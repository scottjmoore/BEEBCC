#!/usr/bin/env python3
"""BeebCC beebdisc — standalone DFS/ADFS disc package/management tool.

Contract: docs/decisions/0008-beebdisc-tool.md (owner directive
2026-12-18). Format precedent: hoglet67 MMFS mmb_utils — command/behaviour
reference only; no code copied (format facts are hardware facts).

Phase 1 commands: blank, package/putfile, info, list, title, opt4.
Disc kinds (owner: NO MMB — never used):
  DFS  SSD  40-track 102,400 B / 80-track 204,800 B per side (.ssd)
  DFS  DSD  two sides interleaved track-major, side 0 first (.dsd;
       beebjit disc_ssd.c: seek_pos = 2*track_size*track, side 1 +
       track_size). package/info/list/title/opt4 operate on side 0;
       side 1 is preserved byte-identically.
  ADFS S/M/L  163,840 / 327,680 / 655,360 B (.adl; mkadfs.py)

Engine: drives tools/mkssd.py + tools/mkadfs.py (kept as the low-level
builders). Read-back verification (mkssd read / mkadfs read) runs after
every write — a bad disc never passes silently.

.inf sidecars (mmb_utils model): <name>.inf beside <name>, one line:

    Filename LLLLLLLL EEEEEEEE [Locked] CRC=####

  - addresses are 32-bit hex (8 digits) — owner directive 2026-12-18
    (ARM2 / PiTube Direct native ARM co-procs). Legacy 4-digit lines are
    accepted (zero-extended). For 6502 DFS/ADFS discs the top 16 bits
    must be zero — clear error otherwise.
  - [Locked] optional lock flag; CRC=#### optional (format-checked only —
    mmb_utils does not publish the CRC algorithm; mmb_utils compat).
  - no .inf -> BBC filename = basename, load/exec 0 (mmb_utils putfile
    behaviour; case preserved).

!BOOT: if the package set includes a file named !BOOT (exact,
case-sensitive), it is packaged via the builders' --boot-file and the boot
option is set to 3 (DFS *OPT 4,3 / ADFS --bootopt 3 — EXEC on boot,
mirroring the builders' --boot behaviour). The !BOOT entry uses the
builders' boot convention (DFS catalogue name "!Boot", load 0, exec
0xFFFFFF marker; ADFS "!Boot", load 0, exec 0xFFFFFFFF, attrs R+L); a
!BOOT.inf's load/exec fields are ignored (warning) — the boot convention
wins, per "mirror the builders' --boot behaviour".

Usage:
  beebdisc.py blank  -o IMAGE [-t TITLE] [--tracks 40|80] [-f S|M|L]
  beebdisc.py package IMAGE FILE [FILE ...]      (alias: putfile)
  beebdisc.py info   IMAGE
  beebdisc.py list   IMAGE NAME
  beebdisc.py title  IMAGE NEWTITLE
  beebdisc.py opt4   IMAGE N

Disc kind is inferred from the extension: .ssd/.dsd -> DFS, .adl -> ADFS.
DFS --tracks default 40 (classic Model B geometry,
docs/hardware/dfs-geometry.md §1); 80 = mmb_utils' 200K SSD. ADFS -f
default L (mkadfs.py default).
"""

import argparse
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
MKSSD = os.path.join(HERE, "mkssd.py")
MKADFS = os.path.join(HERE, "mkadfs.py")

DFS_SECTORS_PER_TRACK = 10
DFS_TRACK_BYTES = DFS_SECTORS_PER_TRACK * 256        # 2560
BOOT_NAME = "!BOOT"          # owner spec: exact, case-sensitive
BOOT_ENTRY = "!Boot"         # builders' catalogue name (mkssd/mkadfs)

ADFS_SIZES = {"S": 163840, "M": 327680, "L": 655360}
ADFS_FORMAT_SECTORS = {"S": 640, "M": 1280, "L": 2560}
ADFS_TRACKS = {"S": 40, "M": 80, "L": 80}
ADFS_SIDES = {"S": 1, "M": 1, "L": 2}
ADFS_ENTRY_SIZE = 26
ADFS_MAX_ENTRIES = 47

