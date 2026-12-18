#!/usr/bin/env python3
"""BeebCC M0/M1 DFS disc-image builder — classic Model B geometry.

Builds a classic single-sided DFS image: 40 tracks x 10 sectors x 256 bytes
= 102,400 bytes (docs/hardware/dfs-geometry.md section 1), with the DFS
catalogue in track 0 sectors 0-1 per NAUG 16.3.3 / dfs-geometry.md section 2.

Catalogue layout (offsets within the 512-byte catalogue, NAUG 16.3.3):

  Sector 0 (&000-&0FF):
    &00-&07   first 8 bytes of the 12-byte disc title
    &08+8n    filename of file n+1 (7 chars, space-padded)
    &0F+8n    directory char ('$' default) + access flag bit 7 (locked)

  Sector 1 (&100-&1FF):
    &00-&03   last 4 bytes of the title
    &04       cycle number (BCD count of catalogue writes)
    &05       catalogue entry count * 8
    &06       bits 0-2: high bits of total sector count;
              bits 4-5: boot option (*OPT 4,n)   [mmb_utils opt4(): mask 0xCF, val<<4]
    &07       total sector count bits 0-7 (LSB)
    &08+8n    per-file 8-byte entry:
      +0,+1   load address, low 16 bits, little endian
      +2,+3   execution address, low 16 bits, little endian
      +4,+5   length in bytes, low 16 bits, little endian
      +6      "most significant bits" byte (NAUG sector-1 table):
              bits 0-1: top 2 bits of start sector
              bits 2-3: top 2 bits of load address
              bits 4-5: top 2 bits of length
              bits 6-7: top 2 bits of execution address
      +7      start sector on disc (bits 0-7)

  Entries are ordered by DESCENDING start sector. The DFS requires this and
  B-Em's sdf geometry parser validates it (src/sdf-geo.c dfs_size():
  "DFS catalogue not sorted"). beebasm's DiscImage::AddFile inserts each new
  file at the top of the catalogue, which yields the same ordering; this
  builder assigns sectors in add order (first file at sector 2, each next
  file after the previous file's sectors) and then sorts entries descending.

Usage:
  mkssd.py build -o OUT.ssd -t TITLE [-c CYCLE] [-opt N] [--tracks N]
                 [--boot CONTENT | --boot-file PATH]
                 NAME:LOAD:EXEC:PATH[:L] [NAME:LOAD:EXEC:PATH[:L] ...]
  mkssd.py read  IMAGE.ssd [--tracks N] (independent structural read-back)

LOAD/EXEC are hex (0x-prefixed) or "-" for 0. --boot adds a "!Boot" file
whose content is CONTENT plus CR, and forces the disc boot option to 3
(*OPT 4,3 — EXEC on Shift+Break boot, as beebasm -boot does).
--boot-file (beebdisc, decision 0008) is the binary-safe sibling: content
taken verbatim from PATH (no CR appended), same "!Boot" entry convention
and same forced boot option 3.

File-spec extensions (additive; beebdisc 0008 — the 4-field classic form
is unchanged):
  - NAME may carry a directory prefix "X.NAME" (DFS catalogue stores a
    separate directory byte; '$' default — mmb_utils model). Without a
    dot the directory is '$'.
  - Optional 5th field "L" marks the file locked (catalogue bit 7).

--tracks N selects the geometry: 40 (default, 102,400 B — classic Model B,
docs/hardware/dfs-geometry.md §1) or 80 (204,800 B — mmb_utils' SSD).
read derives the expected sector count from the catalogue unless --tracks
is given.
"""

import sys

SECTOR = 256
SECTORS_PER_TRACK = 10
DEFAULT_TRACKS = 40
MAX_FILES = 31


def pad_name(name):
    if len(name) > 7:
        raise SystemExit(f"error: filename '{name}' exceeds 7 characters")
    return name.ljust(7).encode("ascii")


