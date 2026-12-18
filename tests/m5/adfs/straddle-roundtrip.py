#!/usr/bin/env python3
"""M6-era ADFS regression — track-straddling file round-trip (host, no emulator).

Root cause fixture: mkadfs build() used to write each file's data as ONE
contiguous slice from logical_to_adl_offset(start). The .adl container is
TRACK-MAJOR SIDES-ALTERNATING (physical (track, head) at
(track*2+head)*4096 + sector*256), while ADFS logical sector numbering is
SIDE-MAJOR (Yellow Pig; guest mapping re-implemented independently below).
The two agree only WITHIN a track (16 sectors): logical 15 -> adl 3840,
logical 16 -> adl 8192 — the 4096..8191 gap is track 0's UPPER head. A file
straddling a track boundary had its tail written into that gap; the guest
ADFS read zeros (M6 owner-probe: printf programs >16 sectors emitted
nothing on master128 two-stage ADFS; the mkadfs read-back could not see it
— structure-only verification).

This fixture builds a disc with a track-straddling file + a within-track
control file, then reads every file byte back at the GUEST-visible location
and compares. It fails on the pre-fix builder and passes on the fixed one.

Usage: straddle-roundtrip.py [BUILDER_DIR]   (default: repo tools/)
Exit: 0 PASS, 1 FAIL.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
BUILDER = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "tools")
sys.path.insert(0, BUILDER)
import mkadfs  # noqa: E402

SECTOR = 256


def guest_offset(n, fmt):
    """GUEST-VISIBLE mapping (independent oracle — do NOT import mkadfs's):
    side-major logical sector -> .adl container offset (track-major, sides
    alternating). L format: side 0 = logical 0..1279, side 1 = 1280..2559;
    within a side: track = within//16, sector = within%16; container
    physical track index = track*2 + side."""
    tracks = {"S": 40, "M": 80, "L": 80}[fmt]
    sides = {"S": 1, "M": 1, "L": 2}[fmt]
    per_side = tracks * 16
    side = n // per_side
    within = n % per_side
    if side >= sides:
        raise ValueError(f"logical {n} needs side {side} of {sides}")
    track, sector = divmod(within, 16)
    if sides == 1:
        return track * (16 * SECTOR) + sector * SECTOR
    return (track * 2 + side) * (16 * SECTOR) + sector * SECTOR


def main():
    problems = 0
    out = "/tmp/opencode/beebcc-check/m6-straddle-roundtrip.adl"
    os.makedirs(os.path.dirname(out), exist_ok=True)

    # STR: 20 sectors from DATA_START 7 -> logical 7..26, STRADDLES the
    # track-0/track-1 boundary at 16. CTRL: within-track control (4 sect).
    straddler = bytes((i * 7 + 3) & 0xFF for i in range(20 * SECTOR))
    ctrl = bytes((i * 11 + 5) & 0xFF for i in range(4 * SECTOR))
    sp = "/tmp/opencode/beebcc-check/m6-straddle.bin"
    cp = "/tmp/opencode/beebcc-check/m6-straddle-ctrl.bin"
    open(sp, "wb").write(straddler)
    open(cp, "wb").write(ctrl)
    mkadfs.build(out, "L", "BEEBCC", 1, 3, None, None,
                 # M6-E00: master128 contract base (manifest load.base;
                 # synthetic payloads never execute — metadata only).
                 [f"STR:0xE00:0xE00:{sp}", f"CTRL:0xE00:0xE00:{cp}"])
    img = open(out, "rb").read()

    # Allocation order: STR first (sect 7..26), then CTRL (sect 27..30).
    for name, start, data in (("STR", 7, straddler), ("CTRL", 27, ctrl)):
        nsect = (len(data) + SECTOR - 1) // SECTOR
        for i in range(nsect):
            off = guest_offset(start + i, "L")
            chunk = data[i * SECTOR:(i + 1) * SECTOR]
            got = img[off:off + len(chunk)]
            if got != chunk:
                problems += 1
                print(f"  FAIL: {name} file-sector {i} (logical {start + i})"
                      f" -> adl {off}: mismatch")
    # Explicit straddle proof: logical 15 and 16 are NOT container-contiguous
    # (the track-boundary gap IS the bug class — if they were adjacent, the
    # fixture would not exercise it).
    if guest_offset(16, "L") - guest_offset(15, "L") == SECTOR:
        problems += 1
        print("  FAIL: oracle mapping shows NO track-boundary gap — "
              "fixture would not exercise the straddle")
    print(f"READ VERDICT: {'FAIL' if problems else 'OK'} — "
          f"{problems} problem(s); straddler STR 20 sect (7..26) + CTRL 4 sect")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
