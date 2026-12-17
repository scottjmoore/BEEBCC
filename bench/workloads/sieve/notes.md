# sieve — bench notes (M6-2, PLAN §10 arithmetic group)

## What is measured
Eratosthenes sieve over a 2048-byte flag array (bss, zeroed at startup by
.init.200 — OUTSIDE the window). Window = SIEVE-BEGIN → SIEVE-DONE: pure
main-RAM computation. Boot, disc I/O, bss zeroing, and checksum output are
excluded (D3). No host input, no randomness — fully deterministic fixture.

## Input / parameter
WB_N=2048 (meta WB_DEFS -DWB_N=2048). flags[2048] uint8 in main RAM.

## Results (cycles/result denominator)
results = count of primes found in [2, 2047] = 309 (oracle cross-checked
against independent trial division; π(2048)=309).

## Checksum
Wrapping uint16 sum of the primes found; expected 0x6998 (oracle
expected-gen.py, explicit & 0xFFFF — no host-width promotion). Emitted
OUTSIDE the bracket (D3), token SIEVE-CK= (WB_CK_PREFIX).

## Widths (PLAN §9)
uint16 loop vars/accumulator (native 6502 width, explicit casts); uint8 flags.
Marking guarded p < 256 so p*p <= 65025 (no uint16 wrap); m + p < N + p < 4096.

## Variance sources (labelled, D3)
- Measured cycles are MACHINE cycles from beebjit -cycles bisection (cycle-
  accurate; deterministic code → expect spread 0, as probe baseline showed).
- Branch direction (flags[p] test) and page crossings (array spans multiple
  pages; crossing adds +1 cycle per access) affect ABSOLUTE cost but are
  deterministic for a fixed binary — they are workload properties, not noise.
- I/O wait states: NONE inside the window (OSWRCH only outside the bracket).
- Interrupts: none bench-generated; MOS default state (recorded policy).
- ESTIMATED instruction cost: WB_CYCLES_EST=0 — NOT derived for M6-2 (honest;
  disassembly counting is M6-4 work). Estimated vs measured are never mixed.

## Baseline comparison
M6-1 probe baseline is -O0; this group is -O2 (meta WB_OPT). Like-for-like -O
comparison is M6-4's matrix — do NOT compare sieve (-O2) against probe (-O0)
as an optimisation delta. Baseline for the §10 5% policy here = first
repeat-3 measurement of this workload itself (deterministic → delta 0 unless
a code change lands).

## Adapters
- beebjit (primary): cycle surface AVAILABLE (marker bisection). Gate run
  expected rc=139 (D1 carryover: &FEE2 exit segfault, beebjit 0.9.8) → marker-
  only validation carries; PARTIAL row, recorded.
- B-Em (secondary): stdin/exec fix verified on probe (rc=0, breakpoint fired).
  Headless checksum capture UNAVAILABLE (sysacia tx → NULL fp, GUI-only path,
  src/sysacia.c) — execution verified via &FEE2 breakpoint; no B-Em cycle
  numbers reported (honest UNAVAILABLE).
