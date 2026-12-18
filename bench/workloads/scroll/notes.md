# scroll — bench notes (M6-3b-4, PLAN §10 graphics group, MODE 7)

## What is measured
MODE 7 teletext page scroll: a fixed 25-row page (25 x 32 chars, 40 B row
stride, 1,000 B footprint at &7C00) pattern-filled at setup (outside the
window), then scrolled UP one row per scroll operation — 24 strided row
copies of 32 chars (768 B moved) + bottom-row fill (32 B) — repeated
WB_SCROLLS=4 times per frame for WB_FRAMES=4 frames (N FIXED in meta;
T = 16 total scrolls). Window = SCROLL-BEGIN -> SCROLL-DONE: the scroll
loop only. Excluded: boot, disc I/O, page pattern fill, checksum walk,
marker emission (D3).

## Geometry basis (derived, recorded — not guessed)
- MODE 7 display RAM &7C00-&7FFF: manifest targets/model-b (display.ceiling
  0x7C00 exclusive, display.mode 7) + beebjit video.c:199
  (`address = (0x7C00 | (address_counter & 0x3FF))`).
- Row stride 40 B: M1 B-Em dump evidence (docs/progress.md EMU matrix +
  m1-acceptance-map row 1): observed text offsets &7D18/&7D40/&7D68/&7D90
  are ALL 40-byte multiples from &7C00 (280/320/360/400 = 7/8/9/10 x 40);
  stride 32 fails 3/4, >=80 fails all — 40 is the unique consistent value.
- 25 rows x 32 chars = 800 chars; page footprint 25 x 40 = 1,000 B at
  &7C00..&7FD7. CORRECTION recorded: the M6-3b report header said
  "25 rows x 32 chars = 10,240 B at &7C00" — arithmetic slip (10,240 is
  MODE 4 geometry: 256 rows x 40 B); the correct MODE 7 figures are 800
  chars / 1,000 B footprint.
- CAVEAT (honest): the workload's linear page layout is WORKLOAD-DEFINED
  (row r at offset r*40); hardware teletext row scrambling / SAA5050
  addressing is NOT claimed (line/sprite/tile direct-RAM-write precedent).
  Control reference (read-only): examples/fileutil.c MODE 7 patterns.
- No VDU mode switch: boot default is MODE 7 (manifest display.mode 7;
  M1/M6-2 precedent) — unlike sprite/line/tile there is no VDU 22 step.

## Row-exclusion design — MEASURED, not sketched
The M6-3b sketch anticipated a row-0 exclusion. The actual zone was
measured, not assumed: a chunk probe (/tmp/opencode/beebcc-check/
m6-scroll-probe/) replicated this workload's emission traffic + scroll
work, then chunk-checksummed the full 1 KiB window (32 x 32 B chunks)
BEFORE emitting results. Result: 30/31 chunks matched the oracle model
exactly (scroll work itself is deterministic and oracle-exact); the
trailing-marker glyph zone (VDU renders oswrch text from the cursor)
dirtied ONLY chunk 12 = offsets 384..415, straddling rows 9 (360..399)
and 10 (400..439). Probe label quirk (recorded, immaterial): chunk labels
for k>=20 were mislabeled P10..P19 by a tens-digit bug in the probe emit
code; values were extracted in emission order, so the chunk->value mapping
is intact and the chunk-12 localization is unaffected.
Design: checksum walk EXCLUDES rows 9..10 (offsets 360..439 — 24 B margin
each side, absorbing the +-1 char cursor shift from the 6-char program name
in the boot echo vs the probe's 5-char name) and walks rows 0..8 + 11..24
(920 B). Rows 9..10 are still genuinely scrolled each frame (the work
covers all rows) — they are simply not checksum-covered: honest coverage
gap, recorded (line rows 0..4 exclusion precedent).

## Checksum
Wrapping uint16 sum over the walk region (rows 0..8 + 11..24), walked
AFTER the bracket (outside the window), emitted as SCROLL-CK=<hex4>. The
walk precedes the SCROLL-CK= emission; at walk time the screen holds the
scroll output + SCROLL-DONE glyphs (excluded zone). Oracle expected-gen.py
mirrors fill/scroll/walk exactly and asserts: (a) scrolled state != pattern
state (no-op scroll -> guest/oracle mismatch -> REJECT), (b) T < N_ROWS
(T=16 < 25: final state mixes pattern rows 16..24 into rows 0..8 with fill
in rows 9..24 — the sum is scroll-count-sensitive, not degenerate).
Final-state arithmetic: after T scrolls, row r = original row r+T (r+T<=24)
else FILL(0x20); pattern = 'A' + (i % 26).

## Input / parameter
WB_FRAMES=4, WB_SCROLLS=4 (meta WB_DEFS, quoted — M6-2 lesson). Fixed page
pattern hardcoded (fill function + FILL constant), mirrored in the oracle.
No runtime input fixture. WB_ITER unused (runner passes it unconditionally).

## Widths (§9)
uint16 offsets (max 999 — no wrap); uint8 pattern/fill bytes; uint16
wrapping checksum (explicit & 0xFFFF in the oracle — no host-width
promotion); uint16 loop counters. scroll_up copy order is safe (row r reads
row r+1 before any later write touches row r+1). No overflow surface.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit, cycle-accurate, deterministic -> spread
  floor 0 expected; MEASURED spread 0 below).