def parse_file_spec(spec):
    parts = spec.split(":")
    if len(parts) not in (4, 5):
        raise SystemExit(
            f"error: file spec '{spec}' must be NAME:LOAD:EXEC:PATH[:L]")
    name, load_s, exec_s, path = parts[0], parts[1], parts[2], parts[3]
    locked = False
    if len(parts) == 5:
        if parts[4].upper() != "L":
            raise SystemExit(
                f"error: file spec '{spec}' 5th field must be 'L' (locked)")
        locked = True
    # Directory prefix "X.NAME": DFS catalogue keeps the directory byte
    # separate from the 7-char filename; '$' default (mmb_utils model).
    directory = "$"
    if "." in name:
        directory, _, name = name.partition(".")
        if len(directory) != 1 or not 0x20 <= ord(directory) <= 0x7E:
            raise SystemExit(
                f"error: file spec '{spec}' directory prefix '{directory}' "
                f"must be exactly one printable character")
    def addr(s):
        if s == "-":
            return 0
        try:
            return int(s, 0)
        except ValueError:
            raise SystemExit(f"error: bad address '{s}' in '{spec}'")
    return name, directory, locked, addr(load_s), addr(exec_s), path


def build(out_path, title, cycle, opt, boot_content, file_specs,
          tracks=DEFAULT_TRACKS, boot_file=None):
    if len(title) > 12:
        raise SystemExit("error: title exceeds 12 characters")
    if not 1 <= tracks <= 204:
        raise SystemExit(
            f"error: track count {tracks} out of range (1..204 — the "
            f"catalogue sector-count field is 11 bits)")
    if boot_content is not None and boot_file is not None:
        raise SystemExit("error: --boot and --boot-file are mutually exclusive")
    total_sectors = tracks * SECTORS_PER_TRACK
    image_size = total_sectors * SECTOR

    # Assign sectors in add order: first file at sector 2 (after the two
    # catalogue sectors), each subsequent file after the previous one.
    files = []
    next_sector = 2
    for spec in file_specs:
        name, directory, locked, load, exec_addr, path = parse_file_spec(spec)
        with open(path, "rb") as f:
            data = f.read()
        length = len(data)
        nsect = (length + SECTOR - 1) // SECTOR
        if next_sector + nsect > total_sectors:
            raise SystemExit(
                f"error: disc full — file '{name}' needs sectors "
                f"{next_sector}..{next_sector + nsect - 1} "
                f"(max {total_sectors - 1}; {tracks}-track geometry)")
        files.append({
            "name": name, "dir": directory, "locked": locked,
            "load": load, "exec": exec_addr,
            "length": length, "start": next_sector, "nsect": nsect, "data": data,
        })
        next_sector += nsect

    if boot_content is not None:
        content = (boot_content + "\r").encode("ascii")
        nsect = (len(content) + SECTOR - 1) // SECTOR
        if next_sector + nsect > total_sectors:
            raise SystemExit("error: disc full — !Boot does not fit")
        # beebasm -boot convention: load 0, exec marker 0xFFFFFF (low 16 bits
        # 0xFFFF, top bits 3 in the MSB byte bits 6-7).
        files.append({
            "name": "!Boot", "dir": "$", "locked": False,
            "load": 0, "exec": 0xFFFFFF,
            "length": len(content), "start": next_sector, "nsect": nsect,
            "data": content,
        })
        opt = 3  # *OPT 4,3 — EXEC

    if boot_file is not None:
        with open(boot_file, "rb") as f:
            content = f.read()
        nsect = (len(content) + SECTOR - 1) // SECTOR
        if next_sector + nsect > total_sectors:
            raise SystemExit("error: disc full — !Boot does not fit")
        # Same entry convention as --boot; content verbatim (binary-safe).
        files.append({
            "name": "!Boot", "dir": "$", "locked": False,
            "load": 0, "exec": 0xFFFFFF,
            "length": len(content), "start": next_sector, "nsect": nsect,
            "data": content,
        })
        opt = 3  # *OPT 4,3 — EXEC

    if len(files) > MAX_FILES:
        raise SystemExit(f"error: {len(files)} files exceeds the 31-file catalogue limit")

    # Catalogue entries sorted by DESCENDING start sector (DFS requirement,
    # validated by B-Em's sdf parser).
    entries = sorted(files, key=lambda f: f["start"], reverse=True)

    sects_total = total_sectors  # full-geometry image: all sectors exist

    img = bytearray(image_size)

    # --- Sector 0 ---
    img[0:8] = title[:8].encode("ascii").ljust(8, b" ")
    for i, f in enumerate(entries):
        base = 8 + 8 * i
        img[base:base + 7] = pad_name(f["name"])
        img[base + 7] = ord(f["dir"]) | (0x80 if f["locked"] else 0)

    # --- Sector 1 ---
    img[0x100:0x104] = title[8:12].encode("ascii").ljust(4, b" ")
    img[0x104] = cycle & 0xFF
    img[0x105] = (len(entries) * 8) & 0xFF
    img[0x106] = ((sects_total >> 8) & 0x07) | ((opt & 3) << 4)
    img[0x107] = sects_total & 0xFF
    for i, f in enumerate(entries):
        base = 0x108 + 8 * i
        start = f["start"]
        msb = (((start >> 8) & 0x03)
               | (((f["load"] >> 16) & 0x03) << 2)
               | (((f["length"] >> 16) & 0x03) << 4)
               | (((f["exec"] >> 16) & 0x03) << 6))
        img[base + 0] = f["load"] & 0xFF
        img[base + 1] = (f["load"] >> 8) & 0xFF
        img[base + 2] = f["exec"] & 0xFF
        img[base + 3] = (f["exec"] >> 8) & 0xFF
        img[base + 4] = f["length"] & 0xFF
        img[base + 5] = (f["length"] >> 8) & 0xFF
        img[base + 6] = msb
        img[base + 7] = start & 0xFF

    # --- File data ---
    for f in files:
        off = f["start"] * SECTOR
        img[off:off + f["length"]] = f["data"]
        # sector padding beyond the file length stays zero

    with open(out_path, "wb") as fh:
        fh.write(img)

    print(f"wrote {out_path}: {image_size} bytes ({tracks}-track), "
          f"{len(entries)} catalogue entries, "
          f"boot option {opt}, total sectors {sects_total}")
    for f in entries:
        print(f"  {f['name']:<8} load=0x{f['load']:04X} exec=0x{f['exec']:06X} "
              f"len={f['length']} start=sect {f['start']} ({f['nsect']} sectors)")


