# Owner-provided hardware facts — M6 close (director)

Date: 2026-12-18 · Source: owner (real Master 128 + LDR testing,
2026-12-18 session). Recorded per D9 (recorded AS OBSERVED, not
assumed) and owner directive. These are the first hardware facts of
their kind in the repo; earlier sessions carried none.

## 1. Master 128 clock: 2 MHz

- Owner-supplied during the div-hw timing run (M6 row 8). Expected
  wall at 2 MHz: 9,712,001 cyc / 2e6 = **4.86 s**; owner estimate
  ~3-4 s (in-place token swap visually subtle; estimate compression
  plausible — recorded, not masked).
- First clock record in the repo (docs/hardware carried none before).
  The D9 Model-B sanity band (0.9-1.1 MHz) is **falsified for the
  Master** — recorded, not masked; emulator cycle numbers unaffected
  (deterministic guest cycles).
- The hardware run confirmed binary completion on real hardware
  (on-screen CK=A64F owner-confirmed) — §10 purpose served.

## 2. VDU line endings (CR+LF)

- BBC VDU semantics: **CR (VDU 13)** = cursor to column 0 of the
  CURRENT line (CR alone overwrites in place — the div-hw token-swap
  behaviour the owner observed); **LF (VDU 10)** = cursor down one
  line, same column. A true new line needs **BOTH (13, 10)**.
- MOS `osnewl` (JMP $FFE7) emits the pair; raw `oswrch` streams must
  emit both themselves.
- RS423 tap shows both bytes as raw characters (bench token greps
  safe either way).
- Repo grounding: M0 finding (progress.md — VDU CR/LF semantics +
  RS423 tap artifacts), ADR 0004 (RS423-tap CR/LF artifacts),
  fileutil.c (no osnewl — CR/LF are VDU cursor commands on the tap).
- Convention: bench/README.md item 7 (owner directive 2026-12-18) —
  NEW workloads emit `\r\n`; existing keep recorded `\r` emission
  (evidence/baselines preserved; emission change = binary change).
- MODE 7 teletext AUTO-WRAPS at 40 columns: a full-width (40-char)
  line needs NO terminator — the VDU advances to the next row by
  itself. An explicit `\r\n` after a full-width line advances an EXTRA
  row (blank rows between rendered lines — owner observed on real
  hardware, 2026-12-18; 20 rows + 20 blanks = 40 > the 32-row screen,
  so it scrolled). `\r\n` is for lines SHORTER than screen width (CR
  returns to column 0, LF advances).
- MODE-WIDTH RULE (owner hardware, 2026-12-18, mandel7): terminator
  needed when W < screen width; auto-wrap handles it when W == screen
  width. MODE 7 = 40 cols (W=40 auto-wraps -> NO terminator); MODE 0 =
  80x32 (W=40 is half-width -> \r\n NEEDED). Owner: first run MODE 7
  (blank rows with \r\n), second run MODE 0 (80x32, clean with \r\n,
  set in left half). A hardcoded-W build is mode-dependent — pick the
  mode or adapt W/terminator to it.
- MODE 0 ASPECT (owner, 2026-12-18): MODE 0 = 640x256 pixel grid, 8x8
  glyphs (NAUG §13.4), on a **4:3 CRT**. Pixel pitch h:v = (4/3)·(256/640)
  = 8:15 — glyphs are 1.875x TALLER than wide on screen; undistorted
  text rendering needs complex-y : complex-x extent per cell = **15:8**
  (mandel7 MODE 0 60x30 uses DX=16/DY=30 — exact 15:8). The older
  teletext 40x20 constants (48:23 ≈ 2.087) were ~11% vertically
  stretched vs this ideal — history, not corrected in place.
  HARDWARE-VERIFIED (owner photo 2026-12-18): mandel7 v2 MODE 0 60x30
  on real Master 128 + RGB monitor — set undistorted (15:8 holds),
  inverted glyphs clean (@ field / blank set), TIME ~21100 ms printed.