- Branch direction: scroll loop is a fixed triple nest (frames x scrolls x
  rows x cols) — deterministic per binary, not run-to-run noise.
- Page crossings: 40 B stride within a 1 KiB window; crossing counts fixed
  by the deterministic loop.
- I/O wait states: NONE inside the window (OSWRCH markers only at bracket
  edges — constant overhead, same protocol as sprite/tile/line).
- Interrupts: MOS default policy (no bench-generated interrupts).
- WB_CYCLES_EST=0 — not derived (honest; deferred to M6-4). Estimated vs
  measured never mixed.

## Measured results — AUTHORITATIVE run (M6-3b-4, 2026-12-18)
Command (direct RC capture, no pipe masking):
  BEEBCC_BENCH_REPEATS=3 BEEBCC_BENCH_NO_BEM=1 \
  BEEBCC_BENCH_EV=/tmp/opencode/beebcc-check/m6-bench-ev/m6-3b \
  sh bench/run-bench.sh scroll
Runner log: m6-bench-ev/m6-3b/runner-scroll-authoritative.log (RC=3
captured directly). Evidence: m6-bench-ev/m6-3b/m6-scroll-3/.
- Checksum: SCROLL-CK=C6E4 3/3 (oracle expected-gen.py match; §10).
- Window: C(begin)=2,724,000; C(done)=2,992,001; window = 268,001 cycles —
  IDENTICAL in all 3 rounds (spread 0 on begin/done/window).
- Metrics: 268,001 / 16 scrolls = 16,750.0625 cyc/scroll;
  268,001 / 4 frames = 67,000.25 cyc/frame; per moved byte: 268,001 /
  (16 * 768) = 21.81 cyc/B (768 B copied per scroll).
- Load: 1,127 B image (FITS; footprint 3,176 B; stack reserved 2,048 B,
  heap disabled). CYCLES_HI: default 4,000,000 sufficient (done marker
  2.99M; window magnitude 268K — no raise needed, checked per brief).
- Verdict: rc=3 PARTIAL — fail=0; partial=1 from (a) gate rc=139 &FEE2
  exit segfault under -test-map (D1 carryover, beebjit 0.9.8, core dumped —
  marker-based validation carries) and (b) B-Em UNAVAILABLE-skipped by knob.
- Noise floor: spread 0 over 3 rounds (D5).
- Preserved pre-runs (§9): m6-scroll-1 (runner crashed on a meta variable
  typo WB_CK_EXPECT vs runner's WB_CKS_EXPECT — unbound variable under
  set -u; bisection data valid: window 268,001 identical; typo fixed in
  meta), m6-scroll-2 (REPEATS=1 verification: C6E4 1/1, window 268,001).

## Baseline comparison
New workload — baseline = this authoritative run (deterministic; spread 0).
No competitor available (B-Em UNAVAILABLE per M6-2; never fabricated).
§10 policy: no prior baseline to regress against; this run is the baseline
for M6-4 optimization comparisons.