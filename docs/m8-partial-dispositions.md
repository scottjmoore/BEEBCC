# M8 WP4 — PARTIAL disposition analysis (four recorded PARTIAL legs)

Source: qa subagent analysis 2026-12-19 (read-only, HEAD `c9b1e33`,
evidence from committed artifacts only — no emulator runs). Persisted
by the director for the 1.0 release decision (m8-plan WP4 / decision
#4). Contract anchors: PLAN §12:2, §9 record discipline.

**Baseline:** suite `m3-suite-20261218-225722` — exactly 4 PARTIAL
legs (m2-files, m2-exitbrk, m5-sideways, m5-adfs), 0 FAIL. The later
`234837` run had clean legs but integrity VIOLATED → invalid; the
clean-window corrective rerun is pending (required for WP4 RC
baseline parity).

## Overall recommendation

**SHIP-WITH-DOCUMENTED-LIMITATIONS** — all four PARTIALs are
defensible for the 1.0 claim under §12:2:

- **m2-files** — reference-document (NAUG) divergence, measurement-
  adjudicated (ADR 0003), vector-attributed to the MOS generic
  handler. No product defect. LOW.
- **m2-exitbrk** — beebjit 0.9.8 injection-surface ceiling (no IRQ/
  BRK injection control); reentrancy contract published from measured
  synchronous facts. No product defect. LOW.
- **m5-adfs** — beebjit/B-Em ADFS !Boot gap, control-proven against a
  genuine Acorn disc (MasterWelcome equally silent); product
  hardware-verified (owner D10 real Master 128 + two-stage recipe).
  No product defect. LOW.
- **m5-sideways** — benign on its leg surface (W3/X2 proven inherent
  to DFS SRAM 1.04 directory state machine, 38/40 green, user-side
  ≥&5000 + small-transfer workaround). **BUT** the compatibility
  matrix must explicitly scope the sideways surface to the proven
  small-transfer envelope and name the M6 D7 finding (silent all-zero
  read-back at all lengths, crash N≥1024, under -master; real-hardware
  behavior untested — D-D load-bearing) as known-unresolved and
  out-of-proven-surface. MEDIUM (W3/X2); **HIGH-if-advertised (D7)**.

**Fix-first candidate (only if the owner wants large sideways
transfers advertised in 1.0):** the load-bearing step is the owner
real-hardware large-transfer test (harness-side small-medium; library
hardening alone is unverifiable without it). Everything else ships.

## Per-leg detail

### 1. m2-files — OTHER (recorded NAUG divergence)

- Sub-checks: 17 PASS / 1 FAIL — the FAIL is the runner's by-design
  NAUG-discrepancy flag (FAIL M): OSFILE A=5 (catalogue) on a missing
  file returns plain A=00, contradicting NAUG:11680-11681's blanket
  "never returns 0 or 2" (m2-files-summary-4.txt:132-137). Suite maps
  FAIL + exact signature → PARTIAL (fail-safe; tests/m3/README.md:64-91).
- Attribution (5c, supersedes the runner's legacy "unresolved"
  wording): FILEV=&FF1B, FINDV/GBPBV/BYTEV in the MOS ROM band → MOS
  generic answered A=5; DFS participates via filing-system messages
  (progress:1481-1486). The A=255 LOAD path does produce the DFS
  error — NAUG holds for load, not A=5.
- Ledger: 0004 recorded-limitations bullet (NAUG divergences per
  ADR 0003) + QA#8 F7. Not one of the 6 deferrals.
- Release-note wording: measured MOS-generic behavior on the declared
  configuration (os12.rom + dfs09.rom); SDK follows measurement
  (ADR 0003); A=255 load path raises the documented DFS error.

### 2. m2-exitbrk — EMULATOR-PLATFORM LIMITATION

- Sub-checks: 35 PASS / 0 real FAIL / 1 UNAVAILABLE — P5-(a): BRK/IRQ
  landing *inside* a wrapper call is injection-untestable (beebjit
  0.9.8 has no IRQ/BRK injection control; the 100 Hz sysVIA timer
  cannot be aimed deterministically — run-m2-exitbrk.sh:48-50, :816).
- Contract already carries it (0004 limitation bullet 1; SPEC §7.1
  stated from measured non-reentrancy facts). B-Em side never run
  (disclosed since M2 — unchanged).
- Release-note wording: injection-verified interrupt behavior is not
  claimed; the contract is stated from measured facts.
- Fix-first not viable in-harness (needs beebjit upstream feature or
  real hardware) — out of 1.0 scope.

### 3. m5-sideways — PLATFORM ROM LIMITATION + unresolved D7 surface (the release-gating leg)

- Sub-checks: 38/40 boundary suite green; 2 FAILs preserved: W3
  (first page≥1 read after prime returns zeros-once) + X2 (&3F3F
  read-back) — console/m5-sideways.log:26-29. Library code UNCHANGED
  (comment-only); no test weakened.
- Root cause: W3/X2 PROVEN INHERENT — DFS SRAM 1.04 directory state
  machine (M5-2c threshold sweep dbg17: prime W-src &4800 FAILS /
  &5000 passes; 10 absorb/dummy variants fail; lib buffers
  necessarily < threshold; no fix within constraint). Dual-emulator
  agreement + ROM identity + owner-hw agreement on small transfers.
- D7 extension (M6, docs/hardware/dfs-sram-directory-state-machine.
  md): srcopy 4,096 B pseudo-transfer at ≥&5000 under -master:
  **silent data loss (all-zero read-back) at EVERY length** + crash
  at N≥1024. Attribution OPEN (neither cleanly library nor confirmed
  beebjit artifact). **D-D load-bearing: large-transfer fidelity
  NEVER established on emulators OR real hardware.** Owner hardware
  verified small transfers only.
- Disposition: SHIP **only with explicit surface scoping** — (a) API
  proven on the M5 boundary surface (38/40; W3/X2 ROM-inherent with
  ≥&5000 + small-transfer workaround); (b) large transfers /
  bbc_sd_copy OUT of the proven surface — D7 finding named, "do not
  use for data-critical transfers pending the owner hardware test."
  Consistent with the M6 record ("M6 close does NOT depend on D7").

### 4. m5-adfs — EMULATOR-PLATFORM LIMITATION (product hardware-verified)

- Sub-checks: all pass except recorded UNAVAILABLE II2 — beebjit
  v0.9.8 -master + ADFS boot read-back (!Boot non-execution,
  control-proven: genuine Acorn MasterWelcome.adl equally silent;
  Model B DFS control + M5-1 E1 pass the same invocation → emulator-
  side gap, NOT a builder defect).
- Gap since filled: owner two-stage DFS-bootstrap recipe (beebjit
  ADFS verification — m5-demo leg 30/30 GREEN); **D10 owner-hardware
  gate SATISFIED 2026-12-17** (real Master 128 + LDR drive 4:
  Shift-boot !Boot AUTO-execution, full demo stream on photo 3,
  ASSET00-19 write-back). Residual: gw companion NOT live-tested
  (stretch; owner used native .adl route).
- Optional non-required fix: fold the proven two-stage recipe into
  run-m5-4.sh II2 to turn the leg green (§11.5 evidence exists) —
  DEFERRED tonight (minimize change surface before the rerun; recorded
  as an M8 stretch candidate).

## UNVERIFIED flags for the director (from the qa analysis)

1. "9 recorded limitations" (progress:2373-2374) vs 8 bullets in
   0004:111-136 — minor records inconsistency; fix in the WP2
   records-sync pass.
2. No clean-window suite rerun since the getchar commit (`234837`
   integrity-invalid) — corrective rerun pending; required for WP4
   RC baseline parity.
3. D7 large-transfer real-hardware behavior — open by record
   (load-bearing for advertising large sideways transfers).
4. Owner D10 photos not yet archived at artifacts/m5/owner-hw-test/
   (pending follow-up, non-blocking per progress:3879-3881).
5. m2-files runner FAIL-M wording still says attribution "unresolved"
   — superseded by the 5c vector-level measurement; runner deliberately
   untouched, so the leg output alone does not carry the resolution.
6. m2-exitbrk B-Em side never exercised (disclosed since M2,
   unchanged).

## Ledger mapping

- m2-files, m2-exitbrk → 0004 recorded **limitations** (direct hits).
- m5-sideways, m5-adfs → **M5/M6 milestone records** (the M2 ledger
  predates them, as expected): m5-acceptance-map rows 4-5/9, M5 close
  record, D7 state-machine doc (M6 row 9).
- None of the 6 deferrals or the 11-item M3+ backlog causes any of
  the four legs.