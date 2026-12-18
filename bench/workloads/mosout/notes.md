# bench/workloads/mosout — notes (D3 declarations)

## Inputs
- N = 4096 chars via -DWB_N (meta WB_DEFS, quoted per M6-2 lesson). Fixed.
- Pattern: pat(i) = 33 + ((i + (i >> 6)) & 0x3F) — printable ASCII 33..96.
  Printable-only is DELIBERATE: the captured stdout stays grep-clean
  (no NUL/control bytes; M6-2 "greps -a" carry-forward concern avoided),
  and RS423 transmits verbatim.
- WIDTH-EXPLICIT (measured lesson, M6-4a): the driver's unsigned-int
  arithmetic wraps at 16 bits on model-b. The FIRST pattern formulation
  (33 + (37i mod 94)) mismatched the exact-arithmetic oracle from
  i=1772 — the first index where 37i exceeds 65535 (observed CK F7DE vs
  oracle F834; wrap-mod-65536 recomputation reproduced F7DE EXACTLY,
  2324 mismatching positions starting at 1772). The kept pattern uses
  ONLY shift/add/AND — identical at every integer width (max intermediate
  4158 < 32767) and cheap on the 6502, so the measured window stays
  dominated by the OSWRCH/RS423 output path, not pattern arithmetic.

## Output checksum
- MOSOUT-CK = wrapping uint16 sum of pat(i), i in 0..4095. Oracle:
  expected-gen.py (off-target, independent code path) = 0800 (raw sum
  264192; script output — AUTHORITATIVE, not hand math). The guest emits
  its OBSERVED sum; the runner compares against WB_CKS_EXPECT. Wrong
  result => REJECT (§10).
- Byte-level emission fidelity: the runner's CK verifies the SUM of the
  formula, not the captured bytes. Independent runner-side check
  (reported, not part of the runner loop): the payload captured between
  MOSOUT-BEGIN and MOSOUT-DONE in stdout.txt is byte-extracted and summed
  offline; result recorded in the M6-4a report.
  RESULT (24M-cycle probe, 2026-12-18): 4096/4096 payload bytes captured
  CONTIGUOUSLY — RS423 transmission under -accurate is byte-faithful (no
  drops/corruption); the extraction method is validated.

## Address alignment
- No data buffers — pure output workload; no alignment axis (unlike the
  data-movement group). Code loads at the manifest base (&1900, model-b).

## Timing boundaries
- MOSOUT-SETUP at program entry; MOSOUT-BEGIN immediately before the loop;
  MOSOUT-DONE immediately after. Window = C(DONE) - C(BEGIN) = the pure
  OSWRCH emission loop. Setup overhead = C(BEGIN) - C(SETUP) — near-zero
  by design (OSWRCH path is MOS-established at boot; no per-workload I/O
  setup). Boot + *RUN + disc load are outside all markers by construction.
- Metric: cycles/char = window / 4096.

## Cost/variance sources (recorded, §10)
- RS423 transmit wait states are REAL guest cycles under -accurate
  (peripheral cycle-driven) — like dfsread's disc wait states, they are
  part of the measured character-output surface, NOT excluded. Default
  RS423 rate (no *ST in the boot chain).
- VDU driver: MODE 7 scroll as 4096 chars pass through a 32x40 screen —
  scroll cycles are part of the surface.
- Branch direction of the emission loop is deterministic (fixed N); no
  page-crossing axis (output path, not memory copy). Interrupts: as MOS
  leaves them; none bench-generated.

## Interrupt policy
- As MOS leaves them (VIAs as MOS leaves; no bench-generated interrupts,
  no CLI-driven IRQs; bench/README.md §2.5).

## Emulator settings (fixed, recorded)
- beebjit 0.9.8 @ 0921edac; `-fast -accurate -opt bbc:cycles-per-run=4000`
  trio + `-no-log-stdout -headless -terminal -autoboot -disc0 <ssd>
  -cycles <budget>`; setarch $(uname -m) -R; cwd = build/upstream/beebjit.
- REPEATS=3 (brief); -O2; WB_CYCLES_EST=0 honest (derivation = M6-4b/D8).
- Host wall time is NOT a guest metric (beebjit -fast runs CPU at host
  speed; only -cycles-budget bisection counts).

## M6-4a baseline (first measurement; 2026-12-18)
- PASS: window=16,432,000 cyc (C(begin)=1,851,999 / C(done)=18,283,999);
  4011.72 cyc/char; setup=52,000 cyc; spread=0 (3 rounds); CK=0800 3/3;
  footprint 2603B FITS (bin 554B); RC=3 (fail=0, gate rc=139 D1 PARTIAL).
- Budget: BEEBCC_BENCH_CYCLES_HI=20,000,000 (raised from 4M on evidence).
- Evidence: /tmp/opencode/beebcc-check/m6-bench-ev/m6-mosout-2
  (run-1 FAIL + 16M/24M probes preserved). RS423 byte-fidelity verified:
  4096/4096 payload bytes captured contiguously.
