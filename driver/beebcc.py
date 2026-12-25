#!/usr/bin/env python3
"""BeebCC driver — the M4-1 build interface (docs/m4-plan.md D2 RESOLVED;
PLAN.md §3:54-65, §2:39, §6:139-165).

A small Python 3 driver (§3:54): compile, link, disk packaging and memory
reporting stay separate steps so each can be diagnosed in isolation.

D2 MUST surface:
  - Canonical spellings (§3:59-63): -mtarget=model-b|master128|tube-6502
    (M5-1: master128 SUPPORTED — the M4-1 leg-C rejection flipped per
    docs/m5-plan.md D2; M7 WP3: tube-6502 SUPPORTED per decision 0006),
    -mmode=0..7|128..135 (§6
    ceiling table + Master 128 shadow modes — owner directive
    2026-12-18; default 7 = the manifest's first configuration;
    REJECTED for tube-6502 — the display is host-owned there, 0006),
    -mshadow (Master 128 shadow-screen API selection — D2; requires
    -mtarget=master128; the LYNNE API itself is M5-3; ORTHOGONAL to
    the mode number — -mmode=128..135 selects the MACHINE shadow mode,
    -mshadow selects the shadow-screen API; the combination is valid;
    REJECTED for tube-6502 — display host-owned),
    -mfs=adfs|dfs (M5-4b D2 decision: filing-system selection for disc
    output; no collision with the M4 reserved flags or -mshadow/-mcpu
    rejection),
    -mload-base=<0xHEX> (OWNER DIRECTIVE 2026-12-20: override the
    manifest load.base for ANY target whose manifest declares it —
    canonical 0x-hex spelling, §2:39; bounds validated against the
    manifest geometry: strictly above memory.excl.low, strictly below
    the declared stack window (stack.window) / display.ceiling — loud
    rejection outside; REJECTED with -o FILE.rom (ROM geometry is
    IMAGE-FORMAT-governed, decision 0012) and with -S/-c (no link)),
    -mrelocate=<0xHEX> (post-1.0 OWNER DIRECTIVE 2026-12-20/21:
    self-relocation — design docs/design/self-relocation.md; stub-at-end
    deviation owner directive 2026-12-21). The image is LINKED at the
    user-chosen exec base E (zero fixups: absolute addresses are correct
    at E) and LOADED at the manifest load base L; a position-independent
    stub at the IMAGE END (.bbc.reloc_stub, after .data — the last
    copied section) copies L->E and JMPs to the code head E+0 (crt0
    chain). Validation: E >= reloc.floor (manifest key, &0400), E < L
    (move lower only); REJECTED with -S/-c, -o FILE.rom and
    -mtarget=tube-6502 (out of scope — owner: nothing free below &0800
    there). Exit contract (owner 2026-12-21): relocated programs exit by
    SOFT RESET (lib bbc_reset(), &FFFC reset-vector fetch), NOT RTS —
    run-and-reset artefact (the footprint occupies MOS structures by
    design). ONE concise warning when the footprint [E, E+extent)
    overlaps manifest caveat zones (reloc.caveat.* keys — page-sweep/
    recon map); informs, never blocks. Disc metadata + .inf sidecars
    carry load = L and exec = L + stub_offset (the stub's end-of-image
    location — *RUN jumps straight to the stub; no head trampoline).
    Audit BEEBCC-Audit-1.0.4 finding 2 — independent bounds BEFORE
    packaging against the active MODE ceiling (single table:
    tools/memory-report.py): (a) the SOURCE interval [L, L+file_size)
    (the disc loads + *RUNs the image at L — the link only bounds the
    destination at E), (b) the stub span + entry (L + stub_offset),
    (c) the destination runtime footprint incl. BSS + stack. Any
    violation is rejected loudly with interval + excess; no bootable
    artefact is promoted; the memory report emits BOTH intervals.
    Default builds: byte-identical (stub linked only with the flag).
    Sound guidance range &0400-&07FF documented, not enforced
    (docs/memory-guide.md).
    -O0/-O2/-Os (and any other -O*) passthrough with NO implicit default
    optimisation (no -O flag -> nothing passed; the default choice is the
    M6 measurement decision, PLAN §10), -o FILE.ssd | FILE.adl | FILE.bin
    | FILE.rom.
  - Disc packaging defaults (D10 owner standing directive, M5-4b):
    master128's DEFAULT disc artifact is the ADFS .adl (L format,
    655,360 B, via tools/mkadfs.py); DFS .ssd only on explicit request
    (-o FILE.ssd extension, or -mfs=dfs). model-b's manifest
    filing_system=dfs is the native default; .adl there is non-native
    (requires an ADFS ROM + 1770 controller) — noted, not rejected
    (decision 0007). Resolution
    rule: -mfs=... selects explicitly and the extension must agree;
    without -mfs the extension names the disc kind and the target
    manifest declares the default filing system.
  - CPU derived from the target (§2:39): model-b -> nmos-6502,
    master128 -> 65c12 NMOS subset (explicit list in the manifest),
    tube-6502 -> nmos-6502 (NMOS subset rule; 65C102/JIT owner
    variants — 0006); incompatible CPU overrides are REJECTED with an
    explanation — no CPU escape hatch.
  - Artifact rules (§3:65): disk builds place ELF + listing + raw image +
    disk metadata + memory report alongside the .ssd; .bin builds place
    ELF + listing + raw image + memory report (no disk metadata —
    disk-build-only). Every LINKED output kind also emits an mmb_utils
    .inf sidecar unconditionally (owner directive 2026-12-20: no flag):
    every primary output gets FILE.inf; the mmb_utils-consumable twin is
    written beside each described artifact (<file>.inf) — FILE.bin.inf
    for .bin, FILE.img.inf for disc raw payloads, FILE.rom.inf for .rom.
    Sidecars use CRC-16/CCITT-FALSE
    (poly 0x1021, init 0xFFFF, no reflect, no final XOR) over the exact
    described bytes. Disc sidecars sit ALONGSIDE the disc image; the
    disc byte layout is unchanged. -S/-c emit no sidecar (no linked
    output geometry exists).
  - Disc-less outputs are first-class (owner directive 2026-12-20):
    -o FILE.bin and -o FILE.rom complete without invoking any disc
    builder (mkssd/mkadfs/beebdisc). ROM .inf load/exec identity is the
    driver's actual payload placement &8000+header-end; -mrom-workspace
    moves writable VMAs below &8000 and does NOT change that placement.
  - ROM profile (§13.3 P1, decision 0012): -o FILE.rom builds a bank-
    agnostic 16KB paged ROM image (NAUG §17.1 header via tools/mkrom.py +
    the linked payload; ROM-profile linker config targets/platform/bbc/
    link-rom.ld staged as link.ld; payload base = &8000 + header end,
    ceiling &C000 — the ROM window is OUTSIDE the manifest main-RAM
    profile, so the memory report is skipped for .rom: extent is enforced
    by the lld region + the mkrom read-back gate — RECORDED deviation, not
    a silent drop). Artifacts: .rom + .img/.elf/.map byproducts. -mfs is
    REJECTED with .rom (a ROM has no filing system). EPROM-safe workspace
    (decision 0016 option (a), review wave 3 item 4): -mrom-workspace=
    <base>:<size> moves the writable sections (.data VMA / .bss / stack)
    to main RAM entirely below the window — the image then carries only
    ROM-resident bytes (.text/.rodata/.data LMAs; crt0 copies .data at
    startup) and works in an EPROM/socket; without the flag the own-page
    layout is kept (SIDEWAYS RAM only, 0014 edge case) with a loud build
    warning. The flag requires -o FILE.rom (rejected otherwise).
  - Language-ROM path (§13.3 WP3, decision 0014): -mrom-lang builds a
    LANGUAGE ROM header — the bbc-rom hook contract wires the end user's
    C entry points into the NAUG §17.1 vectors: the linked image MUST
    define bbc_rom_lang (the language entry — a normal C function the MOS
    JMPs to with A=1; it never returns; crt0 does NOT run for it: no
    .data copy / .bss zero / software-stack init — the entry must be
    self-contained, NAUG §17.3.1) and MAY define bbc_rom_svc (a service
    entry override; absent -> the linked program entry, as every other
    .rom build). The driver resolves both symbols from the link
    (llvm-nm) and feeds them to mkrom --lang-entry/--service-entry; the
    type bits derive (0xC2 lang+svc). Missing bbc_rom_lang with
    -mrom-lang is a clear failure (§3:65) — no guessing. BeebCC ships NO
    language (owner decision 1): the convention is the tooling surface,
    the language is the end user's. ROM output only; recipe:
    docs/wp3-language-rom-recipe.md.
  - Failure clarity (§3:65): unsupported options explained + nonzero exit;
    NEVER leave stale output looking like a successful build — everything
    is built in a staging directory, promoted only on success, and all
    staging + partials are cleaned up on failure. Previous outputs for the
    same -o target are MOVED OUT (quarantined, v1.0.17 WP3/ADR 0019;
    v1.0.18 F-26 ownership fix) BEFORE building, so a failed build can
    never leave a previous success looking current — and the moved files
    stay RECOVERABLE (quarantine retained on failure; on success ONLY
    the current build's own quarantine is discarded, after content
    validation — previous builds' quarantines are never touched, no
    name/prefix matching; ADR 0019 update). Audit
    BEEBCC-Audit-1.0.4 finding 1: the COMPLETE destination list is
    preflighted before ANY removal — directories, symlinks, input aliases
    and conflicting outputs are refused with a clear error and NOTHING
    deleted; staging is a unique PRIVATE mkdtemp directory (recursive
    cleanup limited to this invocation's own directory); builds sharing
    an output directory are SERIALISED (flock on a temp-dir lock file —
    the fixed-name memory-report.json is otherwise ambiguous under
    simultaneous builds). Audit follow-up WP1 (alias data-loss defect):
    preflight canonicalisation is os.path.realpath (symlinks resolved,
    parent directories included) plus device+inode identity checks —
    input/output symlink AND hard-link aliases are refused before ANY
    removal; regression: tests/driver/run-alias-preflight.sh.
  - Command echo on by default (§3:54): every external command is printed
    before execution (satisfies §3:65 "verbose commands" with no extra flag).
  - Platform wrapping: the pinned clang wrapper (mos-bbc-clang, which
    applies targets/platform/bbc/clang.cfg through the installed platform
    config — never bypassed, never modified) + the target manifest
    (load base, zero page, stack, capacity) governs the link. The load
    base flows to lld as -Wl,--defsym=__bbc_load_base (consumed by the
    platform link.ld MEMORY ram region; M6-E00 owner directive — the
    &1900 literal is gone). -mload-base=<0xHEX> (owner directive
    2026-12-20) replaces the manifest value BEFORE it flows here (the
    same defsym + disc load/exec path; bounds-checked against the
    manifest geometry; the memory report records the override).

PASSTHROUGH (D2 tested-cheap set): -S, -c (the driver adds -fno-lto
automatically — platform configs default to -flto, so bare -S/-c would
emit IR; toolchain/pins.md), -I, -D, -Werror, dependency files
(-M*, -MF, -MT, -MP — compile-only: joined AND separated spellings are
parsed, every dependency destination is planned/preflighted like any
other output, v1.0.12 F-11), multiple input TUs (separate compilation =
multi-TU link), other -W* / -Wl,* flags forwarded to clang.
v1.0.12 filesystem-safety option sweep: -include/-imacros values
(separated AND joined) are protected file inputs (F-12); file-WRITING
clang options outside the plan (-MJ, -save-temps, -index-store-path,
-fmodules-cache-path), the -Xclang/-Xassembler/-Xlinker escape hatches,
joined -oFILE and -Wl,-o/--output are rejected explicitly (loud, never
silent); dependency options on a LINK build are rejected (compile-only
concept; clang rejects -M* with -o and multiple inputs anyway).
v1.0.13 filesystem-planning correctness (audit of v1.0.12, F-14/F-15):
implicit dep destinations are OUTPUT-derived (<dir of -o>/<stem>.d —
MEASURED, not guessed) and passed to clang explicitly as -MF so planned
== actual always (F-14; multi-input: clang rejects before writing any
dep — nothing is registered, nothing is removed). EVERY build runs a
compiler-native dependency discovery (-M pass, ~9 ms): the full set of
files clang will READ (forced includes resolved through the REAL search
path + ordinary #include headers + TUs) is protected by resolved
identity before any destructive operation (F-15 — closes the
search-path-resolved -include/-imacros and ordinary-#include collision
exposures). @file response files are rejected (clang would expand them
into arbitrary options outside the plan).
-STRETCH landed: the listing artifact is the link map (-Wl,-Map), wired
by the driver; a user-supplied map flag is rejected with an explanation
(the driver reserves the flag so the artifact set stays deterministic).
v1.0.16 filesystem-safety corrections (audit of v1.0.15, F-21/F-22):
the assembler .include/.incbin literal scan is now LABEL-aware,
RECURSIVE (cycle-safe) and language-aware (-x assembler); the dep-token
ambiguity detection is an EXACT DFS over separator positions with
existence pruning (no complexity threshold — the v1.0.15 k>=3
single-position limit let multi-backslash names escape); publication
destinations are revalidated immediately before publication (WP3;
ADR draft build/adr-drafts/0018). DEFERRED (recorded, M8 candidates):
curated warnings polish, response files, other targets.
v1.0.17 filesystem-safety corrections (audit of v1.0.16, F-23/F-24;
F-23-QA-1 remediation: comment normalisation before line matching —
a separator comment SPANNING lines is invisible to the line-based
matchers and bypassed protection, QA-reproduced; F-25 remediation:
the .incbin/.include quoted-name capture is ESCAPE-AWARE — an escaped
quote inside the filename no longer truncates the captured name (the
assembler opens the DECODED name; MEASURED escape table), closing the
escaped-quote collision silent-overwrite gap, QA-delta-reproduced):
the .include/.incbin scan separator grammar covers the no-whitespace
and C-comment-separated forms the pinned assembler accepts (MEASURED;
the v1.0.16 `\\s+` requirement let `.incbin"app.img"` bypass
protection); CPP-class inputs (.S / -x assembler-with-cpp) are scanned
through the compiler's own '-E' expansion in the build's include
context (the text the assembler actually reads — macro-generated
filenames/directives, -D, #if, nested #include; '-E' verified
zero-write, rc!=0 fails closed before any destructive op; plain .s
stays raw). Stale-output cleanup is QUARANTINE-based (WP3; ADR 0019;
v1.0.18 F-26: quarantine cleanup is ownership-based — the per-
invocation mkdtemp path + recorded entry names THIS run created, with
content validation; NO name/prefix matching, previous builds'
quarantines always retained until manual cleanup): previous outputs
are moved to a private per-invocation quarantine directory —
recoverable on failure.

Usage:  beebcc -mtarget=model-b -mmode=7 -Os hello.c -o hello.ssd
        beebcc -mtarget=model-b -mmode=2 -Os sprite.c -o sprite.bin
        beebcc -mtarget=master128 -mmode=2 -mshadow -O2 demo.c -o demo.adl
        beebcc -mtarget=master128 -mmode=7 -O0 demo.c -mfs=dfs -o demo.ssd
        beebcc -mtarget=master128 -mmode=128 -O2 demo.c -o demo.adl
        beebcc -mtarget=tube-6502 -Os sieve.c -o sieve.ssd
        beebcc -mtarget=tube-6502 -Os -mload-base=0xC000 sieve.c -o sieve.ssd
            (owner directive 2026-12-20: -mload-base overrides the manifest
            load.base — 0x-hex, bounds-checked against the manifest geometry;
            rejected for .rom builds and -S/-c)
        beebcc -mtarget=model-b -mrelocate=0x0400 -Os hello.c -o hello.ssd
            (post-1.0 self-relocation, owner directive 2026-12-20/21: link at
            exec base E=0x0400, load at the manifest load.base L; run-and-reset
            exit contract — docs/design/self-relocation.md)
        beebcc -mtarget=master128 -Os svc.c -o svc.rom   (§13.3 P1: 16KB
            bank-agnostic paged ROM image via tools/mkrom.py; target is
            the code-legality/manifest source, the image format is
            target-independent — 0007)
        beebcc -mtarget=master128 -Os -mrom-lang lang.c -o lang.rom
            (§13.3 WP3: LANGUAGE ROM header — bbc-rom hook contract: the
            image must define bbc_rom_lang (language entry, never
            returns; crt0 bypassed) and may define bbc_rom_svc (service
            entry override; absent = program entry). BeebCC ships no
            language — owner decision 1; recipe:
            docs/wp3-language-rom-recipe.md)
        beebcc --version              (M8 WP3: version + toolchain pins)
        (-mmode=0..7 | 128..135; MODE 128..135 = Master 128 shadow modes:
        MODE 0..7 with the screen in LYNNE RAM, HIMEM &8000 — MRM
        'Shadow Screen', owner directive 2026-12-18; -mmode/-mshadow are
        REJECTED for tube-6502 — the display is host-owned, 0006)
"""

import hashlib
import json
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile

try:
    import fcntl          # POSIX flock — output-directory serialisation
except ImportError:       # non-POSIX host: best effort, noted at use
    fcntl = None

# Report-tool exit contract (tools/memory-report.py): 0 = FITS,
# 1 = OVERFLOW (diagnostics in the report), 2 = tool/usage error.
REPORT_RC_OVERFLOW = 1

# ---- version home (M8 WP3, docs/m8-plan.md) ---------------------------------
# BEEBCC_VERSION is the ONE place for the SDK version string (the Makefile
# VERSION variable is the build-side mirror; tests/m8/run-m8-release.sh
# asserts the two agree). Pin strings are never duplicated here: they are
# read from toolchain/pins.md (single source) at runtime; the mirror below
# is a drift-guarded fallback for installed trees without pins.md (the
# --version output flags the degraded path explicitly — §3:78 doctrine).
BEEBCC_VERSION = "1.0.24"
_PINS_MIRROR = {
    "sdk_tag": "v23.4.0",
    "sdk_commit": "327de902ffc49f8455ca5447b7682bc77be5de05",
    "compiler_commit": "a40207a371b60ff787ece46817d9c0f62eada719",
}

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# -mmode validation is 0..7 or 128..135 (shadow). The ceiling table lives in
# tools/memory-report.py, the single consumer of the ceilings — one table,
# one owner. Shadow modes: MODE 128..135 = MODE 0..7 with the screen RAM
# separate from main RAM (LYNNE), HIMEM &8000 (MRM 'Shadow Screen',
# references/Master_Reference_Manual.txt:7236; owner directive 2026-12-18) —
# master128 only; -mshadow stays the orthogonal API-selection flag.
SHADOW_MODE_MIN = 128
SHADOW_MODE_MAX = 135
DEFAULT_MODE = 7          # manifest display.mode = 7 (first configuration)
# -mstack-size=<bytes> (external review wave 3, P2): the software-stack budget
# override. The reserve lives in targets/platform/bbc/stack.S (.noinit); the
# driver compiles that file into the link with -D__bbc_stack_size=<bytes> only
# when the flag is given, so the DEFAULT build keeps the precompiled libc.a
# reserve (0x800) byte-identical. STACK_SIZE_MIN is the sensible floor (a stack
# below it cannot hold a call chain — rejected loudly); the upper bound is the
# manifest ram region (display.ceiling - load.base), checked in main once the
# geometry is known (a larger stack can never fit — rejected before compiling).
STACK_SIZE_MIN = 0x40
# -mrom-workspace=<base>:<size> (decision 0016 option (a), owner
# 2026-12-19; review wave 3 item 4): EPROM-safe ROM images put the
# writable sections (.data VMA / .bss / .noinit stack — link-rom.ld's
# ramws region) in a user-specified MAIN-RAM workspace; the image
# itself carries only ROM-resident bytes (.text/.rodata/.data LMAs;
# crt0 __copy_data copies at startup). ROM-only flag: requires
# -o FILE.rom. Bounds: the workspace sits entirely below the
# &8000-&BFFF paged window (fixed hardware paging, NAUG §17.1 — not
# header math, so the literal does not duplicate mkrom's math) and
# above &100 (MOS/ZP territory); the size floor mirrors
# STACK_SIZE_MIN's reasoning (the link itself fails on overflow —
# §6:153). Without the flag the ROM build keeps the own-page layout
# (sideways-RAM only, 0014 edge case) and the driver warns loudly.
ROM_WS_WINDOW_LO = 0x8000    # paged-ROM window floor (hardware, NAUG §17.1)
ROM_WS_BASE_MIN = 0x100      # below: MOS/ZP territory
ROM_WS_SIZE_MIN = 0x40       # sensible floor (mirrors STACK_SIZE_MIN)
TARGET = "model-b"        # documented default (the manifest first configuration)
# M5-1 (docs/m5-plan.md D2): master128 SUPPORTED — the M4-1 leg-C rejection
# ("planned for M5") is flipped. M7 WP3: tube-6502 SUPPORTED (decision
# 0006; targets/tube-6502/manifest.txt + tube-crt0.S identity probe).
# CPU is derived from the target (§2:39): model-b -> nmos-6502,
# master128 -> 65c12 NMOS subset (manifest cpu.list), tube-6502 ->
# nmos-6502 (NMOS subset rule; 65C102/JIT owner variants — 0006).
SUPPORTED_TARGETS = ("model-b", "master128", "tube-6502")
TARGET_CPU = {
    "model-b": "nmos-6502",
    "master128": "65c12 NMOS subset (explicit list in the manifest)",
    "tube-6502": "nmos-6502 (NMOS subset rule; 65C102/JIT owner variants — 0006)",
}
UNSUPPORTED_TARGET_MILESTONE = {
    # tube-6502 moved here -> SUPPORTED (M7 WP3). Later profiles (Model A,
    # B+ 64/128, ...) register their milestone here when planned.
}

# lld overflow report (tests/m1/run-neg.sh precedent):
#   ld.lld: error: section '.x' will not fit in region 'r': overflowed by N bytes
LDD_OVERFLOW_RE = re.compile(
    r"ld\.lld: error: section '([^']+)' will not fit in region '([^']+)': "
    r"overflowed by (\d+) bytes")

# FP runtime wiring (PLAN §13.1 P1, 0013 §1): build/fp/libfp.a (tools/
# build-libfp.sh) is appended at the user link position WHEN PRESENT —
# archive precedence resolves the frozen float-core libcalls before the
# implicit platform libs; with no FP symbols referenced nothing is
# extracted, so non-FP images stay byte-identical. If a link fails on an
# undefined FP symbol and libfp.a is absent, the error is FP-specific
# (libcrt is the fallback only when it is itself linked in).
#
# QA INFO (v1.0.15, recorded for the record — NOT a defect): a user `-x c`
# is STICKY per clang semantics and reaches the appended libfp.a too; clang
# then treats the archive as C source and fails LOUDLY (rc=1, diagnostic
# names the archive) — no silent mis-compile, no filesystem corruption.
# Same class as the documented `-x` stickiness cases (F165/F167).
FP_LIBCALLS = (
    "__addsf3", "__subsf3", "__mulsf3", "__divsf3",
    "__eqsf2", "__nesf2", "__ltsf2", "__lesf2", "__gtsf2", "__gesf2",
    "__cmpsf2", "__unordsf2",
    "__floatsisf", "__floatunsisf", "__fixsfsi", "__fixunssfsi",
    "__fp_scratch", "__fp_unpair", "__fp_madd48", "__fp_msub48",
    "__fp_mcmp24", "__fp_mcmp48", "__fp_topn", "__fp_expR", "__fp_rnd3",
    "__fp_packr", "__fp_outnan", "__fp_mul8", "__fp_divcore",
)