# BBC BASIC keyword tokens, &80-&FF (BASIC 4 — a listing superset of
# BASIC 2): Master Reference Manual Part 2 appendix N.3, "BASIC keywords
# in numerical order of tokens" (references/ copy; manual fact, not code).
# &8D is the line-number target marker (not a keyword) — handled specially.
BBC_TOKENS = {
    0x80: "AND", 0x81: "DIV", 0x82: "EOR", 0x83: "MOD", 0x84: "OR",
    0x85: "ERROR", 0x86: "LINE", 0x87: "OFF", 0x88: "STEP", 0x89: "SPC",
    0x8A: "TAB(", 0x8B: "ELSE", 0x8C: "THEN", 0x8E: "OPENIN", 0x8F: "PTR",
    0x90: "PAGE", 0x91: "TIME", 0x92: "LOMEM", 0x93: "HIMEM", 0x94: "ABS",
    0x95: "ACS", 0x96: "ADVAL", 0x97: "ASC", 0x98: "ASN", 0x99: "ATN",
    0x9A: "BGET", 0x9B: "COS", 0x9C: "COUNT", 0x9D: "DEG", 0x9E: "ERL",
    0x9F: "ERR", 0xA0: "EVAL", 0xA1: "EXP", 0xA2: "EXT", 0xA3: "FALSE",
    0xA4: "FN", 0xA5: "GET", 0xA6: "INKEY", 0xA7: "INSTR(", 0xA8: "INT",
    0xA9: "LEN", 0xAA: "LN", 0xAB: "LOG", 0xAC: "NOT", 0xAD: "OPENUP",
    0xAE: "OPENOUT", 0xAF: "PI", 0xB0: "POINT(", 0xB1: "POS", 0xB2: "RAD",
    0xB3: "RND", 0xB4: "SGN", 0xB5: "SIN", 0xB6: "SQR", 0xB7: "TAN",
    0xB8: "TO", 0xB9: "TRUE", 0xBA: "USR", 0xBB: "VAL", 0xBC: "VPOS",
    0xBD: "CHR$", 0xBE: "GET$", 0xBF: "INKEY$", 0xC0: "LEFT$(",
    0xC1: "MID$(", 0xC2: "RIGHT$(", 0xC3: "STR$", 0xC4: "STRING$(",
    0xC5: "EOF", 0xC6: "AUTO", 0xC7: "DELETE", 0xC8: "LOAD", 0xC9: "LIST",
    0xCA: "NEW", 0xCB: "OLD", 0xCC: "RENUMBER", 0xCD: "SAVE", 0xCE: "EDIT",
    0xCF: "PTR", 0xD0: "PAGE", 0xD1: "TIME", 0xD2: "LOMEM", 0xD3: "HIMEM",
    0xD4: "SOUND", 0xD5: "BPUT", 0xD6: "CALL", 0xD7: "CHAIN", 0xD8: "CLEAR",
    0xD9: "CLOSE", 0xDA: "CLG", 0xDB: "CLS", 0xDC: "DATA", 0xDD: "DEF",
    0xDE: "DIM", 0xDF: "DRAW", 0xE0: "END", 0xE1: "ENDPROC",
    0xE2: "ENVELOPE", 0xE3: "FOR", 0xE4: "GOSUB", 0xE5: "GOTO", 0xE6: "GCOL",
    0xE7: "IF", 0xE8: "INPUT", 0xE9: "LET", 0xEA: "LOCAL", 0xEB: "MODE",
    0xEC: "MOVE", 0xED: "NEXT", 0xEE: "ON", 0xEF: "VDU", 0xF0: "PLOT",
    0xF1: "PRINT", 0xF2: "PROC", 0xF3: "READ", 0xF4: "REM", 0xF5: "REPEAT",
    0xF6: "REPORT", 0xF7: "RESTORE", 0xF8: "RETURN", 0xF9: "RUN",
    0xFA: "STOP", 0xFB: "COLOUR", 0xFC: "TRACE", 0xFD: "UNTIL",
    0xFE: "WIDTH", 0xFF: "OSCLI",
}


def die(msg):
    raise SystemExit(f"error: {msg}")


def run_builder(args):
    """Run a builder (mkssd/mkadfs); echo its stdout, die with its output."""
    r = subprocess.run([sys.executable] + args,
                       capture_output=True, text=True)
    if r.stdout:
        print(r.stdout, end="")
    if r.returncode != 0:
        die(f"{os.path.basename(args[0])} failed (rc={r.returncode}):\n"
            f"{r.stderr}")
    return r.stdout


