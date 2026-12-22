#!/usr/bin/env python3
"""BeebCC memory-report generator — D3 schema v1 (docs/m4-plan.md D3
RESOLVED; PLAN.md §6:139-165, §4:89 lineage, §3:65 artifact rules).

Dual output: human summary on stdout + memory-report.json (machine-
readable, beside the artifact). Determinism: same input + toolchain ->
byte-stable report (NO volatile timestamps anywhere — golden-testable).
Declared budgets only: the report never fabricates a measurement (measured
high-water and cycles stay runner/M6 territory).

Schema v1 (versioned for additive M6 extension):
  provenance  source revision + dirty state, toolchain clang/llvm-mos
              revisions (toolchain/pins.md), target manifest path + sha256,
              target profile, mode, flags, inputs, output
              M5-1 additive: provenance.target (all targets);
              provenance.shadow_api (only with driver -mshadow)
              shadow-mode additive: provenance.shadow_mode (only with
              -mmode=128..135; Master 128 shadow machine mode)
  capacity    mode exclusive ceiling (PLAN §6 table), capacity_bytes,
              load base — manifest-governed (§6:141 &1900 convention).
              M5-1/D3: master128 mode ceilings are IDENTICAL to model-b
              for MODE 0..7 (same VDU family); shadow modes 128..135 are
              Master-only with ceiling &8000 (MRM 'Shadow Screen')
  declared_memory  M5-1/D3 (master128 only): HAZEL/ANDY private exclusion
              + LYNNE/sideways declared budgets — DECLARED ONLY, never
              fabricated (owners M5-2/M5-3 measure)
  sizes       file_size_bytes per output SEPARATE from runtime_footprint
              (§6:153); per-section table (name/start/end/size/
              address-space/class); zero-page ownership (§6:157-163);
              reserved software stack; heap (declared per manifest);
              counting rule: each byte once per address space incl.
              alignment and simultaneous copies
  checks      link-time non-overlap assertions per reservation (§6:153);
              mode-ceiling check; status FITS | OVERFLOW
  overflow    OVERFLOW-only: failing_interval start/end, excess_bytes,
              contributors[] top-N (the §6:153 verbatim requirements)
  relocation  post-1.0 self-relocation only (driver -mrelocate, additive
              schema v1): L, E, extent, stub bytes, footprint zones,
              warnings, governed_by (docs/design/self-relocation.md §4);
              audit BEEBCC-Audit-1.0.4 finding 2 additive: source_interval
              [L, L+file_size) with ceiling bound — BOTH lifetimes (source
              + destination footprint) gate the FITS verdict

Exit: 0 = FITS, 1 = OVERFLOW (diagnostics printed), 2 = usage problem.
Prose addresses use Acorn hex (§2:39); JSON machine values are 0x-strings.
"""

import argparse
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# PLAN.md §6 ceiling table (exclusive ceiling per MODE).
MODE_CEILINGS = {
    0: 0x3000, 1: 0x3000, 2: 0x3000,
    3: 0x4000,
    4: 0x5800, 5: 0x5800,
    6: 0x6000,
    7: 0x7C00,
}

# Master 128 shadow modes (MODE 128..135 = MODE 0..7 with the screen RAM
# separate from main RAM — MRM 'Shadow Screen',
# references/Master_Reference_Manual.txt:7236: "Use of MODE 128 to 135
# instead of MODE 0 to 7 results in the use of a section of memory for the
# screen separate from the main area of RAM"). HIMEM is &8000 regardless
# of the mode number (MRM:1179: "the BASIC variable HIMEM will always have
# the value &8000 when LYNNE is used") — exclusive ceiling 0x8000 for ALL
# of 128..135. Owner directive 2026-12-18; PLAN §6 shadow-mode row pending
# director amendment. -mshadow (provenance.shadow_api) stays orthogonal.
SHADOW_MODE_MIN = 128
SHADOW_MODE_MAX = 135
MODE_CEILINGS.update({m: 0x8000 for m in range(SHADOW_MODE_MIN,
                                               SHADOW_MODE_MAX + 1)})

# lld overflow (tests/m1/run-neg.sh precedent), one or more occurrences.
LDD_OVERFLOW_RE = re.compile(
    r"ld\.lld: error: section '([^']+)' will not fit in region '([^']+)': "
    r"overflowed by (\d+) bytes")

TOP_CONTRIBUTORS = 5   # "largest contributors", §6:153

SECTION_CLASS = {
    ".text": "code",
    ".rodata": "rodata",
    ".data": "data",
    ".bss": "bss",
    ".noinit": "stack",
    ".zp.data": "zero-page",
    ".zp.bss": "zero-page",
}
SKIP_SECTIONS = {".comment", ".llvm_sympart", ".symtab", ".strtab",
                 ".shstrtab", ".debug_info", ".debug_abbrev",
                 ".debug_line", ".debug_str"}


