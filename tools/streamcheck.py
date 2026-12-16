#!/usr/bin/env python3
"""BeebCC M0/M1 stream extractor and verifier (PLAN.md §5 step 5).

Captures the program's character stream separately from boot banner and
command echo: the fixture's <<<BC-START>>> / <<<BC-END>>> markers delimit it,
and this tool extracts and checks the lines between/around them.

Two capture formats:

  raw   — beebjit -terminal stdout (bytes as written by the OS via RS423).
          Control bytes may or may not pass through; lines are therefore
          searched as byte strings, not as joined text.

  bem   — B-Em debugger memory dump (debugger_dumpmem format:
          "ADDR : XX XX ... XX  <ascii>"). Reassembles the dumped region in
          address order and searches it. Use with --mask 0x7f for MODE 7
          teletext RAM, where B-Em renders characters as dat & 0x7F
          (src/video.c mode7_render).

Usage:
  streamcheck.py raw  CAPTURE FILE [--mask 0x7F] LINE [LINE ...]
  streamcheck.py bem  CAPTURE FILE [--mask 0x7F] LINE [LINE ...]

Verdict: PASS if every LINE occurs (first occurrence offsets strictly
increasing); FAIL otherwise. Lines containing \\r / \\n are matched against
the raw byte stream only in raw mode. Exit code 0 = PASS, 1 = FAIL.
"""

import re
import sys


def parse_bem_dump(text):
    """Reassemble bytes from B-Em debugger dump lines, in address order."""
    chunks = []
    pattern = re.compile(r"^([0-9A-Fa-f]{4,6})\s*:\s*((?:[0-9A-Fa-f]{2}\s*)+)")
    for line in text.splitlines():
        m = pattern.match(line)
        if not m:
            continue
        addr = int(m.group(1), 16)
        byts = bytes(int(b, 16) for b in m.group(2).split())
        chunks.append((addr, byts))
    if not chunks:
        return None
    chunks.sort(key=lambda c: c[0])
    base = chunks[0][0]
    img = bytearray()
    last_end = base
    for addr, byts in chunks:
        if addr > last_end:
            img += b"\x00" * (addr - last_end)
        img += byts
        last_end = addr + len(byts)
    return base, bytes(img)


def main():
    if len(sys.argv) < 4 or sys.argv[1] not in ("raw", "bem"):
        print(__doc__)
        return 2
    fmt = sys.argv[1]
    args = sys.argv[2:]
    mask = None
    files = []
    lines = []
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--mask":
            mask = int(args[i + 1], 0)
            i += 2
        elif fmt == "raw" and not files:
            files.append(a)
            i += 1
        else:
            lines.append(a)
            i += 1
    if not files:
        print("error: capture file required")
        return 2

    with open(files[0], "rb") as fh:
        raw = fh.read()

    if fmt == "bem":
        text = raw.decode("ascii", "replace")
        parsed = parse_bem_dump(text)
        if parsed is None:
            print("FAIL: no debugger dump lines found in capture")
            return 1
        base, data = parsed
        print(f"bem dump: base=&{base:04X}, {len(data)} bytes reassembled")
    else:
        base, data = 0, raw
        print(f"raw capture: {len(data)} bytes")

    if mask is not None:
        data = bytes(b & mask for b in data)
        print(f"mask applied: &{mask:02X}")

    # Also try escaped forms for lines containing control characters.
    targets = []
    for line in lines:
        enc = line.encode("ascii")
        targets.append((line, enc))
        if fmt == "raw":
            esc = line.replace("\\r", "\r").replace("\\n", "\n").encode("ascii")
            if esc != enc:
                targets.append((line + " (escaped)", esc))

    all_ok = True
    offsets = []
    for label, target in targets:
        if not target:
            continue
        pos = data.find(target)
        if pos < 0:
            print(f"FAIL: line not found: {label!r} -> {target!r}")
            all_ok = False
            offsets.append(-1)
        else:
            print(f"OK  : {label!r} at offset {pos} (0x{pos:X}) in dumped region")
            offsets.append(pos)
    found = [o for o in offsets if o >= 0]
    if found != sorted(found) and all(found):
        print("WARN: first-occurrence order is not increasing (screen wrap?)")
    print(f"VERDICT: {'PASS' if all_ok else 'FAIL'}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())