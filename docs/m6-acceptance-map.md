# M6 Acceptance Map — Performance (fill per dispatch; evidence-not-claims)

Close gate: every row CLOSED with recorded evidence (or explicitly
PARTIAL/OPEN with reason). §9 discipline: timeout/crash/missing =
FAILED; skipped ≠ pass; unavailable ≠ pass; PARTIALs recorded.
Exit evidence (PLAN §8): byte, cycle and stack reports for each
benchmark; correctness suite passes after every change.

| # | Deliverable | Evidence (fill per dispatch) | Status |
|---|---|---|---|
| 1 | bench/ harness: repeatable measurement protocol (inputs/checksum/alignment/timing boundaries/interrupt policy/emulator settings), cycle adapters (beebjit setarch -R + trio + -test-map; B-Em secondary), noise floor measured, report format | M6-1/M6-1b (0aed7bb): protocol DONE (bench/README.md, D3 fields complete); runner DONE (4 bugs fixed; bisection ±1-exact markers); probe DONE (CK=1356 5/5); beebjit adapter DONE (setarch -R + trio + -no-log-stdout MANDATORY; window 44001 spread 0); B-Em adapter PARTIAL (stdin-arg bug line 270 fixable; cycles surface UNAVAILABLE — no headless surface, NO numbers fabricated); -test-map gate UNAVAILABLE (beebjit &FEE2 exit segfault rc=139 discrepancy D1 — markers carry); noise floor 0 -> 5% threshold pre-calibrated (D5); report 177 lines (/tmp/opencode/beebcc-check/m6-1-report.txt). | PARTIAL (B-Em secondary + gate UNAVAILABLE, reasons recorded) |
| 2 | Arithmetic workloads: sieve, CRC16, multiply, divide, fixed-point Mandelbrot — cycles per result + code/helper bytes | M6-2 records | OPEN |
| 3 | Data movement: copy, fill, pointer traversal, sort — cycles per byte + alignment sensitivity + stack peak | M6-2 records | OPEN |
| 4 | Graphics: MODE 2 sprite (sprite-demo control), MODE 4 tile, line drawing, MODE 7 scroll (fileutil control) — cycles per frame + screen checksum + footprint | M6-3 records | OPEN |
| 5 | Platform: MOS char output, DFS block read, sideways copies — end-to-end cycles + throughput + setup overhead (Tube transfers deferred to M7, §8 — recorded) | M6-3 records | OPEN |
| 6 | Optimisation matrix: -O0/-O2/-Os + -Oz/-O3/LTO (after toolchain verification + suite), default choice from measurements (beebcc.py reserved), unmodified LLVM-MOS baseline isolation | M6-4 records | OPEN |
| 7 | Regression gate: 5% policy applied with measured noise floor; absolute + relative changes; correctness suite passes after every change (recorded per change) | M6-2..M6-5 records | OPEN |
| 8 | Hardware timing spot-check (§10 representative results; owner Master 128 + LDR) — owner-assisted; record honestly if unavailable | owner dispatch | OPEN |
| 9 | W3/X2 dfs.rom directory state-machine modelling (stretch; informs sideways-copy benchmark; row-5 follow-up) | researcher records | OPEN |
| 10 | QA#12 close audit + M6 close record | QA#12 records | OPEN |