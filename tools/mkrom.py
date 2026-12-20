#!/usr/bin/env python3
"""BeebCC §13.3 Phase 1 paged-ROM image builder — 16KB, BANK-AGNOSTIC.

Builds a valid 16KB paged ROM image (NAUG §17.1 header + code/data), the
decision-0012 Phase 1 deliverable. The image maps &8000-&BFFF when selected
and carries NO bank number — it is placeable in ANY bank (sideways RAM bank
4-7 via *SRLOAD, cartridge-slot bank 0-3, any vacant socket); the bank is a
load/run-time choice (owner requirement, docs/hardware/owner-hardware-facts.md
§13.3; decision 0012 §1-2).

Header layout (NAUG §17.1 table 12665-12685 + MRM P1 F.7 10277-10322; the
offset-7 field convention below is the MEASURED real-ROM convention — see
"field semantics"):

  offset  size  field
  0       3     language entry — 3-byte JMP (&4C lo hi), or three zeros for
                a non-language (service) ROM (NAUG §17.4.2; MRM: "should
                contain &0000 ... if the ROM does not contain a language").
                WP3 READ-BACK GATE (decision 0014 §WP3.1): the read parser
                enforces the type-bit-6 <-> offset-0 consistency — bit 6 set
                (language) <=> a 3-byte JMP whose target is in the
                &8000-&BFFF window; bit 6 clear => the &0000 rule. Basis:
                WP2-measured MOS 3.20 (types 0x42/0xC2 both enumerate/enter;
                bit 7 does NOT discriminate language entry — contract §10
                erratum-1, &A4 bit-7 BRK contradicted; do not re-litigate).
  3       3     service entry — 3-byte JMP, or three zeros (no service)
  6       1     ROM type flag (MRM P1 bit table: bit 7 = has service entry —
                "all ROMs should have this bit set"; bit 6 = is a language;
                bits 3-0 = code type: 0010 = 6502 code other than BASIC —
                NAUG+MRM agree on value 2; real service ROMs measure 0x82)
  7       1     copyright-string offset pointer (NAUG: =10+t+v)
  8       1     version number (binary)
  9       [t]   title string (NUL-terminated; shown by *ROMS)
  10+t    [v]   optional version string (NUL-terminated; v=0 -> absent)
  field   1     zero byte (the byte the offset-7 pointer targets)
  field+1 [c]   copyright string — MUST start "(C)" (NAUG §17.1.8:12780-12783;
                MOS gates on all 3 bytes &28 &43 &29 [MEASURED WP2 2026-12-19];
                MRM P1:10296-10300 lists "(C" 2-byte — superseded)
  ...     1     NUL terminator
  (+4)    4     2nd-processor relocation address — OPTIONAL ("if necessary",
                MRM); absent by default (P1 has no co-processor)
  then    ...   code and data (the payload), padded to 16384 with &FF
                (blank-EPROM convention, NAUG 12828)

Field semantics (MEASURED, 20+ real ROMs — B-Em mem_romdetail reader is the
corroborating implementation): the offset-7 byte points at the ZERO BYTE that
immediately precedes the "(C" copyright string:
  - no version string: field = 9+t (the title's NUL; "(C" at 10+t)
  - version string:    field = 10+t+v (the version NUL; "(C" at 11+t+v)
The NAUG table's "=10+t+v" formula assumes a version string is present; the
v=0 real-ROM form merges the title NUL and the pointer target (basic2.rom:
title "BASIC" t=5 -> field 14 = 9+5; adfs130.rom: t=10 v=4 -> field 24 =
10+10+4). Both forms satisfy B-Em's reader (base[7] -> 0x00 -> "(C)").

Usage:
  mkrom.py build -o OUT.rom [-t TITLE] [--version-str STR] [-v N]
                 [--copyright STR] [--type N]
                 [--service-entry none|payload|0xADDR]
                 [--lang-entry none|0xADDR] [--reloc 0xADDR]
                 PAYLOAD_BIN
  mkrom.py read  IMAGE.rom          (independent structural read-back)
  mkrom.py offset [-t TITLE] [--version-str STR] [-v N] [--copyright STR]
                                      (print the payload offset a build with
                                      the same header params would use —
                                      compile-base coordination for callers
                                      that assemble position-dependent code;
                                      machine-readable: decimal on stdout)

Type flag (REVIEW FIX 2026-12-19): unless --type is given, bit 7 is set iff
a service entry is present and bit 6 iff a language entry is present (NAUG
§17.1.3) — the default builds a service ROM (0x82); --service-entry none
clears bit 7; --lang-entry sets bit 6. --type overrides the whole byte.

Verification (decision 0012 §7): `build` re-parses the emitted image with the
independent `read` parser after writing and FAILS LOUDLY on any malformed
output (the mkssd/mkadfs build+read discipline — a malformed ROM can never
pass silently); `read` is also callable standalone. Extent checks: header
fields in bounds, field points at NUL, copyright starts "(C", payload within
the 16KB window. WP3 (decision 0014): the read parser also gates the
LANGUAGE VECTOR against type bit 6 (bit 6 set <=> offset-0 3-byte JMP in the
window; clear => the &0000 rule) — a lying header can never pass. Padding to
16KB with 0xFF (blank-EPROM, NAUG 12828) is a build-side guarantee — the
image records no payload length, so the read-back reports the trailing 0xFF
run as information only.

Bank-agnostic: there is NO bank field in the image (the format has none);
the image is a flat 16KB &8000-layout blob. Deployment (owner): *SRLOAD
<file> 8000 <rom-id> with rom-id 4-7, absolute &8000-&BFFF addressing
(MRM P1 G.7).
"""