def atomic_write_image(image, data, verify=None):
    """Atomically replace `image` with `data` (audit-1.0.4 finding 5).

    Writes a sibling temporary image in the destination directory, fsyncs
    it, optionally runs a structural `verify(path)` callback, then
    os.replace()s it over the original. There is no truncate-then-write
    window on the destination: an interrupted or failed write (or a
    verify rejection) leaves the original image untouched and removes the
    temp. os.replace is atomic on the same filesystem (sibling => same)."""
    img_dir = os.path.dirname(os.path.abspath(image))
    fd, tmp = tempfile.mkstemp(dir=img_dir,
                               prefix=f".{os.path.basename(image)}.",
                               suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
        if verify is not None:
            verify(tmp)
        os.replace(tmp, image)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def kind_of(path):
    ext = os.path.splitext(path)[1].lower()
    if ext in (".ssd", ".dsd"):
        return "dsd" if ext == ".dsd" else "ssd"
    if ext == ".adl":
        return "adl"
    die(f"unknown disc kind for '{path}' — extensions: "
        f".ssd/.dsd (DFS), .adl (ADFS)")


# ---------------------------------------------------------------- .inf

def read_inf(path):
    """Parse an mmb_utils-compatible .inf sidecar. Returns
    (filename, load, exec, locked, crc) or None when absent."""
    if not os.path.exists(path):
        return None
    with open(path, "r", encoding="ascii", errors="replace") as f:
        lines = [l for l in f.read().splitlines() if l.strip()]
    if not lines:
        die(f"{path}: empty .inf sidecar")
    toks = lines[0].split()
    if len(toks) < 3:
        die(f"{path}: .inf line must be "
            f"'Filename LLLLLLLL EEEEEEEE [Locked] [CRC=####]'")

    def addr(tok, what):
        if not re.fullmatch(r"[0-9A-Fa-f]+", tok):
            die(f"{path}: {what} address '{tok}' is not hex")
        if len(tok) not in (4, 8):
            die(f"{path}: {what} address '{tok}' must be 4 digits "
                f"(legacy) or 8 digits (32-bit)")
        v = int(tok, 16)
        if v >> 16:
            die(f"{path}: {what} address 0x{v:08X} — the top 16 bits must "
                f"be zero on 6502 DFS/ADFS discs (32-bit addresses are for "
                f"future co-pro disc images; decision 0008)")
        return v

    name = toks[0]
    load = addr(toks[1], "load")
    exe = addr(toks[2], "exec")
    locked = False
    crc = None
    for t in toks[3:]:
        if t.lower() == "locked":
            locked = True
        elif t.upper().startswith("CRC="):
            crc = t[4:]
            if not re.fullmatch(r"[0-9A-Fa-f]{4}", crc):
                die(f"{path}: CRC '{crc}' must be 4 hex digits "
                    f"(mmb_utils format)")
        else:
            die(f"{path}: unknown .inf field '{t}'")
    return name, load, exe, locked, crc


# ---------------------------------------------------------------- DFS

def dsd_extract(dsd_bytes, tracks, side):
    """De-interleave one side from a DSD image (beebjit disc_ssd.c
    layout: side 0 track t at 2*t*track_bytes, side 1 at +track_bytes)."""
    out = bytearray()
    for t in range(tracks):
        off = (2 * t + side) * DFS_TRACK_BYTES
        out += dsd_bytes[off:off + DFS_TRACK_BYTES]
    return bytes(out)


def dsd_combine(side0, side1, tracks):
    out = bytearray()
    for t in range(tracks):
        for side in (side0, side1):
            out += side[t * DFS_TRACK_BYTES:(t + 1) * DFS_TRACK_BYTES]
    return bytes(out)


def dfs_parse(img):
    """Parse a DFS side image (catalogue). Returns dict with title,
    cycle, opt, tracks, sects, entries (deleted/blank slots skipped)."""
    if len(img) < 512:
        die("DFS image too small for a catalogue")
    sects = ((img[0x106] & 0x07) << 8) | img[0x107]
    if sects == 0 or len(img) != sects * 256:
        die(f"DFS image size {len(img)} inconsistent with catalogue sector "
            f"count {sects}")
    if sects % DFS_SECTORS_PER_TRACK:
        die(f"DFS catalogue sector count {sects} is not a multiple of "
            f"{DFS_SECTORS_PER_TRACK}")
    tracks = sects // DFS_SECTORS_PER_TRACK
    title = (img[0:8].decode("ascii", "replace")
             + img[0x100:0x104].decode("ascii", "replace"))
    title = title.rstrip("\x00 ").rstrip()
    dirsize = img[0x105]
    if dirsize & 0x07 or dirsize > 31 * 8:
        die(f"DFS catalogue entry count byte 0x{dirsize:02X} invalid")
    entries = []
    for i in range(dirsize // 8):
        nbase = 8 + 8 * i
        ebase = 0x108 + 8 * i
        dbyte = img[nbase + 7]
        name = img[nbase:nbase + 7].decode("ascii", "replace").rstrip()
        if dbyte == 0xFF or not name:
            continue  # deleted / unused slot
        load = img[ebase] | (img[ebase + 1] << 8)
        exe = img[ebase + 2] | (img[ebase + 3] << 8)
        length = img[ebase + 4] | (img[ebase + 5] << 8)
        msb = img[ebase + 6]
        start = img[ebase + 7] | ((msb & 0x03) << 8)
        length |= ((msb >> 4) & 0x03) << 16
        load |= ((msb >> 2) & 0x03) << 16
        exe |= ((msb >> 6) & 0x03) << 16
        if start == 0 or start * 256 + length > len(img):
            die(f"DFS entry '{name}': start sector {start} / length "
                f"{length} out of range")
        entries.append({
            "name": name, "dir": chr(dbyte & 0x7F),
            "locked": bool(dbyte & 0x80),
            "load": load, "exec": exe, "length": length, "start": start,
            "data": bytes(img[start * 256:start * 256 + length]),
        })
    return {"title": title, "cycle": img[0x104],
            "opt": (img[0x106] >> 4) & 3,
            "tracks": tracks, "sects": sects, "entries": entries}


def dfs_verify(path, tracks):
    run_builder([MKSSD, "read", path, "--tracks", str(tracks)])


def _dsd_verify(path, tracks):
    """Structural read-back of both sides of a DSD image (verify side for
    the atomic final write)."""
    with tempfile.TemporaryDirectory() as td:
        for s in (0, 1):
            sp = os.path.join(td, f"side{s}")
            with open(sp, "wb") as f:
                f.write(dsd_extract(open(path, "rb").read(), tracks, s))
            dfs_verify(sp, tracks)


# ---------------------------------------------------------------- ADFS

def adl_offset(n, fmt):
    """Side-major logical sector -> .adl container offset (mkadfs.py
    logical_to_adl_offset; Yellow Pig / beebjit disc_adl.c)."""
    t, s = ADFS_TRACKS[fmt], ADFS_SIDES[fmt]
    per_side = t * 16
    side = n // per_side
    within = n % per_side
    track, sector = divmod(within, 16)
    if s == 1:
        return track * (16 * 256) + sector * 256
    return (track * 2 + side) * (16 * 256) + sector * 256


def carry_sum_checksum(sec):
    """ADFS sector checksum: sum-with-carry of bytes 0..254 (mkadfs.py /
    B-Em sdf-geo.c adfs_checksum; a hardware fact)."""
    s = 255
    c = 0
    for i in range(254, -1, -1):
        s += sec[i] + c
        c = 0
        if s >= 256:
            s &= 0xFF
            c = 1
    return s


def name_field_decode(fb):
    attrs = ""
    for i, letter in enumerate("RWLE"):
        if fb[i] & 0x80:
            attrs += letter
    if fb[3] & 0x80:
        attrs += "S"
    name = ""
    for i in range(10):
        c = fb[i] & 0x7F
        if c in (0x0D, 0x00):
            break
        name += chr(c)
    return name, attrs


def adfs_parse(img):
    size = len(img)
    fmt = None
    for f, sz in ADFS_SIZES.items():
        if size == sz:
            fmt = f
    if fmt is None:
        die(f"ADFS image size {size} is not S/M/L "
            f"({ADFS_SIZES['S']}/{ADFS_SIZES['M']}/{ADFS_SIZES['L']})")
    total = ADFS_FORMAT_SECTORS[fmt]

    def sect(n):
        off = adl_offset(n, fmt)
        return img[off:off + 256]

    s1 = sect(1)
    bootopt = s1[0xFD]
    root = b"".join(sect(n) for n in range(2, 7))
    title = root[0x4D9:0x4EC].split(b"\x00")[0].rstrip(b"\x0d") \
        .decode("ascii", "replace")
    entries = []
    for n in range(ADFS_MAX_ENTRIES):
        e = root[0x005 + ADFS_ENTRY_SIZE * n:
                 0x005 + ADFS_ENTRY_SIZE * (n + 1)]
        if not any(e):
            continue
        name, attrs = name_field_decode(e[0:10])
        if not name:
            continue
        load = int.from_bytes(e[10:14], "little")
        exe = int.from_bytes(e[14:18], "little")
        length = int.from_bytes(e[18:22], "little")
        start = int.from_bytes(e[22:25], "little")
        if start == 0:
            die(f"ADFS entry '{name}': start sector 0 (impossible)")
        if length and start + (length + 255) // 256 > total:
            die(f"ADFS entry '{name}': data beyond disc end")
        data = bytearray()
        for i in range((length + 255) // 256):
            data += sect(start + i)
        entries.append({"name": name, "attrs": attrs, "load": load,
                        "exec": exe, "length": length, "start": start,
                        "data": bytes(data[:length])})
    return {"title": title, "cycle": root[0], "bootopt": bootopt,
            "fmt": fmt, "entries": entries}


def adfs_verify(path, fmt):
    run_builder([MKADFS, "read", path, "-f", fmt])


# ---------------------------------------------------------------- shared

def validate_title(title, kind):
    limit = 12 if kind in ("ssd", "dsd") else 19
    if len(title) > limit:
        die(f"title exceeds {limit} characters")
    for ch in title:
        if not 0x20 <= ord(ch) <= 0x7E:
            die(f"title contains out-of-range character {ord(ch):#04x}")


def collect_adds(paths, kind):
    """Resolve FILE args -> package adds (mmb_utils putfile semantics:
    .inf sidecar governs filename/load/exec/lock; absent -> basename,
    load/exec 0)."""
    adds = []
    for p in paths:
        if not os.path.isfile(p):
            die(f"file not found: {p}")
        base = os.path.basename(p)
        inf = read_inf(p + ".inf")
        if base == BOOT_NAME:
            if inf and (inf[1] or inf[2]):
                print(f"warning: {p}.inf load/exec ignored for !BOOT — "
                      f"the builders' boot convention wins (decision 0008)")
            adds.append({"boot": True, "path": p})
            continue
        if inf:
            name, load, exe, locked, _crc = inf
        else:
            name, load, exe, locked = base, 0, 0, False
        if kind in ("ssd", "dsd"):
            if "." in name:
                d, _, n = name.partition(".")
                if len(d) != 1 or not 0x20 <= ord(d) <= 0x7E:
                    die(f"{p}: DFS directory prefix '{d}' must be exactly "
                        f"one printable character")
                name = n
            elif not inf and "." in base:
                die(f"{p}: filename '{base}' contains '.' — DFS names carry "
                    f"the directory separately; add a .inf sidecar with a "
                    f"BBC Filename of the form DIR.NAME")
            if len(name) > 7:
                die(f"{p}: DFS filename '{name}' exceeds 7 characters")
        else:
            if len(name) > 10:
                die(f"{p}: ADFS filename '{name}' exceeds 10 characters")
            for ch in name:
                if not 0x21 <= ord(ch) <= 0x7E:
                    die(f"{p}: ADFS filename '{name}' contains "
                        f"out-of-range character {ord(ch):#04x} "
                        f"(ADFS names are ASCII 0x21-0x7E)")
            if ":" in name:
                die(f"{p}: ADFS filename '{name}' contains ':' — not "
                    f"representable through the builder file-spec interface")
        adds.append({"boot": False, "path": p, "name": name,
                     "load": load, "exec": exe, "locked": locked})
    return adds


# ---------------------------------------------------------------- blank

def cmd_blank(image, title, tracks, fmt):
    kind = kind_of(image)
    validate_title(title, kind)
    img_dir = os.path.dirname(os.path.abspath(image))

    def _sibling_tmp():
        # audit-1.0.4 finding 5: build/verify to a sibling temp, then
        # os.replace over the image (no truncate-then-write window).
        fd, tmp = tempfile.mkstemp(dir=img_dir,
                                   prefix=f".{os.path.basename(image)}.",
                                   suffix=".tmp")
        os.close(fd)
        return tmp

    if kind == "adl":
        tmp = _sibling_tmp()
        try:
            run_builder([MKADFS, "build", "-o", tmp, "-f", fmt,
                         "-t", title, "-c", "1", "--bootopt", "3"])
            adfs_verify(tmp, fmt)
            os.replace(tmp, image)
        except BaseException:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
    elif kind == "ssd":
        tmp = _sibling_tmp()
        try:
            run_builder([MKSSD, "build", "-o", tmp, "-t", title,
                         "-c", "1", "-opt", "0", "--tracks", str(tracks)])
            dfs_verify(tmp, tracks)
            os.replace(tmp, image)
        except BaseException:
            try:
                os.unlink(tmp)
            except OSError:
                pass
            raise
    else:  # dsd
        if tracks not in (40, 80):
            die(f"DSD --tracks {tracks}: use 40 or 80")
        with tempfile.TemporaryDirectory() as td:
            sides = []
            for s in (0, 1):
                sp = os.path.join(td, f"side{s}")
                run_builder([MKSSD, "build", "-o", sp, "-t", title,
                             "-c", "1", "-opt", "0",
                             "--tracks", str(tracks)])
                dfs_verify(sp, tracks)
                sides.append(sp)
            data = dsd_combine(*[open(p, "rb").read() for p in sides],
                               tracks)
        atomic_write_image(image, data)
        print(f"wrote {image}: DSD {tracks}-track, {len(data)} bytes "
              f"(2 x {tracks * DFS_TRACK_BYTES})")


# ---------------------------------------------------------------- package

def dfs_spec(e, td, idx):
    fp = os.path.join(td, f"e{idx}")
    with open(fp, "wb") as f:
        f.write(e["data"])
    disp = e["name"] if e["dir"] == "$" else f"{e['dir']}.{e['name']}"
    spec = f"{disp}:{e['load']:#x}:{e['exec']:#x}:{fp}"
    if e["locked"]:
        spec += ":L"
    return spec


def package_dfs(image, adds):
    kind = kind_of(image)
    if not os.path.exists(image):
        die(f"disc image '{image}' not found — create it first: "
            f"beebdisc.py blank -o {image}")
    raw = open(image, "rb").read()
    if kind == "dsd":
        sects = ((raw[0x106] & 0x07) << 8) | raw[0x107]
        tracks = sects // DFS_SECTORS_PER_TRACK
        side1 = dsd_extract(raw, tracks, 1)
        side0 = dsd_extract(raw, tracks, 0)
    else:
        side0 = raw
    p = dfs_parse(side0)
    tracks = p["tracks"]

    with tempfile.TemporaryDirectory() as td:
        specs = []
        boot_data = None
        for i, e in enumerate(p["entries"]):
            if e["name"] == BOOT_ENTRY:
                boot_data = e["data"]
                continue
            specs.append(dfs_spec(e, td, i))
        new_boot = None
        for a in adds:
            if a["boot"]:
                new_boot = a
                continue
            e = {"name": a["name"], "dir": "$", "locked": a["locked"],
                 "load": a["load"], "exec": a["exec"], "data": None}
            if "." in a["name"]:
                d, _, n = a["name"].partition(".")
                e["dir"], e["name"] = d, n
            fp = os.path.join(td, f"n{len(specs)}")
            with open(fp, "wb") as f:
                f.write(open(a["path"], "rb").read())
            spec = f"{a['name']}:{a['load']:#x}:{a['exec']:#x}:{fp}"
            if a["locked"]:
                spec += ":L"
            specs.append(spec)
        # audit-1.0.4 finding 5: preserve the disc's existing *OPT 4
        # option when re-packaging an EXISTING boot file; the EXEC
        # default (3) is defined ONLY when a NEW boot file is supplied.
        opt = p["opt"]
        if new_boot is not None:
            opt = 3  # *OPT 4,3 — EXEC (builders' --boot convention)
        args = [MKSSD, "build", "-o", os.path.join(td, "side0"),
                "-t", p["title"], "-c", str(p["cycle"]),
                "-opt", str(opt), "--tracks", str(tracks)]
        if new_boot is not None:
            args += ["--boot-file", new_boot["path"]]
        elif boot_data is not None:
            bp = os.path.join(td, "boot")
            with open(bp, "wb") as f:
                f.write(boot_data)
            args += ["--boot-file", bp]
        args += specs
        run_builder(args)
        new_side0 = bytearray(open(os.path.join(td, "side0"), "rb").read())
        if boot_data is not None and new_boot is None and opt != 3:
            # mkssd --boot-file forces opt=3; restore the preserved
            # option (cmd_opt4's byte patch) so unrelated additions do
            # not re-enable autoboot.
            new_side0[0x106] = (new_side0[0x106] & 0xCF) | ((opt & 3) << 4)

    if kind == "dsd":
        data = dsd_combine(bytes(new_side0), side1, tracks)
        verify = lambda pth: _dsd_verify(pth, tracks)
    else:
        data = bytes(new_side0)
        verify = lambda pth: dfs_verify(pth, tracks)
    # audit-1.0.4 finding 5: atomic final write (sibling temp -> verify
    # -> os.replace); an interrupted write cannot truncate the original.
    atomic_write_image(image, data, verify)
    n_new = sum(1 for a in adds if not a["boot"]) + (1 if any(
        a["boot"] for a in adds) else 0)
    print(f"packaged {n_new} file(s) onto {image} "
          f"({'DSD' if kind == 'dsd' else 'SSD'} {tracks}-track)")


def package_adfs(image, adds):
    if not os.path.exists(image):
        die(f"disc image '{image}' not found — create it first: "
            f"beebdisc.py blank -o {image} -f S|M|L")
    raw = open(image, "rb").read()
    p = adfs_parse(raw)
    fmt = p["fmt"]

    with tempfile.TemporaryDirectory() as td:
        specs = []
        boot_data = None
        for i, e in enumerate(p["entries"]):
            if e["name"] == BOOT_ENTRY:
                boot_data = e["data"]
                continue
            fp = os.path.join(td, f"e{i}")
            with open(fp, "wb") as f:
                f.write(e["data"])
            specs.append(f"{e['name']}:{e['load']:#x}:{e['exec']:#x}:{fp}")
        new_boot = None
        for a in adds:
            if a["boot"]:
                new_boot = a
                continue
            fp = os.path.join(td, f"n{len(specs)}")
            with open(fp, "wb") as f:
                f.write(open(a["path"], "rb").read())
            specs.append(f"{a['name']}:{a['load']:#x}:{a['exec']:#x}:{fp}")
        # audit-1.0.4 finding 5: preserve the disc's existing boot option
        # when re-packaging an EXISTING boot file; the EXEC default (3)
        # is defined ONLY when a NEW boot file is supplied. (mkadfs
        # honours --bootopt; no post-build patch needed.)
        bootopt = p["bootopt"]
        if new_boot is not None:
            bootopt = 3  # EXEC (builders' --boot convention)
        args = [MKADFS, "build", "-o", os.path.join(td, "out.adl"),
                "-f", fmt, "-t", p["title"], "-c", str(p["cycle"]),
                "--bootopt", str(bootopt)]
        if new_boot is not None:
            args += ["--boot-file", new_boot["path"]]
        elif boot_data is not None:
            bp = os.path.join(td, "boot")
            with open(bp, "wb") as f:
                f.write(boot_data)
            args += ["--boot-file", bp]
        args += specs
        run_builder(args)
        new_img = open(os.path.join(td, "out.adl"), "rb").read()

    # audit-1.0.4 finding 5: atomic final write (sibling temp -> verify
    # -> os.replace); an interrupted write cannot truncate the original.
    atomic_write_image(image, new_img, lambda pth: adfs_verify(pth, fmt))
    n_new = len([a for a in adds if not a["boot"]]) + (
        1 if any(a["boot"] for a in adds) else 0)
    print(f"packaged {n_new} file(s) onto {image} (ADFS-{fmt})")


def cmd_package(image, files):
    kind = kind_of(image)
    adds = collect_adds(files, kind)
    if kind == "adl":
        package_adfs(image, adds)
    else:
        package_dfs(image, adds)


# ---------------------------------------------------------------- info

def cmd_info(image):
    kind = kind_of(image)
    if not os.path.exists(image):
        die(f"disc image '{image}' not found")
    if kind == "adl":
        p = adfs_parse(open(image, "rb").read())
        fmt = p["fmt"]
        sects = ADFS_FORMAT_SECTORS[fmt]
        print(f"Disk title: {p['title']}  (ADFS-{fmt})  "
              f"Disk size: &{sects:X} - {sects * 256 // 1024}K")
        print(f"Boot Option: {p['bootopt']}   File count: "
              f"{len(p['entries'])}")
        print()
        print("Filename: Lck Load     Exec     Length Sector")
        for e in p["entries"]:
            lck = "L" if "L" in e["attrs"] else " "
            nsect = (e["length"] + 255) // 256
            print(f"{e['name']:<11} {lck}  {e['load']:08X} {e['exec']:08X} "
                  f"{e['length']:06X} {nsect:03X}")
        return
    raw = open(image, "rb").read()
    if kind == "dsd":
        sects = ((raw[0x106] & 0x07) << 8) | raw[0x107]
        tracks = sects // DFS_SECTORS_PER_TRACK
        side = dsd_extract(raw, tracks, 0)
        print(f"DSD {tracks}-track: showing side 0 (side 1 preserved)")
    else:
        side = raw
    p = dfs_parse(side)
    print(f"Disk title: {p['title']}  (1)  Disk size: &{p['sects']:X} - "
          f"{p['sects'] * 256 // 1024}K")
    labels = {0: "None", 3: "EXEC"}
    lab = f" ({labels[p['opt']]})" if p["opt"] in labels else ""
    print(f"Boot Option: {p['opt']}{lab}   File count: {len(p['entries'])}")
    print()
    print("Filename: Lck Lo.add Ex.add Length Sct")
    for e in p["entries"]:
        disp = f"{e['dir']}.{e['name']}"
        lck = "L" if e["locked"] else " "
        nsect = (e["length"] + 255) // 256
        print(f"{disp:<11} {lck}  {e['load']:06X} {e['exec']:06X} "
              f"{e['length']:06X} {nsect:03X}")


# ---------------------------------------------------------------- list

def basic_decode_line(seg):
    out = []
    i = 0
    while i < len(seg):
        b = seg[i]
        if b == 0x8D:  # line-number target marker: LE16 follows
            if i + 3 > len(seg):
                out.append("<?>")
                break
            out.append(str(seg[i + 1] | (seg[i + 2] << 8)))
            i += 3
            continue
        if b >= 0x80:
            out.append(BBC_TOKENS.get(b, f"<{b:02X}>") + " ")
            i += 1
        else:
            out.append(chr(b))
            i += 1
    return "".join(out)


def basic_try_parse(data, skip):
    """Parse tokenised BASIC lines starting at offset `skip` (the *SAVE
    header size is not fixed by the NAUG text; the line structure is
    strict — length + line number + text + &0D, ascending line numbers,
    whole file consumed — so heuristic header detection is sound)."""
    p = skip
    n = len(data)
    lines = []
    prev = -1
    while p + 4 <= n:
        L = data[p] | (data[p + 1] << 8)
        lineno = data[p + 2] | (data[p + 3] << 8)
        if L < 3:
            return None
        end = p + 2 + L
        if end > n or data[end - 1] != 0x0D:
            return None
        if lineno <= prev:
            return None
        prev = lineno
        lines.append(f"{lineno} {basic_decode_line(data[p + 4:end - 1])}")
        p = end
    if not lines or p != n:
        return None
    return "\n".join(lines)


def cmd_list(image, name):
    kind = kind_of(image)
    if not os.path.exists(image):
        die(f"disc image '{image}' not found")
    if kind == "adl":
        entries = adfs_parse(open(image, "rb").read())["entries"]
        e = next((x for x in entries if x["name"] == name), None)
        if e is None:
            e = next((x for x in entries
                      if x["name"].lower() == name.lower()), None)
    else:
        raw = open(image, "rb").read()
        if kind == "dsd":
            sects = ((raw[0x106] & 0x07) << 8) | raw[0x107]
            raw = dsd_extract(raw, sects // DFS_SECTORS_PER_TRACK, 0)
        entries = dfs_parse(raw)["entries"]
        e = next((x for x in entries
                  if x["name"] == name
                  or f"{x['dir']}.{x['name']}" == name), None)
    if e is None:
        die(f"file '{name}' not found on {image}")
    listing = None
    for skip in (0, 2, 4):
        listing = basic_try_parse(e["data"], skip)
        if listing is not None:
            break
    if listing is None:
        die(f"file '{name}' does not look like a tokenised BASIC program "
            f"(use 'info' for the catalogue; beebdisc Phase 1 has no "
            f"dump/type)")
    print(listing)


# ---------------------------------------------------------------- title / opt4

def cmd_title(image, title):
    kind = kind_of(image)
    validate_title(title, kind)
    if not os.path.exists(image):
        die(f"disc image '{image}' not found")
    raw = bytearray(open(image, "rb").read())
    if kind == "adl":
        p = adfs_parse(bytes(raw))
        fmt = p["fmt"]
        off = adl_offset(2, fmt) + 0x4D9
        t = title.encode("ascii")
        raw[off:off + 19] = (t + b"\x0d")[:19].ljust(19, b"\x00")
        atomic_write_image(image, bytes(raw),
                           lambda pth: adfs_verify(pth, fmt))
    else:
        if kind == "dsd":
            sects = ((raw[0x106] & 0x07) << 8) | raw[0x107]
            tracks = sects // DFS_SECTORS_PER_TRACK
            side1 = dsd_extract(bytes(raw), tracks, 1)
            side = bytearray(dsd_extract(bytes(raw), tracks, 0))
        else:
            tracks = None
            side = raw
        t = title.encode("ascii")
        side[0:8] = t[:8].ljust(8, b" ")
        side[0x100:0x104] = t[8:12].ljust(4, b" ")
        if kind == "dsd":
            data = dsd_combine(bytes(side), side1, tracks)
            verify = lambda pth: _dsd_verify(pth, tracks)
        else:
            data = bytes(side)
            tracks = dfs_parse(bytes(side))["tracks"]
            verify = lambda pth: dfs_verify(pth, tracks)
        atomic_write_image(image, data, verify)
    print(f"title of {image} set to '{title}'")


def cmd_opt4(image, n):
    if not 0 <= n <= 3:
        die(f"*OPT 4 option must be 0-3, got {n}")
    kind = kind_of(image)
    if not os.path.exists(image):
        die(f"disc image '{image}' not found")
    raw = bytearray(open(image, "rb").read())
    if kind == "adl":
        p = adfs_parse(bytes(raw))
        fmt = p["fmt"]
        off = adl_offset(1, fmt)
        raw[off + 0xFD] = n
        raw[off + 0xFF] = carry_sum_checksum(raw[off:off + 255])
        atomic_write_image(image, bytes(raw),
                           lambda pth: adfs_verify(pth, fmt))
    else:
        if kind == "dsd":
            sects = ((raw[0x106] & 0x07) << 8) | raw[0x107]
            tracks = sects // DFS_SECTORS_PER_TRACK
            side1 = dsd_extract(bytes(raw), tracks, 1)
            side = bytearray(dsd_extract(bytes(raw), tracks, 0))
        else:
            tracks = None
            side = raw
        side[0x106] = (side[0x106] & 0xCF) | ((n & 3) << 4)
        if kind == "dsd":
            data = dsd_combine(bytes(side), side1, tracks)
            verify = lambda pth: _dsd_verify(pth, tracks)
        else:
            data = bytes(side)
            tracks = dfs_parse(bytes(side))["tracks"]
            verify = lambda pth: dfs_verify(pth, tracks)
        atomic_write_image(image, data, verify)
    print(f"*OPT 4,{n} set on {image}")


# ---------------------------------------------------------------- main

def main(argv=None):
    ap = argparse.ArgumentParser(
        prog="beebdisc.py", description=__doc__.splitlines()[0],
        add_help=True)
    sub = ap.add_subparsers(dest="cmd", required=True)

    b = sub.add_parser("blank", help="create a blank disc")
    b.add_argument("-o", required=True)
    b.add_argument("-t", default="BEEBCC")
    b.add_argument("--tracks", type=int, default=40)
    b.add_argument("-f", default="L", choices=["S", "M", "L"])

    for name in ("package", "putfile"):
        pk = sub.add_parser(name, help="put files (with .inf sidecars) + "
                                       "!BOOT onto a disc")
        pk.add_argument("image")
        pk.add_argument("files", nargs="+")

    i = sub.add_parser("info", help="effective *INFO *.*")
    i.add_argument("image")
    l = sub.add_parser("list", help="list a BASIC program")
    l.add_argument("image")
    l.add_argument("name")
    t = sub.add_parser("title", help="set the disc title")
    t.add_argument("image")
    t.add_argument("newtitle")
    o = sub.add_parser("opt4", help="set *OPT 4 boot option")
    o.add_argument("image")
    o.add_argument("n", type=int)

    args = ap.parse_args(argv)
    if args.cmd == "blank":
        cmd_blank(args.o, args.t, args.tracks, args.f.upper())
    elif args.cmd in ("package", "putfile"):
        cmd_package(args.image, args.files)
    elif args.cmd == "info":
        cmd_info(args.image)
    elif args.cmd == "list":
        cmd_list(args.image, args.name)
    elif args.cmd == "title":
        cmd_title(args.image, args.newtitle)
    elif args.cmd == "opt4":
        cmd_opt4(args.image, args.n)
    return 0


if __name__ == "__main__":
    sys.exit(main())
