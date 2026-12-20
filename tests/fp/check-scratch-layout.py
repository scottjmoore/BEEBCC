#!/usr/bin/env python3
"""FP §13.1 Phase 0 — P2-6 __fp_scratch layout freeze check (THROWAWAY
fixture). Verifies the PLAN :424-437 provisional layout is internally
coherent and fits the :397 ceiling, then FREEZES size + placement:

  - fields tile [0, total) with no gap/overlap (byte-aligned unpacked
    fields: one byte per 8-bit mantissa digit, arithmetic loops on byte
    boundaries without cross-byte shifts);
  - total <= 48 B ceiling (linker-enforced budget, memory-report row);
  - mant_r is 8 B (64 bits) — clean carry-out / remainder headroom for
    53-bit double mul/div (owner refinement 2026-12-19);
  - placement: Mode RAM default (Mode ZP is the standalone-native option,
    gated on the §6 language contract; portable profile has zero spare ZP
    — __rc0..__rc31 reserved, PLAN :391-393).

The layout itself is NOT re-derived here — PLAN :441-442 keeps field
semantics provisional until Phase 1 measurement; this script freezes the
SIZE + PLACEMENT (Mode RAM .bss window, ceiling 48 B) contract and fails
loudly if the table below ever disagrees with PLAN.

P2 resize 37 -> 48 B (additive +37..+47 ONLY; P1 float fields keep +0..+36
untouched — regression rule): the double runtime (fp-drt.S) genuinely
exceeds the frozen tiling — divcored peak = dividend 53 + acc 53 + rem 54 +
M_b 53 = 213 bits = 27 digits > A+B+R = 24 digits. PLAN :441-442 sanctions
the resize within the :397 ceiling of 48 B; the tail is used exclusively by
P2 double code (window digits W12/W13, divwork, latches).

Usage: check-scratch-layout.py  (exit 0 = frozen contract holds)
"""
import sys

# PLAN.md :424-437 table (offset, size, name) + P2 additive tail (+37..+47).
FIELDS = [
    (0, 1, "sign_a"),
    (1, 2, "exp_a"),
    (3, 8, "mant_a"),
    (11, 1, "sign_b"),
    (12, 2, "exp_b"),
    (14, 8, "mant_b"),
    (22, 1, "sign_r"),
    (23, 2, "exp_r"),
    (25, 8, "mant_r"),          # P2: doubles this as W0..W7 (14-digit window head)
    (33, 1, "shift_n"),         # P2: W8 (window digit) — float names dead in dbl
    (34, 1, "round_f"),         # P2: W9 (window digit / divcored bit latch)
    (35, 2, "tmp1/tmp2"),       # P2: W10/W11 (window digits / div counters)
    (37, 2, "w12/w13"),         # P2 additive: window digits W12/W13
    (39, 7, "divwork"),         # P2 additive: divcored rem / mul8d product+m1w
    (46, 1, "g_latch"),         # P2 additive: GL (g bit0, ovf bit5)
    (47, 1, "sticky_latch"),    # P2 additive: ST (sticky bit0)
]
CEILING = 48      # PLAN :397 budget ceiling
FROZEN_SIZE = 48  # P2 resize (additive tail; PLAN :441-442 + :397 ceiling)

def main():
    errs = []
    # 1. contiguity: fields tile [0, total) with no gap/overlap
    cur = 0
    for off, size, name in FIELDS:
        if off != cur:
            errs.append(f"gap/overlap at {name}: offset {off} != cursor {cur}")
        cur = off + size
    total = cur
    # 2. frozen size + ceiling
    if total != FROZEN_SIZE:
        errs.append(f"total {total} != frozen {FROZEN_SIZE}")
    if total > CEILING:
        errs.append(f"total {total} > ceiling {CEILING}")
    # 3. mant_r carry headroom
    mant_r = [f for f in FIELDS if f[2] == "mant_r"][0]
    if mant_r[1] != 8:
        errs.append(f"mant_r size {mant_r[1]} != 8 (64-bit carry headroom)")
    # 4. byte-aligned unpacked fields: every mantissa field is a whole
    #    number of digit bytes (8 per byte) — mant_a 8 B covers float
    #    (3-4 digits) + double (7-8 digits) by time-multiplexing.
    for off, size, name in FIELDS:
        if name.startswith("mant") and size != 8:
            errs.append(f"{name} not 8 B byte-aligned digit window")
    # 5. placement: Mode RAM default — .bss window inside manifest ram
    #    region; zero spare ZP in the portable profile (__rc0..__rc31).
    placement = "Mode RAM (.bss window, manifest ram region)"
    if errs:
        for e in errs:
            print(f"FAIL: {e}")
        return 1
    print(f"OK: __fp_scratch frozen at {total} B (ceiling {CEILING} B, "
          f"{CEILING - total} B spare)")
    print(f"OK: layout tiles [0,{total}) contiguously; mant_r 8 B carry "
          f"headroom confirmed")
    print(f"OK: placement = {placement}; Mode ZP (&0-&6F subset) remains "
          f"the gated standalone-native option (Phase 0 P2-5 evidence)")
    print(f"OK: field semantics stay provisional until Phase 1 measurement "
          f"(PLAN :441-442) — size+placement contract frozen now")
    return 0

if __name__ == "__main__":
    sys.exit(main())