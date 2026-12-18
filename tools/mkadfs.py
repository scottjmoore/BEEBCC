#!/usr/bin/env python3
"""BeebCC M5-4 ADFS disc-image builder — Master 128, physical-first.

Builds Acorn ADFS (Advanced Disc Filing System) disc images in the
universal .adl container (beebjit disc_adl.c + B-Em sdf-geo.c:421 +
HXC/Gotek firmware all read it natively) plus an optional byte-identical
Greaseweazle acorn.adfs.640 image (gw 1.22 image/acorn.py: IMG layout =
cylinder-major/head-minor = the same bytes as .adl).

Pipeline (D10 physical-first): logical layout (files, catalogue, !Boot)
-> ARM track-layout physical representation (`phys` command; conformance)
-> .adl logical container extraction. Deterministic: same input -> same
bytes (golden-testable; the only non-content field, the disc identifier,
is derived from a hash of the logical spec).

Formats (ARM ~:8260 *FORMAT S/M/L; Yellow Pig "ADFS Disk Structure"):
  S = 40 tracks x 1 side  x 16 x 256 = 163,840 B (640 sectors)
  M = 80 tracks x 1 side  x 16 x 256 = 327,680 B (1280 sectors)
  L = 80 tracks x 2 sides x 16 x 256 = 655,360 B (2560 sectors)  [default]

Logical sector numbering is SIDE-MAJOR (Yellow Pig: on L discs side 0
holds logical sectors 0..1279, side 1 holds 1280..2559). The .adl FILE
layout is TRACK-MAJOR SIDES ALTERNATING (beebjit disc_adl.c seek_pos =
(track*2 + side)*4096 + sector*256; Yellow Pig + gw img.py agree).

Logical layout (decoded spec — NAUTH 16.3.4 + Yellow Pig + empirical
decode of MasterWelcome.adl; checksums verified against both real discs):

  Sectors 0-1  Free-space map:
    sector 0 &00-&F5: 82 x 3-byte LE start-sector of each free block
              (stale remnants tolerated; real blocks counted via &FE)
    sector 0 &FC-&FE: total sectors on disc (LE24; L = &A00 = 2560)
    sector 0 &FF:     checksum = carry-sum of bytes 0..254 (B-Em
                      sdf-geo.c adfs_checksum; verified vs real discs)
    sector 1 &00-&F5: 82 x 3-byte LE size of each free block
    sector 1 &FB-&FC: disc identifier (this builder: hash-derived, fixed)
    sector 1 &FD:     boot option number (*OPT 4,n; default 3)
    sector 1 &FE:     3 x number of free blocks (end-of-list pointer)
    sector 1 &FF:     checksum (carry-sum of sector 1 bytes 0..254)

  Sectors 2-6  Root directory (1280 B):
    &00 cycle number (BCD), &01-&04 "Hugo", &05+26n 47 entries,
    &4CB 0, &4CC-&4D5 directory name ("$"), &4D6-&4D8 parent start
    (root = 2, points to itself), &4D9-&4EB title (19 B, &D-terminated
    if short), &4EC-&4F9 0, &4FA cycle (BCD), &4FB-&4FE "Hugo", &4FF 0.

  Entry (26 B): name+attributes 10 B (ASCII 0x21-0x7E; attributes are
    the TOP BITS of the first five name bytes: R W L dir E; &D or 0
    terminator unless the name fills the field), load 4 B LE, exec 4 B
    LE, length 4 B LE, start sector 3 B LE, cycle 1 B (BCD).
    Sub-directories: load = exec = 0, length = &500 (not built here).
    Entries sorted alphabetically (case-insensitive; MasterWelcome
    order verified empirically — Yellow Pig: "must be in alphabetical
    order" for some ADFS varieties).

  Data area starts at sector 7 (Yellow Pig: "no gaps between the
  sections"). !Boot convention (MasterWelcome, empirical): first entry,
  load 0, exec 0xFFFFFFFF, attributes R+L, boot option 3.

Physical track representation (ARM track-layout table ~:6200-6240, the
spec; emitted by `phys` for conformance — the .adl/gw containers are
LOGICAL and carry no gaps/CRC):
  WD1770, MFM double density, 16 x 256 B sectors, rate 250 kbit/s
  (ARM "1 byte every 32ms" is a typo for 32us; gw diskdefs rate=250):
    GAP1  4E x 60 (post-index)
    per sector, in PHYSICAL order (skew: logical L sits at physical
      slot (L*skew) mod 16 — gw sec_map stride semantics = ARM "first
      sector offset by 7"; skew default 9 = real Master 128 *FORMAT
      per ARM :8265 "Sector skew is now 4 (it was 9 in the Master
      128)"; skew 7 = the ARM table's generic Acorn value):
      IDAM  00x12 F5x3 FE track head sector 01 CRC16   ("F7" cell =
            CRC placeholder per ARM note 3 — no F7 byte; beebjit/gw)
      GAP2  4E x 22
      DAM   00x12 F5x3 FB data(256) CRC16
      GAP3  4E x 43
    GAP4  4E until index (track length 6250 B/rev = 250 kbit/s / 16
          bits-per-byte / 300 rpm -> 200 ms; consistent with gw rpm=300)
  CRC16 = CCITT-FALSE (poly 0x1021, init 0), big-endian (gw ibm.py
  crc-ccitt-false; WD1770 MSB-first).

Usage:
  mkadfs.py build -o OUT.adl [-f S|M|L] [-t TITLE] [-c CYCLE]
                  [--bootopt N] [--boot CONTENT | --boot-file PATH]
                  [--gw-out PATH]
                  NAME:LOAD:EXEC:PATH [NAME:LOAD:EXEC:PATH ...]
  mkadfs.py read  IMAGE [-f S|M|L]        (independent structural check)
  mkadfs.py phys  IMAGE --track N [--side S] [--skew N]
                                          (ARM physical track bytes)

LOAD/EXEC are hex (0x-prefixed) or "-" for 0, as in mkssd.py.
--boot-file (beebdisc, decision 0008) is the binary-safe sibling of
--boot: "!Boot" content taken verbatim from PATH (no CR appended), same
entry convention (first entry, load 0, exec 0xFFFFFFFF, attrs R+L).
read accepts a 0-entry catalogue (a blank *FORMAT disc is valid); all
other structural checks are unchanged.
"""