def acorn(v):
    """Acorn hex notation for prose (§2:39)."""
    return f"&{v:04X}"


def die(msg):
    """Tool/usage error: exit 2 — NEVER 1, which is the OVERFLOW verdict
    (the driver distinguishes them; an analysis error must not masquerade
    as an overflow)."""
    print(f"memory-report: error: {msg}", file=sys.stderr)
    sys.exit(2)


def sha256_file(path):
    import hashlib
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def parse_manifest(path):
    m = {}
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            mo = re.match(r"^([A-Za-z0-9_.]+)\s*=\s*([^ #]+)", line)
            if mo:
                # M5-1 fix (latent, found by master128 profile compare):
                # [^ #]+ also matches the line's trailing newline — values
                # WITHOUT a '#' comment carried '\n' (int() consumers masked
                # it; string comparisons would not). Strip.
                m[mo.group(1)] = mo.group(2).strip()
    return m


def manifest_caveat_zones(manifest_path):
    """reloc.caveat.* keys -> [(class, lo, hi), ...]: comma-separated
    0xLO-0xHI intervals, '#' comments stripped — the same parsing as the
    driver. The report cross-checks the driver's -mrelocate warning
    independently (evidence, not a copy of the claim)."""
    zones = []
    with open(manifest_path, "r", encoding="utf-8") as fh:
        for line in fh:
            if not line.startswith("reloc.caveat."):
                continue
            kv = line.split("=", 1)
            if len(kv) != 2:
                continue
            cls = kv[0].strip().split(".", 2)[2]
            val = kv[1].split("#", 1)[0].strip()
            for iv in val.split(","):
                iv = iv.strip()
                if not iv:
                    continue
                m = re.fullmatch(
                    r"(0[xX][0-9a-fA-F]+)-(0[xX][0-9a-fA-F]+)", iv)
                if m:
                    zones.append((cls, int(m.group(1), 16),
                                  int(m.group(2), 16)))
    return zones


def run_quiet(argv):
    p = subprocess.run([str(a) for a in argv], capture_output=True,
                       text=True)
    return p.returncode, p.stdout, p.stderr


def readelf_sections(elf, tc):
    """Section table from readelf -S: name, type, addr, size, flags."""
    rc, out, err = run_quiet([os.path.join(tc, "bin", "llvm-readelf"),
                              "-S", elf])
    if rc != 0:
        die(f"readelf failed: {err.strip()}")
    secs = []
    for line in out.splitlines():
        mo = re.match(
            r"^\s*\[\s*\d+\]\s+(\S+)\s+(\S+)\s+([0-9a-f]+)\s+[0-9a-f]+\s+"
            r"([0-9a-f]+)\s+[0-9a-f]+\s+(\S*)", line)
        if not mo:
            continue
        name, typ, addr, size, flags = mo.groups()
        if name in SKIP_SECTIONS or name.startswith(".debug"):
            continue
        secs.append({
            "name": name,
            "type": typ,
            "start": int(addr, 16),
            "size": int(size, 16),
            "flags": flags.strip(),
            "class": SECTION_CLASS.get(name, "other"),
        })
    return secs


def elf_symbols(elf, tc, names):
    rc, out, _ = run_quiet([os.path.join(tc, "bin", "llvm-nm"), elf])
    syms = {}
    if rc != 0:
        return syms
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 3 and parts[2] in names:
            try:
                syms[parts[2]] = int(parts[0], 16)
            except ValueError:
                pass
    return syms


def git_provenance():
    rc, head, _ = run_quiet(["git", "-C", ROOT, "rev-parse", "HEAD"])
    revision = head.strip() if rc == 0 else None
    rc2, por, _ = run_quiet(["git", "-C", ROOT, "status", "--porcelain"])
    dirty = (rc2 == 0 and por.strip() != "")
    return revision, dirty


def toolchain_provenance(tc):
    rc, ver, _ = run_quiet([os.path.join(tc, "bin", "clang"), "--version"])
    ver = ver.splitlines()[0].strip() if rc == 0 and ver else None
    rev = None
    if ver:
        mo = re.search(r"\b([0-9a-f]{40})\b", ver)
        if mo:
            rev = mo.group(1)
    sdk = None
    pin = os.path.join(tc, ".beebeecc-pin")
    if os.path.isfile(pin):
        with open(pin, "r", encoding="utf-8") as fh:
            sdk = fh.readline().strip() or None
    return {"clang": ver, "llvm_mos_revision": rev, "sdk": sdk}


