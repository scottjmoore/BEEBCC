#!/usr/bin/env python3
"""M5-4 physical-track conformance checker (tests/m5/adfs).

Independent structural check of tools/mkadfs.py `phys` output against the
ARM track-layout table (references/Master_Reference_Manual.txt ~:6200-6240):
GAP1 4E x60; per sector in physical order: IDAM (00x12 F5x3 FE track head
sector 01 CRC16-CCITT-false BE), GAP2 4E x22, DAM (00x12 F5x3 FB data
CRC16 BE), GAP3 4E x43; GAP4 4E to TRACK_BYTES (6250 = 250 kbit/s / 16
bits-per-byte at 300 rpm). Physical slot k holds logical sector
(k * skew^-1) mod 16 (gw sec_map stride = ARM "offset by 7"; skew 9 =
Master 128 per ARM :8265).

Usage: phys_check.py TRACKFILE SKEW [TRACK] [SIDE] [ADL IMAGE]
  With ADL IMAGE, DAM data is compared against the image's logical
  sector content (data fidelity), not just CRC.
"""
import sys


def crc16(d):
    c = 0
    for b in d:
        c ^= b << 8
        for _ in range(8):
            c = ((c << 1) ^ 0x1021) & 0xFFFF if c & 0x8000 else (c << 1) & 0xFFFF
    return c


def main():
    path, skew = sys.argv[1], int(sys.argv[2])
    track = int(sys.argv[3], 0) if len(sys.argv) > 3 else 0
    side = int(sys.argv[4], 0) if len(sys.argv) > 4 else 0
    img = open(sys.argv[5], "rb").read() if len(sys.argv) > 5 else None
    t = open(path, "rb").read()
    problems = 0

    def fail(msg):
        nonlocal problems
        problems += 1
        print(f"  FAIL: {msg}")

    inv = None
    for k in range(1, 16):
        if (skew * k) % 16 == 1:
            inv = k
    if inv is None:
        print(f"FAIL: skew {skew} not invertible mod 16")
        return 1
    if len(t) != 6250:
        fail(f"track length {len(t)} != 6250")
    if t[0:60] != b"\x4e" * 60:
        fail("GAP1 not 4E x 60")
    pos = 60
    for slot in range(16):
        logical = (slot * inv) % 16
        idam = t[pos:pos + 22]
        if idam[0:15] != b"\x00" * 12 + b"\xf5" * 3:
            fail(f"slot {slot}: IDAM PLL/sync")
        if idam[15] != 0xFE:
            fail(f"slot {slot}: IDAM mark {idam[15]:#04x} != FE")
        tr, hd, sec, sz = idam[16], idam[17], idam[18], idam[19]
        if (tr, hd, sec, sz) != (track, side, logical, 1):
            fail(f"slot {slot}: IDAM fields {(tr, hd, sec, sz)} != "
                 f"{(track, side, logical, 1)}")
        if int.from_bytes(idam[20:22], "big") != crc16(bytes([tr, hd, sec, sz])):
            fail(f"slot {slot}: IDAM CRC")
        pos += 22
        if t[pos:pos + 22] != b"\x4e" * 22:
            fail(f"slot {slot}: GAP2 not 4E x 22")
        pos += 22
        dam = t[pos:pos + 274]
        if dam[0:15] != b"\x00" * 12 + b"\xf5" * 3 or dam[15] != 0xFB:
            fail(f"slot {slot}: DAM PLL/sync/mark")
        data = dam[16:272]
        if int.from_bytes(dam[272:274], "big") != crc16(data):
            fail(f"slot {slot}: DAM CRC")
        if img is not None:
            per_side = 80 * 16
            n = side * per_side + track * 16 + logical
            off = (track * 2 + side) * 4096 + (n % 16) * 256
            # side-major logical -> track-major file offset:
            w = n % per_side
            tk, sc = divmod(w, 16)
            off = (tk * 2 + side) * 4096 + sc * 256
            if data != img[off:off + 256]:
                fail(f"slot {slot}: DAM data != logical sector {n}")
        pos += 274
        if t[pos:pos + 43] != b"\x4e" * 43:
            fail(f"slot {slot}: GAP3 not 4E x 43")
        pos += 43
    if t[pos:] != b"\x4e" * (6250 - pos):
        fail("GAP4 not 4E to end")
    if problems:
        print(f"PHYS VERDICT: FAIL ({problems} problems)")
        return 1
    print(f"PHYS VERDICT: OK — ARM table conformance, skew={skew} "
          f"(slot k holds logical {inv}k mod 16)"
          + (", data fidelity checked" if img else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