# ---- v1.0.15 F-19: input classification (MEASURED against the pinned
# mos-bbc-clang — the table below is the compiler's OWN behaviour, never a
# driver guess). Dependency discovery (-M) only yields dep lines for inputs
# clang PREPROCESSES; operations whose inputs are never preprocessed (plain
# .s assembly, .o/.a link inputs, previously-preprocessed .i/.ii)
# legitimately produce EMPTY dep output — v1.0.14's unconditional discovery
# rejected those legitimate workflows (F-19a object-only link, F-19b plain
# .s). Classification drives discovery APPLICABILITY only; the fail-closed
# protocol (F-16/F-17/F-20) is UNCHANGED wherever discovery applies.
# Measured 2026-12-23 (pinned clang):
#   dep sources (emit -M dep lines): .c .cc .cp .cxx .cpp .C .c++ .m .mm
#       .M .S   (-x c/c++/objective-c/objective-c++/c-header/
#       assembler-with-cpp — measured DEPS)
#   no dep lines (NEVER emit -M dep lines): .i .ii .mi ("previously
#       preprocessed input unused"), .s .asm ("assembler input unused"),
#       .o .a .so + ANY unknown extension ("linker input unused";
#       measured — clang treats unknown extensions as linker inputs),
#       -x assembler / -x c++-cpp-output
#   -x none: measured to FALL BACK to the extension mapping.
# Unknown -x language: clang rejects it (measured rc=1) — the driver
# classifies it as a dep source (fail-closed: discovery runs, clang's loud
# rejection stands; zero mutation).
DEP_SRC_EXT = frozenset((
    ".c", ".cc", ".cp", ".cxx", ".cpp", ".C", ".c++", ".m", ".mm", ".M", ".S",
))
DEP_SRC_LANG = frozenset((
    "c", "c++", "objective-c", "objective-c++", "c-header",
    "assembler-with-cpp",
))
NON_DEP_LANG = frozenset(("assembler", "c++-cpp-output"))
# Assembler-level file-bearing directives (.include/.incbin) are INVISIBLE
# to -M discovery (measured: .s inputs are ignored under -M; .S #include
# deps ARE enumerated but assembler .include/.incbin directives pass through
# the preprocessor UNEXPANDED — no dep line). Inputs in this set reach the
# assembler, so their .include/.incbin literals get best-effort literal
# protection (scan_asm_includes) on top of discovery. v1.0.16 F-21: the
# effective -x language also selects scan inputs (-x assembler / -x
# assembler-with-cpp reach the assembler whatever the extension).
ASM_SCAN_EXT = frozenset((".s", ".S", ".asm", ".i", ".ii", ".mi"))
ASM_LANGS = frozenset(("assembler", "assembler-with-cpp"))


def input_reaches_assembler(path, xlang):
    """v1.0.16 F-21: does THIS input's content reach the integrated
    assembler (so its .include/.incbin literals are build reads)? The
    effective -x language wins over the extension (MEASURED: -x assembler
    with an extension-less file assembles; -x c on a .s file compiles it as
    C — no assembler directives). Unknown -x languages fail CLOSED (scan —
    clang's loud rejection stands; the scan is over-protection, never a
    mutation)."""
    if xlang is not None and xlang != "none":
        if xlang in ASM_LANGS:
            return True
        if xlang in NON_DEP_LANG:
            # c++-cpp-output: C++ preprocessor output — never assembled.
            return False
        if xlang in DEP_SRC_LANG:
            # C-language inputs: assembler directives are not their surface.
            return False
        return True    # unknown language: fail closed (scan)
    ext = os.path.splitext(path)[1]
    return ext in ASM_SCAN_EXT


def input_is_cpp_asm(path, xlang):
    """v1.0.17 F-24: does THIS input reach the assembler THROUGH the C
    preprocessor — i.e. is the text the assembler actually reads the
    -E-EXPANDED text, not the raw file? Effective -x language wins over
    the extension (same precedence as input_reaches_assembler).
    MEASURED (pinned clang, 2026-12-24): .S and -x assembler-with-cpp
    inputs ARE preprocessed ('-E' shows macro/conditional/#include
    expansion reaching the assembler: `#define ASSET "app.img"` +
    `.incbin ASSET` expands to `.incbin "app.img"` — F-24A; `#define
    LOAD .incbin` + `LOAD "app.img"` expands to `.incbin "app.img"` —
    F-24B; command-line -D, -U, -I, -include/-imacros, #if branches,
    nested CPP includes all honoured). Plain .s/.asm are RAW assembler
    input ('-E': "'assembler' input unused when '-E' is present", rc=1
    — no CPP happens). -x none falls back to the extension. Unknown -x
    language fails CLOSED (True — the -E pass dies loudly exactly like
    the real build's clang rejection does)."""
    if xlang is not None and xlang != "none":
        if xlang == "assembler-with-cpp":
            return True
        if xlang in ASM_LANGS:
            return False     # -x assembler: raw, no CPP
        if xlang in NON_DEP_LANG or xlang in DEP_SRC_LANG:
            # c++-cpp-output / C-language inputs: never assembled —
            # input_reaches_assembler already excludes them from the
            # scan; classification is moot (fail-safe answer).
            return False
        return True          # unknown language: fail closed (scan + -E)
    return os.path.splitext(path)[1] == ".S"


def classify_input_dep_source(path, xlang):
    """v1.0.15 F-19: does THIS input make clang emit -M dep lines? True =
    dep source (discovery applies to the build); False = the input is never
    preprocessed (.s/.asm assembler, .o/.a/.so + unknown-ext linker inputs,
    .i/.ii/.mi previously-preprocessed) — discovery has nothing to discover
    for it and EMPTY dep output is legitimate when NO input is a dep source.
    xlang = the effective -x language for this input (None = extension).
    MEASURED tables: DEP_SRC_EXT / DEP_SRC_LANG / NON_DEP_LANG above."""
    if xlang is not None:
        if xlang in DEP_SRC_LANG:
            return True
        if xlang in NON_DEP_LANG:
            return False
        if xlang == "none":
            pass            # measured: -x none falls back to the extension
        else:
            return True     # unknown language: fail closed (discovery runs;
                            # clang rejects invalid languages loudly, rc!=0)
    ext = os.path.splitext(path)[1]
    return ext in DEP_SRC_EXT


def _strip_asm_comments(text):
    """Remove C-style comment spans NOT inside a quoted string, joining
    the text across the removed spans (v1.0.17 F-23-QA-1: a comment in
    a SEPARATOR position may span lines — the line-based matchers cannot
    see it, so the scan normalises comments before matching).

    MEASURED against the pinned assembler (2026-12-24, oracle first-hand):
    - a multi-line `/* ... \\n ... */` separator is ACCEPTED for .incbin
      and .include (rc=0, asset genuinely read) — labelled, UPPERCASE,
      mixed with single-line comments, and inside D-1 macro bodies;
    - an UNTERMINATED comment is REJECTED (rc=1 'expected string') and
      reads nothing — unterminated spans are left untouched here (no
      real read is lost by not stripping them);
    - comment-like text INSIDE a quoted string is LITERAL (strings are
      strings: `.incbin "a/*b*/c.img"` reads the file at that path) —
      spans inside strings are never stripped;
    - `\\"` inside a string is an ESCAPE (the string continues past it —
      measured: `.incbin "a\\"b.img"` reads the file named `a"b.img`),
      so a backslash pair inside a string is skipped, not treated as a
      string end.
    Only comment spans OUTSIDE strings are removed: the separator regex
    matches between directive and argument, so separator-position spans
    are the exposure; string content stays byte-identical. Over-stripping
    is impossible by construction (string state is tracked); a
    mis-tracked string boundary can only UNDER-strip (comments remain —
    the pre-fix line-based behaviour, never a new false negative)."""
    out = []
    i = 0
    n = len(text)
    in_str = False
    while i < n:
        c = text[i]
        if in_str:
            if c == "\\" and i + 1 < n:
                out.append(text[i:i + 2])   # escape pair (MEASURED \")
                i += 2
            else:
                if c == '"':
                    in_str = False
                out.append(c)
                i += 1
        elif c == '"':
            in_str = True
            out.append(c)
            i += 1
        elif text.startswith("/*", i):
            end = text.find("*/", i + 2)
            if end < 0:
                out.append(text[i:])        # unterminated: keep (rejects)
                break
            i = end + 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def _norm_comment_lines(lines):
    """Comment-normalise source lines for the line-based scanners:
    join -> strip outside-string comment spans -> re-split. A separator
    comment spanning lines vanishes, leaving the separator the existing
    grammar covers (whitespace / none)."""
    return _strip_asm_comments("\n".join(lines)).splitlines()


def _decode_incbin_string(s):
    """v1.0.17 F-25: decode the escape sequences the pinned assembler
    HONOURS inside an .incbin/.include quoted filename, so the scan can
    protect the name the assembler ACTUALLY OPENS — not the raw literal
    text. MEASURED (clang 24.0.0git llvm-mos a40207a3, 2026-12-24,
    oracle first-hand; the 'Could not find incbin file' diagnostic names
    the parsed file, so every row is directly observed):

      \\"  ->  "            \\\\  ->  \\
      \\n  ->  LF           \\r   ->  CR
      \\b  ->  BS           \\f   ->  FF        (lowercase only —
                                                 \\N \\R \\B \\F reject)
      \\ddd  ONE TO THREE octal digits [0-7] -> chr(value); the value
            must be <= 255 ('invalid octal escape sequence (out of
            range)' rejects >255, e.g. \\777=511)
      \\xHH+  \\x/\\X (case-insensitive) + ONE OR MORE hex digits ->
            chr(int(digits, 16) & 0xFF): ALL consecutive hex digits are
            consumed, low 8 bits only (\\x41b -> 0x1B, \\x1234 -> 0x34,
            \\xFFF -> 0xFF); ZERO hex digits -> 'invalid hexadecimal
            escape sequence' rejects
      \\X for any other X (a, v, z, space, 9, ...) -> 'invalid escape
            sequence (unrecognized character)' rejects

    A rejected shape reads NOTHING (the assembler dies rc=1 before any
    file access) — Returns (name, ok): ok=False marks an UNPARSEABLE
    shape; the caller then keeps the RAW literal as its only
    (over-)protection candidate, the documented safe direction."""
    SIMPLE = {'"': '"', "\\": "\\", "n": "\n", "r": "\r",
              "b": "\b", "f": "\f"}
    HEXD = "0123456789abcdefABCDEF"
    OCTD = "01234567"
    out = []
    i = 0
    n = len(s)
    while i < n:
        c = s[i]
        if c != "\\":
            out.append(c)
            i += 1
            continue
        if i + 1 >= n:
            # Unpaired trailing backslash: the escape-aware capture
            # cannot produce one (\\.( needs a partner); defensive.
            return "".join(out), False
        e = s[i + 1]
        if e in SIMPLE:
            out.append(SIMPLE[e])
            i += 2
            continue
        if e in OCTD:
            j = i + 1
            while j < n and j < i + 4 and s[j] in OCTD:
                j += 1
            val = int(s[i + 1:j], 8)
            if val > 255:
                return "".join(out), False    # out of range: rejected
            out.append(chr(val))
            i = j
            continue
        if e == "x" or e == "X":
            j = i + 2
            while j < n and s[j] in HEXD:
                j += 1
            if j == i + 2:
                return "".join(out), False    # zero hex digits: rejected
            out.append(chr(int(s[i + 2:j], 16) & 0xFF))
            i = j
            continue
        return "".join(out), False            # unrecognized escape
    return "".join(out), True


def scan_asm_includes(inputs, input_langs, opts, cc, lib_include):
    """Assembler-level dependency protection (v1.0.15 F-19 mitigation;
    v1.0.16 F-21 CORRECTNESS — the v1.0.15 scan had two confirmed
    data-loss gaps, director-reproduced; v1.0.16 D-1 REMEDIATION —
    macro argument substitution IS real and was measured false before;
    v1.0.17 F-23/F-24 — separator grammar + CPP-expanded-text scanning;
    v1.0.17 F-23-QA-1 — multi-line comment separators normalised before
    line matching):

      F-23 (v1.0.17) SEPARATOR GRAMMAR: the directive/argument separator
        pattern required whitespace (`\\s+`); the pinned assembler
        ACCEPTS the no-whitespace form (`.incbin"app.img"`,
        `.include"t.inc"` — rc=0, MEASURED) and C-comment-separated
        forms — a colliding asset in those forms bypassed protection and
        the stale cleaner DELETED it. The scanner now covers exactly the
        MEASURED-accepted grammar (whitespace / none / /* ... */ in any
        combination); rejected forms (form feed, comma, //, ;, next-line
        argument, angle brackets — all MEASURED rc=1) read nothing, so
        the narrower grammar loses no real read.
      F-23-QA-1 (v1.0.17 remediation) MULTI-LINE SEPARATOR COMMENTS: a
        separator comment may SPAN LINES (`.incbin /* multi\\nline */
        "app.img"` — ACCEPTED rc=0, asset read, MEASURED; same for
        .include, labelled/UPPERCASE forms, mixed with single-line
        comments, and inside D-1 macro bodies). The line-based matchers
        were blind to the span (the v1.0.17 `.*?` comment alternative
        has no DOTALL and the scan is per-line) — the form bypassed
        protection (QA-reproduced: asset QUARANTINED on the branch;
        DELETED on the 8116e91 base). Fix: comment NORMALISATION before
        line matching (_strip_asm_comments — string-aware, so a
        comment-like sequence inside a quoted STRING stays literal:
        MEASURED, strings are strings; `\\"` escape pair MEASURED).
        Stripping can only join lines and expose MORE matches (the safe
        direction); no false negative is introduced — a mis-tracked
        string boundary under-strips at worst (= the pre-fix behaviour).
      F-24 (v1.0.17) CPP-EXPANDED TEXT: .S / -x assembler-with-cpp
        inputs are preprocessed before the assembler sees them
        (MEASURED: `#define ASSET "app.img"` + `.incbin ASSET`,
        `#define LOAD .incbin` + `LOAD "app.img"`, command-line -D,
        #if branches, nested #include, -include/-imacros — the pin's
        '-E' output IS the directive text the assembler reads). Scanning
        the RAW .S text missed every macro-generated filename and
        directive (director-reproduced deletion, negctl below). The scan
        now runs the pinned compiler's '-E' in the BUILD's include
        context (same opts + -I lib/include + the input; -M* modes
        stripped — '-E' must write NOTHING, snapshot-measured) and
        scans the EXPANDED text; '-E' rc != 0 -> die fail-closed before
        any destructive op (incomplete knowledge never authorises
        cleanup). Plain .s/.asm/-x assembler stay RAW (MEASURED: '-E'
        leaves assembler input unused — no CPP semantics exist there).
        The D-1 macro policy applies to the EXPANDED text (.macro
        directives and `\\f` escapes survive CPP — MEASURED); macro
        call sites are searched in the expanded text, never the raw
        file (a raw `M ASSET` vs expanded `M "one.bin"` mismatch would
        over-refuse a legitimate build).
      F-25 (v1.0.17 remediation, QA delta) ESCAPED-QUOTE NAME CAPTURE:
        the quoted capture `"([^"]*)"` STOPPED at an escaped quote —
        `.incbin "a\\"b.img"` captured `a\\`, the real asset `a"b.img`
        (MEASURED: the assembler opens exactly that name — `\\"` is an
        escape, the string continues) went unprotected as an input, and
        a primary collision (`-c -o 'a"b.img'`, single input) OVERWROTE
        it with rc=0 (silent data loss: the stale cleaner moved the
        asset, clang created the output at the same path first, the
        assembler's incbin read then opened the fresh EMPTY output as
        the "asset", rc=0, quarantine superseded — strace-confirmed).
        Identical on 8116e91/498799c/63955a9. Fix: escape-aware capture
        `"((?:[^"\\\\]|\\\\.)*)"` + decode the MEASURED escape table
        (_decode_incbin_string: \\" \\\\ \\n \\r \\b \\f, octal \\ddd<=255,
        hex \\xHH+ low-8-bits; any other \\X rejects and reads NOTHING)
        and protect the DECODED name under every candidate dir (the raw
        literal stays a candidate — over-protection, safe class).
        Interaction notes: the comment normaliser keeps strings
        byte-identical (escape pairs preserved) — no change needed; the
        D-1 recording keeps the RAW literal (macro-body `"\\f"` is
        parameter substitution, not the FF escape); a `\0`-decoded name
        (NUL) can never exist — skipped. All F-23/F-24 forms preserved
        (the capture change only affects strings containing a
        backslash-quote pair or a backslash before the closing quote).

      F-21a LABELLED directives: the v1.0.15 regex required the directive
        at LINE START (`^\\s*\\.(include|incbin)`); a label prefix
        (`graphics_data: .incbin "app.img"`) broke the match — the literal
        slipped past protection and the stale cleaner DELETED the asset
        (the labelled directive assembles rc=0 — MEASURED, pinned clang:
        single label, multiple labels `l1: l2:`, whitespace/tabs, C-style
        comments before the directive, mixed case all accepted; a directive
        after another directive on the SAME line is NOT valid assembler
        syntax — MEASURED, so statement-prefix scanning is complete).
      F-21b NESTED directives: the scan did not recurse into included
        files — `a.s: .include "b.inc"` + `b.inc: .incbin "asset"` lost
        the asset. The scanner now RECURSES (assembler .include literals
        AND — for the .S class — C #include literals, because the
        preprocessor-expanded content of a C-included file reaches the
        assembler: MEASURED). Include CYCLES are handled by the visited
        set (realpath-keyed) AND now refused before the build (D-1
        residual item 2: the pinned assembler HANGS — rc=124 — on a pure
        non-colliding .include cycle; the scan graph is walked, so a
        cycle is detectable driver-side and fail-closed refusal replaces
        the compiler hang).
      D-1 MACRO-GENERATED DIRECTIVES: the earlier claim that macro
        arguments never substitute into .incbin/.include strings was
        FALSE for the pinned assembler. MEASURED (2026-12-24, raw
        mos-bbc-clang): inside a .macro body, a QUOTED string containing
        the escape form `\\f` (a backslash + a DEFINED parameter name) IS
        substituted at instantiation — H1 `.incbin "\\f"` + `M "one.bin"`
        reads one.bin (rc=0; missing argument reads missing.bin, rc=1);
        H2 the substitution is CHARACTER-LEVEL and concatenates —
        `"p\\f"` + `M "one.bin"` yields 'pone.bin', `"\\f\\f"` yields
        'one.binone.bin'; H3 parameters EMBEDDED IN STRING TOKENS WITHOUT
        THE ESCAPE FORM are NOT substituted — `"f.bin"` stays 'f.bin'
        (rc=1), and an unquoted bare `\\f` is rejected ('expected
        string'). The pre-D-1 deletion repro (macro `.incbin "\\f"`
        called with the derived output name) deleted the runtime asset.

    D-1 POLICY (chosen: call-site-literal resolution, fail closed): a
    .macro body file directive whose quoted argument contains a backslash
    is NOT statically enumerable from the directive line alone, so the
    scanner requires EVERY call site in the scanned closure to pass a
    LITERAL QUOTED string for each referenced parameter, and the
    substituted name must resolve to an existing file in the candidate
    set. Supported directive shape (deliberately narrow): the quoted
    argument is exactly `"\\param"` (one defined parameter, nothing else).
    Any other backslash shape (embedded `p\\f`, `\\fX`, unknown
    parameter, unquoted bare argument) is refused as a documented
    restriction rather than guessed. Resolved call-site literals are
    protected and re-scanned (so a resolved .include target's nested
    directives are covered); a missing/non-literal/unresolvable call site
    refuses BEFORE destructive cleanup. Macro definitions are tracked
    across nested .include files (a macro defined in an included file and
    called in another: both are scanned). Zero call sites is safe (the
    macro is never instantiated). Redefinition is an assembler error;
    every definition's directives are still checked so cleanup cannot
    delete an asset before that error.

    Search model (MEASURED, pinned llvm-mos integrated assembler):
    .include/.incbin literals resolve against CWD FIRST, then -I
    directories in order; ABSOLUTE paths verbatim; the INCLUDING file's
    directory is NOT searched (nested literals too); -iquote/-isystem/
    -idirafter do NOT reach the assembler (clang: 'argument unused' on
    assembly inputs). The candidate set {CWD, the directive's file dir,
    every -I-family dir} is therefore a SUPERSET of the assembler's real
    search paths — protecting every existing literal under it covers
    every file the assembler can read (the F-15 lesson honoured: protect
    the real reads, never a predicted location; extra protection is the
    driver-stricter SAFE class). Directive NAME case-insensitivity and
    filename case-sensitivity are MEASURED (v1.0.15 QA) and preserved:
    IGNORECASE scopes to the directive name only.

    Matching is deliberately LOOSE (the directive pattern is searched
    anywhere in the line, not anchored): the DANGEROUS direction is a
    MISS (unprotected read file); a match inside a comment or string is
    over-protection (SAFE class). Zero-length assets and partial-range
    .incbin (skip/count) inputs are protected by the literal — the asset
    is read regardless of range (MEASURED: skip/count accepted;
    zero-length accepted).

    Residual (documented, same class as the TOCTOU accepted model): a
    literal the assembler reads through a search path OUTSIDE the
    candidate set cannot be protected — none is known to exist (the
    measured search model is CWD + -I, fully covered)."""
    found = []
    seen = set()        # realpath keys — dedup
    stack = set()       # active recursion stack — true include-cycle test
    cycles = []         # cycle participants (first hit per file)
    macro_defs = {}     # name -> list of {name,args,file,directives}
    texts = []          # v1.0.17 F-24: (input path, '-E'-expanded text)
                        # virtual sources — macro call-site search covers
                        # these alongside the raw `found` files
    # Directive NAME case-insensitive (MEASURED); filename captures stay
    # case-sensitive (MEASURED). Bare-arg fallback kept: the assembler
    # requires a quoted string (MEASURED: 'expected string' rc=1), so the
    # bare branch is pure over-protection (SAFE class).
    # v1.0.17 F-23 — the directive/argument SEPARATOR grammar is MEASURED
    # against the pinned assembler (2026-12-24, oracle first-hand):
    # ACCEPTED — whitespace (space/tab), NO whitespace at all
    # (`.incbin"app.img"` rc=0, `.include"t.inc"` rc=0), and C-style
    # comments /* ... */ in any combination with whitespace (alone,
    # repeated, both sides, no whitespace: `.incbin/*c*/"x"` rc=0).
    # REJECTED (rc=1 'expected string'): form feed as separator, comma,
    # // and ; comments, angle-bracket argument, argument on the NEXT
    # line, unterminated comment, comment inside the directive name.
    # The v1.0.15/16 pattern required `\s+` — the no-whitespace form
    # bypassed protection and the stale cleaner DELETED the colliding
    # asset (director-reproduced, negctl below). The pattern below is
    # exactly the MEASURED-accepted grammar; over-matching stays the
    # safe direction.
    # v1.0.17 F-23-QA-1 — a separator comment may span LINES (MEASURED:
    # accepted, asset read). The line-based scan cannot see such a span,
    # so _norm_comment_lines strips outside-string comments BEFORE the
    # lines are matched — the span vanishes and the remaining separator
    # is covered by the grammar below (the comment alternative here then
    # serves only un-normalised callers; kept as belt-and-braces).
    # v1.0.17 F-25 — the quoted capture is ESCAPE-AWARE: `"((?:[^"\\]|
    # \\.)*)"` — an escaped quote `\"` inside the name does NOT end the
    # capture (MEASURED: `\"` is an escape, the string continues, the
    # assembler opens `a"b.img` for `.incbin "a\"b.img"`). The v1.0.16/17
    # `[^"]*` capture STOPPED at the escaped quote (extracted `a\`), the
    # real asset `a"b.img` went unprotected as an input, and a primary
    # collision (`-c -o 'a"b.img'`, single input) OVERWROTE it with rc=0
    # (silent data loss — QA-reproduced, identical on 8116e91/498799c/
    # 63955a9; strace: the stale cleaner quarantines/moves the asset,
    # clang creates the output at the same path FIRST, the assembler's
    # incbin read then opens the fresh EMPTY output as the "asset",
    # rc=0, quarantine superseded on success). The captured raw text is
    # DECODED through the measured escape table (_decode_incbin_string)
    # and the DECODED name is protected under every candidate dir (the
    # name the assembler actually opens); the raw literal stays a
    # candidate too (over-protection, safe class).
    inc_re = re.compile(
        r"""\.(?:include|incbin)(?:[ \t]|/\*.*?\*/)*(?:"((?:[^"\\]|\\.)*)"|(\S+))""",
        re.IGNORECASE)
    # C preprocessor include (the .S class): MEASURED — the preprocessor
    # enumerates C-included files under -M, and a C-included file's
    # CONTENTS reach the assembler (its .include/.incbin literals are real
    # build reads invisible to -M). Quote + angle forms both scanned.
    cinc_re = re.compile(
        r"""^[ \t]*\#[ \t]*include[ \t]*(?:"([^"]+)"|<([^>]+)>)""")
    # Macro definition boundaries. MEASURED: .macro is case-insensitive;
    # the closers are lowercase .endm / .endmacro (uppercase .ENDM/.ENDMACRO
    # are rejected by the pinned assembler), so the closer regex is
    # case-SENSITIVE. An unrecognised closer leaves the macro open, which
    # only over-classifies later lines as macro body (safe direction).
    macro_open_re = re.compile(
        r"""^[ \t]*\.macro[ \t]+([^\s,]+)[ \t]*(.*)$""", re.IGNORECASE)
    macro_close_re = re.compile(
        r"""^[ \t]*\.endm(?:acro)?[ \t]*(?:/\*.*?\*/)?[ \t]*$""")
    idirs = []
    i = 0
    n = len(opts)
    while i < n:
        o = opts[i]
        if o in ("-I", "-iquote", "-isystem", "-idirafter") and i + 1 < n:
            idirs.append(opts[i + 1])
            i += 2
            continue
        for pre in ("-I", "-iquote", "-isystem", "-idirafter"):
            if o.startswith(pre) and len(o) > len(pre):
                idirs.append(o[len(pre):])
        i += 1

    def protect_and_recurse(c, scan_nested):
        """Protect c when it exists (isfile: zero-length assets included);
        recurse into it when the build reads assembler-visible content
        through it (scan_nested: assembler .include targets always; C
        #include targets for the preprocessor class). A file reached while
        it is already on the recursion stack is a true include cycle (the
        pinned assembler hangs on it — D-1 residual item 2), recorded for
        fail-closed refusal; a non-stack revisit is a diamond, not a cycle.
        v1.0.17 F-25: a NUL byte in a candidate (a `\0`-decoded name —
        MEASURED: `\0` decodes to NUL) can NEVER exist on this OS (the
        assembler's own open fails: 'embedded null byte') — nothing to
        protect; skip before realpath (which raises ValueError on NUL).
        """
        if "\x00" in c:
            return
        try:
            rp = os.path.realpath(c)
        except OSError:
            return
        if rp in stack:
            if rp not in cycles:
                cycles.append(rp)
            return
        if rp in seen:
            return        # diamond revisit: literals already scanned
        if not os.path.isfile(c):
            return
        seen.add(rp)
        if c not in found:
            found.append(c)
        if scan_nested:
            stack.add(rp)
            _scan_file(c)
            stack.discard(rp)

    def _scan_text(path, lines):
        """Line-scanner core: path = the file context (srcdir candidates,
        macro-def file attribution); lines = an iterable of source lines.
        Used for BOTH raw files (plain .s/.asm/-x assembler) and the
        '-E'-expanded text of CPP-class inputs (v1.0.17 F-24) — the
        expanded text is exactly the directive stream the assembler
        reads (MEASURED), so the same scanner serves both.
        v1.0.17 F-23-QA-1: lines are comment-normalised first — a
        separator comment spanning lines is invisible to line matching
        otherwise (QA-reproduced bypass)."""
        srcdir = os.path.dirname(path) or "."
        in_macro = None       # current macro definition dict, if inside body
        for line in _norm_comment_lines(lines):
            if in_macro is not None:
                if macro_close_re.match(line):
                    in_macro = None
                    continue
            else:
                mo = macro_open_re.match(line)
                if mo:
                    name = mo.group(1)
                    args = [a for a in
                            re.split(r"[,\s]+", mo.group(2).strip())
                            if a]
                    in_macro = {
                        "name": name, "args": args,
                        "file": path, "directives": [],
                    }
                    macro_defs.setdefault(name, []).append(in_macro)
                    continue
            # Assembler directives: LOOSE search anywhere in the
            # line (labels/comment prefixes are the accepted
            # statement shapes — MEASURED; over-matching is the
            # safe direction). Literal directives inside a macro
            # body remain visible to the scan (D-1 requirement:
            # literal-only macro bodies stay buildable).
            for m in inc_re.finditer(line):
                quoted = m.group(1) is not None
                lit = (m.group(1) if quoted else m.group(2))
                if not lit:
                    continue
                # v1.0.17 F-25: the QUOTED capture is escape-aware raw
                # text; the name the assembler actually opens is the
                # DECODED string (measured escape table). Protect BOTH
                # the decoded name (the real read — the fix) and the raw
                # literal (over-protection, safe class): an unparseable
                # escape shape reads NOTHING (the assembler rejects the
                # directive), so the raw literal is its only candidate
                # there. The D-1 recording below keeps the RAW literal
                # (macro-body `"\f"` is parameter substitution, NOT the
                # FF escape — decoding there would be wrong; policy-(b)
                # resolution is unaffected).
                names = [lit]
                if quoted:
                    dec, ok = _decode_incbin_string(lit)
                    if ok and dec and dec != lit:
                        names.append(dec)
                for name in names:
                    for c in [name, os.path.join(srcdir, name)] \
                            + [os.path.join(d, name) for d in idirs]:
                        protect_and_recurse(c, True)
                # D-1: a backslash inside a macro-body file
                # directive argument is a parameter reference (or
                # an escape the pin may interpret); record it for
                # call-site resolution instead of trusting the
                # directive line alone.
                if in_macro is not None and "\\" in lit:
                    in_macro["directives"].append({
                        "raw": lit,
                        "quoted": m.group(1) is not None,
                    })
            # C preprocessor include: the file itself is protected
            # (over-protection for the plain-.s class — safe);
            # recurse for assembler directives inside it. For
            # '-E'-expanded text no #include line can remain (CPP
            # consumed them — MEASURED); the match simply never fires.
            m = cinc_re.match(line)
            if m:
                lit = m.group(1) if m.group(1) is not None \
                    else m.group(2)
                if lit:
                    for c in [lit, os.path.join(srcdir, lit)] \
                            + [os.path.join(d, lit) for d in idirs]:
                        protect_and_recurse(c, True)

    def _scan_file(path):
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as fh:
                _scan_text(path, fh)
        except OSError:
            pass    # unreadable input: the real build's clang diagnostic
                    # stands (zero-mutation discipline)

    def _expand_cpp_input(p):
        """v1.0.17 F-24: run the pinned compiler's '-E' on a CPP-class
        input in the BUILD's include context and return the expanded
        text. Context = strip_dep_opts(opts) (dep modes would WRITE files
        — '-E' must write NOTHING: snapshot-measured; -MG is a
        preprocessing-semantics modifier and stays) + -I lib/include +
        the input; the platform wrapper applies the target's clang.cfg
        (target/compiler-provided macros, -isystem/-I include dirs —
        MEASURED present in the '-E' output). ZERO-WRITE: '-E' emits to
        stdout only (measured 2026-12-24: full-tree snapshot identical
        across success and failure '-E' runs). FAIL CLOSED: rc != 0 ->
        die before any destructive op — incomplete knowledge never
        authorises cleanup (same invariant as discovery, F-16)."""
        cmd = ([cc, "-E"] + strip_dep_opts(opts) +
               ["-I", lib_include] + [p])
        try:
            rc, out, _ = run(cmd, capture=True, encoding="utf-8",
                             errors="replace")
        except OSError as e:
            die(f"assembly preprocessing could not run the pinned compiler "
                f"({e}) — refusing to build: the read closure is "
                f"INCOMPLETE (v1.0.17 F-24 fail-closed)")
        if rc != 0:
            die(f"assembly preprocessing failed for {p!r} (clang rc={rc}) — "
                f"the read closure is INCOMPLETE; refusing to build and "
                f"preserving every file (v1.0.17 F-24 fail-closed; the "
                f"underlying diagnostic is above)")
        return out

    for p, xl in zip(inputs, input_langs):
        if input_reaches_assembler(p, xl):
            if input_is_cpp_asm(p, xl):
                # v1.0.17 F-24: the assembler reads the EXPANDED text,
                # not the raw file — scan the expansion. The raw file is
                # NOT scanned for directives/macro call sites (its text
                # never reaches the assembler verbatim; scanning it would
                # over-refuse legitimate CPP workflows, e.g. `M ASSET`
                # raw vs `M "one.bin"` expanded).
                expanded = _expand_cpp_input(p)
                texts.append((p, expanded))
                _scan_text(p, expanded.splitlines())
            else:
                protect_and_recurse(p, True)

    def die_cycle():
        die("assembler .include cycle detected among input files ("
            + ", ".join(cycles) + ") — refusing before the build: the "
            "pinned assembler hangs (rc=124) on include cycles; every "
            "file is preserved")

    if cycles:
        die_cycle()

    def split_macro_args(s):
        """Tokenise a macro call's argument text. Quoted strings are
        one token (commas/spaces inside quotes do not split); bare tokens
        end at whitespace/comma/quote. Returns None on an unbalanced
        quote (unrecoverable — fail closed)."""
        toks = []
        i = 0
        n = len(s)
        while i < n:
            c = s[i]
            if c in " \t,":
                i += 1
                continue
            if c == '"':
                j = i + 1
                buf = []
                while j < n and s[j] != '"':
                    buf.append(s[j])
                    j += 1
                if j >= n:
                    return None
                toks.append((True, "".join(buf)))
                i = j + 1
                continue
            j = i
            while j < n and s[j] not in " \t,\"":
                j += 1
            toks.append((False, s[i:j]))
            i = j
        return toks

    def macro_call_sites(names):
        """Find invocations of the given macro names in every scanned
        source. LOOSE token search (safe direction: a false hit can only
        over-refuse, never miss a call). Macro-body lines are skipped.
        v1.0.17 F-24: sources = raw `found` files PLUS the '-E'-expanded
        texts (virtual sources keyed by their input path) — a CPP-class
        macro's call sites live in the EXPANDED text (the raw file's
        `M ASSET` is not what the assembler instantiates)."""
        sites = []

        def scan_lines(f, lines):
            in_macro = False
            # v1.0.17 F-23-QA-1: comment-normalised like the directive
            # scan — a separator comment spanning lines at a call site
            # would otherwise truncate the argument text (over-refusal
            # of a form the assembler accepts; MEASURED).
            for line in _norm_comment_lines(lines):
                if in_macro:
                    if macro_close_re.match(line):
                        in_macro = False
                    continue
                if macro_open_re.match(line):
                    in_macro = True
                    continue
                for name in names:
                    pat = (r"""(?<![A-Za-z0-9_.$])"""
                           + re.escape(name)
                           + r"""(?![A-Za-z0-9_.$])""")
                    for m in re.finditer(pat, line):
                        sites.append((f, name, line[m.end():]))

        for f in found:
            try:
                with open(f, "r", encoding="utf-8",
                          errors="replace") as fh:
                    scan_lines(f, fh)
            except OSError:
                pass
        for (f, text) in texts:
            scan_lines(f, text.splitlines())
        return sites

    def resolve_macro_directives():
        """D-1 policy (b): every call site of a macro with a backslash
        file directive must pass a literal quoted string that resolves to
        an existing file; resolved files are protected and re-scanned.
        Anything else refuses before cleanup."""
        while True:
            unsafe = {
                name: ds for name, ds in macro_defs.items()
                if any("\\" in d["raw"] for dm in ds
                       for d in dm["directives"])
            }
            if not unsafe:
                return
            before = len(found)
            for (cf, name, argtext) in macro_call_sites(set(unsafe)):
                defs = unsafe[name]
                toks = split_macro_args(argtext)
                if toks is None:
                    die(f"macro {name!r} call site has an unrecoverable "
                        f"argument shape ({argtext!r}) — refusing to "
                        f"build: the runtime asset name cannot be "
                        f"resolved (fail closed, D-1)")
                for dm in defs:
                    for d in dm["directives"]:
                        if "\\" not in d["raw"]:
                            continue
                        if not d["quoted"]:
                            die(f"macro {name!r} body directive "
                                f".incbin/.include {d['raw']!r} is "
                                f"unquoted — refusing to build: the "
                                f"pinned assembler rejects bare arguments "
                                f"('expected string'), and the asset name "
                                f"is not statically enumerable (D-1 "
                                f"restriction)")
                        m = re.fullmatch(r"\\([A-Za-z_][A-Za-z0-9_]*)",
                                         d["raw"])
                        if not m:
                            die(f"macro {name!r} body directive "
                                f".incbin/.include {d['raw']!r} is not "
                                f"the supported exact \"\\\\param\" shape "
                                f"— refusing to build: the runtime asset "
                                f"name is not statically enumerable (D-1 "
                                f"restriction: embedded/adjacent escapes "
                                f"are refused, not guessed)")
                        param = m.group(1)
                        if param not in dm["args"]:
                            die(f"macro {name!r} body directive "
                                f"references unknown parameter {param!r} "
                                f"— refusing to build (fail closed, D-1)")
                        idx = dm["args"].index(param)
                        if idx >= len(toks):
                            die(f"macro {name!r} call site does not pass "
                                f"a literal argument for parameter "
                                f"{param!r} — refusing to build (fail "
                                f"closed, D-1)")
                        quoted, val = toks[idx]
                        if not quoted:
                            die(f"macro {name!r} call site passes "
                                f"parameter {param!r} as a bare token, "
                                f"not a literal quoted string — refusing "
                                f"to build (D-1 restriction: call-site "
                                f"literals only)")
                        if "\\" in val:
                            die(f"macro {name!r} call site argument for "
                                f"parameter {param!r} contains a "
                                f"backslash (escape ambiguity) — refusing "
                                f"to build (fail closed, D-1)")
                        srcdirs = [os.path.dirname(cf) or ".",
                                   os.path.dirname(dm["file"]) or "."]
                        cands = [val] + [os.path.join(sd, val)
                                         for sd in srcdirs] \
                            + [os.path.join(id_, val) for id_ in idirs]
                        existing = [c for c in cands
                                    if os.path.isfile(c)]
                        if not existing:
                            die(f"macro {name!r} call site literal "
                                f"{val!r} does not resolve to an "
                                f"existing file in the candidate set — "
                                f"refusing to build (fail closed, D-1)")
                        for c in existing:
                            protect_and_recurse(c, True)
            if cycles:
                die_cycle()
            if len(found) == before:
                return

    resolve_macro_directives()
    return found


