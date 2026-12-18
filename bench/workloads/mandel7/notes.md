# bench/workloads/mandel7 — notes (bench/README.md §2/§4/§7; PLAN §9/§10)

MODE 4 30x30 GENERAL progressive-render Mandelbrot — promoted from
`examples/owner-tests/mandel7.c` (owner redesign 2026-12-18; READ-ONLY
reference — SAME algorithm, window constants, ramp, widths). Bench-protocol
differences only: oswrch not stdio, NO clock()/TIME print (host-dependent —
excluded from the measured window and the checksum entirely), marker
bracket + checksum token, inline uint16 accumulation. No mirror (general
renderer — every row computed directly), render-as-calculated (progressive,
no full-screen buffer), window as compile-time parameters.

## Kind of work / fixture (deterministic)
- 8.8 fixed point (int16 coords, int32 intermediates via `long`), MAXIT=30
  cap per point, early escape |z|^2 > 4.0 (ESC = 4*S*S = 262144), incremental
  coords (c_re += DX per column, c_im per row), PRE-SCALED window constants.
- Window: X0=-672 DX=32 Y0=-450 DY=30 S=256 -> x [-2.625, 1.125),
  y [-1.7578125, +1.7578125). Aspect DY:DX = 30:32 = 15:16 EXACT (MODE 4
  320x256 grid on a 4:3 CRT — owner header derivation). 30x30 = 900 points,
  ALL computed directly (no symmetry assumption).
- Fixed window/MAXIT; no runtime input; no host-dependent value inside the
  measured window. The owner-test's `clock()` TIME print (100 Hz system
  clock) is host-dependent and is NOT a bench metric — omitted from the
  bench variant (D3: deterministic fixture only).

## Geometry / capacity (build-time, driver-verified)
- master128 load base &E00 (ADR 0005; targets/master128/manifest.txt):
  payload footprint **3,247 B (&E00..&1AAB)** — BELOW the MODE 4 screen
  &3000: ZERO runtime overlap (screen activity from VDU 22,4 cannot touch
  the payload). Bench variant is far smaller than the owner-test build
  (7,881 B) because it drops stdio/printf — same algorithm, same widths.
- MODE 4 ceiling &5800 (PLAN §6 / tools/memory-report.py table): capacity
  18,944 B from &E00. Status **FITS** (memory report; build log in evidence).
- Loaded bytes (.bin raw image): **1,198 B** (runner loaded_bytes surface).
- model-b ALTERNATIVE — caveat, NOT benched (owner scope directive): load
  base &1900; footprint would end ~&37D8, OVERLAPPING the MODE 4 screen
  &3000+ by ~2,009 B at RUNTIME — rendering into the screen would clobber
  the payload tail even though the build FITS (16,128 B capacity from
  &1900). master128 (&E00) is the default for this reason; a model-b leg
  would need a relocated base or a smaller payload first.

## Timing boundaries (D3)
- `MANDEL7-SETUP` at program entry, then `VDU 22,4` mode switch, then
  `MANDEL7-BEGIN` — setup overhead C(BEGIN)-C(SETUP) measured OUTSIDE the
  window (WB_MARK_SETUP, M6-4a mechanism).
- Measured window = compute + progressive render (900 chars + explicit
  CRLF per line — MODE 4 is 40 columns, 30-char lines do NOT auto-wrap,
  owner-hardware-facts §2), bracketed by MANDEL7-BEGIN/DONE.
- Checksum token emitted AFTER DONE (OUTSIDE the bracket); accumulation is
  inline (one uint16 add per rendered char — mandel.c precedent; 900 adds
  vs a ~41M-cycle window: negligible, deterministic).
- MOS boot, disc I/O, bss zeroing, marker/checksum I/O: all OUTSIDE.
- Interrupt policy: as MOS leaves them (no bench-generated interrupts;
  bench/README.md §2.5).
- Emulator settings: beebjit 0.9.8 D1 trio (`-fast -accurate
  opt bbc:cycles-per-run=4000`) under `setarch -R` (ASLR bypass), `-master`
  (master128), `-headless -terminal -autoboot`, DFS !BOOT
  `*FX2,1 / *FX3,5 / *RUN MANDEL7` (mkssd, catalog LOAD/EXEC &E00).

## Checksum semantics
- Wrapping uint16 sum over the 900 rendered chars (ASCII-only via oswrch;
  900*'@' = 57,600 < 65,536 — no wrap at these parameters, masked per-step
  anyway for retargeted-window consistency). Token `MANDEL7-CK=<HEX4>`
  (uppercase, bare — runner greps `"$ckp=$WB_CKS_EXPECT"`).
- Expected **B255** — THREE-WAY agreement, 0 mismatches:
  1. oracle `expected-gen.py` (mirrors the guest loop exactly; asserts every
     width bound);
  2. native host build of the SAME source (`native-stub/bbc/mos.h`, host cc
     -O2; oswrch -> unbuffered write; rc=139 AFTER all output — the &FEE2
     gate poke is unmapped on the host, same rc class as the beebjit D1 gate
     crash; expected and documented, not a failure);
  3. guest beebjit RS423 token (measured).
- Oracle arithmetic notes: Python `>>` floors == llvm `asr` (arithmetic);
  host `long` is 64-bit vs guest 32-bit — identical VALUES at these bounds
  (asserted < 2^31), so the native cross-check is width-safe.

## Variance sources (labelled, D3)
- Measured machine cycles via beebjit `-cycles` budget bisection
  (cycle-accurate surface, README §4); deterministic code -> spread 0
  expected (M6-1b precedent across m6-2/m6-3/m6-4).