def build_report(args):
    man = parse_manifest(os.path.join(ROOT, args.manifest))
    for key in ("load.base", "capacity", "zero_page"):
        if key not in man:
            die(f"manifest {args.manifest}: missing key {key}")
    load_base = int(man["load.base"], 0)
    if args.load_base:
        # Driver -mload-base override (owner directive 2026-12-20): the
        # EFFECTIVE link base — capacity/interval follow it; the override
        # is recorded in capacity.governed_by below.
        load_base = int(args.load_base, 0)
    reloc_L = reloc_E = None
    if args.relocate:
        # Driver -mrelocate (post-1.0 self-relocation, owner directive
        # 2026-12-20/21): the LINK base is the exec base E; L (manifest
        # load.base) is where the disc loads the image + the stub entry.
        # capacity/interval follow E; the plan is recorded below.
        reloc_L, reloc_E = args.relocate
        load_base = reloc_E
    profile = man.get("profile", "")
    if profile == "tube-6502":
        # M7 WP3 / decision 0006: the tube-6502 display is HOST-owned —
        # --mode does not apply ("na"); the exclusive ceiling is the
        # manifest display.ceiling = &F800, which for this target is the
        # SOFTWARE STACK TOP (the client MOS copy starts at &F800), not a
        # display boundary.
        if args.mode != "na":
            die("--mode na is required for tube-6502 (display host-owned; "
                "decision 0006)")
        if "display.ceiling" not in man:
            die(f"manifest {args.manifest}: missing key display.ceiling "
                f"(tube-6502 ceiling = software stack top, 0006)")
        ceiling = int(man["display.ceiling"], 0)
    else:
        if args.mode == "na":
            die("--mode na is tube-6502 only (display host-owned, 0006); "
                "this target's display is client-owned")
        ceiling = MODE_CEILINGS[args.mode]
    capacity = ceiling - load_base

    revision, dirty = git_provenance()
    tc = args.toolchain
    prefix_rel = os.path.relpath(tc, ROOT)

    report = {
        "schema": 1,
        "generator": {"tool": "tools/memory-report.py",
                      "milestone": "M4-1"},
        "provenance": {
            "source_revision": revision,
            "source_dirty": dirty,
            "toolchain": dict(toolchain_provenance(tc), prefix=prefix_rel),
            "target_manifest": {"path": args.manifest,
                                "sha256": sha256_file(
                                    os.path.join(ROOT, args.manifest))},
            "target": profile or None,
            "mode": args.mode,
            "flags": json.loads(args.flags_json) if args.flags_json else [],
            "inputs": json.loads(args.inputs_json) if args.inputs_json else [],
            "output": args.output_name,
        },
        "capacity": {
            "mode_ceiling": f"0x{ceiling:x}",
            "capacity_bytes": capacity,
            "load_base": f"0x{load_base:x}",
            "governed_by": ["PLAN.md §6 ceiling table",
                            f"{args.manifest} (load.base)"],
        },
    }
    if args.load_base:
        report["capacity"]["governed_by"].append(
            f"driver -mload-base={args.load_base} override (owner directive "
            f"2026-12-20; the manifest load.base is the default)")
    if reloc_L is not None:
        report["capacity"]["governed_by"].append(
            f"driver -mrelocate=0x{reloc_E:x} (post-1.0 self-relocation: "
            f"link base = exec base E; L = 0x{reloc_L:x} — the disc loads "
            f"at L, the stub copies L->E)")
    if args.shadow:
        # M5-1 D2 additive field: -mshadow selection recorded (the LYNNE
        # API itself is M5-3; this is the CLI-selection breadcrumb).
        report["provenance"]["shadow_api"] = True
    if isinstance(args.mode, int) and SHADOW_MODE_MIN <= args.mode <= SHADOW_MODE_MAX:
        # Shadow-mode additive field (owner directive 2026-12-18): the
        # MACHINE mode number selects shadow display (HIMEM &8000 —
        # MRM 'Shadow Screen'); orthogonal to -mshadow (API selection).
        report["provenance"]["shadow_mode"] = True
        report["capacity"]["governed_by"].append(
            "MRM 'Shadow Screen' (MODE 128..135: screen RAM separate from "
            "main RAM, HIMEM &8000) — PLAN §6 shadow-mode row pending "
            "director amendment (owner directive 2026-12-18)")
    if profile == "tube-6502":
        # M7 WP3 / decision 0006 additive fields: display ownership + the
        # code+data / stack capacity breakdown (manifest-declared). The
        # ceiling (&F800) is the software stack top; the linker places the
        # fixed 2 KiB .noinit stack after code/data/BSS inside the region,
        # so the code+data+BSS budget is enforced exactly (region - stack).
        report["provenance"]["display"] = (
            "host-owned (Tube client — output reaches the host display "
            "via OSWRCH through the Tube; -mmode/-mshadow rejected; "
            "decision 0006)")
        report["capacity"]["governed_by"].append(
            "decision 0006 (ceiling = software stack top &F800 — the "
            "client MOS copy starts there; display host-owned)")
        report["capacity"]["breakdown"] = {
            "code_data": man.get("capacity.code"),
            "stack": man.get("capacity.stack"),
            "note": ("0006 + owner map 2026-12-20: %s code+data + %s "
                     "software stack; the .noinit stack is placed by the "
                     "linker after code/data/BSS within the region "
                     "(worst-case position = the &F000-&F7FF window)"
                     % (man.get("capacity.code"), man.get("capacity.stack"))),
        }
    if profile == "master128":
        # M5-1 D3: master128 declared budgets — DECLARED ONLY, never
        # fabricated (sideways/LYNNE accounting is measured by M5-2/M5-3;
        # this section records the manifest declarations + arithmetic).
        # Mode ceilings are IDENTICAL to model-b (same VDU family) — the
        # capacity section above needs no master128-specific numbers.
        def interval_bytes(v):
            lo, hi = v.split("-")
            return int(hi, 0) - int(lo, 0) + 1
        hazel = man.get("memory.excl.hazel")
        andy = man.get("memory.excl.andy")
        lynne = man.get("memory.decl.lynne")
        sideways = man.get("memory.decl.sideways")
        report["declared_memory"] = {
            "note": ("declared budgets only (D3): HAZEL/ANDY excluded from "
                     "the application allocator (PLAN §8:208); LYNNE + "
                     "sideways are declared budgets with named owners — "
                     "never fabricated measurements"),
            "private_excluded": {
                "hazel": hazel,
                "andy": andy,
                "total_bytes": (interval_bytes(hazel) + interval_bytes(andy)
                                if hazel and andy else None),
                "arm_addresses": ("HAZEL overlays the MOS VDU drivers at "
                                  "&C000-&DFFF (ACCCON bit Y); ANDY is the "
                                  "&8000-&8FFF ROMSEL.RAM segment (Watford "
                                  "ARM memory map)"),
            },
            "lynne_shadow": lynne,
            "sideways": sideways,
            "owners": {"lynne": "M5-3 (shadow screen)",
                       "sideways": "M5-2 (OSBYTE &44/&45 discovery; never "
                                   "assume disposable)"},
        }

    # ---- overflow from the linker (no ELF produced) ------------------------
    if args.lld_error:
        with open(args.lld_error, "r", encoding="utf-8",
                  errors="replace") as fh:
            text = fh.read()
        hits = LDD_OVERFLOW_RE.findall(text)
        if not hits:
            die("--lld-error given but no overflow report found in it")
        # Region intervals: the platform link.ld MEMORY regions (ram =
        # load base .. manifest ceiling; zp = zero-length at __rc31+1).
        ram_lo, ram_hi = load_base, load_base + int(man["capacity"], 0)
        zp_lo = int(man["zero_page"].split("-")[1], 0) + 1  # __rc31+1
        intervals = {"ram": (ram_lo, ram_hi), "zp": (zp_lo, zp_lo)}
        contributors = []
        fail_iv = None
        excess = 0
        for sec, region, nb in hits:
            nb = int(nb)
            contributors.append({"name": sec, "region": region,
                                 "bytes": nb})
            lo, hi = intervals.get(region, (None, None))
            if lo is not None:
                fail_iv = {"start": f"0x{lo:x}", "end": f"0x{hi:x}"}
            excess = max(excess, nb)
        contributors.sort(key=lambda c: -c["bytes"])
        report["sizes"] = {
            "file_size_bytes": {"raw_image": None,
                                "disc_image": None},
            "runtime_footprint_bytes": None,
            "sections": [],
            "zero_page": None,
            "note": "link rejected — no runtime sections measured",
        }
        report["checks"] = {
            "non_overlap": ("link-time region placement rejected the "
                            "payload (lld MEMORY regions: zp LENGTH=0, "
                            "ram load-base..ceiling) — §6:153"),
            "mode_ceiling": {"checked": False},
            "status": "OVERFLOW",
        }
        report["overflow"] = {
            "source": "linker rejection (lld region overflow)",
            "failing_interval": fail_iv,
            "excess_bytes": excess,
            "contributors": contributors[:TOP_CONTRIBUTORS],
        }
        return report

    # ---- ELF analysis (link succeeded) ------------------------------------
    secs = readelf_sections(args.elf, tc)
    rc_names = {f"__rc{i}" for i in range(32)}
    syms = elf_symbols(args.elf, tc, rc_names | {
        "stack_start", "__stack", "__data_start", "__data_load_start",
        "__bbc_reloc_stub", "__reloc_stub_end", "__reloc_stub_off"})

    # Address spaces (§6:153: count each byte once per address space).
    zp_secs = [s for s in secs if s["class"] == "zero-page"]
    main_secs = [s for s in secs if s["start"] >= load_base]
    below = [s for s in secs
             if 0x100 < s["start"] < load_base and s["class"] != "zero-page"]

    def entry(s):
        end = s["start"] + s["size"]
        space = ("zero-page" if s["class"] == "zero-page"
                 else "main" if s["start"] >= load_base else "other")
        return {"name": s["name"], "start": f"0x{s['start']:x}",
                "end": f"0x{end:x}", "size": s["size"],
                "address_space": space, "class": s["class"]}

    footprint_end = max((s["start"] + s["size"] for s in main_secs),
                        default=load_base)
    footprint = footprint_end - load_base
    stack_start = syms.get("stack_start")
    stack_top = syms.get("__stack")

    img_size = os.path.getsize(args.img) if args.img and os.path.isfile(
        args.img) else None
    ssd_size = os.path.getsize(args.ssd) if args.ssd and os.path.isfile(
        args.ssd) else None

    rc0 = syms.get("__rc0")
    rc31 = syms.get("__rc31")
    zp_range = man.get("zero_page", "0x70-0x8F")

    # Pair layout (§6:157-163): __rc0..__rc31 present and contiguous
    # (imag-regs.ld defines them; link.ld ASSERTs the __rc31 endpoint).
    rc_vals = {n: syms.get(n) for n in sorted(rc_names,
                                              key=lambda s: int(s[4:]))}
    pair_ok = (len(rc_vals) == 32
               and all(v == 0x70 + i for i, v in enumerate(rc_vals.values())))
    zp_pair = {"present": len(rc_vals),
               "contiguous_0x70_0x8F": pair_ok if len(rc_vals) == 32 else None,
               "detail": ("all 32 __rcN symbols present, values 0x70..0x8F"
                          if pair_ok else
                          "CHECK — endpoints or contiguity not as declared")}

    # Simultaneous copies (§6:153: count each byte once per address
    # space, including any simultaneous data copies): the platform
    # links .data LMA==VMA (raw image in place, targets/platform/bbc/
    # link.ld TRIM(ram) + M1 verification), so there is NO second copy
    # of initialised data — measured, not assumed.
    dls = syms.get("__data_load_start")
    dvs = syms.get("__data_start")
    if dls is not None and dvs is not None:
        copies = {"data_lma_equals_vma": dls == dvs,
                  "second_copy_present": dls != dvs,
                  "counted": "once (LMA==VMA in place)" if dls == dvs
                             else "REVIEW — LMA != VMA"}
    else:
        copies = {"data_lma_equals_vma": None, "second_copy_present": None,
                  "counted": "not observable (no .data symbols)"}

    # Alignment padding (§6:153): gaps inside the footprint interval are
    # padding, counted once — footprint minus the sum of section sizes.
    main_sum = sum(s["size"] for s in main_secs)
    padding = footprint - main_sum

    report["sizes"] = {
        "file_size_bytes": {"raw_image": img_size,
                            "disc_image": ssd_size},
        "runtime_footprint_bytes": footprint,
        "runtime_footprint_interval": {"start": f"0x{load_base:x}",
                                       "end": f"0x{footprint_end:x}"},
        "alignment_padding_bytes": padding,
        "simultaneous_copies": copies,
        "sections": [entry(s) for s in secs
                     if s["class"] != "other" or s["start"] != 0],
        "zero_page": {
            "range": zp_range,
            "owner": "__rc0..__rc31 portable profile (PLAN §6:163)",
            "endpoints": {"__rc0": f"0x{rc0:x}" if rc0 is not None else None,
                          "__rc31": f"0x{rc31:x}" if rc31 is not None else None},
            "endpoints_ok": rc0 == 0x70 and rc31 == 0x8F,
            "pair_layout": zp_pair,
            "zp_section_sizes": {s["name"]: s["size"] for s in zp_secs},
            "extra_allocations": ("none — zp MEMORY region LENGTH=0 "
                                  "(linker-enforced)" if not below and
                                  all(s["size"] == 0 for s in zp_secs)
                                  else "REVIEW — see sections table"),
        },
        "heap": man.get("heap", "unknown"),
        "reserved_stack": ({"start": f"0x{stack_start:x}",
                            "end": f"0x{stack_top:x}",
                            "bytes": stack_top - stack_start}
                           if stack_start is not None and stack_top is not None
                           else None),
        "counting_rule": ("each byte counted once within each address space, "
                          "including alignment padding and simultaneous "
                          "copies (PLAN §6:153)"),
    }

    if reloc_L is not None:
        # Self-relocation plan (design §4: L, E, extent, stub bytes,
        # footprint zones, warnings, governed_by). Zones parsed from the
        # manifest independently of the driver's warning (cross-check).
        # Stub-at-END deviation (owner directive 2026-12-21): the stub
        # is the LAST copied section; __reloc_stub_off = its LMA offset
        # from E; the disc EXEC address = L + stub_off (*RUN jumps
        # straight to the stub — no head trampoline).
        zones = manifest_caveat_zones(os.path.join(ROOT, args.manifest))
        stub = syms.get("__bbc_reloc_stub")
        stub_end = syms.get("__reloc_stub_end")
        stub_off = syms.get("__reloc_stub_off")
        overlaps = [{"class": cls, "start": f"0x{lo:x}", "end": f"0x{hi:x}"}
                    for (cls, lo, hi) in zones
                    if reloc_E <= hi and lo < footprint_end]
        # Audit BEEBCC-Audit-1.0.4 finding 2: the SOURCE interval [L,
        # L+file_size) — the loaded image + stub entry live at L, a
        # SEPARATE lifetime from the destination footprint measured from
        # E. Both intervals are emitted; the FITS verdict below bounds
        # BOTH against the mode ceiling.
        source_interval = None
        if img_size is not None:
            src_end = reloc_L + img_size
            source_interval = {
                "start": f"0x{reloc_L:x}",
                "end": f"0x{src_end:x}",
                "extent_bytes": img_size,
                "ceiling": f"0x{ceiling:x}",
                "ok": src_end <= ceiling,
                "excess_bytes": max(0, src_end - ceiling),
            }
        report["relocation"] = {
            "load_base": f"0x{reloc_L:x}",
            "exec_base": f"0x{reloc_E:x}",
            "note": ("link-at-exec-base split (design §1-§2; stub-at-END "
                     "deviation, owner directive 2026-12-21): the image "
                     "is LINKED at E and LOADED at L; the end-of-image "
                     "stub copies L->E forward (dst<src — safe under "
                     "overlap) then JMPs to the code head E+0 (crt0); "
                     "disc LOAD = L, EXEC = L + stub_offset; zero fixups. "
                     "BOTH lifetimes bounded (audit BEEBCC-Audit-1.0.4 "
                     "finding 2): source interval [L, L+file_size) + "
                     "stub entry, and destination footprint incl. BSS + "
                     "stack, against the mode ceiling"),
            "extent_bytes": footprint,
            "extent_interval": {"start": f"0x{reloc_E:x}",
                                "end": f"0x{footprint_end:x}"},
            "source_interval": source_interval,
            "stub_offset_bytes": stub_off,
            "stub_bytes": (stub_end - stub)
                          if stub is not None and stub_end is not None
                          else None,
            "stub_location": f"0x{stub:x}" if stub is not None else None,
            "stub_end": f"0x{stub_end:x}" if stub_end is not None else None,
            "disc_exec_address": (f"0x{reloc_L + stub_off:x}"
                                  if stub_off is not None else None),
            "exit_contract": ("soft reset (lib bbc_reset — the &FFFC "
                              "reset-vector fetch), NOT RTS: run-and-reset "
                              "artefact (design §2; owner directive "
                              "2026-12-21)"),
            "footprint_zones": overlaps,
            "warnings": ([args.reloc_warning] if args.reloc_warning else []),
            "governed_by": ["docs/design/self-relocation.md §1-§7",
                            f"{args.manifest} (reloc.floor/reloc.caveat.*)",
                            "artifacts/self-relocation-probes/page-sweep/"
                            "REPORT.txt"],
        }

    fits = footprint_end <= ceiling
    src_violation = None
    rl_src = (report.get("relocation") or {}).get("source_interval")
    if rl_src is not None and not rl_src["ok"]:
        fits = False
        src_violation = rl_src
    report["checks"] = {
        "non_overlap": {
            "enforced_by": ["lld MEMORY regions (link.ld): zp LENGTH=0, "
                            f"ram {acorn(load_base)}..{acorn(ceiling)}",
                            "link.ld ASSERT __rc31 == &8F"],
            "result": ("link accepted every section within its reserved "
                       "region — §6:153 non-overlap holds"),
        },
        "mode_ceiling": {"footprint_end": f"0x{footprint_end:x}",
                         "ceiling": f"0x{ceiling:x}",
                         "ok": fits},
        "status": "FITS" if fits else "OVERFLOW",
    }
    if fits:
        report["overflow"] = None
    else:
        by_size = sorted((s for s in secs if s["start"] >= load_base),
                         key=lambda s: -s["size"])
        if src_violation is not None:
            # Audit finding 2: the SOURCE interval overran the ceiling (the
            # destination may fit on its own — the excess/interval reported
            # here are the source's; both lifetimes are in the report).
            report["overflow"] = {
                "source": ("self-relocation source interval exceeds the "
                           "mode ceiling (audit BEEBCC-Audit-1.0.4 "
                           "finding 2)"),
                "failing_interval": {"start": f"0x{ceiling:x}",
                                     "end": src_violation["end"]},
                "excess_bytes": src_violation["excess_bytes"],
                "contributors": [{"name": s["name"], "bytes": s["size"]}
                                 for s in by_size[:TOP_CONTRIBUTORS]],
                "note": (f"loaded image at {src_violation['start']} "
                         f"({src_violation['extent_bytes']:,} B); "
                         f"destination footprint_end "
                         f"0x{footprint_end:x} "
                         f"{'also exceeds' if not (footprint_end <= ceiling) else 'fits'}"),
            }
        else:
            excess = footprint_end - ceiling
            report["overflow"] = {
                "source": "driver-side mode-ceiling check (link succeeded)",
                "failing_interval": {"start": f"0x{ceiling:x}",
                                     "end": f"0x{footprint_end:x}"},
                "excess_bytes": excess,
                "contributors": [{"name": s["name"], "bytes": s["size"]}
                                 for s in by_size[:TOP_CONTRIBUTORS]],
            }
    return report