def die(msg, rc=2):
    print(f"beebcc: error: {msg}", file=sys.stderr)
    sys.exit(rc)


def valid_mode(m):
    """-mmode values: 0..7 (PLAN §6 ceiling table) or 128..135 (Master 128
    shadow modes — MODE 128..135 = MODE 0..7 with the screen in LYNNE RAM,
    HIMEM &8000; MRM 'Shadow Screen')."""
    return 0 <= m <= 7 or SHADOW_MODE_MIN <= m <= SHADOW_MODE_MAX


def read_pins(root=ROOT):
    """Parse toolchain/pins.md — the single source for the pin strings
    (M8 WP3: never a divergent copy). Returns dict(sdk_tag, sdk_commit,
    compiler_commit) or None when the file is unreadable/unparseable."""
    try:
        with open(os.path.join(root, "toolchain", "pins.md"),
                  encoding="utf-8") as fh:
            text = fh.read()
    except OSError:
        return None
    sdk = re.search(r"tag \*\*(v[\d.]+)\*\* = commit `([0-9a-f]{40})`", text)
    cc = re.search(r"Compiler inside the asset.*?commit `([0-9a-f]{40})`",
                   text, re.S)
    if not sdk or not cc:
        return None
    return {"sdk_tag": sdk.group(1), "sdk_commit": sdk.group(2),
            "compiler_commit": cc.group(1)}


def version_string(root=ROOT):
    """--version text (M8 WP3): version from BEEBCC_VERSION (one place),
    pins from toolchain/pins.md when readable, else the drift-guarded
    mirror with an explicit note (§3:78: never silent)."""
    pins = read_pins(root)
    note = ""
    if pins is None:
        pins = _PINS_MIRROR
        note = "; pins: embedded mirror (toolchain/pins.md unreadable)"
    return ("beebcc %s (llvm-mos %.8s + SDK %s, platform bbc)%s"
            % (BEEBCC_VERSION, pins["compiler_commit"], pins["sdk_tag"], note))


def echo(argv):
    """Command echo on by default (§3:54/§3:65 verbose commands)."""
    print("+ " + shlex.join([str(a) for a in argv]))
    sys.stdout.flush()


def run(argv, capture, encoding=None, errors=None):
    """Echo then run; capture=True returns (rc, stdout, stderr) with the
    child's stderr replayed to ours (diagnosable), else inherited stdio.
    v1.0.14: optional encoding/errors for capture (dependency discovery
    decodes clang's dep output as UTF-8 explicitly — locale-independent;
    errors='replace' keeps invalid bytes from crashing the diagnostic
    replay, and a mangled dep path then simply fails the discovery
    existence check — fail closed)."""
    argv = [str(a) for a in argv]
    echo(argv)
    if capture:
        p = subprocess.run(argv, capture_output=True, text=True,
                           encoding=encoding, errors=errors)
        if p.stderr:
            sys.stderr.write(p.stderr)
            sys.stderr.flush()
        return p.returncode, p.stdout, p.stderr
    p = subprocess.run(argv)
    return p.returncode, "", ""