import os
import sys

IMAGE_SIZE = 0x4000          # 16KB paged ROM (MRM P1:10277; beebjit bbc.h
                             # k_bbc_rom_size; B-Em mem.h ROM_SIZE)
WINDOW_LO = 0x8000
WINDOW_HI = 0xC000           # exclusive — the image maps &8000-&BFFF
PAD_BYTE = 0xFF              # blank-EPROM convention (NAUG 12828)
DEFAULT_TITLE = "ROM"
DEFAULT_VERSION = 0
# bit 7 = has service entry — "All ROMs should have this bit set" (NAUG
# §17.1.3:12745-12746). MEASURED (beebjit MOS 3.20): a ROM whose bit 7 is
# clear is never offered user commands — *<cmd> returns "Bad command"
# (the service entry is not entered); with bit 7 set the same image works.
# A BeebCC ROM always has a service entry, so the default sets bit 7.
# bits 3-0 = 2 = 6502 code other than BASIC (NAUG+MRM agree).
DEFAULT_TYPE = 0x82          # default type byte: bit7 (service entry) |
                             # 2 (6502 code). The entry bits are DERIVED
                             # from --service-entry / --lang-entry unless
                             # --type is explicit (REVIEW FIX 2026-12-19):
                             # bit 7 set iff a service entry, bit 6 set iff
                             # a language entry (NAUG §17.1.3). This
                             # constant is the default for a service ROM
                             # with no language — the common case.
DEFAULT_COPYRIGHT = "(C) Scott Moore"   # repo LICENCE holder; override as needed


def die(msg):
    raise SystemExit(f"error: {msg}")


def _check_str(s, what, allow_empty=False):
    """Printable-ASCII strings only (title/version/copyright fields are
    displayed by MOS tools; NUL is the terminator and cannot be embedded)."""
    if not s and not allow_empty:
        die(f"{what} must not be empty")
    for ch in s:
        o = ord(ch)
        if not 0x20 <= o <= 0x7E:
            die(f"{what} {s!r}: byte {o:#04x} out of printable-ASCII range "
                f"(0x20-0x7E); NUL/CR cannot be embedded (they terminate the "
                f"string)")
    return s