## 3. Master 128 program floor: &E00

- Owner-supplied: "on the master, programs can be loaded and run from
  E00 unlike the BBC B, the disc uses different memory for its
  workspace and PAGE starts at E00".
- Master relocates the disc workspace: program floor &E00 (vs the BBC
  B floor); BASIC PAGE starts &E00 there.
- OWNER-SYMPTOM (2026-12-18): *RUNning an &E00-loaded program from
  BASIC ends with "Escape" + "Bad program" on exit/Escape — the payload
  overwrites BASIC's program space at &E00 (the documented ADR 0005
  trade-off: "any BASIC program loaded at the time will be gone").
  Expected, NOT a defect.
- MODE 0 OVERFLOW (2026-12-18, mandel7 photo): running the 9,065 B
  payload with MODE 0 + HIMEM &3000 puts its top 361 B (footprint to
  &316f, stack-reserve top) into SCREEN memory -> stray glyph in a cell
  the render never overwrites (e.g. row 30 col ~65 margin). This is the
  +361 B the driver's -mmode=0 rejection flags (building -mmode=7 +
  runtime MODE 0 bypasses the check, not the geometry). FIX: -mmode=128
  shadow (HIMEM &8000, screen in LYNNE, zero overlap — verified FITS +
  beebjit clean: 30x60 render + TIME).
- MODEL B EXCLUSION (owner directive 2026-12-18): mandel7 v2 (60x30,
  ~9 KB payload) is **Master/TUBE only** — NOT stock BBC Model B: the
  payload exceeds MODE 0 capacity (5,888 B from &1900) by 3,183 B,
  Model B has no shadow mode, and 60-col lines need 80-col geometry.
  Header updated; bench workload targets master128 only.
- BeebCC implication: manifests use load.base &1900 (both targets).
  A Master-only lowering to &E00 gains ~2.75 KiB contiguous headroom
  (&7C00 - &E00 = 28,160 B vs &7C00 - &1900 = 25,344 B).
- **OWNER DIRECTIVE (2026-12-18)**: change master128 builds to load+exec
  from &E00 — queued first post-M6 task. Needs decision record + PLAN
  §6 amendment (the §6 capacity table assumes &1900 base) + owner
  hardware re-verify (PAGE=&E00 means the program overwrites the BASIC
  heap — fine for native *RUN, but the !Boot chain must be re-proven;
  F1-F3: owner hardware is the gold standard).

## 4. TUBE co-processor PAGE: &800

- Owner-supplied: "when running code on the TUBE co-processor, PAGE is
  800, not E00 or 1900".
- The second-processor memory contract differs from both main-CPU
  targets.
- BeebCC relevance: tube-6502 = third release target (PLAN.md:17,34 —
  "Establish the client memory map independently"), scheduled M7
  (docs/m4-plan.md:136: master128->M5, tube-6502->M7). PAGE &800 is a
  direct input to the M7 client-memory-map work. M6 defers Tube
  transfers (m6-plan.md:32; PLAN §8 — repeat M6 measurements for the
  Tube once M7 works).