import hashlib
import sys

SECTOR = 256
SECTORS_PER_TRACK = 16
TRACKS = {"S": 40, "M": 80, "L": 80}
SIDES = {"S": 1, "M": 1, "L": 2}
FORMAT_SECTORS = {"S": 640, "M": 1280, "L": 2560}  # ARM: &280/&500/&A00
MAX_ENTRIES = 47
MAX_NAME = 10
MAX_TITLE = 19
ROOT_SECTORS = 5                 # sectors 2-6
DATA_START = 7                   # Yellow Pig: data area starts at 7
ENTRY_SIZE = 26

# Physical track constants (ARM table ~:6200-6240).
PHYS_GAP1 = b"\x4e" * 60
PHYS_GAP2 = b"\x4e" * 22
PHYS_GAP3 = b"\x4e" * 43
PHYS_GAPBYTE = 0x4E
PHYS_TRACK_BYTES = 6250          # 250 kbit/s / 16 * 200 ms (300 rpm)
PHYS_PLL = b"\x00" * 12
PHYS_SYNC = b"\xf5" * 3
IDAM_MARK = 0xFE
DAM_MARK = 0xFB
SIZE_CODE_256 = 0x01
DEFAULT_SKEW = 9                 # Master 128 (ARM :8265); ARM table = 7


def die(msg):
    raise SystemExit(f"error: {msg}")


# ---------------------------------------------------------------- CRC/cks