- FLOOR-ROUNDING ASYMMETRY (MEASURED, load-bearing): `(x) >> 8` floors, so
  the arithmetic is NOT conjugation-symmetric — floor(-c/256) != -floor(c/256)
  when c is not a multiple of 256. The rendered set is therefore NOT
  mirror-symmetric despite the y-symmetric window (rows 10 vs 20 differ:
  '-' vs ':'). This is LEGITIMATE fixture behaviour of the general
  renderer — and a mirror shortcut would NOT reproduce this checksum. The
  old 60x30 mirrored build's symmetry assumption does not transfer here.
- `-fast` drops cycle-accurate VIAs (wall-clocked): guest wall-TIME prints
  are UNRELIABLE under the D1 trio — the CYCLE window is the metric, never
  TIME. (The old build's "TIME 23930 ms" anchor is wall-ish; superseded by
  the direct cycle measurement below.)
- Branch direction: escape test is data-dependent per point — deterministic
  for the fixed window; workload property, not noise. Page crossings:
  negligible (no large data structures). I/O: RS423 oswrch inside the window
  is part of the measured render span (owner's definition of the measured
  span) — deterministic, cycle-counted.

## Widths / bounds (§9, oracle-asserted)
- Coords int16 (8.8): c_re -672..+256, c_im -450..+420; post-update
  |zr| <= 1024+672 = 1696, |zi| <= 2048+450 = 2498 — within int16.
- Intermediates int32 via `long` (llvm-mos long = 32-bit): ar+ai <=
  1696^2 + 2498^2 = 9,116,420; 2*zr*zi <= 2*1696*2498 = 8,472,256 < 2^31 —
  no int32 overflow at any reachable state.
- Checksum uint16 with explicit per-step wrap cast.

## Baseline comparison (§10)
- Baseline = the promotion run: `BEEBCC_BENCH_REPEATS=5 sh bench/run-bench.sh
  mandel7` (beebjit, master128, -O2). Window measured ~41.3-42.5M cycles by
  manual probes (DONE present at 42.5M, absent at 41.25M); the runner bisects
  the exact emission cycles (C(begin), C(done), window) with spread across 5
  rounds. WB_CYCLES_HI=50000000 (meta; env knob precedence); matrix.sh hi_for
  mirrors (50000000).
- Threshold (PLAN §10): REJECT incorrect checksum, build failure, memory
  overflow, broken ABI. FLAG any reproducible increase > 5% in window cycles
  or loaded bytes for review (absolute + relative deltas reported). First
  failing run kept (§9) — never masked, never re-run-until-green.

## Owner-hardware references (REFERENCE ONLY — never a beebjit pass)
- Host Master 128 6502: TIME ~16-19 s for the new build (owner expectation;
  old 60x30 build measured 21.1 s; owner hardware TIME ~18000 ms
  photo-confirmed).
- TUBE 65C102 (PiTube Direct): ~2x faster (old build 10.4 s vs 21.1 s) — the
  cross-target point of MODE 4. **beebjit CANNOT emulate Tube** (and B-Em
  cannot either): these are REFERENCE numbers recorded for context; beebjit
  verdicts never confirm or refute them, and a Tube number is never a beebjit
  pass.
- The owner-test's TIME print (clock(), 100 Hz) is the owner's surface on
  hardware; the bench cycle window is the reproducible in-repo surface.

## Adapters (§3)
- beebjit: AVAILABLE (primary). `-test-map` completion gate: rc=139 on the
  &FEE2 exit path under -test-map (beebjit 0.9.8; D1 discrepancy, mode- and
  ASLR-independent) -> gate UNAVAILABLE, PARTIAL expected — NOT a workload
  FAIL; marker-based validation carries the verdict.
- B-Em: headless checksum capture UNAVAILABLE (sysacia tx -> NULL fp; no
  serial-capture surface headless) — &FEE2 breakpoint evidence only ->
  PARTIAL convention, never a silent pass. `-m3` = "BBC B w/8271 FDC"
  (Model B; b-em model 10 = Master 128 is unwired in the runner) — the
  master128-linked .bin is a mode-agnostic payload (oswrch/VDU only, no
  master-specific ROM calls), so the Model B leg is a secondary execution
  check only; outcome recorded as measured.
- Tube: UNAVAILABLE in every in-repo emulator — owner-hardware REFERENCE
  only (above).
## B-Em adapter finding (MEASURED, 2026-12-18)

The B-Em secondary adapter FAILS to fully load the mandel7 workload's 5-sector
disc image (1198 B, sectors 2-6, master128 &E00 base). At program entry (&E00
breakpoint), RAM &1200..&12FF is zeros except the 28-byte !BOOT string at &1200
(the OS boot-line buffer), and &1120..&113F contains non-image OS/DFS scratch
data. The program crashes when it reaches `__mulsi3` at &122B (missing from RAM)
→ BRK instruction → the &FEE2 write breakpoint never fires → runner records
"no execution evidence" → FAIL for the B-Em leg.

Root cause: B-Em with the real dfs09.rom loads only part of the file (boundary
between 4 and 5 sectors for this disc configuration). The catalog entry is
correct (load=&0E00, exec=&0E00, length=0x04AE=1198, start=sector 2, MSB byte
0x00 — all per NAUG), and the disc data sectors 2-6 match the .bin exactly.
beebjit (primary adapter) loads the full file and verifies the checksum (B255,
5/5 PASS). The mandel workload (4 sectors, model-b &1900 base) loads fully
under B-Em.

This is an adapter/environment limitation (B-Em + DFS 0.9 ROM + 5-sector
master128-&E00 image), not a workload defect. The B-Em leg is recorded as
UNVERIFIED (runner FAIL line), never a silent pass. The beebjit verdict carries
the checksum measurement. No fix attempted (out of scope; B-Em is secondary).