def _parse_entry(spec, what):
    """'none' -> 0 (three zeros emitted); 'payload' -> None (resolved by the
    caller once the payload offset is known); hex -> 16-bit address inside the
    &8000-&BFFF window (ROM code lives in the window; a JMP outside it is a
    bug — rejected)."""
    if spec == "none":
        return 0
    if spec == "payload":
        return None
    try:
        v = int(spec, 0)
    except ValueError:
        die(f"--{what} {spec!r}: expected 'none', 'payload', or a hex address")
    if not WINDOW_LO <= v < WINDOW_HI:
        die(f"--{what} {v:#06x}: outside the ROM window &8000-&BFFF "
            f"(entry code must live in this image)")
    return v


def _parse_reloc(spec):
    if spec is None:
        return None
    try:
        v = int(spec, 0)
    except ValueError:
        die(f"--reloc {spec!r}: expected a hex address")
    if not 0 <= v <= 0xFFFFFFFF:
        die(f"--reloc {v:#x}: outside 32-bit range")
    return v


def parse_header_args(argv):
    """Shared by build/offset so both agree on the layout byte-for-byte."""
    title = DEFAULT_TITLE
    version = DEFAULT_VERSION
    version_str = None
    copyright_str = DEFAULT_COPYRIGHT
    type_flag = DEFAULT_TYPE
    type_explicit = False              # REVIEW FIX 2026-12-19: --type wins
    service = "none"
    language = "none"
    reloc = None
    i = 0
    n = len(argv)

    def val(opt):
        # REVIEW FIX 2026-12-19: bounds-check EVERY option value — a
        # trailing option dies cleanly instead of IndexError.
        if i + 1 >= n:
            die(f"{opt} requires a value")
        return argv[i + 1]

    while i < n:
        a = argv[i]
        if a == "-o":
            val("-o")
            i += 2                      # consumed by build only
        elif a == "-t":
            title = val(a); i += 2
        elif a == "--version-str":
            version_str = val(a); i += 2
        elif a in ("-v", "--version"):
            version = int(val(a), 0); i += 2
        elif a == "--copyright":
            copyright_str = val(a); i += 2
        elif a == "--type":
            type_flag = int(val(a), 0); type_explicit = True; i += 2
        elif a == "--service-entry":
            service = val(a); i += 2
        elif a == "--lang-entry":
            language = val(a); i += 2
        elif a == "--reloc":
            reloc = val(a); i += 2
        elif a.startswith("-"):
            die(f"unknown option {a!r}")
        else:
            # positional: the payload path — build() extracts it separately
            i += 1
        # each branch above advances i

    # REVIEW FIX 2026-12-19: derive the type-flag entry bits from the
    # entries themselves unless --type is explicit (NAUG §17.1.3: bit 7
    # = has a service entry, bit 6 = is a language; processor-type bits
    # stay at DEFAULT_TYPE's 2 = 6502 code). Previously the default 0x82
    # was emitted unconditionally: --service-entry none still claimed a
    # service entry (bit 7 set) — a lying header.
    if not type_explicit:
        type_flag = DEFAULT_TYPE & ~0xC0
        if service != "none":
            type_flag |= 0x80
        if language != "none":
            type_flag |= 0x40

    _check_str(title, "title", allow_empty=True)
    if version_str is not None:
        _check_str(version_str, "version string", allow_empty=True)
    if not 0 <= version <= 0xFF:
        die(f"version {version} out of byte range")
    if not 0 <= type_flag <= 0xFF:
        die(f"type flag {type_flag} out of byte range")
    if not copyright_str.startswith("(C)"):
        die(f"copyright {copyright_str!r} must start with \"(C)\" "
            f"(NAUG §17.1.8:12780-12783: the string must start with the "
            f"characters '(C)'; MOS gates recognition on all THREE bytes "
            f"&28 &43 &29 — MEASURED, WP2 2026-12-19: a '(C ' copyright "
            f"passed this 2-byte check and MOS then showed 'ROM 8 ?' / "
            f"refused entry; MRM P1:10296-10300 lists only the 2-byte "
            f"\"(C\" — superseded by the 3-byte measurement)")
    _check_str(copyright_str, "copyright string")
    return {
        "title": title, "version": version, "version_str": version_str,
        "copyright": copyright_str, "type": type_flag,
        "service": service, "language": language, "reloc": reloc,
    }