def parse_args(argv):
    opts = []               # user flags forwarded to clang (incl. -O*)
    inputs = []
    target = None
    mode = None
    out = None
    shadow = False          # -mshadow (M5-1 D2: shadow-screen API selection)
    fs = None               # -mfs=adfs|dfs (M5-4b D2: filing-system selection)
    stack_size = None       # -mstack-size=<bytes> (review wave 3 P2: stack override)
    load_base_ovr = None    # -mload-base=<0xHEX> (owner directive 2026-12-20: load-base override)
    relocate = None         # -mrelocate=<0xHEX> (post-1.0: self-relocation exec base E)
    rom_workspace = None    # -mrom-workspace=<base>:<size> (0016: EPROM-safe workspace)
    rom_lang = False        # -mrom-lang (0014 WP3: language-ROM header, bbc-rom convention)
    compile_only = False    # -S / -c present
    # ---- v1.0.12 filesystem-safety parsing (audit of v1.0.11) --------------
    # F-11: dependency options parsed WITHOUT losing option-value
    # associations (the old catch-all forwarded -M* opaquely, so a joined
    # -MF<file> wrote its dependency file over an INPUT and a separated
    # -MF <file> value was misclassified as an input TU). F-12: file-bearing
    # option values (-include/-imacros) are recorded as protected inputs.
    dep_dests = []          # -MF values (dependency-file destinations)
    dep_gen = False         # -M/-MM/-MD/-MMD present (dep generation active)
    dep_file_mode = False   # -MD/-MMD present (file-WRITING dep modes)
    dep_mods = False        # -MG/-MP/-MV present (dep modifiers)
    forced_files = []       # -include/-imacros values (READ files -> inputs)
    # v1.0.15 F-19: -x language selection (clang-owned; the driver records
    # the EFFECTIVE language per input for dependency-discovery
    # classification — separated '-x <lang>' AND joined '-x<lang>' both
    # measured working on the pinned clang). xlang is STICKY (clang
    # semantics: -x applies to all following inputs until the next -x).
    xlang = None
    input_kinds = []        # parallel to inputs: True = dep source (F-19)
    input_langs = []        # parallel to inputs: effective -x language or None
                            # (v1.0.16 F-21: the assembler scan must see -x
                            # assembler inputs whose extension is not .s/.S)
    i = 0
    n = len(argv)
    while i < n:
        a = argv[i]
        if a == "--help":
            print(__doc__.strip().split("\n")[0])
            print("usage: beebcc -mtarget=model-b|master128|tube-6502 "
                  "[-mmode=0..7|128..135] "
                  "[-mshadow] "
                  "[-mstack-size=N] "
                  "[-mload-base=0xHEX] "
                  "[-mrelocate=0xHEX] "
                  "[-mrom-workspace=B:S] "
                  "[-mrom-lang] "
                  "[-mfs=adfs|dfs] [-O...] inputs... -o FILE.ssd|FILE.adl|FILE.bin|FILE.rom")
            print("full surface: the driver/beebcc.py docstring (docs/m4-plan.md D2, "
                  "docs/m5-plan.md D2/D10, decision 0006).")
            print("--version: print the SDK version + toolchain pins (M8 WP3).")
            sys.exit(0)
        elif a == "--version":
            # M8 WP3 (docs/m8-plan.md): version home — BEEBCC_VERSION +
            # pins from toolchain/pins.md (single sources).
            print(version_string())
            sys.exit(0)
        elif a.startswith("-mtarget="):
            if target is not None:
                die("duplicate -mtarget= (one canonical spelling per option, §2:39)")
            target = a.split("=", 1)[1]
        elif a.startswith("-mmode="):
            if mode is not None:
                die("duplicate -mmode= (one canonical spelling per option, §2:39)")
            v = a.split("=", 1)[1]
            if not re.fullmatch(r"\d+", v) or not valid_mode(int(v)):
                die(f"-mmode={v!r} invalid: MODE must be 0..7 (PLAN §6 ceiling "
                    f"table) or 128..135 (Master 128 shadow modes: MODE "
                    f"128..135 = MODE 0..7 with the screen in LYNNE RAM, "
                    f"HIMEM &8000 — MRM 'Shadow Screen'); got {v!r}")
            mode = int(v)
        elif a == "-mshadow":
            if shadow:
                die("duplicate -mshadow (one canonical spelling per option, §2:39)")
            shadow = True
        elif a == "-mfs" or a.startswith("-mfs="):
            # M5-4b D2: filing-system selection (canonical spelling
            # -mfs=adfs|dfs). No collision: distinct from -mtarget/-mmode/
            # -mshadow/-o/-mcpu-rejection (checked) and the -Wl,-map
            # reservation; consumed here, never forwarded to clang.
            if fs is not None:
                die("duplicate -mfs (one canonical spelling per option, §2:39)")
            if a == "-mfs":
                die("-mfs requires the canonical spelling -mfs=adfs|dfs "
                    "(D10: master128 disc output defaults to ADFS)")
            v = a.split("=", 1)[1]
            if v not in ("adfs", "dfs"):
                die(f"-mfs={v!r} invalid: the filing system must be 'adfs' "
                    f"or 'dfs' (D2/D10)")
            fs = v
        elif a.startswith("-mstack-size="):
            # External review wave 3 (P2): software-stack size override. The
            # value flows to stack.S as -D__bbc_stack_size=<bytes> (and that
            # file is compiled into the link); the default build is untouched.
            if stack_size is not None:
                die("duplicate -mstack-size= (one canonical spelling per "
                    "option, §2:39)")
            v = a.split("=", 1)[1]
            if not re.fullmatch(r"(0[xX][0-9a-fA-F]+|[0-9]+)", v):
                die(f"-mstack-size={v!r} invalid: the stack size must be a "
                    f"non-negative integer in decimal or 0x-hex (e.g. "
                    f"-mstack-size=0x400)")
            stack_size = (int(v, 16) if v[:2].lower() == "0x"
                          else int(v, 10))
            if stack_size < STACK_SIZE_MIN:
                die(f"-mstack-size={v} is below the sensible minimum "
                    f"{STACK_SIZE_MIN} bytes: a software stack smaller than "
                    f"that cannot hold a call chain (rejecting; the default "
                    f"is 0x800 = 2048 bytes)")
        elif a.startswith("-mload-base="):
            # OWNER DIRECTIVE 2026-12-20: override the manifest load.base
            # for ANY target whose manifest declares load.base. Canonical
            # 0x-hex spelling (§2:39 "C and manifests use 0x"); the bounds
            # (above memory.excl.low, below stack.window/display.ceiling)
            # are validated in main() once the manifest geometry is known.
            if load_base_ovr is not None:
                die("duplicate -mload-base= (one canonical spelling per "
                    "option, §2:39)")
            v = a.split("=", 1)[1]
            if not re.fullmatch(r"0[xX][0-9a-fA-F]+", v):
                die(f"-mload-base={v!r} invalid: the load base must be a "
                    f"0x-hex address (e.g. -mload-base=0xC000; §2:39 — "
                    f"addresses in prose use Acorn hex, C/manifests use 0x)")
            load_base_ovr = int(v, 16)
        elif a.startswith("-mrelocate="):
            # Post-1.0 self-relocation (owner directive 2026-12-20/21 —
            # design docs/design/self-relocation.md §4): the END USER
            # chooses the exec base E. Canonical 0x-hex spelling (§2:39,
            # -mload-base precedent); the bounds (E >= reloc.floor,
            # E < L) are validated in main() once the manifest geometry
            # is known. Consumed here, never forwarded to clang.
            if relocate is not None:
                die("duplicate -mrelocate= (one canonical spelling per "
                    "option, §2:39)")
            v = a.split("=", 1)[1]
            if not re.fullmatch(r"0[xX][0-9a-fA-F]+", v):
                die(f"-mrelocate={v!r} invalid: the relocation exec base "
                    f"must be a 0x-hex address (e.g. -mrelocate=0x0400; "
                    f"§2:39 — addresses in prose use Acorn hex, "
                    f"C/manifests use 0x)")
            relocate = int(v, 16)
        elif a.startswith("-mrom-workspace="):
            # Decision 0016 option (a): EPROM-safe ROM workspace region
            # (main RAM below the &8000-&BFFF window; review wave 3 item 4).
            if rom_workspace is not None:
                die("duplicate -mrom-workspace= (one canonical spelling per "
                    "option, §2:39)")
            v = a.split("=", 1)[1]
            m = re.fullmatch(
                r"(0[xX][0-9a-fA-F]+|[0-9]+):(0[xX][0-9a-fA-F]+|[0-9]+)", v)
            if not m:
                die(f"-mrom-workspace={v!r} invalid: expected <base>:<size>, "
                    f"each a decimal or 0x-hex integer (e.g. "
                    f"-mrom-workspace=0x4000:0x1000)")
            ws_base = (int(m.group(1), 16) if m.group(1)[:2].lower() == "0x"
                       else int(m.group(1), 10))
            ws_size = (int(m.group(2), 16) if m.group(2)[:2].lower() == "0x"
                       else int(m.group(2), 10))
            if ws_size < ROM_WS_SIZE_MIN:
                die(f"-mrom-workspace={v}: size {ws_size} is below the "
                    f"sensible minimum {ROM_WS_SIZE_MIN} bytes — the region "
                    f"must hold at least a software stack (rejecting)")
            if ws_base < ROM_WS_BASE_MIN:
                die(f"-mrom-workspace={v}: base &{ws_base:04X} is below "
                    f"&{ROM_WS_BASE_MIN:04X} — MOS/ZP territory (rejecting)")
            if ws_base + ws_size > ROM_WS_WINDOW_LO:
                die(f"-mrom-workspace={v} reaches into the &8000-&BFFF paged "
                    f"ROM window — the workspace must sit entirely below it "
                    f"(rejecting; decision 0016)")
            rom_workspace = (ws_base, ws_size)
        elif a == "-mrom-lang":
            # §13.3 WP3 (decision 0014): language-ROM header build — the
            # bbc-rom hook contract (driver docstring; recipe:
            # docs/wp3-language-rom-recipe.md). The hook symbols
            # (bbc_rom_lang required / bbc_rom_svc optional) are resolved
            # from the LINK after compilation — the flag only selects the
            # header kind; no symbol-name surface (one convention, not a
            # parameter space — §2:39 minimalism).
            if rom_lang:
                die("duplicate -mrom-lang (one canonical spelling per "
                    "option, §2:39)")
            rom_lang = True
        elif a == "-o":
            i += 1
            if i >= n:
                die("-o requires a value")
            if out is not None:
                die("duplicate -o (one canonical spelling per option, §2:39)")
            out = argv[i]
        elif a.startswith("-o") and len(a) > 2:
            # v1.0.12: the joined -oFILE spelling must NEVER reach clang —
            # it would write an artifact the driver's plan does not know
            # about (bypassing preflight/stale-output discipline entirely).
            die(f"{a}: -o requires the separated spelling '-o FILE' — the "
                "joined form would bypass the driver's output plan "
                "(explicit rejection, never silent)")
        elif a.startswith("-mcpu") or a.startswith("-march") \
                or a.startswith("-target") or a.startswith("--target"):
            die(f"{a}: CPU selection is derived from the target (model-b -> "
                f"nmos-6502, master128 -> 65c12 NMOS subset, per the target "
                f"manifests); incompatible overrides are rejected (§2:39) — "
                f"no CPU escape hatch")
        elif a in ("-S", "-c"):
            compile_only = True
            opts.append(a)
        elif a in ("-I", "-D", "-U", "-include", "-imacros", "-iquote",
                   "-isystem", "-idirafter", "-isysroot", "--sysroot"):
            # Flags taking a SEPARATE value: the value is part of the
            # flag, never an input file (clang accepts both spellings;
            # the space form is common user habit).
            i += 1
            if i >= n:
                die(f"{a} requires a value")
            opts.append(a)
            opts.append(argv[i])
            # v1.0.12 F-12: -include/-imacros values are FILES THE BUILD
            # READS — register them as protected inputs so the stale-output
            # cleaner can never delete them (the defect: -o app.bin derived
            # the name app.map, the cleaner removed the -include file, the
            # compile then failed 'file not found'). -I/-iquote/-isystem/
            # -idirafter/-isysroot/--sysroot values are search-path
            # DIRECTORIES (never deletion targets); -D/-U are non-path
            # macro values.
            if a in ("-include", "-imacros"):
                forced_files.append(argv[i])
        elif a.startswith(("-include", "-imacros", "-iquote", "-isystem",
                           "-idirafter")):
            # v1.0.12 F-12: the JOINED spelling (-includeFILE etc.) carries
            # the same file-bearing semantics — parse it explicitly rather
            # than letting the catch-all forward it opaquely. (Exact
            # separated spellings were consumed by the branch above, so
            # startswith() here implies a joined value.)
            for pre in ("-include", "-imacros", "-iquote", "-isystem",
                        "-idirafter"):
                if a.startswith(pre):
                    v = a[len(pre):]
                    if not v:
                        die(f"{a}: empty value")
                    opts.append(a)
                    if pre in ("-include", "-imacros"):
                        forced_files.append(v)
                    break
        elif a in ("-M", "-MM", "-MD", "-MMD"):
            # v1.0.12 F-11: dependency-generation mode flags. -MD/-MMD
            # WRITE dep files (destination: -MF value if given, else the
            # clang default <input dir>/<input stem>.d — measured);
            # -M/-MM write deps to STDOUT (measured) — no implicit file
            # destination. Forwarded unchanged (Makefile semantics
            # preserved); the PLAN registers the destination(s).
            dep_gen = True
            if a in ("-MD", "-MMD"):
                dep_file_mode = True
            opts.append(a)
        elif a in ("-MG", "-MP", "-MV"):
            # v1.0.12 F-11: dependency modifiers — no filesystem writes of
            # their own (-MP phony targets, -MG missing-header assumption,
            # -MV verbatim rules); forwarded unchanged.
            dep_mods = True
            opts.append(a)
        elif a in ("-MF", "-MT", "-MQ"):
            # v1.0.12 F-11: SEPARATED value form (-MF <file> — the old
            # catch-all left the value to be misclassified as an input TU).
            i += 1
            if i >= n:
                die(f"{a} requires a value")
            v = argv[i]
            if not v:
                die(f"{a} requires a non-empty value")
            opts.append(a)
            opts.append(v)
            if a == "-MF":
                if dep_dests:
                    die("duplicate -MF (one canonical destination per "
                        "option, §2:39 — clang silently takes the last, "
                        "which is ambiguous; rejecting)")
                dep_dests.append(v)
            # -MT/-MQ values are makefile TARGET NAMES, never filesystem
            # paths — not registered as inputs/outputs.
        elif re.fullmatch(r"-M[FTQ]\S+", a):
            # v1.0.12 F-11: JOINED value form (-MF<file>, -MT<target>,
            # -MQ<target>) — the old catch-all forwarded it opaquely, so
            # -MFdep.c wrote its dependency file over the input dep.c.
            opts.append(a)
            if a.startswith("-MF"):
                if dep_dests:
                    die("duplicate -MF (one canonical destination per "
                        "option, §2:39 — clang silently takes the last, "
                        "which is ambiguous; rejecting)")
                dep_dests.append(a[3:])
        elif a == "-x":
            # v1.0.15 F-19: explicit language selection — clang-owned
            # flag, recorded here so the VALUE never leaks into inputs
            # (the pre-v1.0.15 catch-all left it there: '-x c t.c' parsed
            # 'c' as an input file). Sticky until the next -x (clang
            # semantics); classification uses it (classify_input_dep_source).
            i += 1
            if i >= n:
                die("-x requires a language value (clang surface: c, c++, "
                    "assembler, assembler-with-cpp, none, ...)")
            opts.append(a)
            opts.append(argv[i])
            xlang = argv[i]
        elif re.fullmatch(r"-x\S+", a):
            # v1.0.15 F-19: joined spelling '-x<lang>' (measured working on
            # the pinned clang, e.g. -xc).
            opts.append(a)
            xlang = a[2:]
        elif a.startswith(("-MJ", "-save-temps", "-index-store-path",
                           "-fmodules-cache-path")):
            # v1.0.12 option sweep: these clang options WRITE files outside
            # the driver's staged artifact plan (-MJ compdb JSON, -save-temps
            # .i/.s intermediates in the CWD, index store / module caches) —
            # unsupported: loud rejection, never silent (§3:65).
            die(f"{a}: unsupported file-writing option — the driver's "
                "artifact plan is fixed (§3:65) and options that write "
                "files outside it are rejected explicitly; for inspection "
                "use -S/-c (pre-v1.0.12 these passed through opaquely)")
        elif a.startswith("-M"):
            die(f"{a}: unsupported dependency-generation option — the "
                "supported set is -M, -MM, -MD, -MMD (modes), -MF/-MT/-MQ "
                "(values, joined OR separated) and -MG/-MP/-MV (modifiers); "
                "unknown -M* options are rejected explicitly (never silent, "
                "§3:65)")
        elif a.startswith(("-Xclang", "-Xassembler", "-Xlinker")):
            # v1.0.12 option sweep: generic tool-argument escape hatches —
            # they can smuggle file-writing/linker options past the driver
            # plan. The documented passthrough surface is -W*/-Wl,* (and
            # the -m* driver flags); anything else is rejected loudly.
            die(f"{a}: generic tool-argument escape hatches are unsupported "
                "(they can smuggle file-writing/linker options past the "
                "driver's plan); use the documented passthrough surface "
                "(-W*/-Wl,* flags, -I/-D include/define flags)")
        elif a.startswith("-Wl,"):
            if re.search(r"(?:^|,)-{1,2}map(?:=|$)", a, re.IGNORECASE):
                die(f"{a}: the driver reserves the linker map flag for the "
                    f"listing artifact (§3:65 artifact rules); remove it "
                    f"from your flags")
            # v1.0.12 option sweep: lld's own output flag must never compete
            # with the driver-governed clang -o (an artifact the plan does
            # not know about).
            for t in a[4:].split(","):
                if t == "-o" or (t.startswith("-o") and len(t) > 2) \
                        or t.startswith("--output"):
                    die(f"{a}: the driver reserves the linker OUTPUT flag "
                        "(clang -o governs the artifact plan, §3:65); "
                        "remove it from your flags")
        elif a.startswith("@"):
            # v1.0.13 architecture review (confirmed escape): clang expands
            # @file response files (MEASURED: '@opts.rsp' carrying
            # -save-temps wrote unplanned .i/.bc intermediates with rc=0 —
            # a file-writing option surface outside the driver's plan, the
            # same class as the -X*/-save-temps rejections above). The
            # driver's documented surface has no response files: reject
            # loudly, never expand, never forward.
            die(f"{a}: response files (@file) are unsupported — clang would "
                "expand them into arbitrary compiler options (including "
                "file-writing ones) outside the driver's artifact plan "
                "(explicit rejection, never silent, §3:65)")
        elif a.startswith("-"):
            opts.append(a)      # clang-owned: -O*, -I, -D, -W, -Wl,...
        else:
            inputs.append(a)
            # v1.0.15 F-19: record whether THIS input makes clang emit -M
            # dep lines (discovery applicability — the effective -x language
            # wins over the extension; xlang is sticky per clang semantics).
            input_kinds.append(classify_input_dep_source(a, xlang))
            # v1.0.16 F-21: record the EFFECTIVE language for the assembler
            # scan (-x assembler / -x assembler-with-cpp inputs reach the
            # integrated assembler regardless of extension).
            input_langs.append(xlang)
        i += 1

    if target is None:
        target = TARGET        # documented default (manifest first configuration)
    if target not in SUPPORTED_TARGETS:
        where = UNSUPPORTED_TARGET_MILESTONE.get(target)
        why = f" is planned for {where}" if where else " is not a supported target"
        die(f"-mtarget={target}{why}; the supported targets are "
            f"'model-b' (M4), 'master128' (M5) and 'tube-6502' (M7) "
            f"(§3:59-63; decision 0006)")
    if target == "tube-6502":
        # M7 WP3 / decision 0006: the tube-6502 display is HOST-owned —
        # output reaches the host display via OSWRCH through the Tube;
        # the program sets the host mode via VDU through Tube if it
        # wants to. -mmode/-mshadow are client-side display flags and
        # do not apply: REJECTED with explanation (§3:65).
        if mode is not None:
            die(f"-mmode={mode} is rejected for tube-6502: the display is "
                f"HOST-owned (the client reaches the host display via "
                f"OSWRCH through the Tube; decision 0006 — the program "
                f"sets the host mode via VDU through Tube if it wants to)")
        if shadow:
            die("-mshadow is rejected for tube-6502: the shadow screen is "
                "a Master 128 LYNNE feature, and the tube-6502 display is "
                "HOST-owned (decision 0006)")
    if shadow and target != "master128":
        die("-mshadow requires -mtarget=master128: the shadow screen is a "
            "Master 128 feature (LYNNE 20 KiB overlay, ACCCON D/E/X — "
            "docs/m5-plan.md D5); model-b has no shadow hardware")
    if mode is None and target != "tube-6502":
        mode = DEFAULT_MODE
    if mode is not None and mode >= SHADOW_MODE_MIN and target != "master128":
        die(f"-mmode={mode} (shadow mode) requires -mtarget=master128: the "
            "shadow screen is a Master 128 feature (LYNNE 20 KiB overlay, "
            "ACCCON D/E/X; HIMEM &8000 — MRM 'Shadow Screen'); model-b has "
            "no shadow hardware (same rule as -mshadow, docs/m5-plan.md D5)")

    if not inputs:
        die("no input files")
    if out is None:
        die("-o FILE is required (beebcc never guesses an output name)")
    ext = os.path.splitext(out)[1].lower()
    if not compile_only and ext not in (".ssd", ".adl", ".bin", ".rom"):
        die(f"output extension {ext!r} is not supported: beebcc links to a "
            f"DFS disc image (.ssd, via tools/mkssd.py), an ADFS disc image "
            f".adl (master128 default, D10, via tools/mkadfs.py), a raw "
            f"image .bin (PLAN §3:60) or a 16KB bank-agnostic paged ROM "
            f"image .rom (§13.3 P1, decision 0012, via tools/mkrom.py); "
            f"anything else would be a guess (§3:65). Compile-only "
            f"(-S/-c) accepts any explicit -o")
    if rom_lang and ext != ".rom":
        die("-mrom-lang requires -o FILE.rom — the language-ROM header "
            "(bbc-rom hook convention: JMP language entry + type bit 6, "
            "NAUG §17.1) IS the .rom image profile (decisions 0012/0014); "
            "disc/bin builds have no such header")
    if compile_only and "-fno-lto" not in opts:
        # Platform configs enable -flto by default (toolchain/pins.md):
        # bare -S/-c would emit IR. M1 convention: -fno-lto for per-TU
        # assembly/object inspection.
        opts.append("-fno-lto")
    # v1.0.12 F-11: dependency generation is a COMPILE-TIME concept — the
    # driver's link command always carries multiple inputs (platform TU
    # injection), and clang rejects -M* together with -o in that shape
    # ("cannot specify -o when generating multiple output files"); the
    # link artifact set (§3:65) has no dependency-file slot either. Any
    # dep option on a link build is REJECTED explicitly (loud, never
    # silent — the pre-v1.0.12 catch-all forwarded it opaquely and clang
    # could still write a dep file before failing).
    if (dep_gen or dep_dests or dep_mods) and not compile_only:
        die("dependency-generation options (-M/-MM/-MD/-MMD, -MF/-MT/-MQ, "
            "-MG/-MP/-MV) are supported for compile-only (-c/-S) builds "
            "only: the link artifact set has no dependency-file slot and "
            "the driver's link command always carries multiple inputs "
            "(clang rejects -M* with -o in that shape) — remove them from "
            "the link build (explicit rejection, §3:65)")
    return {
        "opts": opts, "inputs": inputs, "target": target, "mode": mode,
        "out": out, "shadow": shadow, "fs": fs, "stack_size": stack_size,
        "load_base_ovr": load_base_ovr, "relocate": relocate,
        "rom_workspace": rom_workspace, "rom_lang": rom_lang,
        "compile_only": compile_only, "ext": ext,
        # v1.0.12 filesystem-safety planning inputs:
        "forced_files": forced_files,   # -include/-imacros file values
        "dep_gen": dep_gen,             # dep generation active (-M* modes)
        "dep_file_mode": dep_file_mode, # -MD/-MMD (file-writing modes)
        "dep_dests": dep_dests,         # explicit -MF destinations
        # v1.0.15 F-19: parallel to inputs — True = dep source (clang
        # preprocesses it; -M discovery applies to the build when ANY input
        # is a dep source; empty dep output is legitimate only when none is).
        "input_kinds": input_kinds,
        # v1.0.16 F-21: parallel to inputs — effective -x language (None =
        # extension mapping); the assembler scan consumes it.
        "input_langs": input_langs,
    }


def implicit_dep_dest(out):
    """Clang's implicit dependency-file destination for -MD/-MMD WITHOUT
    -MF (v1.0.13 F-14 — MEASURED against the pinned compiler, not derived):
    <dir of -o>/<stem of -o>.d — OUTPUT-derived. The v1.0.12 guess
    (<input dir>/<input stem>.d) was WRONG: it removed an UNRELATED
    source-side <stem>.d this invocation never regenerates (F-14A) and
    left clang's real OUTPUT-derived destination unguarded, so a symlink
    planted there was written THROUGH (F-14B). Measured: identical rule
    for -c/-S x -MD/-MMD; an extension-less -o (obj/b) still yields
    obj/b.d; -MT/-MQ do not affect the destination; the destination is
    written even when the compile later fails (dep emission follows
    preprocessing). The driver PLANS this destination and passes it to
    clang explicitly as -MF (plan == actual, always — the prediction
    class is eliminated, not re-guessed)."""
    d, name = os.path.split(out)
    stem = os.path.splitext(name)[0]
    return os.path.join(d, stem + ".d")


def strip_dep_opts(opts):
    """Drop EVERY -M* option (modes, values, joined forms, modifiers) from
    an opts list — used to build a clean dependency-DISCOVERY command (the
    driver supplies its own -M). Separated -MF/-MT/-MQ consume their value
    token too (a leftover value would be classified as an input file).
    -c/-S are dropped as well: under -M clang reports them as unused
    (measured) — the discovery pass is preprocess-only, mode-independent.
    v1.0.14 F-17: -MG is KEPT (it changes PREPROCESSING semantics —
    missing headers are treated as generated instead of fatal — so the
    discovery pass must mirror the real build's include context; without
    it a legitimate -MG build would fail discovery). -MP/-MV are dropped:
    they only alter the dep OUTPUT FORMAT (phony-target lines / version
    comments), never which files are read, and the driver's own -M needs
    the canonical shape to parse."""
    out = []
    i = 0
    n = len(opts)
    while i < n:
        o = opts[i]
        if o in ("-MF", "-MT", "-MQ"):
            i += 2          # flag + value
            continue
        if o in ("-S", "-c"):
            i += 1          # compile mode — irrelevant to -M discovery
            continue
        if o == "-MG":
            out.append(o)   # v1.0.14: preprocessing-semantics modifier — keep
            i += 1
            continue
        if o.startswith("-M"):
            i += 1          # -M/-MM/-MD/-MMD/-MP/-MV + joined forms
            continue
        out.append(o)
        i += 1
    return out


def decode_make_dep_token(tok):
    """Decode ONE Makefile dependency token (v1.0.14 F-17 — the escaping
    is MEASURED against the pinned compiler, not assumed):
      '$'        -> emitted as '$$'   (a literal '$' is doubled)
      ' '        -> emitted as '\\ '  (backslash-escaped)
      '#'        -> emitted as '\\#'  (backslash-escaped)
      '\\' IN A NAME -> normalised to '/' by clang (MEASURED: 'a\\b.map'
                        reports as 'a/b.map') — UNRECOVERABLE, and a raw
      TAB            in a name stays a raw tab — a separator, so tokens
                        split — also UNRECOVERABLE.
    The v1.0.13 decoder's blanket `\\\\X -> X` strip passed '$$' through
    unchanged (F-17: 'a$$b.map' decoded to the wrong name, the real file
    went unprotected and the cleaner deleted it). This single left-to-
    right pass decodes '\\X' -> X and '$$' -> $; the UNRECOVERABLE
    shapes are caught by the caller's existence check (a token that does
    not resolve to an existing file means the dep list cannot be trusted
    — fail closed), never guessed."""
    out = []
    i = 0
    n = len(tok)
    while i < n:
        c = tok[i]
        if c == "\\" and i + 1 < n:
            out.append(tok[i + 1])       # \X -> X (space, #, \, : ...)
            i += 2
        elif c == "$" and i + 1 < n and tok[i + 1] == "$":
            out.append("$")              # $$ -> $
            i += 2
        else:
            out.append(c)
            i += 1
    return "".join(out)