def read_image(path, tracks=None):
    """Independent structural read-back of the catalogue (verification side).

    Deliberately written as a straight parse of the on-disk bytes with the
    NAUG rules applied, separate from the build path above. The expected
    sector count is derived from the catalogue itself; --tracks additionally
    cross-checks it against the requested geometry."""
    with open(path, "rb") as fh:
        img = fh.read()

    sects = ((img[0x106] & 0x07) << 8) | img[0x107]
    expected = sects * SECTOR
    if len(img) != expected:
        print(f"WARNING: image size {len(img)} != {expected} bytes "
              f"(catalogue sector count {sects})")
    if tracks is not None:
        exp_sects = tracks * SECTORS_PER_TRACK
        if sects != exp_sects:
            print(f"FAIL: total sector count {sects} != {exp_sects} "
                  f"(--tracks {tracks})")
            return 1

    title = img[0:8].decode("ascii", "replace") + img[0x100:0x104].decode("ascii", "replace")
    cycle = img[0x104]
    dirsize = img[0x105]
    opt = (img[0x106] >> 4) & 3

    if dirsize & 0x07 or dirsize > MAX_FILES * 8:
        print(f"FAIL: catalogue entry count byte 0x{dirsize:02X} invalid")
        return 1
    count = dirsize // 8

    print(f"title={title!r} cycle=0x{cycle:02X} entries={count} opt={opt} "
          f"total_sectors={sects}")

    problems = 0
    prev_start = None
    used = []
    for i in range(count):
        nbase = 8 + 8 * i
        ebase = 0x108 + 8 * i
        name = img[nbase:nbase + 7].decode("ascii", "replace").rstrip()
        directory = img[nbase + 7] & 0x7F
        locked = (img[nbase + 7] & 0x80) != 0
        load = img[ebase] | (img[ebase + 1] << 8)
        exec_addr = img[ebase + 2] | (img[ebase + 3] << 8)
        length = img[ebase + 4] | (img[ebase + 5] << 8)
        msb = img[ebase + 6]
        start = (img[ebase + 7]) | ((msb & 0x03) << 8)
        length |= ((msb >> 4) & 0x03) << 16
        load |= ((msb >> 2) & 0x03) << 16
        # DFS directory format stores only bits 16-17 of the exec address,
        # so the beebasm-convention !Boot marker 0xFFFFFF round-trips as
        # 0x03FFFF (bits 18-23 are not storable; exec is ignored for boot
        # files under *OPT 4,3). info.pl prints the convention marker —
        # display difference only, no functional impact (QA D5, 2026-12-16).
        exec_addr |= ((msb >> 6) & 0x03) << 16

        flags = []
        if start == 0:
            flags.append("start sector 0 (impossible)")
        if prev_start is not None and start > prev_start:
            flags.append("catalogue not sorted by decreasing start sector")
        prev_start = start
        nsect = (length + 255) // 256
        for s in range(start, start + nsect):
            if s in used:
                flags.append(f"sector {s} overlaps another file")
            if s >= sects:
                flags.append(f"sector {s} beyond disc end")
        used.extend(range(start, start + nsect))

        print(f"  {i + 1:2}: {name:<8} dir='{chr(directory)}' "
              f"{'(L) ' if locked else ''}load=0x{load:06X} exec=0x{exec_addr:06X} "
              f"len={length} start=sect {start} end=sect {start + nsect - 1}")
        if flags:
            problems += 1
            print(f"      FAIL: {'; '.join(flags)}")

    if problems:
        print(f"READ VERDICT: FAIL ({problems} problem entries)")
        return 1
    print(f"READ VERDICT: OK — {count} entries, sorted, non-overlapping, in range")
    return 0


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    cmd = sys.argv[1]
    if cmd == "read":
        tracks = None
        args = sys.argv[2:]
        image = None
        i = 0
        while i < len(args):
            a = args[i]
            if a == "--tracks":
                tracks = int(args[i + 1], 0); i += 2
            elif a.startswith("-"):
                raise SystemExit(f"error: unknown option '{a}'")
            elif image is None:
                image = a; i += 1
            else:
                raise SystemExit("error: one image argument expected")
        if image is None:
            raise SystemExit("usage: mkssd.py read IMAGE.ssd [--tracks N]")
        return read_image(image, tracks)
    if cmd == "build":
        out = None
        title = "BEEBCC"
        cycle = 1
        opt = 0
        boot = None
        boot_file = None
        tracks = DEFAULT_TRACKS
        rest = []
        args = sys.argv[2:]
        i = 0
        while i < len(args):
            a = args[i]
            if a == "-o":
                out = args[i + 1]; i += 2
            elif a == "-t":
                title = args[i + 1]; i += 2
            elif a == "-c":
                cycle = int(args[i + 1], 0); i += 2
            elif a == "-opt":
                opt = int(args[i + 1], 0); i += 2
            elif a == "--tracks":
                tracks = int(args[i + 1], 0); i += 2
            elif a == "--boot":
                boot = args[i + 1]; i += 2
            elif a == "--boot-file":
                boot_file = args[i + 1]; i += 2
            else:
                rest.append(a); i += 1
        if out is None:
            raise SystemExit("error: -o OUT.ssd required")
        build(out, title, cycle, opt, boot, rest,
              tracks=tracks, boot_file=boot_file)
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())