def header_layout(h):
    """Build the header bytes + resolve entries. Returns
    (header: bytes, payload_offset: int, service_addr: int|None,
    language_addr: int|None).

    Entry resolution: 'payload' (None here) is resolved by the caller with the
    payload offset; explicit addresses pass through; 'none' -> 0."""
    title = h["title"].encode("ascii")
    t = len(title)
    vstr = h["version_str"]
    v = len(vstr.encode("ascii")) if vstr else 0
    copyr = h["copyright"].encode("ascii")

    # Offset-7 field -> the zero byte immediately before "(C" (measured
    # real-ROM convention; NAUG =10+t+v assumes v>0):
    field = (9 + t) if v == 0 else (10 + t + v)
    payload_base_guess = field + 1 + len(copyr) + 1     # + NUL
    if h["reloc"] is not None:
        payload_base_guess += 4

    lang_addr = _parse_entry(h["language"], "lang-entry")
    svc_addr = _parse_entry(h["service"], "service-entry")
    # 'payload' resolves to the payload start (first byte of code/data).
    if svc_addr is None:
        svc_addr = WINDOW_LO + payload_base_guess
    if lang_addr is None:
        die("--lang-entry payload: a language entry must be an explicit "
            "address (the payload start is not a language init contract)")

    hdr = bytearray()
    # language entry (offset 0)
    hdr += (b"\x00\x00\x00" if lang_addr == 0
            else b"\x4c" + lang_addr.to_bytes(2, "little"))
    # service entry (offset 3)
    hdr += (b"\x00\x00\x00" if svc_addr == 0
            else b"\x4c" + svc_addr.to_bytes(2, "little"))
    hdr.append(h["type"])
    hdr.append(field)
    hdr.append(h["version"])
    hdr += title + b"\x00"
    if vstr:
        hdr += vstr.encode("ascii") + b"\x00"
    # (field points at the NUL that precedes the copyright: with v==0 that is
    #  the title NUL just emitted; with v>0 the version NUL just emitted.)
    hdr += copyr + b"\x00"
    if h["reloc"] is not None:
        hdr += h["reloc"].to_bytes(4, "little")

    assert len(hdr) == payload_base_guess, \
        f"header size drift: built {len(hdr)} != predicted {payload_base_guess}"
    assert hdr[7] == 9 + t or (v > 0 and hdr[7] == 10 + t + v)
    return bytes(hdr), payload_base_guess, svc_addr, lang_addr


def build(out_path, payload_path, h):
    with open(payload_path, "rb") as fh:
        payload = fh.read()
    hdr, payload_off, svc_addr, lang_addr = header_layout(h)

    end = payload_off + len(payload)
    if end > IMAGE_SIZE:
        # PLAN §6 discipline: failing interval + excess + contributors.
        excess = end - IMAGE_SIZE
        die(f"ROM image overflow — header {payload_off} B + payload "
            f"{len(payload)} B needs &8000..&{WINDOW_LO + end - 1:04X}; "
            f"window ends &BFFF; excess {excess} bytes "
            f"(payload contributor: {os.path.basename(payload_path)}, "
            f"{len(payload)} B)")

    img = bytearray(IMAGE_SIZE)
    img[0:len(hdr)] = hdr
    img[payload_off:end] = payload
    # pad with the blank-EPROM convention (NAUG 12828)
    for i in range(end, IMAGE_SIZE):
        img[i] = PAD_BYTE

    with open(out_path, "wb") as fh:
        fh.write(img)

    print(f"wrote {out_path}: {IMAGE_SIZE} bytes (16KB paged ROM, "
          f"&8000-&BFFF when selected — BANK-AGNOSTIC, no bank field)")
    print(f"  title={h['title']!r} version={h['version']} "
          f"version_str={h['version_str']!r} type=0x{h['type']:02x} "
          f"copyright={h['copyright']!r}")
    print(f"  language entry: "
          f"{'none (three zeros)' if lang_addr == 0 else f'&{lang_addr:04X}'}")
    print(f"  service entry:  "
          f"{'none (three zeros)' if svc_addr == 0 else f'JMP &{svc_addr:04X}'}")
    print(f"  header {payload_off} bytes; payload {len(payload)} bytes at "
          f"&{WINDOW_LO + payload_off:04X}..&{WINDOW_LO + end - 1:04X}; "
          f"padding {IMAGE_SIZE - end} bytes (0xFF)")