def discover_dep_closure(opts, inputs, cc, lib_include):
    """Compiler-native dependency discovery (v1.0.13 F-15 architecture;
    v1.0.14 F-16/F-17 hardening — audit of v1.0.13): ask the PINNED
    compiler ITSELF which files a build will READ — one '-M' (deps to
    STDOUT; measured: no object/dep file is written) run in the SAME
    include context as the real build (user opts incl. -I/-D/forced
    includes + the driver-injected -I lib/include + the inputs).
    Returns the list of dependency paths clang enumerated, relative to
    the CWD exactly as clang opened them.

    WHY: the F-15 defect class is the driver PREDICTING a file location
    (include search order) and protecting the prediction instead of the
    file clang actually reads. Measured against the pinned compiler, the
    -include/-imacros lookup is: CWD FIRST (before -iquote), the primary
    file's directory is NOT searched, then -iquote > -I > -isystem >
    C_INCLUDE_PATH > -idirafter > platform/built-in dirs — plus every
    env/driver-injected dir participates. Reimplementing that order in
    the driver would duplicate exactly the assumption class this audit
    eliminates; discovery makes the order MOOT — clang answers with the
    files it opened. The full closure (forced includes AND ordinary
    #include headers AND the TUs) is protected, closing the ordinary-
    include collision exposure in the same mechanism.

    COST: one preprocess-only pass (measured ~9 ms on a small TU).

    v1.0.14 FAIL-CLOSED PROTOCOL (owner core invariant: incomplete
    dependency discovery must NEVER authorise destructive filesystem
    operations). The v1.0.13 'best effort' stance (ignore the -M rc, use
    whatever deps were enumerated) is REMOVED: it authorised cleanup on
    an EMPTY closure when the -M run fatal-errored (F-16: a resolved
    forced include — a derived output name — was deleted, then the build
    failed). Now:
      - clang rc != 0 (missing header, preprocess failure, invocation
        failure)  -> die BEFORE any destructive op; clang's diagnostic is
        replayed by run() first, so the user sees the underlying cause;
      - rc == 0 but no dep lines / an unparseable dep line -> die
        (malformed output == incomplete knowledge). v1.0.15 F-19: this
        function is only CALLED when at least one input is a dep source
        (clang will preprocess it) — operations with no preprocessed
        inputs skip discovery entirely (empty output is legitimate there,
        not a failure); with dep sources present, empty is STILL fatal;
      - every decoded token must resolve to an EXISTING file — a token
        that does not means the Makefile escaping was ambiguous or
        unrecoverable for that name (measured: backslash-in-name is
        normalised to '/', raw TAB is a separator — neither recoverable),
        so the closure cannot be trusted -> die (F-17). The -MG exception:
        under -MG missing headers are declared GENERATED (never read), so
        a non-existent token is legitimate there, not ambiguous.

    v1.0.15 F-20 — EXISTENCE IS NOT VERIFIED IDENTITY. The v1.0.14
    per-token existence check passes when clang's LOSSY representation
    maps one legitimate filename onto ANOTHER EXISTING filename:
      - a name containing a backslash is NORMALISED to '/' (measured), so
        the token 'a/b.map' can stand for the real file 'a\\b.map' — and
        'a/b.map' may equally be a real, unrelated file (F-20a: the real
        include was DELETED by stale cleanup because its normalised
        spelling resolved to a different existing file);
      - a name containing a raw TAB is SPLIT into fragments (measured), so
        'x<TAB>y.map' yields tokens 'x' + 'y.map' — each may resolve to a
        different existing file while the joined name is the real include
        (F-20b: the tab-named include was DELETED the same way).
    The GENERAL detection (owner directive: prefer general ambiguity
    detection over narrow special cases): for each decoded token, a
    PRE-NORMALISATION variant exists as a DIFFERENT existing file ->
    AMBIGUOUS -> die fail-closed before any destructive op. Variants:
      - backslash: every '/' position in the token may have been '\\' in
        the real name (measured: each backslash normalises to one slash —
        1-2 backslashes: ALL position subsets, ≤3 variants; ≥3: every
        single position — the general rule; multi-backslash names beyond
        that are a documented residual, same class as the unrecoverable-
        name restrictions);
      - TAB: every consecutive join of TAB-separated fragments may be the
        real name (all sub-joins of each TAB run, O(k²) within the run).
    Variant existence is checked against a conservative candidate set
    {CWD, each input's directory, each -I-family directory} — the real
    include may sit in any of them; an existing variant anywhere is a
    fail-closed signal. Ordinary names (no '/', no TAB, no existing
    variant) are UNAFFECTED; the check is O(tokens × variants) stat calls
    (measured: negligible vs the -M pass itself).
    The caller keeps literal -include/-imacros values as belt-and-braces
    protection on top of the (now validated) closure."""
    cmd = ([cc, "-M"] + strip_dep_opts(opts) +
           ["-I", lib_include] + list(inputs))
    try:
        rc, out, _ = run(cmd, capture=True, encoding="utf-8",
                         errors="replace")
    except OSError as e:
        die(f"dependency discovery could not run the pinned compiler ({e}) "
            f"— refusing to build: incomplete discovery NEVER authorises "
            f"destructive cleanup (v1.0.14 F-16)")
    if rc != 0:
        die(f"dependency discovery failed (clang rc={rc}) — the read "
            f"closure is INCOMPLETE; refusing to build and preserving "
            f"every file (v1.0.14 F-16: incomplete discovery never "
            f"authorises destructive cleanup; the underlying diagnostic "
            f"is above)")
    deps = []
    # v1.0.15 F-20 candidate bases for variant-existence checks: CWD
    # ("") + each input's directory + each -I-family directory (the real
    # include may sit in any of them; conservative union — an existing
    # variant ANYWHERE is the fail-closed signal).
    bases = [""]
    for p in inputs:
        d = os.path.dirname(p)
        if d and d not in bases:
            bases.append(d)
    j = 0
    while j < len(opts):
        o = opts[j]
        if o in ("-I", "-iquote", "-isystem", "-idirafter") and j + 1 < len(opts):
            d = opts[j + 1]
            if d not in bases:
                bases.append(d)
            j += 2
            continue
        for pre in ("-I", "-iquote", "-isystem", "-idirafter"):
            if o.startswith(pre) and len(o) > len(pre):
                d = o[len(pre):]
                if d not in bases:
                    bases.append(d)
        j += 1

    def variant_exists(v):
        """Does the pre-normalisation variant v exist under any candidate
        base? (v always differs from the token — one char replaced.)"""
        for b in bases:
            if os.path.exists(os.path.join(b, v) if b else v):
                return True
        return False

    def die_ambiguous(tok, variant, how):
        die(f"dependency discovery yielded {tok!r}, whose name is "
            f"AMBIGUOUS under clang's lossy Makefile dep representation "
            f"(v1.0.15 F-20: existence is NOT verified identity) — "
            f"{how}: the pre-normalisation variant {variant!r} exists as "
            f"a DIFFERENT file, so the real read file cannot be resolved "
            f"from the dep list; refusing to build and preserving every "
            f"file (fail closed before destructive cleanup)")

    def find_backslash_variant(tok):
        """v1.0.16 F-22: every '/' position in the token may have been
        '\\' in the real name (measured: each backslash normalises to one
        slash). The v1.0.15 enumeration was THRESHOLD-BASED (k<=2: all
        position subsets; k>=3: single positions only) — an arbitrary
        separator-count limit let MULTI-backslash names escape at k>=3
        (director repro: 'inc/a\\b\\c.map' -> token 'inc/a/b/c.map', k=3 ->
        single-position variants only -> the real two-backslash file
        ESCAPED -> cleanup DELETED it). This is an EXACT DFS over slash
        positions — each slash branches keep-'/' (component boundary) vs
        '\\' (component continues) — with PRUNING: a branch whose
        completed directory components do not exist under any candidate
        base is dropped (SOUND: a path resolves only if every parent
        component exists as a directory; symlinks resolve consistently
        with the isdir/exists checks). No complexity threshold: no
        variant that could exist is ever skipped; the work is bounded by
        the EXISTING directory structure — ordinary deep trees do not
        branch exponentially (backslash branches die at the first absent
        component), and nothing is silently accepted because a threshold
        was reached. Returns the first existing variant differing from
        tok, or None."""
        slash_pos = [i for i, c in enumerate(tok) if c == "/"]
        if not slash_pos:
            return None
        found = []

        def filter_bases(comps, vb):
            """Bases where every completed component exists as a directory
            (the path prefix a completed variant must traverse). Empty/
            absent component lists constrain nothing."""
            p = os.path.join(*comps) if comps else ""
            if not p:
                return list(vb)
            out = []
            for b in vb:
                pth = os.path.join(b, p) if b else p
                if os.path.isdir(pth):     # isdir: False on any OSError —
                    out.append(b)          # uninspectable prefix = no proof
            return out

        def walk(s, start, variant, cur, comps, vb, bs):
            """cur = the CURRENT incomplete component (variant chars since
            the last kept slash — a backslash segment extends it, it does
            not start a new one). A kept slash COMPLETES cur+seg."""
            if found:
                return
            if s == len(slash_pos):
                v = "".join(variant) + tok[start:]
                if not bs:
                    return        # variant == tok itself: not a variant
                for b in vb:
                    pth = os.path.join(b, v) if b else v
                    if os.path.exists(pth):
                        found.append(v)
                        return
                return
            p = slash_pos[s]
            seg = tok[start:p]
            # Branch 1: keep the slash — component boundary. An empty
            # component (leading/double slash) constrains nothing:
            # filter_bases' join semantics + the empty-path guard cover it.
            newcomps = comps + [cur + seg]
            vb1 = filter_bases(newcomps, vb)
            walk(s + 1, p + 1, variant + [seg, "/"], "", newcomps, vb1, bs)
            if found:
                return
            # Branch 2: the slash was a backslash — component continues.
            walk(s + 1, p + 1, variant + [seg, "\\"], cur + seg + "\\",
                 comps, vb, True)

        walk(0, 0, [], "", [], list(bases), False)
        return found[0] if found else None

    def check_backslash_ambiguity(tok):
        v = find_backslash_variant(tok)
        if v is not None:
            die_ambiguous(tok, v, "backslash-in-name normalisation "
                         "('\\\\' reported as '/')")

    def check_tab_run(run):
        """A raw TAB in a name stays a separator (measured): the name was
        SPLIT into the run's fragments. Every consecutive TAB-joined join
        of the fragments may be the real name — if any exists as a
        different file, the token stream is ambiguous. v1.0.16 F-22: the
        joined name may ALSO carry a backslash (normalised to '/') — the
        COMBINED tab-split + backslash-normalisation shape is the same
        ambiguity class and is checked the same way."""
        k = len(run)
        for i in range(k):
            for jj in range(i + 1, k):
                joined = "\t".join(run[i:jj + 1])
                if variant_exists(joined):
                    die_ambiguous(run[i], joined, "TAB-in-name splitting "
                                 "(a raw tab separates the fragments)")
                v = find_backslash_variant(joined)
                if v is not None:
                    die_ambiguous(run[i], v, "TAB-in-name splitting "
                                 "COMBINED with backslash-in-name "
                                 "normalisation (a raw tab separates the "
                                 "fragments; the joined name's backslash is "
                                 "reported as '/')")

    # Makefile dep shape: 'TARGET: dep1 dep2 ...' — the list may wrap over
    # multiple lines with trailing-backslash continuations (measured: -MD
    # with a system header). Join continuations FIRST, then split each
    # line on the first UNESCAPED colon FOLLOWED BY whitespace (the
    # separator; a colon INSIDE a target or dep name is not a separator —
    # measured: clang does not escape colons, 'a:b.o: a:b.c' parses).
    # v1.0.15 F-20: the separator TYPE before each token is tracked (raw
    # TAB vs space) — a TAB separator is the lossy split signal.
    out = re.sub(r"\\\n[ \t]*", " ", out)
    for line in out.splitlines():
        if not line.strip():
            continue
        parts = re.split(r"(?<!\\):[ \t]", line, maxsplit=1)
        if len(parts) != 2:
            die(f"dependency discovery output is malformed (unparseable "
                f"dep line {line!r}) — refusing to build: never assume a "
                f"parsed dep list is complete (v1.0.14 F-17)")
        # Interleaved capture split: [tok, sep, tok, sep, ..., tok] —
        # pieces[2m+1] is the separator AFTER token m.
        pieces = re.split(r"((?<!\\)[ \t]+)", parts[1].strip())
        tab_run = []      # maximal run of TAB-separated fragments
        for m in range(0, len(pieces), 2):
            tok = pieces[m]
            sep_before = pieces[m - 1] if m > 0 else None
            if not tok or tok == "\\":
                tab_run = []
                continue
            dec = decode_make_dep_token(tok)
            deps.append(dec)
            if sep_before == "\t":
                tab_run.append(dec)
            else:
                if len(tab_run) >= 2:
                    check_tab_run(tab_run)
                tab_run = [dec]
        if len(tab_run) >= 2:
            check_tab_run(tab_run)
    if not deps:
        die("dependency discovery produced no dependencies (clang rc=0) — "
            "refusing to build: discovery APPLIES to this operation (at "
            "least one input is preprocessed — v1.0.15 F-19), so empty "
            "output is incomplete knowledge (v1.0.14 F-16); legitimate "
            "empty discovery happens only when the build has NO "
            "preprocessed inputs, and the driver skips discovery there")
    # v1.0.15 F-20: ambiguity detection BEFORE the existence check (a
    # lossy-normalised name can resolve to a different existing file —
    # existence alone does not verify identity).
    for d in deps:
        check_backslash_ambiguity(d)
    # F-17 fail closed: every decoded dep must resolve to a real file.
    for d in deps:
        if not os.path.exists(d) and "-MG" not in opts:
            die(f"dependency discovery yielded {d!r}, which does not "
                f"resolve to an existing file — the Makefile dep escaping "
                f"is ambiguous/unrecoverable for this name (measured: "
                f"backslash inside a name is normalised to '/', a raw tab "
                f"is a separator); refusing to build and preserving every "
                f"file (v1.0.14 F-17)")
    return deps


def plan_filesystem(a, have_libfp):
    """THE single build input/output planning stage (v1.0.12 consolidation
    — audit of v1.0.11, defect CLASS F-11/F-12/F-13; v1.0.13 F-14/F-15 —
    audit of v1.0.12). ONE place enumerates every filesystem contact of
    the build, in filesystem order:

      inputs (READ):  user TUs + -include/-imacros values (F-12: file-
        bearing options, separated AND joined) + the driver-referenced
        platform files (tube-crt0/stack.S/reloc stubs/bbc-strings.c/
        libfp.a/link-rom scripts) + — v1.0.13 F-15 — the FULL compiler-
        discovered dependency closure (every file the pinned clang will
        READ: forced includes resolved through the REAL search path,
        ordinary #include headers) — so -o can never alias a file the
        build reads, in ANY mode;
      outputs (WRITE): the primary -o, the derived artifact set (finals +
        memory-report.json) and — compile-only — the dependency
        destinations (explicit -MF + implicit -MMD/-MD defaults, F-11;
        v1.0.13 F-14: implicit dests are OUTPUT-derived — measured — and
        forwarded to clang as -MF so planned == actual always);
      outdir: resolved with realpath — filesystem order (symlink
        components and '..' resolve in the order the OS sees them; F-13:
        os.path.abspath collapsed 'alias/..' LEXICALLY before symlink
        resolution and landed the build in the WRONG directory, silently
        overwriting an unrelated file).

    The returned plan feeds preflight_outputs (via remove_previous) — the
    COMPLETE plan is validated BEFORE any destructive operation; staging
    (mkdtemp), locking, cleanup, reporting and publication all consume
    the SAME resolved identities."""
    out = a["out"]
    ext = a["ext"]
    compile_only = a["compile_only"]
    # F-13: filesystem-order directory resolution (open(2) semantics).
    outdir = os.path.realpath(os.path.dirname(out) or ".")
    stem = os.path.splitext(os.path.basename(out))[0]
    # Inputs the build READS beyond the user's TUs.
    protected = list(a["inputs"]) + list(a["forced_files"])
    # v1.0.13 F-15: COMPILER-NATIVE dependency discovery — every file the
    # pinned clang will actually READ (forced includes resolved through
    # the REAL search path, ordinary #include headers, the TUs) is
    # protected by its resolved identity, never by a driver prediction.
    # One -M run in the build's include context (measured ~9 ms; see
    # discover_dep_closure). Literal -include/-imacros values stay in
    # protected as belt-and-braces (they are valid v1.0.12 protections;
    # a resolved file elsewhere is protected by the closure too).
    tc = os.environ.get("BEEBCC_TOOLCHAIN",
                        os.path.join(ROOT, "build", "toolchain", "llvm-mos"))
    cc = os.path.join(tc, "bin", "mos-bbc-clang")
    lib_include = os.path.join(ROOT, "lib", "include")
    # v1.0.15 F-19: discovery is CONDITIONAL on the inputs actually being
    # PREPROCESSED (MEASURED classification — DEP_SRC_EXT/DEP_SRC_LANG;
    # classify_input_dep_source): operations with no dep-source inputs
    # (.o/.a link, plain .s assembly, .i/.ii previously-preprocessed)
    # legitimately produce EMPTY dep output — the v1.0.14 UNCONDITIONAL
    # discovery rejected them (F-19a README object-only link / F-19b plain
    # .s). Empty is accepted ONLY where demonstrably legitimate: no
    # preprocessed inputs at all -> discovery not required. With dep
    # sources present, discovery runs and the v1.0.14 fail-closed protocol
    # is UNCHANGED (F-16: empty still fatal; F-17/F-20: existence +
    # ambiguity validated before any destructive op).
    if any(a["input_kinds"]):
        protected += discover_dep_closure(a["opts"], a["inputs"], cc,
                                          lib_include)
    # v1.0.15 F-19 mitigation / v1.0.16 F-21 correction: assembler-level
    # .include/.incbin files are INVISIBLE to -M discovery (measured — .s
    # ignored under -M; .S assembler directives pass the preprocessor
    # unexpanded; the search model is CWD + -I, measured). scan_asm_includes
    # protects every literal the build reads: label-prefixed statements
    # (F-21a), NESTED includes with cycle-safe recursion (F-21b), -x
    # assembler inputs, zero-length/partial-range assets — conservative
    # candidate set superset of the measured search paths; NEVER a
    # replacement for discovery. v1.0.17 F-23: the separator grammar
    # covers the no-whitespace + comment-separated forms the pin accepts.
    # v1.0.17 F-24: CPP-class inputs (.S / -x assembler-with-cpp) are
    # scanned through the compiler's own '-E' expansion (the text the
    # assembler actually reads), in the build's include context; plain
    # .s/.asm stay raw.
    protected += scan_asm_includes(a["inputs"], a["input_langs"],
                                   a["opts"], cc, lib_include)
    # Driver-referenced platform files (mirrors main()'s implicit-input
    # wiring; union in BOTH modes — a compile-only -o pointing at a repo
    # file must be refused just like a link one).
    protected.append(os.path.join(ROOT, "lib", "src", "bbc-strings.c"))
    if not compile_only:
        if a["target"] == "tube-6502":
            protected.append(os.path.join(ROOT, "targets", "tube-6502",
                                          "tube-crt0.S"))
        if a["stack_size"] is not None:
            protected.append(os.path.join(ROOT, "targets", "platform",
                                          "bbc", "stack.S"))
        if a["relocate"] is not None:
            protected += [
                os.path.join(ROOT, "targets", "platform", "bbc",
                             "reloc-stub.S"),
                os.path.join(ROOT, "targets", "platform", "bbc",
                             "reloc-exit.S"),
                os.path.join(ROOT, "lib", "src", "bbc-reset.S"),
            ]
        if have_libfp:
            protected.append(os.path.join(ROOT, "build", "fp", "libfp.a"))
        if ext == ".rom":
            protected.append(os.path.join(
                ROOT, "targets", "platform", "bbc",
                "link-rom-ws.ld" if a["rom_workspace"] else "link-rom.ld"))
    # Outputs the build WRITES.
    if compile_only:
        dep_dests = []
        dep_forward = []    # -MF values the driver appends to the clang
                            # command so planned == actual ALWAYS (F-14)
        if a["dep_gen"]:
            # -MF given -> the explicit destination(s) (clang writes them
            # for ANY dep mode incl. -M/-MM — measured). Otherwise the
            # implicit default ONLY for the file-writing modes -MD/-MMD
            # (clang writes <OUTPUT dir>/<OUTPUT stem>.d — MEASURED
            # v1.0.13 F-14, output-derived; the v1.0.12 input-derived
            # guess deleted unrelated source-side .d files (F-14A) and
            # left clang's real dest unguarded (F-14B)): -M/-MM alone
            # write deps to STDOUT (measured) — there is NO implicit file
            # destination to plan, and planning one would delete a file
            # this build never regenerates (QA follow-up: the
            # over-deletion mirror of the F-11 class). -MF WITHOUT -M*
            # is inert in clang (measured: 'argument unused' warning, no
            # write) — not registered (registering it would delete a file
            # this build never regenerates).
            if a["dep_dests"]:
                dep_dests = list(a["dep_dests"])
            elif a["dep_file_mode"] and len(a["inputs"]) == 1:
                dep_dests = [implicit_dep_dest(out)]
                # Pass the PLANNED destination to clang explicitly:
                # planned and actual can no longer diverge (the v1.0.12
                # prediction class). Measured: -MF is honoured identically
                # in -c/-S x -MD/-MMD, with -MT/-MQ, in any position; the
                # dep content/target is unchanged.
                dep_forward = dep_dests
            # elif dep_file_mode with MULTIPLE inputs: clang rejects
            # '-o' + multiple output files BEFORE writing any dep (measured
            # m10b) — the invocation will not generate an implicit dest;
            # register NOTHING so the cleaner cannot remove a file it
            # cannot regenerate (clang's own diagnostic stands).
        primary_c = os.path.realpath(out)
        for d in dep_dests:
            if os.path.realpath(d) == primary_c:
                die(f"dependency destination {d!r} aliases the primary "
                    f"output -o {out!r} — one file, two writers (clang "
                    f"would write the dependency file and the object to "
                    f"the same path; refusing; input/output alias)")
        finals = []
        report_final = None
        outputs = [out] + dep_dests
    else:
        dep_forward = []    # link builds: no dep destinations (rejected)
        finals = {
            ".ssd": [os.path.join(outdir, f"{stem}.ssd"),
                     os.path.join(outdir, f"{stem}.img"),
                     os.path.join(outdir, f"{stem}.elf"),
                     os.path.join(outdir, f"{stem}.map"),
                     os.path.join(outdir, f"{stem}.meta.json"),
                     os.path.join(outdir, f"{stem}.inf"),
                     os.path.join(outdir, f"{stem}.img.inf")],
            # ADFS (.adl): the universal logical container + the
            # byte-identical Greaseweazle acorn.adfs.640 image
            # (<stem>-gw.img — the owner-testable artifact pair,
            # tests/m5/adfs/HARDWARE-TEST.md).
            ".adl": [os.path.join(outdir, f"{stem}.adl"),
                     os.path.join(outdir, f"{stem}-gw.img"),
                     os.path.join(outdir, f"{stem}.img"),
                     os.path.join(outdir, f"{stem}.elf"),
                     os.path.join(outdir, f"{stem}.map"),
                     os.path.join(outdir, f"{stem}.meta.json"),
                     os.path.join(outdir, f"{stem}.inf"),
                     os.path.join(outdir, f"{stem}.img.inf")],
            ".bin": [os.path.join(outdir, f"{stem}.bin"),
                     os.path.join(outdir, f"{stem}.elf"),
                     os.path.join(outdir, f"{stem}.map"),
                     os.path.join(outdir, f"{stem}.inf"),
                     os.path.join(outdir, f"{stem}.bin.inf")],
            # ROM (§13.3 P1, decision 0012): the 16KB image + the disc-path
            # byproducts (.img raw payload / .elf / .map). No memory report
            # — RECORDED deviation (the ROM window is outside the manifest
            # main-RAM profile; extent = lld region + mkrom read-back
            # gate). No disk metadata (no disc).
            ".rom": [os.path.join(outdir, f"{stem}.rom"),
                     os.path.join(outdir, f"{stem}.img"),
                     os.path.join(outdir, f"{stem}.elf"),
                     os.path.join(outdir, f"{stem}.map"),
                     os.path.join(outdir, f"{stem}.inf"),
                     os.path.join(outdir, f"{stem}.rom.inf")],
        }[ext]
        report_final = os.path.join(outdir, "memory-report.json")
        outputs = finals + [report_final]
    return {
        "outdir": outdir, "stem": stem, "finals": finals,
        "report_final": report_final, "outputs": outputs,
        "protected": protected, "primary": out,
        "dep_forward": dep_forward,
    }


def preflight_outputs(paths, inputs, primary):
    """Audit BEEBCC-Audit-1.0.4 finding 1 — validate the COMPLETE destination
    list BEFORE any removal: a collision must return a clear error while
    NOTHING has been deleted yet (a failed preflight must not cost the user
    siblings). Refused, loudly:
      - directories — the old cleaner rmtree'd ANY directory in the list,
        including derived paths (e.g. <stem>.map) the user never named;
      - symlinks — an unexpected link is never removed or written through
        (INCLUDING dangling ones: lstat-based, so a link to nothing is
        refused just like a live link);
      - non-regular existing files (fifo/device/socket) — classification
        never opens the path, so a FIFO cannot block the check;
      - input aliases — a destination equal to one of the input files, by
        canonical path OR by filesystem identity (device+inode): covers
        hard links and symlinks in BOTH directions, parent-directory
        symlinks and chained symlinks;
      - conflicting outputs — two destinations mapping to the same file
        (identical canonical paths other than the primary -o, or distinct
        paths sharing one inode).
    Audit follow-up WP1 (alias data-loss defect): canonicalisation is
    os.path.realpath — symlinks resolved INCLUDING in parent directories —
    NOT os.path.abspath, which is purely lexical: `ln -s real.c source.c;
    beebcc -c source.c -o real.c` used to sail through (two distinct
    lexical paths, one file) and the cleaner deleted the target, leaving
    a dangling link. Identity is then double-checked with device+inode
    (os.stat) so hard links cannot hide behind differing paths either.
    Filesystem inspection errors are REJECTED with an actionable message
    (never proceed blind on a path whose type cannot be verified).
    v1.0.11 (output-corruption defect, audit of ee3051e HIGH): the symlink
    check runs BEFORE canonical-path deduplication for EVERY path. The
    old ordering let a DERIVED sidecar symlink pointing at the primary
    (`ln -s app.bin app.inf`) canonicalise to primary_c, hit the dedup
    `continue`, and bypass the symlink refusal — the .inf writer then
    wrote THROUGH the link and clobbered the primary (silent corruption,
    exit 0). Deduplication now covers only the primary -o's own reappearance
    in the derived finals list (its canonical form, not a symlink — links
    are refused first); distinct paths resolving to the same destination
    still die as conflicting outputs (canonical collision or shared inode).
    v1.0.12 (filesystem-safety hardening, audit of 2e37e5f HIGH): the
    destination/input lists feeding this function come from the ONE build
    plan (plan_filesystem) — dependency destinations (F-11), -include/
    -imacros file values (F-12) and driver-referenced platform files are
    first-class plan members, and every path has already been resolved in
    filesystem order (F-13). The validation layers themselves are
    UNCHANGED; the plan simply feeds them the complete truth.
    Returns the deduplicated canonical paths to remove, in list order.
    The primary -o legitimately also appears in the derived finals list —
    it is removed ONCE (deduplicated), never a conflict."""
    def canon(p):
        # realpath: resolves symlinks INCLUDING parent directories; the
        # lexical-only abspath let input->output symlink aliases through
        # (audit follow-up WP1 data-loss defect).
        return os.path.realpath(p)

    def classify(p):
        """Single-stat classification of p: ((dev, ino), is_regular) when
        p exists, (None, None) when absent. os.stat never opens the path,
        so a FIFO/device/socket is classified WITHOUT blocking; any other
        inspection error (EACCES/ELOOP/...) is a LOUD rejection — never
        proceed blind on a path whose type cannot be verified (audit
        follow-up WP1 item 9)."""
        try:
            st = os.stat(p)
        except FileNotFoundError:
            return None, None
        except OSError as e:
            die(f"filesystem inspection failed for {p!r} ({e.strerror}) — "
                f"refusing to build over a destination whose type cannot "
                f"be verified")
        return (st.st_dev, st.st_ino), stat.S_ISREG(st.st_mode)

    primary_c = canon(primary)
    # Input identities: canonical paths (catch symlink/chained/parent-link
    # aliases lexically) AND device+inode of existing inputs (catch hard
    # links, which carry no lexical signature). os.stat on an input
    # follows its symlinks — the identity a writer would actually hit.
    input_set = {canon(p) for p in inputs}
    input_idents = {}
    for p in inputs:
        ident, _ = classify(p)
        if ident is not None:
            input_idents[ident] = p
    seen = {}        # canonical path -> the path string it first arrived as
    inodes = {}      # (dev, ino) -> canonical path (existing entries only)
    accepted = []
    for p in paths:
        c = canon(p)
        if c in input_set:
            die(f"output destination {p!r} aliases an input file — refusing "
                f"to build over the source (input/output alias)")
        # Symlink refusal BEFORE canonical dedup (v1.0.11 output-corruption
        # fix): a derived sidecar symlink resolving to the primary used to
        # canonicalise to primary_c and hit the dedup `continue` below,
        # bypassing this check — the writer then wrote through the link
        # (audit of ee3051e HIGH). lstat-based: a DANGLING link is refused
        # just like a live one (audit follow-up WP1 item 5 — the link is
        # never removed, written through, or followed).
        if os.path.islink(p):
            die(f"output destination {p!r} is a symlink — refusing to remove "
                f"or write through an unexpected link (the stale-output "
                f"discipline covers regular artifact files only)")
        if c in seen:
            if c != primary_c:
                die(f"conflicting outputs: {seen[c]!r} and {p!r} map to the "
                    f"same file {c} — two destinations, one file (refusing "
                    f"before any deletion)")
            continue        # the primary -o in the derived list: already queued
        if os.path.isdir(c):
            die(f"output destination {p!r} is a DIRECTORY — refusing to "
                f"delete it: the stale-output cleaner removes regular "
                f"artifact files only, never directory trees (audit "
                f"BEEBCC-Audit-1.0.4 finding 1)")
        ident, is_reg = classify(c)
        if ident is None:
            seen[c] = p
            accepted.append(c)
            continue        # absent destination: nothing to classify
        if not is_reg:
            die(f"output destination {p!r} is not a regular file — refusing "
                f"to remove it")
        if ident in input_idents:
            die(f"output destination {p!r} is the same file as input "
                f"{input_idents[ident]!r} (device+inode identity — hard "
                f"link or symlink alias) — refusing to build over the "
                f"source (input/output alias)")
        if ident in inodes and inodes[ident] != c:
            die(f"conflicting outputs: {p!r} and {inodes[ident]!r} are the "
                f"same file (shared inode) — refusing")
        inodes[ident] = c
        seen[c] = p
        accepted.append(c)
    return accepted