def human_summary(report):
    """Human summary on stdout (§3:65 / D3 dual output). Acorn hex in
    prose (§2:39). No timestamps (byte-stability discipline extends to
    stdout too)."""
    c = report["capacity"]
    p = report["provenance"]
    print(f"memory report (schema v1): MODE {p['mode']}  target manifest "
          f"{p['target_manifest']['path']}")
    if p.get("shadow_mode"):
        print("  shadow mode (MODE 128..135): screen RAM relocated to "
              "LYNNE — HIMEM &8000 (MRM 'Shadow Screen')")
    if p.get("target") == "tube-6502":
        print("  tube-6502: display HOST-owned (OSWRCH via Tube; 0006) — "
              "ceiling = software stack top, not a display boundary")
        bd = c.get("breakdown")
        if bd:
            print(f"  capacity breakdown: code+data {bd['code_data']} + "
                  f"stack {bd['stack']}")
    print(f"  load base {acorn(int(c['load_base'], 0))}  "
          f"ceiling {acorn(int(c['mode_ceiling'], 0))}  "
          f"capacity {c['capacity_bytes']:,} B")
    rl = report.get("relocation")
    if rl:
        print(f"  relocation: L {acorn(int(rl['load_base'], 0))} -> E "
              f"{acorn(int(rl['exec_base'], 0))}; extent "
              f"{rl['extent_bytes']:,} B; stub@end "
              f"{rl['stub_bytes'] if rl['stub_bytes'] is not None else '?'} B; "
              f"exit = soft reset (run-and-reset)")
        si = rl.get("source_interval")
        if si:
            print(f"    source interval {si['start']}..{si['end']} "
                  f"({si['extent_bytes']:,} B loaded at L) vs ceiling "
                  f"{si['ceiling']}: "
                  + ("ok" if si["ok"] else
                     f"EXCEEDS by {si['excess_bytes']:,} B"))
        for z in rl["footprint_zones"]:
            print(f"    caveat zone overlap: {z['start']}-{z['end']} "
                  f"({z['class']})")
        for w in rl["warnings"]:
            print(f"    {w}")
    dm = report.get("declared_memory")
    if dm:
        pe = dm["private_excluded"]
        print(f"  declared (master128): private excluded HAZEL "
              f"{pe['hazel']} + ANDY {pe['andy']} = {pe['total_bytes']:,} B; "
              f"LYNNE {dm['lynne_shadow']} (M5-3); sideways {dm['sideways']} "
              f"(M5-2) — declared budgets only")
    if report["checks"]["status"] == "FITS":
        s = report["sizes"]
        fi = s.get("runtime_footprint_interval")
        raw = s["file_size_bytes"].get("raw_image")
        disc = s["file_size_bytes"].get("disc_image")
        print(f"  file size (raw image)   {raw:,} B" if raw is not None
              else "  file size (raw image)   n/a")
        if disc is not None:
            print(f"  file size (disc image)   {disc:,} B")
        print(f"  runtime footprint       {s['runtime_footprint_bytes']:,} B "
              f"({fi['start']}..{fi['end']})" if fi else
              f"  runtime footprint       {s['runtime_footprint_bytes']:,} B")
        zp = s["zero_page"]
        print(f"  zero page {zp['range']}: endpoints __rc0={zp['endpoints']['__rc0']} "
              f"__rc31={zp['endpoints']['__rc31']} "
              f"({'OK' if zp['endpoints_ok'] else 'MISMATCH'}); "
              f"pair layout: {zp['pair_layout']['detail']}; "
              f"extra allocations: {zp['extra_allocations']}")
        cp = s["simultaneous_copies"]
        print(f"  simultaneous copies: {cp['counted']}; "
              f"alignment padding: {s['alignment_padding_bytes']:,} B")
        st = s.get("reserved_stack")
        if st:
            print(f"  reserved software stack {st['start']}..{st['end']} "
                  f"({st['bytes']:,} B); heap: {s['heap']}")
        print("  status: FITS (non-overlap enforced at link; footprint "
              "within the mode ceiling)")
    else:
        o = report["overflow"]
        fi = o["failing_interval"]
        print(f"  status: OVERFLOW — payload does not fit (PLAN §6:153)")
        print(f"  failing interval: {fi['start']}..{fi['end']}")
        print(f"  excess bytes: {o['excess_bytes']:,}")
        print("  largest contributors:")
        for contrib in o["contributors"]:
            print(f"    {contrib['name']}: {contrib['bytes']:,} B")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--toolchain", required=True)
    ap.add_argument("--manifest", required=True,
                    help="target manifest, repo-relative")
    ap.add_argument("--mode", required=True,
                    help="display mode 0..7 or 128..135 (shadow); 'na' "
                         "for tube-6502 (display host-owned — 0006; the "
                         "ceiling comes from the manifest instead)")
    ap.add_argument("--elf")
    ap.add_argument("--img")
    ap.add_argument("--ssd")
    ap.add_argument("--flags-json")
    ap.add_argument("--inputs-json")
    ap.add_argument("--output-name")
    ap.add_argument("--lld-error")
    ap.add_argument("--shadow", action="store_true",
                    help="driver -mshadow passthrough (M5-1 D2: Master 128 "
                         "shadow-screen API selection; recorded in "
                         "provenance, additive schema v1)")
    ap.add_argument("--load-base",
                    help="driver -mload-base override (0x hex, owner "
                         "directive 2026-12-20): the EFFECTIVE link base "
                         "— capacity/interval reflect the override, "
                         "recorded in capacity.governed_by")
    ap.add_argument("--relocate",
                    help="driver -mrelocate plan (post-1.0 self-relocation, "
                         "owner directive 2026-12-20/21): '0xL,0xE' — L = "
                         "load base (disc metadata; stub entry), E = exec "
                         "base = the LINK base (capacity/interval follow "
                         "it). Records the relocation section: extent, "
                         "stub bytes, footprint zones, warnings "
                         "(docs/design/self-relocation.md §4)")
    ap.add_argument("--reloc-warning",
                    help="the driver's one-line -mrelocate caveat warning "
                         "(recorded verbatim in the relocation section)")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    # -mload-base override (owner directive 2026-12-20): 0x-hex only.
    if args.load_base is not None and \
            not re.fullmatch(r"0[xX][0-9a-fA-F]+", args.load_base):
        die(f"--load-base {args.load_base!r} invalid: expected 0x-hex "
            f"(e.g. 0xc000)")
    # -mrelocate plan (post-1.0): '0xL,0xE' — both 0x-hex.
    if args.relocate is not None:
        m = re.fullmatch(r"(0[xX][0-9a-fA-F]+),(0[xX][0-9a-fA-F]+)",
                         args.relocate)
        if not m:
            die(f"--relocate {args.relocate!r} invalid: expected '0xL,0xE' "
                f"(e.g. 0x1900,0x400)")
        args.relocate = (int(m.group(1), 16), int(m.group(2), 16))

    # Mode parsing: int 0..7 / 128..135 (shadow), or "na" (tube-6502 only
    # — validated against the manifest profile in build_report).
    if args.mode != "na":
        try:
            args.mode = int(args.mode)
        except ValueError:
            die(f"mode {args.mode!r} invalid: expected 0..7, 128..135 "
                f"(shadow) or 'na' (tube-6502 only)")
        if args.mode not in MODE_CEILINGS:
            die(f"mode {args.mode} not in 0..7 or 128..135 (shadow)")
    if not args.lld_error and not (args.elf and args.img):
        die("--elf and --img required (unless --lld-error)")

    report = build_report(args)
    with open(args.out, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2)
        fh.write("\n")
    human_summary(report)
    sys.exit(0 if report["checks"]["status"] == "FITS" else 1)


if __name__ == "__main__":
    main()