def read_image(path):
    """Independent structural read-back (verification side) — a straight
    parse of the on-disk bytes, separate from the build path. Verdict lines
    mirror the mkssd/mkadfs read convention; exit 0 = OK, 1 = FAIL."""
    with open(path, "rb") as fh:
        img = fh.read()
    problems = 0

    def fail(msg):
        nonlocal problems
        problems += 1
        print(f"  FAIL: {msg}")

    if len(img) != IMAGE_SIZE:
        fail(f"image size {len(img)} != {IMAGE_SIZE} (16KB paged ROM)")
        print(f"READ VERDICT: FAIL ({problems} problem(s))")
        return 1

    def entry(off, what):
        b = img[off:off + 3]
        if b == b"\x00\x00\x00":
            return "none"
        if b[0] == 0x4C:
            return f"JMP &{b[1] | (b[2] << 8):04X}"
        return f"INVALID ({b.hex()})"

    lang = entry(0, "language")
    svc = entry(3, "service")
    if lang.startswith("INVALID"):
        fail(f"language entry {lang}")
    if svc.startswith("INVALID"):
        fail(f"service entry {svc}")
    type_flag = img[6]
    field = img[7]
    version = img[8]

    # WP3 language-vector gate (decision 0014 §WP3.1): type bit 6
    # ("is a language", NAUG §17.1.3:12738-12744) must AGREE with the
    # offset-0 language entry — bit 6 set <=> a 3-byte JMP (&4C lo hi)
    # whose target sits in the &8000-&BFFF window (the MOS enters the
    # language there); bit 6 clear => the &0000 rule (three zeros: MRM
    # "should contain &0000 ... if the ROM does not contain a language").
    # A lying header (JMP without bit 6, bit 6 without a JMP) never passes.
    # Validation basis — WP2-measured MOS 3.20 (contract §10 erratum-1):
    # types 0x42 and 0xC2 BOTH enumerate/enter; bit 7 does NOT discriminate
    # language entry (the &A4 bit-7 BRK is contradicted by measurement —
    # do not re-litigate). This gate is bit-6 consistency ONLY.
    lang_bit6 = bool(type_flag & 0x40)
    lang_jmp = img[0] == 0x4C and not lang.startswith("INVALID")
    if lang_bit6 and not lang_jmp:
        fail(f"type bit 6 set (language ROM, 0x{type_flag:02x}) but the "
             f"language entry at offset 0 is {lang} — a language ROM must "
             f"carry a 3-byte JMP (&4C lo hi) there (NAUG §17.1.3)")
    if not lang_bit6 and lang_jmp:
        fail(f"language entry at offset 0 is {lang} but type bit 6 is "
             f"clear (0x{type_flag:02x}) — a non-language ROM keeps the "
             f"&0000 rule (three zeros; MRM/NAUG §17.4.2)")
    if lang_jmp:
        lang_tgt = img[1] | (img[2] << 8)
        if not WINDOW_LO <= lang_tgt < WINDOW_HI:
            fail(f"language entry target &{lang_tgt:04X} is outside the "
                 f"ROM window &8000-&BFFF (the MOS enters the language "
                 f"there)")

    # title (offset 9, NUL-terminated)
    z = img.find(b"\x00", 9)
    if z < 0:
        fail("title string not NUL-terminated within the image")
        print(f"READ VERDICT: FAIL ({problems} problem(s))")
        return 1
    title = img[9:z].decode("ascii", "replace")
    t = z - 9

    # version string: present iff field > 9+t (field targets the NUL before
    # "(C"); with no version string that NUL IS the title's).
    vstr = None
    if field > 9 + t:
        v = field - (10 + t)
        if v < 1 or field + 1 > IMAGE_SIZE:
            fail(f"copyright field {field} inconsistent with title length {t}")
            print(f"READ VERDICT: FAIL ({problems} problem(s))")
            return 1
        vstr = img[10 + t:field].decode("ascii", "replace")
    elif field != 9 + t:
        fail(f"copyright field {field} != 9+t ({9 + t}) for a header without "
             f"a version string")

    # copyright: field -> NUL -> "(C..."
    if field >= IMAGE_SIZE:
        fail(f"copyright field {field} beyond image")
    elif img[field] != 0x00:
        fail(f"byte at copyright field {field} is 0x{img[field]:02x}, not "
             f"0x00 (the field must point at the NUL preceding \"(C\")")
    else:
        c_end = img.find(b"\x00", field + 1)
        if c_end < 0:
            fail("copyright string not NUL-terminated")
        else:
            copyr = img[field + 1:c_end].decode("ascii", "replace")
            if not copyr.startswith("(C"):
                fail(f"copyright {copyr!r} does not start with \"(C\"")
            payload_off = c_end + 1
            print(f"  title={title!r} (t={t}) version={version} "
                  f"version_str={vstr!r} type=0x{type_flag:02x} "
                  f"field={field} copyright={copyr!r}")
            print(f"  language entry: {lang}")
            print(f"  service entry:  {svc}")
            print(f"  payload extent: &{WINDOW_LO + payload_off:04X}.."
                  f"&{WINDOW_HI - 1:04X} ({IMAGE_SIZE - payload_off} bytes "
                  f"from &{WINDOW_LO + payload_off:04X}; note: the optional "
                  f"4-byte relocation address is not header-recorded — NAUG "
                  f"makes it conditional)")
            # Padding is a BUILD-side guarantee (the builder knows the payload
            # extent; the image records no payload length, so the read-back
            # cannot locate the payload/padding boundary) — report the
            # trailing 0xFF run as information only.
            run = 0
            for b in reversed(img[payload_off:]):
                if b == PAD_BYTE:
                    run += 1
                else:
                    break
            print(f"  trailing 0x{PAD_BYTE:02X} run: {run} byte(s) "
                  f"(payload/padding boundary not header-recorded; the "
                  f"builder pads to 16KB — NAUG 12828 blank-EPROM)")
    if problems:
        print(f"READ VERDICT: FAIL ({problems} problem(s))")
        return 1
    print("READ VERDICT: OK — 16KB, header fields in bounds, field->NUL->(C "
          "verified, payload extent in window, language vector consistent "
          "with type bit 6 (WP3 gate), bank-agnostic (no bank field in the "
          "format)")
    return 0


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    cmd = sys.argv[1]
    if cmd == "read":
        args = sys.argv[2:]
        if len(args) != 1 or args[0].startswith("-"):
            raise SystemExit("usage: mkrom.py read IMAGE.rom")
        return read_image(args[0])
    if cmd in ("build", "offset"):
        h = parse_header_args(sys.argv[2:])
        if cmd == "offset":
            _, payload_off, _, _ = header_layout(h)
            print(payload_off)
            return 0
        out = None
        payload_path = None
        args = sys.argv[2:]
        i = 0
        while i < len(args):
            a = args[i]
            if a == "-o":
                out = args[i + 1]; i += 2
            elif a.startswith("-"):
                i += 2  # header param consumed by parse_header_args above
            elif payload_path is None:
                payload_path = a; i += 1
            else:
                die("one payload argument expected")
        if out is None:
            die("-o OUT.rom required")
        if payload_path is None:
            die("payload binary path required")
        if not os.path.isfile(payload_path):
            die(f"payload file not found: {payload_path}")
        build(out, payload_path, h)
        # Read-back gate (decision 0012 §7): re-parse the EMITTED image with
        # the independent parser; a malformed ROM never passes silently.
        rc = read_image(out)
        if rc != 0:
            die(f"read-back verification of the emitted image FAILED "
                f"({out}) — build rejected")
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
