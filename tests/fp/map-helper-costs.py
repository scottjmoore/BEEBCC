#!/usr/bin/env python3
"""FP §13.1 Phase 0 — P1-3 remainder: per-helper in-image cost from linker
maps (THROWAWAY measurement tool). Parses the cost-*.map files produced by
tests/fp/run-phase0.sh and reports the in-image section size of every FP
helper symbol, per phase probe and -O level.

Two attribution forms in the map (both seen in build/fp-phase0/*.map):
  bitcode (C) members:  "<addr> <addr> <size> 1 <img>.lto.o:(.text.__sym)"
  asm members:          "<addr> <addr> <size> 1 <lib>.a(<mem>.obj):(.text.__sym)"
Merged sections (several symbols sharing one section, e.g. __lesf2/__ltsf2)
appear as repeated bare symbol lines under one section line; the section is
counted ONCE and the sharing symbols are listed.

Usage: map-helper-costs.py <build/fp-phase0 dir>
"""
import os
import re
import sys

SECT = re.compile(
    r"^\s*([0-9a-f]+)\s+([0-9a-f]+)\s+([0-9a-f]+)\s+1\s+(\S+)$")
BARE = re.compile(r"^\s*[0-9a-f]+\s+[0-9a-f]+\s+[0-9a-f]+\s+1\s+(__\S+)$")


def is_helper(sym):
    s = sym
    if s.startswith("__add") or s.startswith("__sub") or s.startswith("__mul") \
            or s.startswith("__div"):
        return s.endswith("sf3") or s.endswith("df3")
    for p in ("__eq", "__ne", "__lt", "__le", "__gt", "__ge", "__unord", "__cmp"):
        if s.startswith(p):
            return s.endswith("sf2") or s.endswith("df2")
    for p in ("__float", "__fix"):
        if s.startswith(p):
            return True
    return s in ("__extendsfdf2", "__truncdfsf2", "__negsf2", "__negdf2") \
        or s.startswith("__fe_")


def parse_map(path):
    """-> list of [addr, size, path, [syms]] for FP-helper sections.

    Handles both map forms:
      - bitcode: section line carries ".text.__sym"; the symbol is known
        immediately.
      - asm member: section line carries plain "(.text)"; the symbol name
        appears on the following bare symbol line(s).
    A section with no FP-helper symbol on its bare lines is dropped.
    """
    out = []
    pend = None  # [addr, size, path, syms] awaiting bare symbol lines
    with open(path) as f:
        for line in f:
            m = SECT.match(line)
            if m and "/" in m.group(4):  # bare symbol lines also match SECT
                addr, size, fpath = m.group(1), m.group(3), m.group(4)
                if pend is not None and pend[3]:
                    out.append(pend)
                sm = re.search(r"\.text\.(__[A-Za-z0-9_]+)", fpath)
                if sm and is_helper(sm.group(1)):
                    pend = [addr, size, fpath, [sm.group(1)]]
                elif fpath.endswith("(.text)"):
                    pend = [addr, size, fpath, []]  # asm member; syms from bare lines
                else:
                    pend = None
                continue
            b = BARE.match(line)
            if b and pend is not None:
                sym = b.group(1)
                if is_helper(sym) and sym not in pend[3]:
                    pend[3].append(sym)
    if pend is not None and pend[3]:
        out.append(pend)
    return out


def main():
    d = sys.argv[1] if len(sys.argv) > 1 else "build/fp-phase0"
    maps = sorted(f for f in os.listdir(d)
                  if f.startswith("cost-") and f.endswith(".map"))
    grand = {}
    for mp in maps:
        path = os.path.join(d, mp)
        rows = parse_map(path)
        if not rows:
            continue
        print(f"== {mp[:-4]}")
        tot = 0
        for addr, size, fpath, syms in rows:
            n = int(size, 16)
            tot += n
            member = fpath.split("/")[-1]
            print(f"   {n:6d} B  &{addr}  {member}  [{', '.join(syms)}]")
        print(f"   total helper bytes in image: {tot}")
        grand[mp[:-4]] = tot
    if grand:
        print("== summary (helper bytes per probe)")
        for k in sorted(grand):
            print(f"   {k}: {grand[k]}")


if __name__ == "__main__":
    main()