def crc16_ccitt_false(data):
    """WD1770 CRC: CCITT-FALSE (poly 0x1021, init 0), as returned
    big-endian (MSB first) by the FDC."""
    crc = 0
    for b in data:
        crc ^= b << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 \
                else (crc << 1) & 0xFFFF
    return crc


def carry_sum_checksum(sec):
    """ADFS sector checksum: sum-with-carry of bytes 0..254 (B-Em
    sdf-geo.c adfs_checksum; verified against MasterWelcome/Blank-ADFS).
    sec = the 255 data bytes; returns the byte stored at &FF."""
    s = 255
    c = 0
    for i in range(254, -1, -1):
        s += sec[i] + c
        c = 0
        if s >= 256:
            s &= 0xFF
            c = 1
    return s


def bcd(n):
    if not 0 <= n <= 99:
        die(f"cycle number {n} out of BCD range")
    return ((n // 10) << 4) | (n % 10)


# ---------------------------------------------------------------- spec parse

def parse_file_spec(spec):
    parts = spec.split(":")
    if len(parts) != 4:
        die(f"file spec '{spec}' must be NAME:LOAD:EXEC:PATH")
    name, load_s, exec_s, path = parts

    def addr(s):
        if s == "-":
            return 0
        try:
            v = int(s, 0)
        except ValueError:
            die(f"bad address '{s}' in '{spec}'")
        if not 0 <= v <= 0xFFFFFFFF:
            die(f"address '{s}' in '{spec}' out of 32-bit range")
        return v

    if not 1 <= len(name) <= MAX_NAME:
        die(f"filename '{name}' must be 1-{MAX_NAME} characters")
    for ch in name:
        if not 0x21 <= ord(ch) <= 0x7E:
            die(f"filename '{name}' contains non-printable/out-of-range "
                f"character {ord(ch):#04x} (ADFS names are ASCII 0x21-0x7E)")
    return name, addr(load_s), addr(exec_s), path


def name_field(name, attrs):
    """10-byte name+attributes field. Attributes are the top bits of
    the first five bytes (R W L dir E); terminator &D at position len
    unless the name fills the field; bytes past the terminator zero."""
    r, w, l, d, e = attrs
    bits = (r << 0) | (w << 1) | (l << 2) | (d << 3) | (e << 4)
    # bit order per byte: byte0=R, byte1=W, byte2=L, byte3=dir, byte4=E
    fb = bytearray(10)
    for i in range(10):
        c = ord(name[i]) if i < len(name) else 0
        if i < 5 and (bits >> i) & 1:
            c |= 0x80
        fb[i] = c
    if len(name) < 10:
        fb[len(name)] |= 0x0D
    return bytes(fb)


def pack_entry(name, attrs, load, exec_addr, length, start, cycle):
    e = bytearray(ENTRY_SIZE)
    e[0:10] = name_field(name, attrs)
    e[10:14] = (load & 0xFFFFFFFF).to_bytes(4, "little")
    e[14:18] = (exec_addr & 0xFFFFFFFF).to_bytes(4, "little")
    e[18:22] = (length & 0xFFFFFFFF).to_bytes(4, "little")
    e[22:25] = (start & 0xFFFFFF).to_bytes(3, "little")
    e[25] = bcd(cycle)
    return bytes(e)


# ---------------------------------------------------------------- build

def logical_to_adl_offset(n, fmt):
    """Side-major logical sector n -> .adl file offset (track-major,
    sides alternating). Single-side formats: side is always 0."""
    t, s = TRACKS[fmt], SIDES[fmt]
    per_side = t * SECTORS_PER_TRACK
    side = n // per_side
    within = n % per_side
    if side >= s:
        die(f"logical sector {n} needs side {side} but {fmt} is "
            f"{s}-sided")
    track, sector = divmod(within, SECTORS_PER_TRACK)
    if s == 1:
        return track * (SECTORS_PER_TRACK * SECTOR) + sector * SECTOR
    return (track * 2 + side) * (SECTORS_PER_TRACK * SECTOR) \
        + sector * SECTOR


def build(out_path, fmt, title, cycle, bootopt, boot_content, gw_out,
          file_specs, boot_file=None):
    if len(title) > MAX_TITLE:
        die(f"title exceeds {MAX_TITLE} characters")
    for ch in title:
        if not 0x20 <= ord(ch) <= 0x7E:
            die(f"title contains out-of-range character {ord(ch):#04x}")
    if boot_content is not None and boot_file is not None:
        die("--boot and --boot-file are mutually exclusive")

    files = []
    if boot_file is not None:
        # Binary-safe boot content (beebdisc 0008): verbatim file bytes,
        # same !Boot entry convention as --boot.
        with open(boot_file, "rb") as f:
            content = f.read()
        files.append({"name": "!Boot", "attrs": (1, 0, 1, 0, 0),  # R, L
                      "load": 0, "exec": 0xFFFFFFFF,
                      "length": len(content), "data": content})
    if boot_content is not None:
        content = (boot_content + "\r").encode("ascii")
        files.append({"name": "!Boot", "attrs": (1, 0, 1, 0, 0),  # R, L
                      "load": 0, "exec": 0xFFFFFFFF,
                      "length": len(content), "data": content})
    for spec in file_specs:
        name, load, exec_addr, path = parse_file_spec(spec)
        if name == "!Boot":
            die("'!Boot' is reserved for --boot (first entry)")
        with open(path, "rb") as f:
            data = f.read()
        files.append({"name": name, "attrs": (1, 0, 1, 0, 0),  # R, L
                      "load": load, "exec": exec_addr,
                      "length": len(data), "data": data})

    if len(files) > MAX_ENTRIES:
        die(f"{len(files)} files exceeds the {MAX_ENTRIES}-entry "
            f"catalogue limit")

    # Allocate data sectors contiguously from DATA_START (add order).
    total = FORMAT_SECTORS[fmt]
    next_sector = DATA_START
    for f in files:
        nsect = (f["length"] + SECTOR - 1) // SECTOR
        f["start"] = next_sector
        f["nsect"] = nsect
        next_sector += nsect
    if next_sector > total:
        # PLAN §6 discipline: failing interval + excess + contributors.
        biggest = max(files, key=lambda f: f["nsect"])
        die(f"disc full ({fmt} = {total} sectors) — allocation needs "
            f"sectors {DATA_START}..{next_sector - 1}; excess "
            f"{next_sector - total} sectors; largest contributor "
            f"'{biggest['name']}' ({biggest['nsect']} sectors)")

    # Catalogue order: alphabetical, case-insensitive (MasterWelcome
    # order verified empirically). Cycles: BCD(index+1).
    order = sorted(range(len(files)), key=lambda i: files[i]["name"].lower())
    entries = []
    for idx, i in enumerate(order):
        f = files[i]
        entries.append(pack_entry(f["name"], f["attrs"], f["load"],
                                  f["exec"], f["length"], f["start"],
                                  idx + 1))

    # Deterministic disc identifier from the logical spec (same input ->
    # same bytes; real ADFS rewrites it on every change).
    spec_hash = hashlib.sha256()
    spec_hash.update(fmt.encode())
    spec_hash.update(title.encode("ascii"))
    spec_hash.update(bytes([cycle & 0xFF, bootopt & 0xFF]))
    for f in files:
        spec_hash.update(f["name"].encode("ascii"))
        spec_hash.update(f["data"])
    disc_id = spec_hash.digest()[:2]

    # ---- logical image (track-major sides alternating, zero-filled)
    img = bytearray(total * SECTOR)

    # File data — PER SECTOR, never one contiguous slice: the .adl
    # container is track-major sides-alternating, so side-major logical
    # sectors are NOT contiguous in the container across track boundaries
    # (logical 15 -> adl 3840; logical 16 -> adl 8192; the 4096..8191 gap
    # is track 0's UPPER head). A slice write scattered a track-straddling
    # file's tail into that gap and the guest ADFS read zeros there
    # (M6-era owner-probe root cause: printf programs >16 sectors
    # emitted nothing on master128 two-stage ADFS; mkadfs read-back could
    # not see it — it verifies structure, not file bytes).
    for f in files:
        for i in range(f["nsect"]):
            off = logical_to_adl_offset(f["start"] + i, fmt)
            chunk = f["data"][i * SECTOR:(i + 1) * SECTOR]
            img[off:off + len(chunk)] = chunk

    # ---- root directory: logical sectors 2-6 (side-major numbering;
    # for L these live on side 0: (t*2+s)*4096 with t=0, s=0).
    root = bytearray(ROOT_SECTORS * SECTOR)
    root[0x000] = bcd(cycle)
    root[0x001:0x005] = b"Hugo"
    for n, e in enumerate(entries):
        root[0x005 + ENTRY_SIZE * n: 0x005 + ENTRY_SIZE * (n + 1)] = e
    root[0x4CB] = 0
    root[0x4CC:0x4D6] = b"$".ljust(10, b"\x00")
    root[0x4D6:0x4D9] = (2).to_bytes(3, "little")       # parent = itself
    t = title.encode("ascii")
    if len(t) < MAX_TITLE:
        root[0x4D9:0x4D9 + len(t) + 1] = t + b"\x0d"
    else:
        root[0x4D9:0x4EC] = t
    root[0x4FA] = bcd(cycle)
    root[0x4FB:0x4FF] = b"Hugo"
    root[0x4FF] = 0
    off = logical_to_adl_offset(2, fmt)
    img[off:off + len(root)] = root

    # ---- free-space map: one block [first_free, total - first_free]
    first_free = next_sector
    s0 = bytearray(SECTOR)
    s1 = bytearray(SECTOR)
    if first_free < total:
        size = total - first_free
        s0[0:3] = first_free.to_bytes(3, "little")
        s1[0:3] = size.to_bytes(3, "little")
        ptr = 3
    else:
        ptr = 0
    s0[0xFC:0xFF] = total.to_bytes(3, "little")
    s1[0xFB:0xFD] = disc_id
    s1[0xFD] = bootopt & 0xFF
    s1[0xFE] = ptr
    s0[0xFF] = carry_sum_checksum(s0)
    s1[0xFF] = carry_sum_checksum(s1)
    off = logical_to_adl_offset(0, fmt)
    img[off:off + SECTOR] = s0
    off = logical_to_adl_offset(1, fmt)
    img[off:off + SECTOR] = s1

    with open(out_path, "wb") as fh:
        fh.write(img)
    if gw_out:
        with open(gw_out, "wb") as fh:
            fh.write(img)

    print(f"wrote {out_path}: {fmt} format, {len(img)} bytes "
          f"({total} sectors), {len(entries)} catalogue entries, "
          f"boot option {bootopt}, first free sector {first_free}, "
          f"disc id {disc_id.hex()}")
    if gw_out:
        print(f"wrote {gw_out}: byte-identical gw acorn.adfs image "
              f"(gw 1.22 IMG layout == .adl)")
    for n, i in enumerate(order):
        f = files[i]
        print(f"  {f['name']:<10} load=0x{f['load']:08X} "
              f"exec=0x{f['exec']:08X} len={f['length']} "
              f"start=sect {f['start']} ({f['nsect']} sectors)")
    return 0


# ---------------------------------------------------------------- read

def read_image(path, fmt):
    """Independent structural read-back (verification side), separate
    from the build path — straight parse of the on-disk bytes."""
    with open(path, "rb") as fh:
        img = fh.read()
    total = FORMAT_SECTORS[fmt]
    problems = 0

    def fail(msg):
        nonlocal problems
        problems += 1
        print(f"  FAIL: {msg}")

    if len(img) != total * SECTOR:
        fail(f"image size {len(img)} != {fmt} {total * SECTOR}")
        print(f"READ VERDICT: FAIL ({problems} problems)")
        return 1

    def sect(n):
        off = logical_to_adl_offset(n, fmt)
        return img[off:off + SECTOR]

    s0, s1 = sect(0), sect(1)
    if carry_sum_checksum(s0) != s0[0xFF]:
        fail("sector 0 checksum")
    if carry_sum_checksum(s1) != s1[0xFF]:
        fail("sector 1 checksum")
    tot = int.from_bytes(s0[0xFC:0xFF], "little")
    if tot != total:
        fail(f"total sectors {tot} != {total}")
    nblocks = s1[0xFE] // 3
    if s1[0xFE] % 3:
        fail("free-list pointer not a multiple of 3")
    used = set()
    free_total = 0
    for i in range(nblocks):
        st = int.from_bytes(s0[3 * i:3 * i + 3], "little")
        sz = int.from_bytes(s1[3 * i:3 * i + 3], "little")
        if st + sz > total:
            fail(f"free block {i} [{st}+{sz}] beyond disc end")
        free_total += sz
        for s in range(st, st + sz):
            if s in used:
                fail(f"free block {i} overlaps another block at {s}")
            used.add(s)
    root = b"".join(sect(n) for n in range(2, 7))
    title = root[0x4D9:0x4EC].split(b"\x00")[0].rstrip(b"\x0d").decode(
        "ascii", "replace")
    print(f"  title={title!r} cycle=0x{sect(2)[0]:02X} "
          f"free blocks={nblocks} free sectors={free_total} "
          f"bootopt={s1[0xFD]} discid={s1[0xFB:0xFD].hex()}")

    if root[1:5] != b"Hugo" or root[0x4FB:0x4FF] != b"Hugo":
        fail("root directory identifier")
    nfiles = 0
    prev = None
    for n in range(MAX_ENTRIES):
        e = root[0x005 + ENTRY_SIZE * n: 0x005 + ENTRY_SIZE * (n + 1)]
        if not any(e):
            continue
        nf = name_field_decode(e[0:10])
        if nf is None:
            fail(f"entry {n}: undecodable name field")
            continue
        name, attrs = nf
        load = int.from_bytes(e[10:14], "little")
        exe = int.from_bytes(e[14:18], "little")
        ln = int.from_bytes(e[18:22], "little")
        st = int.from_bytes(e[22:25], "little")
        nfiles += 1
        print(f"  {nfiles:2}: {name:<10} attrs={attrs} load=0x{load:08X} "
              f"exec=0x{exe:08X} len={ln} start=sect {st}")
        if st == 0:
            fail(f"entry {n}: start sector 0 (impossible)")
        if prev is not None and name.lower() < prev.lower():
            fail(f"entry {n} '{name}' out of alphabetical order")
        prev = name
        if ln:
            for s in range(st, st + (ln + 255) // 256):
                if s >= total:
                    fail(f"entry {n} '{name}': data beyond disc end")
                if s in used:
                    fail(f"entry {n} '{name}': sector {s} in free list")
                used.add(s)
    if nfiles == 0:
        # A blank *FORMAT disc legitimately has an empty catalogue
        # (beebdisc 0008 blank discs); every other structural check above
        # still applies.
        print("  note: 0 catalogue entries — blank disc")
    if problems:
        print(f"READ VERDICT: FAIL ({problems} problems)")
        return 1
    print(f"READ VERDICT: OK — {nfiles} entries, sorted, checksums valid, "
          f"in range, non-overlapping")
    return 0


def name_field_decode(fb):
    """(name, attrs) or None. attrs = 'RWLE' letters present (dir='S')."""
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


# ---------------------------------------------------------------- phys

def skew_inverse(skew):
    for k in range(1, 16):
        if (skew * k) % 16 == 1:
            return k
    die(f"skew {skew} is not invertible mod 16")


def physical_track(img, fmt, track, side, skew):
    """ARM track-layout physical bytes for one track (the `phys` output).
    Sector order: physical slot k holds logical sector
    (k * skew^-1) mod 16 — gw sec_map stride semantics."""
    inv = skew_inverse(skew)
    out = bytearray(PHYS_GAP1)
    for slot in range(SECTORS_PER_TRACK):
        logical = (slot * inv) % SECTORS_PER_TRACK
        # Logical sector numbering is side-major; physical track data is
        # the logical sector within this track/side.
        n = side * TRACKS[fmt] * SECTORS_PER_TRACK \
            + track * SECTORS_PER_TRACK + logical
        off = logical_to_adl_offset(n, fmt)
        data = img[off:off + SECTOR]
        idbody = bytes([track, side, logical, SIZE_CODE_256])
        out += PHYS_PLL + PHYS_SYNC
        out += bytes([IDAM_MARK]) + idbody \
            + crc16_ccitt_false(idbody).to_bytes(2, "big")
        out += PHYS_GAP2
        out += PHYS_PLL + PHYS_SYNC + bytes([DAM_MARK]) + data \
            + crc16_ccitt_false(data).to_bytes(2, "big")
        out += PHYS_GAP3
    used = len(out)
    if used > PHYS_TRACK_BYTES:
        die(f"physical track {used} B exceeds {PHYS_TRACK_BYTES} B/rev")
    out += bytes([PHYS_GAPBYTE]) * (PHYS_TRACK_BYTES - used)
    return bytes(out)


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    cmd = sys.argv[1]
    if cmd == "build":
        out = None
        fmt = "L"
        title = "BEEBCC"
        cycle = 1
        bootopt = 3
        boot = None
        boot_file = None
        gw_out = None
        rest = []
        args = sys.argv[2:]
        i = 0
        while i < len(args):
            a = args[i]
            if a == "-o":
                out = args[i + 1]; i += 2
            elif a == "-f":
                fmt = args[i + 1].upper(); i += 2
            elif a == "-t":
                title = args[i + 1]; i += 2
            elif a == "-c":
                cycle = int(args[i + 1], 0); i += 2
            elif a == "--bootopt":
                bootopt = int(args[i + 1], 0); i += 2
            elif a == "--boot":
                boot = args[i + 1]; i += 2
            elif a == "--boot-file":
                boot_file = args[i + 1]; i += 2
            elif a == "--gw-out":
                gw_out = args[i + 1]; i += 2
            elif a.startswith("-"):
                die(f"unknown option '{a}'")
            else:
                rest.append(a); i += 1
        if fmt not in TRACKS:
            die(f"format '{fmt}' not one of S/M/L")
        if out is None:
            die("-o OUT.adl required")
        return build(out, fmt, title, cycle, bootopt, boot, gw_out, rest,
                     boot_file=boot_file)
    if cmd == "read":
        if len(sys.argv) != 5 or sys.argv[3] != "-f":
            raise SystemExit("usage: mkadfs.py read IMAGE -f S|M|L")
        fmt = sys.argv[4].upper()
        if fmt not in TRACKS:
            die(f"format '{fmt}' not one of S/M/L")
        return read_image(sys.argv[2], fmt)
    if cmd == "phys":
        if len(sys.argv) < 4:
            raise SystemExit("usage: mkadfs.py phys IMAGE --track N "
                             "[--side S] [--skew N]")
        img_path = sys.argv[2]
        track = side = None
        skew = DEFAULT_SKEW
        args = sys.argv[3:]
        i = 0
        while i < len(args):
            a = args[i]
            if a == "--track":
                track = int(args[i + 1], 0); i += 2
            elif a == "--side":
                side = int(args[i + 1], 0); i += 2
            elif a == "--skew":
                skew = int(args[i + 1], 0); i += 2
            else:
                die(f"unknown option '{a}'")
        if track is None:
            die("--track required")
        if side is None:
            die("--side required")
        with open(img_path, "rb") as fh:
            img = fh.read()
        sys.stdout.buffer.write(physical_track(img, "L", track, side, skew))
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
