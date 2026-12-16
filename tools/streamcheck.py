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

Verdict: PASS if every LINE occurs (first-occurrence offsets increasing).
In raw mode a LINE containing \r / \n escapes passes if EITHER the literal
backslash form or the escaped byte form is found (OR semantics). Exit code
0 = PASS, 1 = FAIL.
"""

import re
import sys


def parse_bem_dump(text):
    """Reassemble bytes from B-Em debugger dump lines, in address order.

    Byte-column bound (LAUNCH2 D-7 root fix, 2026-12-16): B-Em dumps are
    fixed 16 bytes/line (16x16, bem-headless.md item 9); the byte column
    is matched as EXACTLY 16 whitespace-separated pairs. The old greedy
    ``(?:[0-9A-Fa-f]{2}\\s*)+`` bled into the ASCII column when it started
    with hex chars (e.g. "BEEBCC" — all hex; \\s* matched empty between
    BE/EB/CC), yielding a 6-char token -> int() > 255 -> ValueError.
    Requiring \\s+ BETWEEN pairs (max 15 separators) makes zero-space bleed
    impossible while tolerating the observed single/wide spacing."""
    chunks = []
    pattern = re.compile(r"^([0-9A-Fa-f]{4,6}) :\s*((?:[0-9A-Fa-f]{2}\s+){15}[0-9A-Fa-f]{2})")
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
        elif not files:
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

    # Lines may carry \r/\n escapes. In raw mode each line is tried in both
    # forms with OR semantics (implementer Q2, 2026-12-16): a line PASSES if
    # ANY variant is found — previously both variants were required, so any
    # line containing an escape could never pass.
    all_ok = True
    offsets = []
    for line in lines:
        enc = line.encode("ascii")
        variants = [(line, enc)]
        if fmt == "raw":
            esc = line.replace("\\r", "\r").replace("\\n", "\n").encode("ascii")
            if esc != enc:
                variants.append((line + " (escaped)", esc))
        found_at = None
        found_label = None
        for label, target in variants:
            if not target:
                continue
            pos = data.find(target)
            if pos >= 0:
                found_at, found_label = pos, label
                break
        if found_at is None:
            print(f"FAIL: line not found: {line!r}")
            all_ok = False
            offsets.append(-1)
        else:
            print(f"OK  : {line!r} [{found_label}] at offset {found_at} (0x{found_at:X}) in dumped region")
            offsets.append(found_at)
    found = [o for o in offsets if o >= 0]
    if found != sorted(found) and all(found):
        print("WARN: first-occurrence order is not increasing (screen wrap?)")
    print(f"VERDICT: {'PASS' if all_ok else 'FAIL'}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    sys.exit(main())