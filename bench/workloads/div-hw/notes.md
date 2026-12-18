# div-hw — bench notes (M6-4b, D9 scaled hardware-timing variant, row 8)

## What is measured
div (bench/workloads/div) scaled x100: WB_ITER=20000 (vs 200). SAME
algorithm, widths, fixture pattern (a = 37*i + 11 uint16 wrapping,
b = i+1, q = a/b, r = a%b, wrapping uint16 sum of q+r). Window =
DIVHW-BEGIN → DIVHW-DONE. Boot/I/O/output excluded (D3).

## Why scaled (§10 "hardware timing to check representative emulator
results"; docs/m6-plan.md D9)
div at WB_ITER=200 measures 199,999 cyc (~1000.0 cyc/div) — too short to
stopwatch reliably. x100 → ~20M-cycle window ≈ 20 s at the nominal 1 MHz:
stopwatch-able on a real Master 128.

## Emulator-side measurement (beebjit, -O2, REPEATS=1) — MEASURED
window = 9,712,001 cyc (485.6 cyc/div); C(begin)=1,795,998; C(done)=11,507,999;
spread 0 (1 run); CK A64F 1/1 (oracle expected-gen.py); FITS footprint 2,751 B;
loaded 702 B; evidence /tmp/opencode/beebcc-check/m6-4b-divhw/m6-div-hw-1.
Deviation from the x100-linear expectation (~20M): per-iter cost drops
1000.0 -> 485.6 at trip 20,000 because the -O2 LTO loop lowering differs
(single high-byte exit `cpy #$4e` vs div@200's `cmp #$1c`+`cpy #$f3`
double-counter) — recorded in the report §8/§9, expectation corrected to
the MEASURED window (~9.7 s at 1 MHz).
Budget note: b = i+1 exceeds 255 for i >= 255 → the 16-bit-divisor path is
exercised in later iterations (recorded, deterministic for the fixture).

## OWNER PROCEDURE (real Master 128, LDR — D10-proven loader path)
1. Build:  sh bench/run-bench.sh div-hw   (or the driver directly:
   python3 driver/beebcc.py -mtarget=model-b -mmode=7 -O2 -DWB_ITER=20000
   bench/workloads/div-hw/div-hw.c -o div-hw.bin; package with tools/mkssd.py).
2. Copy the disc image to real hardware via the owner's proven LDR route.
3. Boot, *RUN DIVHW. The program prints DIVHW-BEGIN, then after the loop
   DIVHW-DONE and DIVHW-CK=<hex4> to screen.
4. START the stopwatch at DIVHW-BEGIN appearing; STOP at DIVHW-DONE
   appearing (markers are on screen — bracketed section = the loop only;
   startup and checksum emission are outside the bracket, D3).
5. Report wall seconds. Sanity check: window_cycles / wall_seconds must land
   in the 0.9–1.1 MHz band (Model B nominal); record the measured rate.
   The Master 128 clock rate is RECORDED AS OBSERVED, not assumed.
6. Expected ~20 s +/- (per the measured emulator window above; if the
   emulator window differs from 20.0M, scale the expectation accordingly).
7. Checksum: the on-screen DIVHW-CK must equal the oracle value (A64F for
   -O2; recompute per variant if the flags change) — wrong CK = reject.
Owner declines/unavailable → row 8 recorded UNAVAILABLE honestly (§9:
unavailable ≠ pass); M6 close proceeds on emulator evidence.

## Variance sources (labelled, D3)
- Emulator: measured machine cycles (beebjit, deterministic → spread 0).
- Hardware: stopwatch reaction (~0.1-0.3 s on ~20 s → ~1% — within the
  sanity band); CRT refresh/VSync not in the loop; no interrupts generated
  (as MOS leaves them); RS423 output outside the bracket.
- Branch direction: divide-helper internal branches are data-dependent but
  deterministic for the fixed fixture. Page crossings: negligible.