def rel_display(p):
    """Display path for diagnostics (repo-relative inside the repo)."""
    r = os.path.relpath(p, ROOT)
    return r if not r.startswith("..") else p


def remove_previous(paths, inputs, primary, outdir, stem):
    """Stale-output discipline (§3:65): move everything a build of this
    -o target could have left behind OUT of the destination paths BEFORE
    building, so a failure can never leave stale output looking like a
    success. Audit BEEBCC-Audit-1.0.4 finding 1: the COMPLETE list is
    preflighted first (directories, symlinks, input aliases and
    conflicting outputs are refused with NOTHING touched); recursive
    cleanup is never used here — only this invocation's own regular
    artifact files.

    v1.0.17 WP3 (ADR 0018 revision — QUARANTINE-BASED RECOVERABLE
    CLEANUP): the previous outputs are RENAMED into a private
    per-invocation quarantine directory (mkdtemp inside outdir — same
    filesystem, serialised by the outdir lock, unique name) instead of
    being unlinked. §3:65 semantics are preserved exactly — the
    destination paths are ABSENT during and after a failed build, never
    stale-present. The fundamental objective (v1.0.17 audit): a MISSED
    input dependency must not automatically result in PERMANENT data
    loss — with unlink, a stale-cleanup miss (F-21/F-22/F-23/F-24
    class) destroyed the file forever; with quarantine the file
    survives in the quarantine directory and is RECOVERABLE.

    v1.0.18 F-26 (audit of v1.0.17): ownership is the RECORDED
    PER-INVOCATION IDENTITY — the mkdtemp path THIS run created plus
    the exact entry names placed inside it — returned as a record and
    consumed by discard_quarantine ONLY. Nothing is ever matched by
    name/prefix/convention (the v1.0.17 stem-wide prune deleted OTHER
    targets' quarantine dirs, user dirs that merely looked similar and
    other builds' recovery files — F-26 HIGH). Lifecycle: build success
    -> THIS invocation's quarantine is discarded after content
    validation (previous invocations' quarantines are NEVER touched —
    conservative retention: a failed build's recovery stays
    recoverable until manual cleanup); failure / interruption -> the
    quarantine is RETAINED and its path printed (recovery =
    move/copy the files back, then delete the directory). Cost measured
    2026-12-24: rename-vs-unlink delta +0.1 ms at a 7-file artifact set
    (both are metadata ops; mkdtemp dominates). Residual (recorded,
    ADR 0018/0019): interruption mid-sequence leaves a PARTIAL
    quarantine + partial stale-present state — the same interruption
    class as the unlink era (no journal; deferred; the individual
    renames are atomic but the sequence is NOT transactional).

    Returns (qdir, entry_names) for THIS run's quarantine, or None
    when nothing was quarantined."""
    targets = preflight_outputs(paths, inputs, primary)
    removed = []
    for c in targets:
        if os.path.exists(c):
            removed.append(c)
    if not removed:
        return None
    # v1.0.17 QA INFO-2: a quarantine dir that cannot be created (e.g.
    # outdir permissions) dies clean BEFORE any file moves — zero
    # mutation, fail closed. The mkdtemp prefix keeps the v1.0.17 name
    # shape (.beebcc-quarantine-<stem>-<rand>): names are HUMAN labels
    # only — ownership is the recorded path below, never the name.
    try:
        qdir = tempfile.mkdtemp(prefix=f".beebcc-quarantine-{stem}-",
                                dir=outdir)
    except OSError as e:
        die(f"quarantine directory could not be created in {outdir!r} "
            f"({e.strerror}) — refusing to build; no file was moved")
    entries = []
    for c in removed:
        dest = os.path.join(qdir, os.path.basename(c))
        # Basename collision guard: two distinct destinations can share
        # a basename (e.g. -MF <dir>/x.img + derived <outdir>/x.img);
        # rename would silently overwrite — number the collision
        # instead (quarantine must never lose a file).
        n = 0
        while os.path.lexists(dest):
            n += 1
            dest = os.path.join(qdir, f"{os.path.basename(c)}.{n}")
        try:
            os.rename(c, dest)
        except OSError as e:
            # Cross-filesystem -MF destinations (EXDEV) or permission
            # failures: fail CLOSED before the build — the files already
            # moved stay recoverable in qdir, the rest stay untouched.
            die(f"quarantine move failed for {c!r} ({e.strerror}) — "
                f"refusing to build; previous outputs moved so far are "
                f"preserved in {rel_display(qdir)} (fail closed, WP3)")
        entries.append(os.path.basename(dest))
    print("beebcc: quarantined previous outputs for this -o target "
          "(stale-output discipline, §3:65 — RECOVERABLE):")
    for p in removed:
        print(f"  - {rel_display(p)}")
    print(f"beebcc: quarantine directory: {rel_display(qdir)} "
          f"(this build deletes it on success; PREVIOUS builds' "
          f"quarantines are never touched — recover or delete them "
          f"manually)")
    return (qdir, entries)


def discard_quarantine(qrec):
    """v1.0.18 F-26 (audit of v1.0.17): build success — discard ONLY
    THIS invocation's quarantine, and ONLY after the exact recorded
    identity + contents validate:

      - the recorded mkdtemp path is still a directory (lstat — symlinks
        are NEVER followed; a path replaced by a link/file/anything is
        never deleted);
      - its entries are EXACTLY the names this run quarantined (the
        recorded set), each entry a regular file (lstat — links inside
        the directory are never followed);
      - anything else — a user file injected into the directory, a
        swapped path, a malformed record, a gone directory — PRESERVE +
        note (manual cleanup).

    NEVER matches by name/prefix/convention: the v1.0.17 stem-wide
    prune deleted other targets' quarantine dirs, unrelated user dirs
    sharing the naming pattern and other builds' recovery files (F-26
    HIGH — three director-reproduced shapes). NEVER recurses: the
    validated regular files are unlinked and the directory rmdir'd —
    a non-empty directory cannot be removed by this path. Previous
    failed builds' quarantines are ALWAYS retained (conservative
    retention — recovery stays recoverable; accumulation until manual
    cleanup is documented in the ADR 0019 update). Serial by the
    outdir lock; a discard that cannot validate never fails an
    otherwise-successful build."""
    if not qrec:
        return
    qdir, entries = qrec

    def preserved(reason):
        print(f"beebcc: note: quarantine {rel_display(qdir)} PRESERVED — "
              f"{reason}; manual cleanup required", file=sys.stderr)

    try:
        st = os.lstat(qdir)
    except OSError:
        return  # already gone (user cleaned it up) — nothing to discard
    if not stat.S_ISDIR(st.st_mode):
        preserved("the recorded path is no longer a directory "
                  "(ownership validation failed — symlinks/files are "
                  "never deleted)")
        return
    try:
        actual = sorted(os.listdir(qdir))
    except OSError:
        preserved("the directory could not be listed")
        return
    if actual != sorted(entries):
        preserved("its contents differ from this build's recorded "
                  "quarantine set (unexpected entries)")
        return
    for n in entries:
        try:
            est = os.lstat(os.path.join(qdir, n))
        except OSError:
            preserved(f"entry {n!r} vanished")
            return
        if not stat.S_ISREG(est.st_mode):
            preserved(f"entry {n!r} is not a regular file "
                      "(symlinks/directories are never followed/removed)")
            return
    # Validated: unlink each regular file, then rmdir. Never recursive.
    try:
        for n in entries:
            os.unlink(os.path.join(qdir, n))
        os.rmdir(qdir)
    except OSError:
        preserved("the directory could not be removed cleanly")


def quarantine_failure_note(qrec):
    """v1.0.17 WP3: build failure — point the user at the retained
    quarantine (the recovery route for anything stale cleanup moved).
    v1.0.18: takes THIS invocation's record; previous builds'
    quarantines are retained independently (each printed its own route
    when it failed) and are never touched here."""
    if qrec:
        qdir = qrec[0]
        print(f"beebcc: build FAILED — previous outputs are preserved in "
              f"quarantine {rel_display(qdir)} (recoverable: move/copy "
              f"them back, then delete the directory)", file=sys.stderr)


def acquire_outdir_lock(outdir):
    """Serialise builds sharing an output directory (audit BEEBCC-Audit-
    1.0.4 finding 1, concurrency half): memory-report.json is a FIXED name
    in the artifact set (§3:65), so simultaneous builds in one directory
    would race on it (and on every shared derived path). Chosen remedy:
    SERIALISE — flock a lock file keyed by the canonical outdir path, held
    until process exit. The lock file lives in the system temp dir, NEVER
    inside outdir (the artifact listing stays clean — the m4 stale-
    discipline 'dir contains ONLY ...' checks). Best effort: without
    fcntl (non-POSIX) or if the lock file cannot be opened, the build
    proceeds with a note."""
    if fcntl is None:
        print("beebcc: note: no fcntl on this host — concurrent builds "
              "sharing an output directory are NOT serialised",
              file=sys.stderr)
        return
    key = hashlib.sha1(outdir.encode("utf-8")).hexdigest()[:16]
    lock_path = os.path.join(tempfile.gettempdir(), f"beebcc-outlock-{key}")
    try:
        fd = os.open(lock_path, os.O_CREAT | os.O_RDWR, 0o666)
    except OSError as e:
        print(f"beebcc: note: output-directory lock unavailable ({e}) — "
              f"concurrent builds in this directory are NOT serialised",
              file=sys.stderr)
        return
    fcntl.flock(fd, fcntl.LOCK_EX)   # held until process exit (fd close)