- Owner observation (2026-12-18): mandel7 runs ON ALL 6502-based TUBE
  co-processors AS IS. Portability principle: programs that use the
  correct MOS routines (oswrch/osnewl/etc.) and do NOT access host-side
  hardware directly will work on the Tube client. Corroborates the
  PLAN M7 note ("keep host hardware addresses out of client APIs") and
  the BeebCC SDK design (feature-table maps libc to MOS routines).
  mandel7 = a known-good Tube-candidate binary for M7 (PLAN M7 exit:
  "same C calculation runs locally and on the named second processor";
  "verify filing-system load and execution address encoding with a
  small known-good binary"). "All 6502-based" covers the named
  tube-6502 + later Tube-client profiles (PLAN.md:35).
- Owner's Tube hardware (2026-12-18): **PiTube Direct**
  (github.com/hoglet67/PiTubeDirect) — Raspberry Pi emulating BBC
  co-processors on the Master 128's Tube port. Wiki CPU list
  (`*FX 151,230,n`): n0/1/24 = 65C02 (fast / 3 MHz / JIT), n2/3 =
  65C102, n4-7 = Z80, n8 = 80286, n9 = MC6809, n11 = PDP-11, n12 =
  ARM2, n13 = 32016, n15 = ARM Native, n16/17 = LIB65C02 64K / 256K
  Turbo, n18/19 = 65C816 (Dossy / ReCo), n20-22 = OPC5LS/6/7, n28 =
  Ferranti F100-L. OWNER SCOPE: **currently = 6502-based only** (the
  M7 tube-6502 target; the 65C02 / 65C102 / 65C816-native family —
  PiTube n0/1/2/3/16/17/18/19/24); **eventually = all of the above**
  for Tube builds (owner aspiration, NOT a committed milestone —
  candidate for PLAN §13 post-1.0 research if formalised). M7's
  tube-6502 is testable on the owner's PiTube Direct in 65C02 mode.
- OWNER TUBE RUN (2026-12-18, photo): mandel7 v2 on **TUBE 65C102**
  (PiTube Direct) — "all good on host and tube". Clean inverted 60x30
  render, TIME 10400 ms (~2x faster than the 21100 ms host 6502 run —
  65C102/PiTube speedup), no stray glyph, no escape symptoms. Confirms
  the Tube-portability prediction (MOS-routine-only program runs as-is
  on the Tube client) + gives a real-hardware Tube performance
  reference. OWNER DIRECTIVE: mark green + promote to the benchmark
  test for future builds (bench promotion — host cycle baseline via
  beebjit is the reproducible regression metric; the Tube 10400 ms is
  an owner-hardware reference, beebjit cannot emulate Tube).- MODE 4 30×30 HARDWARE RUNS (2026-12-18, owner photos): mandel7
  redesigned build (general progressive, no mirror) renders clean —
  inverted 30×30 (@ field → ramp → blank set), right margin dark
  (30 < 40 cols expected), no stray glyph/escape. MODE 4 &5800 screen
  placement keeps the 7,881 B payload clear. PERFORMANCE (owner real
  hw — cycle-bound, scales with clock):
    Master 128 HOST  2 MHz 6502 .... ~18000 ms (beebjit est. 18.6 s)
    Master 128 TUBE  3 MHz 6502 .... 11310 ms  (1.59x host; 3/2 clock)
    Master 128 TUBE  4 MHz 65C102 ..  8490 ms  (2.12x host; 4/2 clock;
                                               3→4 MHz = 1.33x = 4/3 EXACT)
    Master 128 TUBE  65C02 JIT .....   360 ms  (~50x host — PiTube n24
                                    dynarec: 6502 code recompiled to native
                                    ARM on the Pi; NOT a 6502-clock effect,
                                    breaks the cycle-bound linear scaling)
  - Tube-portability CONFIRMED across the owner's whole 6502-based Tube
    set — 6502 (3 MHz), 65C102 (4 MHz), AND 65C02 JIT (n24): same binary,
    MOS-routine-only, no host-hardware access. M7-relevant: the same
    binary runs host + named second processor (PLAN M7 exit criterion);
    owner's PiTube Direct validates the tube-6502 + 65C102 + 65C02-JIT
    modes (owner M7 scope = 6502-based). The exact 4/3 scaling 3→4 MHz
    confirms the 6502/65C102 runs are cycle-bound; the JIT's ~50x is the
    dynarec regime (native ARM), a separate performance tier.
  - Model B cross-target: build/beebjit-verified (7,881 B < 16,128 B
    cap). **HARDWARE RUN OWNER-IMPOSSIBLE** — owner has no Model B
    hardware (2026-12-18); deferred to post-release / community. The
    emulator (beebjit) leg + build-fit IS the verification baseline;
    real-hw Model B is a post-release item (§9: unavailable ≠ pass —
    recorded honestly, not masked). Release posture note: Model B is
    emulator-qualified; a future support matrix may mark real-hw
    Model B verification as community/pending. (The earlier Tube 65C102
    10400 ms ref was the OLD MODE 0 60×30 build — different render
    size.)

## M7 tube-6502 first hardware run (2026-12-18, owner photo)

- hello.ssd (tube-6502 -Os, 2,265 B, &C000; sha256 ac3d5a29...) on
  Master 128 + PiTube Direct, TUBE mode + DFS: boot chain shows
  "Acorn TUBE 6502 64K" (original extern banner — cross-validates ROM
  data string / B-Em dump &F863 / ug.txt:264; settles open item (b)
  for this mode = external 6502 variant), "Acorn 1770 DFS" (host
  filing system via Tube), *BASIC then *RUN HELLO ->
  "Hello from the 6502 second processor!" -> clean return to > prompt.
- PROVES: client identity (banner + message), filing-system load
  (host DFS *RUN transfer), execution address encoding (&C000 entry),
  console output (OSWRCH via Tube), &EA identity probe pass (silent,
  Tube-equipped host), exit via normal services.
- PENDING for full M7 exit evidence: mandel7 tube run (host-vs-Tube),
  PAGE/HIMEM/OSBYTE probes (0006 hw-confirm), negative Tube-disabled
  test, other CoPro modes (65C102/JIT banners).
- NEGATIVE TEST PASSED (2026-12-18, owner photo, same hello.ssd,
  TUBE ABSENT): "Acorn MOS" boot (no TUBE banner), *RUN HELLO ->
  "BeebCC: no 6502 second processor (Tube absent)" -> clean return.
  &EA identity probe caught absent Tube, failed LOUDLY via OSWRCH +
  exit (normal services) — no silent host execution. PLAN §8 M7
  negative requirement hardware-verified; both probe sides proven
  (present -> SP run; absent -> loud refusal). m7-plan B7 CLOSED.
- mandel7.ssd TUBE+DFS FIRST ATTEMPT FAILED (2026-12-18, owner photo,
  KEPT per §9): "Disc fault 10 at :0 02/06" during boot-chain
  *RUN MANDEL7 — HOST-side DFS read fault (drive :0, track 2, sector
  6; MRM Error 199 format; J.11 fault table not in local extracts).
  Diagnosis: host FDC read failed on a mandel7 data sector — Tube
  request path worked (fault message is host DFS format; hello.ssd
  proved the small-file Tube path). Image verified structurally
  sound director-side (boot marker !Boot $MANDEL7$, directory entry,
  payload sectors incl. &EA probe code; same builder as working
  hello.ssd) -> media/write-path suspect (incomplete write of the
  larger file, or bad sector). Discriminating steps for owner:
  (1) re-copy mandel7.ssd to media + retry; (2) different disc;
  (3) *CAT; (4) Tube-off comparison (rules Tube in/out definitively).
  NOT a product failure yet; mandel7 tube run PENDING.
- mandel7 TUBE follow-ups (2026-12-18, owner): (1) re-copy same disc
  fault; first run after re-copy LOADED+RAN but did NOT change mode;
  now disc fault again (intermittent). (2) MODE GAP FOUND + FIXED:
  owner mandel7.c had NO self mode-switch — model-b/master128 boot
  chains carry MODE 4, tube boot chain deliberately has NONE
  (host-owned display, -mmode rejected, 0006) -> tube run rendered in
  the host's current mode. FIX: mandel7.c now self-switches VDU 22,4
  (putchar(22); putchar(4)) before t0=clock() — same pattern as the
  bench variant; idempotent on model-b/master128. Rebuilds: tube
  7,987 B FITS (sha256 1970aa6d...), model-b/master128 7,897 B FITS.
  (3) Disc-fault instability (intermittent, size-dependent: hello
  small=consistent, mandel7 larger=faults) = drive/media marginality
  — first successful run proved the load path; owner advised:
  different disc / head clean / *CAT; product load path exonerated
  pending a clean-disc repro.
- TUBE+DFS bad-sector evidence (2026-12-18, owner photo): catalog
  reads clean (!Boot + MANDEL7 listed — track 0 fine), TYPE !BOOT
  faults "Disc fault 10 at :0 02/06" — SAME fault position with the
  NEW image -> physical bad sector on the .ssd media (not the write
  path, not the product). hello.ssd (~10 sectors) avoids it;
  mandel7 (~32 sectors) hits it. Owner switching to ADF media.
- mandel7 tube ADF built (owner request 2026-12-18): driver tube-6502
  + .adl was REJECTED (manifest-governed guard: filing_system !=
  adfs). Fix: tube EXCEPTION — the client has NO local filing system;
  the HOST provides it and the *RUN Tube transfer is
  filing-system-agnostic (host ADFS serves the client as DFS does;
  Master 128 ADFS-native, D10 hw-verified). Boot chain *ADFS*BASIC*
  RUN MANDEL7 (no MODE — host-owned display, program self-switches).
  mandel7.adl 655,360 B L-format, sha256 5a350975..., 7,987 B FITS,
  read-back passed. README + manifest updated.
- mandel7.ssd Gotek diagnosis (2026-12-18, owner + director decode):
  owner reports mandel7.ssd WORKS in B-Em (same USB stick) but FAULTS
  on the Gotek (:0 02/06); other discs (DFS+ADFS) + mandel7-m128.adl
  work on the Gotek. Director decoded both images:
  * mandel7.ssd: MANDEL7 load=0xC000 len=5938 (24 sectors) start
    sector 2 -> tracks 0-2 (t0 s2-s9, t1 s0-s9, t2 s0-s5); !BOOT at
    sector 26 = TRACK 2 SECTOR 6. Image VALID + standard (1:1 sector
    order, no overlap; B-Em runs it) -> NOT a builder/product bug.
    (The 7,987 B "footprint" includes the 2 KiB .noinit stack, not
    stored in the file; file len 5,938 B.)
  * hello.ssd: HELLO 1 sector t0 s2, !BOOT t0 s3 — ALL TRACK 0.
  DISCRIMINATOR: hello (track 0 only) works; mandel7 faults reading
  !BOOT at track 2 s6 — the FIRST track-2+ sector the auto-boot
  touches. => Gotek (USB->Gotek sector emulation) has trouble with
  track 2+ of this DFS image; track 0/1 proven fine (hello). Caveat:
  if owner's working "other discs" also reach track 2+, this is
  mandel7.ssd-specific and needs further digging.
  WORKAROUND: tube mandel7.adl (sha256 5a350975...) — ADFS geometry,
  path proven on owner hardware (m128.adl works), sidesteps the DFS
  track-2 Gotek quirk. DFS layout cannot avoid track 2 by size
  (24 sectors > 18 on t0+t1) or by reordering (MANDEL7 spans t2).
- CORRECTION — mandel7.ssd Gotek diagnosis SUPERSEDED (2026-12-18,
  owner hardware): the track-2/+ image theory above was WRONG. Owner
  power-cycled the external drive unit (no fix), other .ssd DFS discs
  also failed, then TOGGLED the Gotek drive number (0/2 <-> 1/3):
  drive 1 worked, toggled back to drive 0 it worked again, and
  mandel7.ssd RAN. Root cause = Gotek/drive-unit STATE (drive-0
  channel glitch, reset by drive-number toggle) — NOT the image, NOT
  track 2, NOT a builder/product issue. The image was always valid
  (B-Em + the now-working hardware run agree). Lesson: owner hardware
  is ground truth; do not over-theorize from image layout alone — the
  hello-vs-mandel7 track correlation was coincidence, not cause.
  mandel7 TUBE RUN: ACHIEVED (owner: "it ran") — render/TIME capture
  pending for the M7 exit-evidence record.
- mandel7 mode-no-change ROOT CAUSE (2026-12-18, owner *INFO): owner
  ran *INFO MANDEL7 -> "00c000 00c000 001722 002" = length 0x1722 =
  5,922 B = the OLD image (NO self-switch; current = 5,938 B =
  0x1732). The stick held the pre-switch build -> stayed in mode 128
  (no VDU 22,4 in that copy). VDU 22,4 via Tube CONFIRMED working by
  owner ("changes to mode 4" on real hw + tube active) — mechanism
  sound, no OSCLI fallback needed. Fix: recopy current mandel7.ssd
  (sha256 1970aa6d, *INFO length 001732). *INFO = the file-info
  command (resolves map-doc open item (e); UG *INF0 was a typo).

## M7 EXIT EVIDENCE — mandel7 on Tube (2026-12-18, owner photo)

- MODE 4 TUBE 3MHz DFS: mandel7 client-profile build (5,938 B, &C000)
  rendered the 30x30 inverted Mandelbrot in MODE 4 (self-switch VDU
  22,4 via OSWRCH-through-Tube worked) and printed **TIME: 11320 ms**.
- SCALE CHECK: 11,320 ms @ 3 MHz vs the old MODE 4 build's 11,310 ms
  @ 3 MHz — client profile performs IDENTICALLY (+10 ms = VDU
  self-switch overhead). Cycle-bound scaling holds across the table
  (host 2MHz ~18000 / Tube 3MHz 11320 / Tube 4MHz 8490 / JIT 360).
- PROVES (M7 exit, PLAN §8): same C calculation runs locally (host,
  prior runs) AND on the named second processor (this run); client
  identity (hello banner + message); output (MODE 4 render + TIME);
  return (ran to completion — TIME is the last statement); clock()
  OSWORD &01 host-forwarder CONFIRMED on hw; exec-address encoding
  (&C000 entry) CONFIRMED; &EA probe CONFIRMED (pass on Tube host,
  loud failure Tube-absent).
- 0006 memory layout VALIDATED BY EXECUTION (code &C000, stack below
  &F800, no overlap corruption — correct render). PAGE/HIMEM BASIC
  probe optional residual (not gating). 0006 -> ACCEPTED +
  OWNER-HARDWARE-VERIFIED.

## §13.3 ROM / banking configuration (owner, 2026-12-19)

- **Owner-supplied banking layout** (Master 128): **4 sideways RAM
  banks (banks 4-7)** + **4 banked ROMs available via 2 cartridge
  slots (banks 0-3)** = **8 addressable banks**. This is the §13.3
  deployment surface — "enough to start."
- **Owner requirement (verbatim intent)**: "We need to be able to
  build a valid 16K image which could then be placed in any available
  bank with *SRLOAD." The **bank used is decided by the user building
  with the tools, or at run time by the program checking what's
  available** — i.e. the image is **bank-agnostic** (no hard-coded
  bank; a flat 16K &8000-layout image), and the bank is a load-time /
  run-time choice.
- **Answers the §13.3 [Q-OWNER] list** (rom-image-format.md §8):
  - #1 (which bank/socket): **banks 4-7 = sideways RAM (*SRLOAD
    path); banks 0-3 = banked ROM via 2 cartridge slots** (physical
    ROM, owner tooling). IC27/IC41/IC37 specifics superseded by this
    8-bank statement.
  - #2 (deployment route): **sideways RAM via *SRLOAD** is the P1
    path (`*SRLOAD <file> 8000 <rom-id>`, rom-id 4-7 = W/X/Y/Z).
    EPROM burning = image-level only (owner hardware tooling, prior
    directive) — not a P1 blocker.
  - Addressing: the *SRLOAD recipe is **absolute** (&8000-&BFFF); the
    bbc-sideways.c OSWORD &42 pseudo-mode API is a separate route
    (bank 4 window) — P1 targets *SRLOAD/absolute per the owner.
- **Still open** (not P1 blockers): EEPROM programmer availability
  (only if physical ROM burning is ever wanted); Phase 3 language-ROM
  -in-C scope (separate scoping per PLAN §13.3).