def load_mode_ceiling_table():
    """MODE_CEILINGS from tools/memory-report.py — the SINGLE SOURCE of the
    mode-ceiling table (driver docstring: 'one table, one owner'). Loaded
    by file path (tools/ is not a package; the load_mkrom precedent) so the
    driver never duplicates the table. Used by the -mrelocate source/
    entry/footprint bounds (audit BEEBCC-Audit-1.0.4 finding 2)."""
    import importlib.util
    path = os.path.join(ROOT, "tools", "memory-report.py")
    spec = importlib.util.spec_from_file_location("beebcc_memory_report",
                                                  path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.MODE_CEILINGS


def dfs_name(stem):
    """DFS catalogue name from the output stem: uppercase, 7 chars max
    (mkssd.py convention, tests/m1/run-m1.sh precedent). Truncation is
    recorded in the disk metadata; non-ASCII cannot be encoded -> error."""
    name = stem.upper()[:7]
    try:
        name.encode("ascii")
    except UnicodeEncodeError:
        die(f"output stem {stem!r} cannot form a DFS file name (ASCII only)")
    if name != stem.upper():
        print(f"beebcc: note: DFS name truncated to {name!r} "
              f"(7-char catalogue limit)")
    return name


def adfs_name(stem):
    """ADFS catalogue name from the output stem: uppercase, 10 chars max
    (mkadfs.py MAX_NAME; ADFS names are ASCII 0x21-0x7E). Mirrors
    dfs_name (7-char DFS limit); truncation is recorded, non-ASCII -> error."""
    name = stem.upper()[:10]
    try:
        name.encode("ascii")
    except UnicodeEncodeError:
        die(f"output stem {stem!r} cannot form an ADFS file name (ASCII only)")
    if name != stem.upper():
        print(f"beebcc: note: ADFS name truncated to {name!r} "
              f"(10-char catalogue limit)")
    return name


def load_mkrom():
    """tools/mkrom.py as a module — the SINGLE SOURCE for the ROM header
    math (header_layout) and header defaults (§13.3 P1, decision 0012):
    the driver never duplicates the header layout, it imports it. Loaded
    by file path (tools/ is not a package)."""
    import importlib.util
    path = os.path.join(ROOT, "tools", "mkrom.py")
    spec = importlib.util.spec_from_file_location("mkrom", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def rom_title(stem):
    """ROM header title from the output stem (decision 0012 §6: title =
    program name; the .rom profile spells it stem .upper(), ASCII — the
    ROM header has no DFS/ADFS catalogue length limit, so NO truncation).
    mkrom.py re-checks printable-ASCII at build; this front-stops the
    obviously-unencodable cases with a driver message."""
    title = stem.upper()
    if not title:
        die("output stem is empty — cannot form a ROM title")
    try:
        title.encode("ascii")
    except UnicodeEncodeError:
        die(f"output stem {stem!r} cannot form a ROM title (ASCII only)")
    return title


def nm_symbol_addr(nmout, name):
    """Address of a DEFINED global text symbol from llvm-nm output — the
    WP3 bbc-rom hook resolver (§13.3, decision 0014). llvm-nm line shapes:
    '<addr> T <name>' (defined text), '         U <name>' (undefined).
    Returns None when the symbol is absent or undefined — the caller
    distinguishes 'required hook missing' from 'optional override absent'."""
    for line in nmout.splitlines():
        parts = line.split()
        if len(parts) >= 3 and parts[1] == "T" and parts[2] == name:
            return int(parts[0], 16)
    return None


def write_disk_meta(path, title, cycle, opt, boot, entries, fmt=None):
    """Disk metadata artifact (§3:65): what the disc now contains.
    Deterministic (no volatile fields). fmt: disc format key (ADFS 'L';
    absent for DFS — additive, the DFS meta shape is untouched)."""
    meta = {
        "title": title,
        "cycle": cycle,
        "boot_option": opt,
        "boot_chain": boot,
        "files": entries,
    }
    if fmt is not None:
        meta["format"] = fmt
    with open(path, "w", encoding="ascii") as fh:
        json.dump(meta, fh, indent=2)
        fh.write("\n")


def crc16_ccitt_false(data):
    """CRC-16/CCITT-FALSE: polynomial 0x1021 (MSB-first), init 0xFFFF,
    no reflection, no final XOR. Known answer: '123456789' -> 0x29B1.

    The .inf CRC field is format-checked by tools/beebdisc.py but the
    emitted value must still be truthful (owner directive 2026-12-20);
    this is the repository's existing standard 16-bit CRC choice."""
    crc = 0xFFFF
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 \
                else (crc << 1) & 0xFFFF
    return crc


def write_inf(path, described_path, filename, load, exe):
    """Write one mmb_utils-format .inf sidecar for described_path.

    Format (tools/beebdisc.py read_inf):
        Filename LLLLLLLL EEEEEEEE CRC=####
    The CRC is CRC-16/CCITT-FALSE over the DESCRIBED FILE'S EXACT BYTES
    (not the .inf, and not the disc image for a disc build). Locked is
    deliberately absent: BeebCC artifacts are ordinary writable files.
    """
    try:
        filename.encode("ascii")
    except UnicodeEncodeError:
        die(f".inf filename {filename!r} cannot be encoded as ASCII")
    with open(described_path, "rb") as fh:
        crc = crc16_ccitt_false(fh.read())
    with open(path, "w", encoding="ascii") as fh:
        fh.write(f"{filename} {load & 0xFFFFFFFF:08X} "
                 f"{exe & 0xFFFFFFFF:08X} CRC={crc:04X}\n")


def main():
    argv = sys.argv[1:]
    if not argv:
        print(__doc__.strip())
        sys.exit(2)
    parsed = parse_args(argv)
    opts = parsed["opts"]
    inputs = parsed["inputs"]
    target = parsed["target"]
    mode = parsed["mode"]
    out = parsed["out"]
    shadow = parsed["shadow"]
    fs = parsed["fs"]
    stack_size = parsed["stack_size"]
    load_base_ovr = parsed["load_base_ovr"]
    relocate = parsed["relocate"]
    rom_workspace = parsed["rom_workspace"]
    rom_lang = parsed["rom_lang"]
    compile_only = parsed["compile_only"]
    ext = parsed["ext"]

    tc = os.environ.get("BEEBCC_TOOLCHAIN",
                        os.path.join(ROOT, "build", "toolchain", "llvm-mos"))
    cc = os.path.join(tc, "bin", "mos-bbc-clang")
    # Per-target manifest (§2:28): targets/<target>/manifest.txt.
    manifest_rel = os.path.join("targets", target, "manifest.txt")
    manifest = os.path.join(ROOT, manifest_rel)
    lib_include = os.path.join(ROOT, "lib", "include")
    report_tool = os.path.join(ROOT, "tools", "memory-report.py")
    mkssd = os.path.join(ROOT, "tools", "mkssd.py")
    mkadfs = os.path.join(ROOT, "tools", "mkadfs.py")
    mkrom_tool = os.path.join(ROOT, "tools", "mkrom.py")

    if not os.path.isfile(cc):
        die(f"pinned clang not found at {os.path.relpath(cc, ROOT)} — run "
            f"'make bootstrap' (or sh toolchain/bootstrap.sh) first; set "
            f"BEEBCC_TOOLCHAIN to override the toolchain prefix")
    if not os.path.isfile(manifest):
        die(f"target manifest missing: {manifest_rel}")

    # ---- v1.0.12: THE single build input/output plan -----------------------
    # (audit of v1.0.11 — defect CLASS consolidation: F-11 dependency
    # destinations, F-12 file-bearing option values, F-13 filesystem-order
    # resolution). Computed from the parsed arguments BEFORE any
    # destructive operation; every consumer below (lock, stale-output
    # removal, staging, reporting, publication) uses the plan's resolved
    # identities — no second lexical interpretation anywhere.
    libfp = os.path.join(ROOT, "build", "fp", "libfp.a")
    plan = plan_filesystem(parsed, os.path.isfile(libfp))
    outdir = plan["outdir"]
    stem = plan["stem"]

    # Manifest-governed geometry (§2:28): the link base and the exclusive
    # ceiling come from the target manifest, never hardcoded here.
    # filing_system likewise (D2: master128 = adfs per D10, model-b = dfs —
    # the manifest declares). M7 WP3: display.ceiling flows to lld as
    # --defsym=__bbc_display_ceiling (link.ld ram region); for tube-6502
    # it is the software stack top &F800 (display host-owned — 0006).
    load_base = None
    display_ceiling = None
    manifest_fs = None
    excl_low_hi = None      # memory.excl.low high (owner-map bound for -mload-base)
    stack_window_lo = None  # stack.window low (owner-map bound for -mload-base)
    reloc_floor = None      # reloc.floor (post-1.0: minimum self-relocation exec base E)
    caveat_zones = []       # [(class, lo, hi), ...] reloc.caveat.* — the -mrelocate warning source
    with open(manifest, "r", encoding="utf-8") as fh:
        for line in fh:
            mo = re.match(r"^load\.base\s*=\s*(0x[0-9a-fA-F]+)", line)
            if mo:
                load_base = int(mo.group(1), 16)
            mc = re.match(r"^display\.ceiling\s*=\s*(0x[0-9a-fA-F]+)", line)
            if mc:
                display_ceiling = int(mc.group(1), 16)
            mf = re.match(r"^filing_system\s*=\s*(\S+)", line)
            if mf:
                manifest_fs = mf.group(1)
            me = re.match(r"^memory\.excl\.low\s*=\s*(0x[0-9a-fA-F]+)"
                          r"-(0x[0-9a-fA-F]+)", line)
            if me:
                excl_low_hi = int(me.group(2), 16)
            sw = re.match(r"^stack\.window\s*=\s*(0x[0-9a-fA-F]+)"
                          r"-(0x[0-9a-fA-F]+)", line)
            if sw:
                stack_window_lo = int(sw.group(1), 16)
            rf = re.match(r"^reloc\.floor\s*=\s*(0x[0-9a-fA-F]+)", line)
            if rf:
                reloc_floor = int(rf.group(1), 16)
            if line.startswith("reloc.caveat."):
                # value = comma-separated 0xLO-0xHI intervals; '#' comments
                # stripped (the manifests carry citations after the value).
                kv = line.split("=", 1)
                if len(kv) == 2:
                    cls = kv[0].strip().split(".", 2)[2]
                    val = kv[1].split("#", 1)[0].strip()
                    for iv in val.split(","):
                        iv = iv.strip()
                        if not iv:
                            continue
                        miv = re.fullmatch(
                            r"(0[xX][0-9a-fA-F]+)-(0[xX][0-9a-fA-F]+)", iv)
                        if not miv:
                            die(f"{manifest_rel}: reloc.caveat.{cls} "
                                f"interval {iv!r} malformed — expected "
                                f"0xLO-0xHI (comma-separated list)")
                        caveat_zones.append(
                            (cls, int(miv.group(1), 16),
                             int(miv.group(2), 16)))
        if load_base is None:
            die(f"{manifest_rel}: no load.base key — the manifest governs "
                f"the link geometry (§2:28)")
        if display_ceiling is None:
            die(f"{manifest_rel}: no display.ceiling key — the manifest "
                f"governs the link ceiling (§2:28; M7 WP3)")

    # -mload-base=<0xHEX> (OWNER DIRECTIVE 2026-12-20): override the
    # manifest load.base. Bounds — strictly above the exclusive-low region
    # (memory.excl.low high, independent owners) and strictly below the
    # stack window base (stack.window, when declared) / display.ceiling:
    # outside that interval the payload cannot coexist with the declared
    # owners — loud rejection BEFORE compiling (§6:172 reject-before-
    # overwrite discipline; the lld region still guards fit at link).
    if load_base_ovr is not None:
        if compile_only:
            die("-mload-base= has no effect with -S/-c (compile-only: no "
                "link, no link geometry to override)")
        if ext == ".rom":
            die("-mload-base= is rejected with -o FILE.rom: the ROM "
                "geometry is IMAGE-FORMAT-governed (the &8000-&BFFF paged "
                "window, decision 0012 — a RECORDED deviation), not the "
                "manifest load.base; the override has nothing to override")
        if excl_low_hi is not None and load_base_ovr <= excl_low_hi:
            die(f"-mload-base=0x{load_base_ovr:04X} is not above the "
                f"exclusive-low region of {manifest_rel} (memory.excl.low "
                f"high &{excl_low_hi:04X} — independent owners: ZP/stack/"
                f"MOS workspace; rejecting)")
        hi = display_ceiling
        hi_why = f"display.ceiling &{display_ceiling:04X}"
        if stack_window_lo is not None and stack_window_lo < hi:
            hi = stack_window_lo
            hi_why = (f"stack window base &{stack_window_lo:04X} "
                      f"(stack.window; the software-stack window owner)")
        if load_base_ovr >= hi:
            die(f"-mload-base=0x{load_base_ovr:04X} is not below the "
                f"{hi_why} — the payload base must leave room for "
                f"code+data+BSS and the software stack (rejecting)")
        load_base = load_base_ovr

    # -mrelocate=<0xHEX> (post-1.0 self-relocation, owner directive
    # 2026-12-20/21 — design docs/design/self-relocation.md §4; stub-at-
    # END deviation owner directive 2026-12-21): the image is LINKED at
    # the user-chosen exec base E and LOADED at L (the effective manifest
    # load.base / -mload-base override above). The end-of-image stub
    # (.bbc.reloc_stub) copies L->E at runtime (zero fixups — the code's
    # absolute addresses are correct at E); the disc metadata carries
    # load = L, exec = L + stub_offset (*RUN jumps straight to the stub).
    # Validation per design §4: E >= reloc.floor, E < L (move lower only);
    # rejected with -S/-c, .rom and tube-6502 (owner: out of scope —
    # nothing free below &0800 there). §6:172 reject-before-overwrite
    # discipline.
    reloc_src = None
    if relocate is not None:
        if compile_only:
            die("-mrelocate= has no effect with -S/-c (compile-only: no "
                "link, no relocation stub to place)")
        if ext == ".rom":
            die("-mrelocate= is rejected with -o FILE.rom: the ROM "
                "geometry is IMAGE-FORMAT-governed (the &8000-&BFFF "
                "paged window, decision 0012) — there is no load/exec "
                "split below the window")
        if target == "tube-6502":
            die("-mrelocate= is rejected for tube-6502: out of scope "
                "(owner 2026-12-20) — the tube client already loads at "
                "&0800 and the owner map leaves nothing free below it")
        if reloc_floor is None:
            die(f"{manifest_rel}: no reloc.floor key — -mrelocate= "
                f"requires the manifest to declare the relocation floor "
                f"(§2:28 manifest-governed geometry)")
        if relocate < reloc_floor:
            die(f"-mrelocate=0x{relocate:04X} is below the relocation "
                f"floor &{reloc_floor:04X} of {manifest_rel} (reloc.floor "
                f"— below it: MOS/ZP/vectors territory, independent "
                f"owners; rejecting)")
        if relocate >= load_base:
            die(f"-mrelocate=0x{relocate:04X} is not below the load base "
                f"&{load_base:04X}: self-relocation moves the image "
                f"LOWER only — the forward copy requires dst < src (a "
                f"higher destination's write head runs AHEAD of the read "
                f"head and clobbers not-yet-copied source — rejecting)")
        reloc_src = load_base        # L = effective manifest/override load base
        load_base = relocate         # the LINK base is E (ram ORIGIN = E)

    # M7 WP3: the memory report's --mode is the display-mode knob; the
    # tube-6502 display is HOST-owned (0006) — mode does not apply there
    # and the report takes "na" (ceiling from the manifest instead).
    report_mode = "na" if target == "tube-6502" else str(mode)

    # ---- filing-system resolution (M5-4b D2 decision; D10 owner standing
    # directive: master128 disc output DEFAULTS to ADFS, DFS only on
    # explicit request). Rule: -mfs=... selects explicitly and the output
    # extension must agree; without -mfs the extension names the disc kind
    # (.adl -> adfs, .ssd -> dfs) and the target manifest declares the
    # default filing system. .bin is the raw link image (no disc).
    DISC_EXT = {".ssd": "dfs", ".adl": "adfs"}
    if compile_only:
        # -S/-c passthrough: no link, no packaging — filing resolution is
        # not applicable. (M6-4b full-suite finding: the M5-4b ordering
        # put this block before the compile-only exit, so -S/-c outputs
        # (ext '.s'/'.o') raised KeyError in DISC_EXT. Regression window
        # eff2021 -> M6-4b; caught by the first full --milestone m5-5 run.)
        pass
    elif ext == ".bin":
        if fs is not None:
            die("-mfs selects a disc filing system; .bin is the raw link "
                "image (no disc)")
    elif ext == ".rom":
        # §13.3 P1 (decision 0012): a paged ROM image has NO filing system —
        # -mfs (disc filing-system selection) is rejected with .rom.
        if fs is not None:
            die("-mfs selects a disc filing system; .rom is a 16KB paged "
                "ROM image (decision 0012) — a ROM has no filing system")
    else:
        if fs is not None:
            if DISC_EXT[ext] != fs:
                die(f"-mfs={fs} contradicts the output extension {ext!r}: "
                    f"-mfs=adfs packages an ADFS disc (.adl, D10); -mfs=dfs "
                    f"packages a DFS disc (.ssd) — one filing system per "
                    f"build, no guessing (§3:65)")
        else:
            fs = DISC_EXT[ext]
            if target == "master128" and ext == ".ssd":
                print("beebcc: note: master128 disc output defaults to "
                      "ADFS (.adl, D10); -o FILE.ssd = explicit DFS request")
        # Disc format is USER-SELECTABLE, independent of machine target
        # (decision 0007, owner 2026-12-18): the manifest filing_system is
        # the NATIVE/DEFAULT descriptor (drives the note above), NOT a
        # restriction gate. ADFS/DFS are not strictly Master/ADFS and BBC/
        # DFS — the Master uses both, and a Model B with the right ROMs +
        # 1770 controller can too. Non-native combos are noted, not
        # rejected. tube-6502: host-provided FS; the *RUN Tube transfer is
        # filing-system-agnostic (0006), so a host ADFS disc serves the
        # client as a host DFS disc does; its .adl boot chain carries no
        # MODE (host-owned display — program self-switches, 0006).
        if target == "model-b" and fs == "adfs":
            print("beebcc: note: ADFS disc (.adl) on model-b is non-native "
                  "— requires an ADFS ROM + 1770 disc controller fitted "
                  "(decision 0007; DFS .ssd is the Model B native format)")

    # v1.0.12 F-13: outdir comes from the plan — resolved in FILESYSTEM
    # ORDER (realpath), never os.path.abspath's lexical '..' collapse.
    # v1.0.17 QA INFO-2: an unwritable/occupied outdir dies with a clean
    # diagnostic, not a traceback (nothing touched yet — fail closed).
    try:
        os.makedirs(outdir, exist_ok=True)
    except OSError as e:
        die(f"cannot create output directory {outdir!r} "
            f"({e.strerror}) — refusing to build (no file was touched)")
    # Audit BEEBCC-Audit-1.0.4 finding 1: serialise builds sharing an
    # output directory (the fixed-name memory-report.json is ambiguous
    # otherwise); the lock file lives in the system temp dir, never here.
    acquire_outdir_lock(outdir)
    # Staging is a UNIQUE PRIVATE temp directory (mkdtemp below, after the
    # destination preflight) — the old deterministic .beebcc-<stem>.stage
    # path could collide with a user directory and was rmtree'd by the
    # stale-output cleaner. Recursive cleanup is limited to this
    # invocation's own mkdtemp directory (cleanup_stage).

    def rel(p):
        """Display path: repo-relative inside the repo, absolute outside."""
        p = os.path.abspath(p)
        r = os.path.relpath(p, ROOT)
        return r if not r.startswith("..") else p

    # ---- compile-only passthrough (-S / -c): no link, no packaging --------
    if compile_only:
        # Stale-output discipline (§3:65): a failed compile must never
        # leave a previous output looking current. Audit finding 1: the
        # COMPLETE plan (primary -o + dependency destinations, F-11) is
        # preflighted against every protected input (user TUs +
        # -include/-imacros + driver-referenced platform files, F-12)
        # BEFORE any removal: directory/symlink/alias/conflict -> clear
        # error, NOTHING deleted. v1.0.17 WP3: stale outputs are
        # QUARANTINED (recoverable), not unlinked. v1.0.18 F-26:
        # cleanup consumes THIS run's recorded identity only.
        quarantine = remove_previous(plan["outputs"], plan["protected"],
                                     out, outdir, stem)
        # v1.0.13 F-14: the PLANNED implicit dep destination is passed to
        # clang explicitly as -MF — planned and actual destinations always
        # agree (the prediction class is eliminated; measured: -MF is
        # honoured identically in every supported dep mode).
        cc_args = ([cc] + opts + ["-I", lib_include] + inputs +
                   ["-o", out])
        for d in plan["dep_forward"]:
            cc_args += ["-MF", d]
        rc, _, _ = run(cc_args, capture=False)
        if rc == 0:
            # v1.0.12 QA follow-up: report the OS-RESOLVED destination
            # (the plan's identity — F-13), not the lexical user spelling.
            print(f"beebcc: compile-only OK — "
                  f"{rel(os.path.join(outdir, os.path.basename(out)))}")
            discard_quarantine(quarantine)
        else:
            quarantine_failure_note(quarantine)
        sys.exit(rc)

    # ---- link + package (staging -> promote on success) --------------------
    # ---- ROM profile (§13.3 P1, decision 0012): -o FILE.rom ----------------
    # Geometry is IMAGE-FORMAT-governed, NOT manifest-governed (RECORDED
    # deviation): the 16KB paged-ROM window &8000-&BFFF is OUTSIDE the
    # manifest main-RAM profile — load.base/display.ceiling govern main RAM
    # only (link-rom.ld header comment; the manifest still validates the
    # target above). Payload base = &8000 + header end and ceiling =
    # window end &C000, both from mkrom.header_layout — SINGLE SOURCE, the
    # driver never duplicates the header math. Header params: title =
    # output stem .upper() ASCII (decision 0012 §6), version/copyright/type
    # = mkrom defaults (copyright holder from LICENCE), service entry =
    # payload (the linked program's entry; generic-image-first, 0012 §5),
    # language entry = none (three zeros, NAUG §17.4.2). WITH -mrom-lang
    # (§13.3 WP3, decision 0014) the language entry is resolved from the
    # LINK after compilation (bbc-rom hook 'bbc_rom_lang' via llvm-nm) and
    # fed to mkrom at package time — the header SIZE is identical either
    # way (a 3-byte entry field), so the payload offset computed here holds.
    rom = None
    if ext == ".rom":
        mkrom = load_mkrom()
        rom_h = {
            "title": rom_title(stem),
            "version": mkrom.DEFAULT_VERSION,
            "version_str": None,
            "copyright": mkrom.DEFAULT_COPYRIGHT,
            "type": mkrom.DEFAULT_TYPE,
            "service": "payload",
            "language": "none",
            "reloc": None,
        }
        _hdr, payload_off, _svc, _lang = mkrom.header_layout(rom_h)
        load_base = mkrom.WINDOW_LO + payload_off
        display_ceiling = mkrom.WINDOW_HI
        rom = True

    # -mrom-workspace (decision 0016 option (a)): EPROM-safe workspace for
    # the ROM profile only. No flag -> own-page layout (ramws = the full
    # window; sideways-RAM only, 0014 edge case) + a loud warning.
    if rom_workspace is not None and not rom:
        die("-mrom-workspace=<base>:<size> requires -o FILE.rom — the "
            "workspace region is the ROM profile's EPROM-safe working "
            "storage (decision 0016); disc/bin builds have no such region")
    ramws_base = ramws_size = None
    if rom and rom_workspace is None:
        print("beebcc: WARNING: -o FILE.rom without -mrom-workspace — "
              "the image uses its own &8000-&BFFF page as working "
              "storage (.data/.bss/stack): SIDEWAYS RAM only (decision "
              "0014 edge case); EPROM/socket deployment requires "
              "-mrom-workspace=<base>:<size> (decision 0016)",
              file=sys.stderr)
    if rom and rom_workspace is not None:
        ramws_base, ramws_size = rom_workspace

    # v1.0.12: the derived artifact set (finals + fixed-name report) comes
    # from the plan — built on the plan's FILESYSTEM-ORDER outdir (F-13),
    # never a second lexical interpretation.
    finals = plan["finals"]
    report_final = plan["report_final"]
    # Audit BEEBCC-Audit-1.0.4 finding 1: preflight the COMPLETE destination
    # list (finals + the fixed-name report) against every protected input
    # (F-12) BEFORE any removal — directories, symlinks, input aliases and
    # conflicting outputs are refused with a clear error and NOTHING
    # deleted. Staging then moves into a UNIQUE PRIVATE mkdtemp directory:
    # no user path can collide with it, and cleanup_stage's rmtree is
    # limited to this invocation's own directory. v1.0.17 WP3: stale
    # outputs are QUARANTINED (recoverable), not unlinked. v1.0.18
    # F-26: cleanup consumes THIS run's recorded identity only.
    quarantine = remove_previous(plan["outputs"], plan["protected"], out,
                                 outdir, stem)
    stage = tempfile.mkdtemp(prefix=f".beebcc-{stem}.", dir=outdir)

    stage_img = os.path.join(stage, f"{stem}.img")
    stage_elf = stage_img + ".elf"
    stage_map = os.path.join(stage, f"{stem}.map")
    stage_report = os.path.join(stage, "memory-report.json")
    stage_meta = os.path.join(stage, f"{stem}.meta.json")
    stage_ssd = os.path.join(stage, f"{stem}.ssd")
    stage_adl = os.path.join(stage, f"{stem}.adl")
    stage_gw = os.path.join(stage, f"{stem}-gw.img")
    stage_lld = os.path.join(stage, "lld-error.txt")

    def cleanup_stage():
        # Audit finding 1: recursive cleanup is limited to THIS invocation's
        # own private mkdtemp directory — never a user-named path.
        if os.path.isdir(stage):
            shutil.rmtree(stage)

    def promote_report():
        """The memory report is promoted on BOTH success and overflow —
        status OVERFLOW inside it is the diagnostic, never 'a success'.
        WP3 (v1.0.16): destination identity is revalidated IMMEDIATELY
        before publication — the stale-output cleaner removed this
        destination before compiling; if something reappeared there
        during the build (external actor), it is NOT verified content
        and must never be published over (the staged report is the only
        verified bytes; refuse loudly, publish nothing)."""
        if os.path.lexists(report_final):
            cleanup_stage()
            die(f"publication refused: {report_final!r} reappeared during "
                f"the build — refusing to publish over an unverified "
                f"destination (WP3 revalidation; nothing published)")
        shutil.copyfile(stage_report, report_final)

    # 1. Compile + link (platform wrapper applies clang.cfg; manifest
    #    governs geometry: load.base flows to lld as --defsym=__bbc_load_base
    #    and display.ceiling as --defsym=__bbc_display_ceiling (M7 WP3),
    #    which the platform link.ld MEMORY ram region consumes — §2:28; the
    #    link.ld PROVIDE defaults (&1900 / &7C00, model-b conventions) never
    #    apply on driver links because the defsyms are always passed).
    #    tube-6502 (M7 WP3 / 0006): the Tube identity probe startup
    #    (targets/tube-6502/tube-crt0.S, .init.060) is an explicit link
    #    input for THIS target only — model-b/master128 never reference it,
    #    so their builds stay byte-identical (regression gate:
    #    tests/m7-tube/run-m7-tube.sh section B).
    if target == "tube-6502":
        inputs = list(inputs) + [os.path.join(
            ROOT, "targets", "tube-6502", "tube-crt0.S")]
    # -mstack-size=<bytes> (external review wave 3, P2): the software-stack
    # reserve is parameterised in targets/platform/bbc/stack.S (.noinit). This
    # compiles THAT file into the link with -D__bbc_stack_size=<bytes> so the
    # reserve follows the flag; the default build (no flag) keeps the
    # precompiled libc.a reserve (0x800) byte-identical (stack.S's #ifndef
    # fallback is the direct-clang / libc.a default). Upper bound = the ram
    # region: a stack larger than (display.ceiling - load.base) can never fit
    # alongside any code/data — rejected loudly before compiling. An
    # in-range-but-still-too-big stack still fails the link (the .noinit
    # reserve sits inside the region, §6:153 lld overflow — no silent overlap).
    if stack_size is not None:
        region = display_ceiling - load_base
        if stack_size > region:
            die(f"-mstack-size={stack_size} exceeds the ram region "
                f"({region} bytes = &{display_ceiling:04X} - &{load_base:04X}): "
                f"a stack that large can never fit alongside any code/data "
                f"(rejecting before compiling; §6:153)")
        inputs = list(inputs) + [os.path.join(
            ROOT, "targets", "platform", "bbc", "stack.S")]
        opts = opts + ["-D__bbc_stack_size=0x%x" % stack_size]
    # -mrelocate (post-1.0 self-relocation): the end-of-image copy stub
    # (.bbc.reloc_stub — placed after .data by link.ld; the disc EXEC
    # field points at it), the reset-exit override (__after_main/_Exit ->
    # bbc_reset — the run-and-reset exit contract, design §2) and the
    # lib reset function ride into the link as explicit inputs (the
    # stack.S / tube-crt0.S precedent: driver references them by path,
    # default builds never see them — byte-identity gate:
    # tests/reloc/run-reloc-impl.sh identity leg).
    if relocate is not None:
        inputs = list(inputs) + [
            os.path.join(ROOT, "targets", "platform", "bbc", "reloc-stub.S"),
            os.path.join(ROOT, "targets", "platform", "bbc", "reloc-exit.S"),
            os.path.join(ROOT, "lib", "src", "bbc-reset.S"),
        ]
    if rom:
        # ROM-profile linker config (decision 0012 §4): stage
        # targets/platform/bbc/link-rom.ld (own-page default) or
        # link-rom-ws.ld (-mrom-workspace, decision 0016 option (a):
        # writable-section VMAs in a main-RAM workspace below the window —
        # EPROM-safe image) as link.ld in the private stage dir + pass
        # -Wl,-L<stage> — the platform wrapper auto-adds -Tlink.ld (the
        # disc raw-image config), and user -L paths precede platform ones
        # (measured — link-rom.ld header), so the staged ROM script wins.
        # Never both scripts in one link: duplicate MEMORY regions error.
        shutil.copyfile(
            os.path.join(ROOT, "targets", "platform", "bbc",
                         "link-rom-ws.ld" if rom_workspace
                         else "link-rom.ld"),
            os.path.join(stage, "link.ld"))
    # Audit-3 string overrides (BEEBCC-Audit-1.0.4 finding 3; OWNER
    # DECISION 2026-12-23 — conformance BY DEFAULT): lib/src/bbc-strings.c
    # is wired into EVERY link at the same user-link position as libfp.a
    # (after inputs, before the implicit platform libs) together with
    # -Wl,--wrap=strstr in the link opts below — every default build is
    # conformant: strong strncat/strrchr beat the weak libc members
    # (archive precedence), __wrap_strstr reaches strstr via the wrap (the
    # pinned strstr is STRONG — a direct redefinition collides, measured
    # in both LTO modes; decision record: header of lib/src/bbc-strings.c).
    # Programs referencing none of the three routines dead-strip the
    # object (--gc-sections) -> byte-identity gates unaffected (reloc
    # identity leg; FP-wiring precedent). DEDUPE: an input list that
    # already contains the file (explicit-wiring precedent, rt_build) is
    # NOT compiled twice — same source twice = duplicate strong symbols.
    strings_src = os.path.join(ROOT, "lib", "src", "bbc-strings.c")
    # realpath (not abspath — audit follow-up WP1 item 11): a symlinked
    # input pointing AT bbc-strings.c must dedupe too, or the file would
    # compile twice -> duplicate strong symbols.
    strings_real = os.path.realpath(strings_src)
    strings_dupe = any(os.path.realpath(p) == strings_real for p in inputs)
    # FP runtime wiring (PLAN §13.1 P1): build/fp/libfp.a at the user link
    # position WHEN PRESENT (after inputs, before the implicit platform
    # libs) — archive precedence resolves the frozen float-core libcalls;
    # no FP symbols referenced -> nothing extracted -> non-FP images stay
    # byte-identical. Absent libfp.a: links proceed via the libcrt
    # fallback; a failure naming an FP symbol is diagnosed below.
    # (libfp path computed once at the planning stage above.)
    have_libfp = os.path.isfile(libfp)
    link_inputs = (list(inputs)
                   + ([] if strings_dupe else [strings_src])
                   + ([libfp] if have_libfp else []))
    # bbc-rom hook retention (§13.3 WP3, decision 0014): -mrom-lang roots
    # the hook symbols against --gc-sections/LTO dead-strip — an
    # unreferenced global C function would otherwise be dropped and the
    # header vectors left unwired. bbc_rom_lang (REQUIRED) is rooted
    # directly with -u (clang.cfg -Wl,-u,__bbc_crt0_init precedent: an
    # undefined -u symbol does not fail the link — the driver's llvm-nm
    # check below is the diagnostic gate); the OPTIONAL bbc_rom_svc is
    # rooted via a generated weak shim: a weak reference resolves to 0
    # when the user does not define it (no link error), so absence falls
    # back to the program entry with no silent mis-wire. Without
    # -mrom-lang NONE of this applies — non-language .rom builds stay
    # byte-identical (regression gate: tests/rom/run-rom1.sh e leg).
    hook_ldflags = []
    if rom_lang:
        shim_path = os.path.join(stage, "bbc-rom-svc-shim.c")
        with open(shim_path, "w", encoding="ascii") as fh:
            fh.write("""\
/* Driver-generated (stage-internal; never promoted): retention shim for
 * the OPTIONAL bbc_rom_svc hook (WP3 bbc-rom convention, decision
 * 0014). The weak reference keeps a user-defined bbc_rom_svc alive
 * through --gc-sections/LTO dead-strip; when the user does not define
 * it, the weak symbol resolves to 0 (no link error). The driver's
 * llvm-nm check is the diagnostic gate (absent -> service entry =
 * program entry). */
extern void bbc_rom_svc(void) __attribute__((weak));
void (*const bbc_rom_svc_root)(void) = bbc_rom_svc;
""")
        link_inputs = link_inputs + [shim_path]
        hook_ldflags = ["-Wl,-u,bbc_rom_lang", "-Wl,-u,bbc_rom_svc_root"]
    cc_cmd = ([cc] + opts + ["-I", lib_include] + link_inputs +
              ["-Wl,--defsym=__bbc_load_base=%d" % load_base,
               "-Wl,--defsym=__bbc_display_ceiling=%d" % display_ceiling,
               # Audit-3 wrap (audit finding 3; owner decision 2026-12-23):
               # EVERY link wraps strstr -> __wrap_strstr (decision record:
               # header of lib/src/bbc-strings.c). Unconditional + target-
               # independent (tube-6502/ROM-profile links included — the
               # wrap is a symbol-level lld feature, independent of the
               # linker script); repetition is idempotent in lld, so a
               # user-supplied --wrap=strstr is harmless.
               "-Wl,--wrap=strstr"] +
               # -mrelocate: L for the stub's __reloc_src (link.ld maps
               # __reloc_src = __bbc_reloc_load_base; PROVIDE default =
               # no split). Default builds: defsym absent, symbols inert.
               (["-Wl,--defsym=__bbc_reloc_load_base=%d" % reloc_src]
                if relocate is not None else []) +
              (["-Wl,-L" + stage] +
               (["-Wl,--defsym=__bbc_ramws_base=%d" % ramws_base,
                 "-Wl,--defsym=__bbc_ramws_size=%d" % ramws_size]
                if rom_workspace else []) if rom else []) +
              hook_ldflags +
              ["-o", stage_img, "-Wl,-Map=" + stage_map])
    # v1.0.17 QA INFO-1: decode the link-step stderr explicitly as UTF-8
    # with replacement (discovery-path precedent since v1.0.14) — clang/lld
    # stderr can carry invalid bytes (e.g. huge sticky -x source dumps);
    # strict locale decoding crashed the diagnostic replay with a
    # UnicodeDecodeError traceback instead of a clean diagnostic.
    rc, _, err = run(cc_cmd, capture=True, encoding="utf-8",
                     errors="replace")
    if rc != 0:
        m = LDD_OVERFLOW_RE.search(err or "")
        if m:
            if rom:
                # ROM profile: no memory report (RECORDED deviation — the
                # ROM window is outside the manifest main-RAM profile the
                # report measures). The lld error itself carries the §6:153
                # failing interval + excess bytes (echoed above); mkrom's
                # extent check re-guards the final image at package time.
                cleanup_stage()
                if m.group(2) == "ramws":
                    bounds = ("workspace &%04X..&%04X"
                              % (ramws_base, ramws_base + ramws_size - 1))
                else:
                    bounds = ("window &%04X..&%04X"
                              % (load_base, display_ceiling - 1))
                die(f"ROM link REJECTED — section '{m.group(1)}' will not "
                    f"fit in region '{m.group(2)}': overflowed by "
                    f"{m.group(3)} bytes ({bounds}; lld diagnostics above)",
                    rc=1)
            # Productized M1 precedent: lld rejected the overflow (§6:153
            # failing interval + excess + contributors via the report tool).
            with open(stage_lld, "w", encoding="utf-8") as fh:
                fh.write(err)
            run([sys.executable, report_tool]
                + (["--shadow"] if shadow else []) +
                (["--load-base", "0x%x" % load_base_ovr]
                 if load_base_ovr is not None else []) +
                (["--relocate", "0x%x,0x%x" % (reloc_src, load_base)]
                 if relocate is not None else []) +
                ["--toolchain", tc,
                 "--manifest", manifest_rel,
                 "--mode", report_mode,
                 "--lld-error", stage_lld,
                 "--out", stage_report], capture=False)
            if os.path.isfile(stage_report):
                promote_report()
            print("beebcc: link REJECTED — payload does not fit (PLAN §6:153 "
                  "diagnostics in memory-report.json; no artifacts promoted)")
            cleanup_stage()
            quarantine_failure_note(quarantine)
            sys.exit(1)
        # Non-overflow failure: an FP libcall with libfp.a absent gets an
        # actionable message (no auto-scan, no silent fallback — 0013 §1).
        if not have_libfp:
            for sym in FP_LIBCALLS:
                if sym in (err or ""):
                    die(f"undefined float-core symbol {sym} with libfp.a "
                        f"absent — build it first: sh tools/build-libfp.sh "
                        f"(PLAN §13.1 P1)", rc=1)
        # Otherwise clang's own message stands; no artifacts. v1.0.17
        # WP3: the quarantine (if any) is retained — recoverable.
        cleanup_stage()
        quarantine_failure_note(quarantine)
        sys.exit(rc)

    # -mrelocate caveat warning (design §4 — owner directive: ONE short
    # concise warning; informs, NEVER blocks). Footprint = [E, E+extent)
    # = code+data+bss+stack: extent top = __stack (the .noinit reserve
    # top; the raw-image end is the fallback floor). Zones = the
    # manifest reloc.caveat.* table (page-sweep/recon map — the
    # manifests carry the citations).
    reloc_warning = None
    reloc_stub_off = None
    if relocate is not None:
        nm_tool = os.path.join(tc, "bin", "llvm-nm")
        nrc, nmout, _ = run([nm_tool, stage_elf], capture=True)
        if nrc != 0:
            cleanup_stage()
            die("-mrelocate internal error: llvm-nm on the linked image "
                "failed — the disc EXEC address (L + stub_offset) cannot "
                "be resolved", rc=1)
        stack_top = None
        for ln in nmout.splitlines():
            parts = ln.split()
            if len(parts) >= 3 and parts[2] == "__stack":
                try:
                    stack_top = int(parts[0], 16)
                except ValueError:
                    pass
                break
        # __reloc_stub_off (link.ld absolute symbol): the stub's LMA
        # offset from E — the disc EXEC address = L + off (owner
        # directive 2026-12-21: stub at the image END, *RUN jumps
        # straight to it; LOAD stays L). REQUIRED for a relocated
        # build: without it the metadata would point MOS at the wrong
        # entry — fail loud, never guess.
        for ln in nmout.splitlines():
            parts = ln.split()
            if len(parts) >= 3 and parts[2] == "__reloc_stub_off":
                try:
                    reloc_stub_off = int(parts[0], 16)
                except ValueError:
                    pass
                break
        if reloc_stub_off is None:
            cleanup_stage()
            die("-mrelocate internal error: the linked image does not "
                "define __reloc_stub_off (link.ld reloc symbols missing) "
                "— the disc EXEC address cannot be resolved", rc=1)
        # Stub span symbols (VMA, E-based): the stub SIZE bounds the entry
        # check below; link.ld places the stub at the image END, so the
        # loaded span is [L + off, L + off + size).
        stub_vma = stub_end_vma = None
        for ln in nmout.splitlines():
            parts = ln.split()
            if len(parts) >= 3 and parts[2] in ("__bbc_reloc_stub",
                                                "__reloc_stub_end"):
                try:
                    v = int(parts[0], 16)
                except ValueError:
                    continue
                if parts[2] == "__bbc_reloc_stub":
                    stub_vma = v
                else:
                    stub_end_vma = v
        stub_size = (stub_end_vma - stub_vma
                     if stub_vma is not None and stub_end_vma is not None
                     else None)
        fp_end = max(stack_top or 0, load_base + os.path.getsize(stage_img))
        overlaps = [(lo, hi, cls) for (cls, lo, hi) in caveat_zones
                    if load_base <= hi and lo < fp_end]
        if overlaps:
            CAVEAT_LABEL = {
                "live": "LIVE (MOS structures; Break/NMI may crash)",
                "conditional": "MOS-owned conditional (sound/RS423/soft-key/font/Econet)",
                "paged-rom": "paged-ROM workspace (MOS-owned)",
                "live-content": "live content (condition-dependent)",
            }
            ztext = ", ".join("&%04X-&%04X %s"
                              % (lo, hi, CAVEAT_LABEL.get(cls, cls))
                              for (lo, hi, cls) in overlaps)
            reloc_warning = ("beebcc: warning: reloc footprint &%04X-&%04X "
                             "overlaps caveat zones: %s"
                             % (load_base, fp_end, ztext))
            print(reloc_warning, file=sys.stderr)

        # ---- Audit BEEBCC-Audit-1.0.4 finding 2 — independent bounds -------
        # The link bounds only the DESTINATION (ram region starts at E); the
        # disc LOADS the image at L and *RUN jumps to the stub entry
        # (L + stub_offset). Before packaging, bound INDEPENDENTLY against
        # the active MODE ceiling (the screen constraint for this
        # machine/mode — the single ceiling table owner is
        # tools/memory-report.py; every supported mode ceiling is <= the
        # main-RAM end &8000, so the ceiling is the binding bound):
        #   (a) the source interval [L, L + file_size),
        #   (b) the entire stub and its entry point,
        #   (c) the destination runtime footprint INCLUDING BSS + stack.
        # The permitted source/destination overlap for the forward copy is
        # untouched (dst < src is enforced at flag validation). Reject
        # loudly; promote no bootable artefact.
        ceiling = load_mode_ceiling_table()[mode]
        img_size = os.path.getsize(stage_img)
        src_end = reloc_src + img_size
        if src_end > ceiling:
            cleanup_stage()
            die(f"-mrelocate image REJECTED — source interval does not "
                f"fit: the image loads at L=&{reloc_src:04X} and spans "
                f"[&{reloc_src:04X},&{src_end:04X}) ({img_size} bytes), "
                f"exceeding the MODE {mode} ceiling &{ceiling:04X} by "
                f"{src_end - ceiling} bytes — the LOADED image, not just "
                f"the destination, must stay below the screen/main-RAM "
                f"boundary ({manifest_rel}; audit BEEBCC-Audit-1.0.4 "
                f"finding 2)")
        entry = reloc_src + reloc_stub_off
        if entry >= ceiling:
            cleanup_stage()
            die(f"-mrelocate image REJECTED — stub entry L+stub_offset "
                f"=&{entry:04X} is not below the MODE {mode} ceiling "
                f"&{ceiling:04X}: *RUN would enter outside safe memory "
                f"(source interval [&{reloc_src:04X},&{src_end:04X}))")
        if stub_size is not None and entry + stub_size > ceiling:
            cleanup_stage()
            die(f"-mrelocate image REJECTED — the stub span "
                f"[&{entry:04X},&{entry + stub_size:04X}) crosses the "
                f"MODE {mode} ceiling &{ceiling:04X} by "
                f"{entry + stub_size - ceiling} bytes")
        if fp_end > ceiling:
            cleanup_stage()
            die(f"-mrelocate image REJECTED — destination runtime footprint "
                f"[&{load_base:04X},&{fp_end:04X}) (code+data+BSS+stack) "
                f"exceeds the MODE {mode} ceiling &{ceiling:04X} by "
                f"{fp_end - ceiling} bytes (audit BEEBCC-Audit-1.0.4 "
                f"finding 2)")

    # Disc/payload identity: LOAD = L for a relocated build (the link
    # base otherwise); EXEC = the stub's end-of-image location
    # L + stub_offset for a relocated build (owner directive 2026-12-21:
    # "*RUN jumps straight to the stub" via the file EXEC value — no
    # head trampoline), the link base otherwise (the head IS the entry:
    # the crt0 chain).
    img_load_base = reloc_src if relocate is not None else load_base
    img_exec_base = ((reloc_src + reloc_stub_off)
                     if relocate is not None else load_base)

    # 2. Disk packaging (.ssd/.adl; raw .bin is the link output itself) —
    #    BEFORE the report, so the report can measure the real disc size.
    disc_entries = None
    stage_disc = None          # staged disc image for the report's size row
    stage_rom = None           # staged 16KB ROM image (§13.3 P1)
    if ext == ".ssd":
        name = dfs_name(stem)
        if target == "tube-6502":
            # M7 WP3 / 0006: the display is HOST-owned — no MODE line (the
            # host's mode is preserved; the program may set it via VDU
            # through Tube). The host boots this DFS and *RUN transfers the
            # payload to the client (filing_system = host-provided-via-Tube).
            boot = f"*BASIC\r*RUN {name}"
        else:
            boot = f"*BASIC\rMODE {mode}\r*RUN {name}"
        title = "BEEBCC"
        brc, _, berr = run([sys.executable, mkssd, "build",
                            "-o", stage_ssd, "-t", title,
                            "--boot", boot,
                            f"{name}:0x{img_load_base:x}:0x{img_exec_base:x}:"
                            f"{stage_img}"],
                           capture=True)
        if brc != 0:
            cleanup_stage()
            die("DFS packaging failed (tools/mkssd.py — see the echoed "
                "command's output above)", rc=1)
        rrc2, _, _ = run([sys.executable, mkssd, "read", stage_ssd],
                         capture=False)
        if rrc2 != 0:
            cleanup_stage()
            die("DFS read-back verification failed (mkssd.py read)", rc=1)
        # Disk metadata (§3:65): what the DFS now contains — the inputs
        # fed the builder + measured sizes (deterministic, no volatile
        # fields); the read-back above verified the built disc itself.
        disc_entries = [{
            "name": name,
            "load": f"0x{img_load_base:x}",
            "exec": f"0x{img_exec_base:x}",
            "length_bytes": os.path.getsize(stage_img),
            "start_sector": 2,
            "sectors": (os.path.getsize(stage_img) + 255) // 256,
        }]
        write_disk_meta(stage_meta, title, 1, 3, boot, disc_entries)
        stage_disc = stage_ssd
    elif ext == ".adl":
        # ADFS packaging (M5-4b; D10 owner standing directive — the
        # master128 DEFAULT disc output). Builder integration point per
        # M5-4a Part 3 handoff: tools/mkadfs.py build, L format
        # (655,360 B), --gw-out companion (bytes identical to .adl).
        name = adfs_name(stem)
        # !Boot command file (ARM :7932: set language + screen mode,
        # assume nothing about the boot state). *ADFS is issued
        # EXPLICITLY per the owner directive (observed DFS-default ->
        # disc error; manual *ADFS -> catalogued — M5-4a recon); the
        # *FX pair is NOT driver-owned (RS423 capture is the test
        # harness's route, added by the runners to their scratch discs).
        boot = f"*ADFS\r*BASIC\rMODE {mode}\r*RUN {name}"
        if target == "tube-6502":
            # M7 / 0006: the tube display is HOST-owned — no MODE line
            # (the program self-switches via VDU 22,4 through Tube);
            # same rule as the .ssd tube branch above.
            boot = f"*ADFS\r*BASIC\r*RUN {name}"
        title = "BEEBCC"
        brc, _, berr = run([sys.executable, mkadfs, "build",
                            "-o", stage_adl, "-f", "L", "-t", title,
                            "--boot", boot,
                            f"{name}:0x{img_load_base:x}:0x{img_exec_base:x}:"
                            f"{stage_img}",
                            "--gw-out", stage_gw],
                           capture=True)
        if brc != 0:
            cleanup_stage()
            die("ADFS packaging failed (tools/mkadfs.py — see the echoed "
                "command's output above)", rc=1)
        rrc2, _, _ = run([sys.executable, mkadfs, "read", stage_adl,
                          "-f", "L"], capture=False)
        if rrc2 != 0:
            cleanup_stage()
            die("ADFS read-back verification failed (mkadfs.py read)", rc=1)
        # Disk metadata (§3:65): deterministic. Allocation mirrors the
        # builder (add order from DATA_START=7: !Boot content first —
        # mkadfs appends a CR — then the payload); the read-back above
        # verified the built disc's own structure.
        boot_len = len(boot) + 1            # mkadfs appends "\r"
        payload_start = 7 + (boot_len + 255) // 256
        disc_entries = [{
            "name": name,
            "load": f"0x{img_load_base:x}",
            "exec": f"0x{img_exec_base:x}",
            "length_bytes": os.path.getsize(stage_img),
            "start_sector": payload_start,
            "sectors": (os.path.getsize(stage_img) + 255) // 256,
        }]
        write_disk_meta(stage_meta, title, 1, 3, boot, disc_entries,
                        fmt="L")
        stage_disc = stage_adl
    elif ext == ".rom":
        # ROM image (§13.3 P1, decision 0012): tools/mkrom.py build
        # assembles the linked payload into the 16KB bank-agnostic image
        # (NAUG §17.1 header + payload at the header end — the SAME
        # header_layout the link geometry above used, so the defsym base
        # and the image base agree by construction). Version/copyright/
        # type take mkrom's defaults (copyright holder from LICENCE); the
        # read-back gate is a SEPARATE mkrom.py read invocation
        # (mkssd/mkadfs discipline — a malformed ROM never passes
        # silently; build's internal re-read is a second layer, not a
        # replacement).
        stage_rom = os.path.join(stage, f"{stem}.rom")
        # bbc-rom hook resolution (§13.3 WP3, decision 0014): -mrom-lang
        # wires the end user's C entry points into the header vectors.
        # Symbols come from the LINK (llvm-nm over the staged ELF):
        #   bbc_rom_lang — REQUIRED language entry (MOS JMPs here with
        #     A=1; never returns; crt0 bypassed — the entry is
        #     self-contained, NAUG §17.3.1).
        #   bbc_rom_svc  — OPTIONAL service-entry override; absent ->
        #     "payload" (the linked program entry, every other .rom build).
        # No hook symbol -> no header vector -> clear failure (§3:65),
        # never a guessed entry.
        svc_entry = "payload"
        lang_argv = []
        if rom_lang:
            nm_tool = os.path.join(tc, "bin", "llvm-nm")
            if not os.path.isfile(nm_tool):
                cleanup_stage()
                die(f"llvm-nm not found at {nm_tool} — run 'make bootstrap' "
                    f"(the bbc-rom hook resolver needs it)", rc=1)
            nrc, nmout, _ = run([nm_tool, stage_elf], capture=True)
            if nrc != 0:
                cleanup_stage()
                die("bbc-rom hook resolution failed (llvm-nm on the linked "
                    "image — see the echoed command's output above)", rc=1)
            lang_addr = nm_symbol_addr(nmout, "bbc_rom_lang")
            if lang_addr is None:
                cleanup_stage()
                die("-mrom-lang: the linked image does not define the "
                    "bbc-rom hook 'bbc_rom_lang' — the language entry "
                    "(a normal C function; the MOS JMPs here with A=1 and "
                    "it NEVER returns; crt0 is bypassed for it: no .data "
                    "copy / .bss zero / software-stack init — the entry "
                    "must be self-contained; NAUG §17.3.1; recipe: "
                    "docs/wp3-language-rom-recipe.md)", rc=1)
            if not (mkrom.WINDOW_LO <= lang_addr < mkrom.WINDOW_HI):
                cleanup_stage()
                die(f"-mrom-lang: bbc_rom_lang linked at &{lang_addr:04X} "
                    f"is outside the ROM window &8000-&BFFF (the MOS "
                    f"enters the language there)", rc=1)
            lang_argv = ["--lang-entry", "0x%04x" % lang_addr]
            svc_addr = nm_symbol_addr(nmout, "bbc_rom_svc")
            if svc_addr is not None:
                if not (mkrom.WINDOW_LO <= svc_addr < mkrom.WINDOW_HI):
                    cleanup_stage()
                    die(f"-mrom-lang: bbc_rom_svc linked at &{svc_addr:04X} "
                        f"is outside the ROM window &8000-&BFFF", rc=1)
                svc_entry = "0x%04x" % svc_addr
            # Evidence, not assumptions (§9): print what the link resolved.
            print("beebcc: note: bbc-rom hooks resolved — "
                  "bbc_rom_lang @ &%04X (language entry); %s"
                  % (lang_addr,
                     ("bbc_rom_svc @ &%04X" % svc_addr) if svc_addr is not None
                     else "bbc_rom_svc absent (service entry = program entry)"))
        brc, _, berr = run([sys.executable, mkrom_tool, "build",
                            "-o", stage_rom,
                            "-t", rom_h["title"],
                            "--service-entry", svc_entry] + lang_argv +
                           [stage_img],
                           capture=True)
        if brc != 0:
            cleanup_stage()
            die("ROM image build failed (tools/mkrom.py — see the echoed "
                "command's output above)", rc=1)
        rrc2, _, _ = run([sys.executable, mkrom_tool, "read", stage_rom],
                         capture=False)
        if rrc2 != 0:
            cleanup_stage()
            die("ROM read-back verification failed (mkrom.py read)", rc=1)

    # 3. Memory report (schema v1, D3) — sections, footprint, zero page,
    #    stack, non-overlap + MODE-ceiling check. Exit 1 => OVERFLOW;
    #    exit >= 2 => tool error (NOT overflow — never mask it as one).
    #    SKIPPED for .rom (RECORDED deviation, decision 0012 §4 +
    #    link-rom.ld header): the ROM window &8000-&BFFF is OUTSIDE the
    #    manifest main-RAM profile the report measures; extent is enforced
    #    by the lld region at link + the mkrom read-back gate at package.
    #    Not silently dropped — recorded here and in tests/rom/run-rom1.sh.
    if not rom:
        inputs_json = json.dumps([os.path.relpath(os.path.abspath(p), ROOT)
                                  for p in inputs])
        out_abs = os.path.join(outdir, os.path.basename(out))
        output_name = rel(out_abs)
        rep_cmd = [sys.executable, report_tool,
                   "--toolchain", tc,
                   "--manifest", manifest_rel,
                   "--mode", report_mode,
                   "--flags-json", json.dumps(opts),
                   "--inputs-json", inputs_json,
                   "--output-name", output_name,
                   "--elf", stage_elf,
                   "--img", stage_img,
                   "--out", stage_report]
        if load_base_ovr is not None:
            # -mload-base (owner directive 2026-12-20): the report must
            # reflect the EFFECTIVE link base, not the manifest default.
            rep_cmd += ["--load-base", "0x%x" % load_base_ovr]
        if relocate is not None:
            # -mrelocate (post-1.0): the report records the relocation
            # plan — L, E, extent, stub bytes, footprint zones, warnings
            # (design §4). The link base is E; --relocate carries both.
            rep_cmd += ["--relocate", "0x%x,0x%x" % (reloc_src, load_base)]
            if reloc_warning is not None:
                rep_cmd += ["--reloc-warning", reloc_warning]
        if stage_disc is not None:
            # The report's disc_image row is format-generic (size only);
            # the ADFS image reuses it unchanged (no report-tool edit —
            # declared_memory already covers master128, D3).
            rep_cmd += ["--ssd", stage_disc]
        if shadow:
            rep_cmd += ["--shadow"]
        rrc, _, _ = run(rep_cmd, capture=False)
        if rrc == REPORT_RC_OVERFLOW:
            # Link succeeded but the MODE ceiling is exceeded (driver-side
            # check; report exit 1): §6:153 diagnostics are in the report;
            # promote ONLY the report, clean everything else. v1.0.17
            # WP3: the quarantine (if any) is retained — recoverable.
            promote_report()
            cleanup_stage()
            print("beebcc: build REJECTED — MODE ceiling exceeded (PLAN §6:153 "
                  "diagnostics in memory-report.json; no artifacts promoted)")
            quarantine_failure_note(quarantine)
            sys.exit(1)
        if rrc != 0:
            cleanup_stage()
            die(f"memory-report generator failed (exit {rrc} — tool error, not "
                f"an overflow verdict)", rc=1)

    # 4. Promote on success: every artifact of the §3:65 set, then clean.
    # WP3 (v1.0.16): destination identity revalidation IMMEDIATELY before
    # publication — between remove_previous (before compiling) and here,
    # an external actor could have created any destination; the staged
    # files are the only verified bytes, so a reappeared destination is
    # refused (nothing published; staging cleaned). Residual (ADR 0018):
    # the multi-file publish itself is not atomic — an interruption
    # mid-sequence needs journal-level recovery (separate work package).
    for p in finals:
        if os.path.lexists(p):
            cleanup_stage()
            die(f"publication refused: {p!r} reappeared during the build — "
                f"refusing to publish over an unverified destination "
                f"(WP3 revalidation; nothing published)")
    if not rom:
        promote_report()
    if ext == ".ssd":
        shutil.move(stage_ssd, finals[0])
        shutil.move(stage_img, finals[1])
        shutil.move(stage_elf, finals[2])
        shutil.move(stage_map, finals[3])
        shutil.move(stage_meta, finals[4])
        # Sidecars beside the build artifacts (owner directive:
        # unconditional). FILE.inf mirrors the payload identity next to
        # the disc; FILE.img.inf is the sidecar beebdisc actually consumes
        # when packaging the raw payload artifact. Neither is placed
        # inside the disc, so disc bytes are unchanged.
        write_inf(finals[5], finals[1], name, img_load_base, img_exec_base)
        write_inf(finals[6], finals[1], name, img_load_base, img_exec_base)
    elif ext == ".adl":
        shutil.move(stage_adl, finals[0])
        shutil.move(stage_gw, finals[1])
        shutil.move(stage_img, finals[2])
        shutil.move(stage_elf, finals[3])
        shutil.move(stage_map, finals[4])
        shutil.move(stage_meta, finals[5])
        write_inf(finals[6], finals[2], name, img_load_base, img_exec_base)
        write_inf(finals[7], finals[2], name, img_load_base, img_exec_base)
    elif ext == ".rom":
        shutil.move(stage_rom, finals[0])
        shutil.move(stage_img, finals[1])
        shutil.move(stage_elf, finals[2])
        shutil.move(stage_map, finals[3])
        # ROM sidecar identity is the driver's actual payload placement
        # (WINDOW_LO + header end), not the linear file start: the ROM
        # header/payload layout is fixed by mkrom. -mrom-workspace only
        # relocates writable VMAs below &8000; the image placement is the
        # same own-page/window geometry either way.
        write_inf(finals[4], finals[0], rom_title(stem),
                  load_base, load_base)
        write_inf(finals[5], finals[0], rom_title(stem),
                  load_base, load_base)
    else:
        shutil.move(stage_img, finals[0])
        shutil.move(stage_elf, finals[1])
        shutil.move(stage_map, finals[2])
        write_inf(finals[3], finals[0], stem.upper(), img_load_base, img_exec_base)
        write_inf(finals[4], finals[0], stem.upper(), img_load_base, img_exec_base)
    cleanup_stage()
    # v1.0.18 F-26: success — THIS invocation's quarantine is discarded
    # after content validation (previous builds' quarantines are never
    # touched — conservative retention).
    discard_quarantine(quarantine)
    print("beebcc: build OK — artifacts:")
    listed = list(finals)
    if not rom:
        listed.append(report_final)
    for p in listed:
        print(f"  - {rel(p)}")
    sys.exit(0)


if __name__ == "__main__":
    main()