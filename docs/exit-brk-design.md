# Exit/BRK design — normal exit, failure paths, interrupt contract (IMPLEMENTED)

Status: **IMPLEMENTED + MEASURED (EXIT/BRK dispatch, run-4 authoritative
2026-12-16)** — PARTIAL verdict (0 FAILs; P5-(a) injection UNAVAILABLE —
§9-honest). Contract published at SPEC §7.1; limitations recorded
(B-Em not run disclosed; &B402 skipped; discfill single-stack;
HWSP=&F1 tension → ABI-freeze top open question). All 7 decisions
held; the S4 unarmed control settled the CLOSE flip attribution
(handler-state). Evidence: artifacts/m2/bjj-{exn,efc,efi,bctl,bmos,
bcsq,dfl,esc,rent}-O0* + m2-exitbrk-summary{,-2,-3,-4}.txt.
Inputs: CLOSE's clean armed
re-measurement (landed 450f3c1), LAUNCH2's exit-shape handoff note,
IMPL#4/5b/5c BRK evidence (QA#7-audited), manifest claims.
Contract: PLAN §7 (exit/BRK paths) + m2-plan sequenced item 4.

## Scope (m2-plan item 4, verbatim)

"Exit/BRK paths (§7): normal exit, failed init, MOS BRK; restore claimed
vectors/workspace; test missing files, disk-full, Escape, repeated
execution. Interrupt-sensitive code: assembly wrappers first; async C
calls need a proven reentrancy contract (imaginary registers, compiler
static storage, both stacks, MOS restrictions, restoration of any
changed bank)."

## Settled facts (measured/landed — rely on these)

### Exit mechanism (current, proven)

- crt0: `main` return → `__exit_return` (`_fini`; **RTS to the caller**)
  — proven in every M1/M2 fixture (runs terminate cleanly to the MOS
  prompt under `*RUN`).
- Manifest rules: `entry` — "OS *RUN command JSRs to exec.base; return
  address on the hardware stack"; `return` — "payload RTSes to the
  caller; exit status in A (caller ignores it)".
- **LAUNCH2 handoff note (measured data point)**: the launcher adds NO
  exit machinery; refusal returns nonzero C via main (MOS ignores A per
  manifest rule; image-level evidence = diagnostic + payload-marker
  absence); the pass path returns through crt0 `__exit_return`
  (measured round trip BEEBCC DONE, both emulators); NO BRK handler is
  installed; op-5-probe-first avoids load-path BRK reliance.
- Consequence: the clean-exit path EXISTS and works; this dispatch
  FORMALIZES it (documented contract + tests), it does not invent new
  machinery.

### BRK facts (QA#7-corrected + CLOSE armed re-measurement)

- BRK traps ONLY when I=0 (entry I=0 measured: IFLAG=30, bit 2 clear;
  CLI-when-I=1 is the arming pattern).
- Default BRKV = **&B402** (measured header dump; attribution UNRESOLVED
  — &B402 < &C000 → not ROM-mapped; decision 3 keeps the optional probe).
- Rescue mechanism PROVEN (mos.h ERROR-PATH CONTRACT): save SP (TSX/
  STX) + resume address; handler at BRKV (&0202, RAM): SEI; count;
  TXS; JMP (resume); I=0 gate; disarm after. On rescue A/X/Y are NOT
  preserved. Platform installs NO handler — caller policy.
- **BRK-trapable map (current, clean measurements only)**:
  - empty name armed: **4/5 BRK+rescue**, 1/5 plain-first-iteration
    (5c syn1rep, deterministic);
  - digit-initial name armed: **2/3 BRK+rescue** (CLOSE syn2dp D01-03;
    iteration-1 plain carries a NON-ZERO handle — anomaly recorded);
  - **double-open: HANDLER-DEPENDENT FLIP (CLOSE)** — ARMED clean name
    → PLAIN RETURN (no BRK, no message; DP-RET, deterministic);
    UNARMED → FATAL ("File open" + "Bad program" + termination, 5b
    run 1). Mechanism UNRESOLVED (DFS should not branch on BRKV;
    candidates: 5b run-1's never-committed pre-fix binary/workspace
    differences). **The handler's presence can itself change the
    outcome — bindings/fixtures must assume NEITHER** (mos.h
    HANDLER-DEPENDENCE paragraph).
  - file-locked write/delete: **FATAL** ("File locked" + termination,
    unarmed; 5c write / CLOSE delete) — MOS error path, never BRK.
  - OSFILE A=5 missing: plain A=00 (clean); LOAD-class/A=255 missing:
    FATAL "File not found\r\r" + "Bad program" (clean).
  - 'Not found error' (NAUG:11278) NEVER appears on any path.
- MOS BRK (unarmed) → "Bad program" termination path — measured; the
  MOS error path never returns.

### Workspace/vectors claimed so far (manifest + platform)

- Hardware stack &0100-&01FF: MOS/interrupt-owned; payloads budget
  JSR/RTS depth against it (manifest stack.hw). LAUNCH2 measured
  caller frames at the transfer point = 6 B (entry JSR + crt0 jsr
  main + jsr tramp) — the budget methodology exists.
- Software stack &0800, 2 KiB, .noinit (stack.S; manifest stack.ram).
- Zero page &70-&8F: __rc0..__rc31 portable profile; NO spare scratch;
  ASSERT __rc31 == &8F (manifest zero_page).
- Vectors: BRKV &0202 is the only soft vector touched (caller policy);
  no IRQV/IRQ claims landed so far.
- Display ceiling &7C00; load.base &1900; capacity &6300.

### Emulator + evidence conventions (standing)

- beebjit: cwd build/upstream/beebjit; ASLR bail-retry (toolchain/pins.
  md); **beebjit version per-run (CLOSE D3 convention LANDED: git
  rev-parse + describe; v0.9.8 @ 0921eda; rom_sha256 + seed in per-run
  meta — the closeout runner is the pattern to copy)**.
- B-Em: isolated HOME=/tmp/opencode/bem-home (cfg model=3,
  vdfsenable=false — responder-check "Acorn DFS"/"format Acorn DFS"
  first; EMU#2 gate proven both directions); DFS ROM hash ea8230cf…
  per run; never the user's real B-Em config location; **streamcheck.py D-7
  root-fixed (16-pair bound) — raw captures now parse directly**.
- §9 discipline: fresh RUNDIR on every path incl. retry; timeouts/
  crashes = FAILED (kept); NMOS scans; zp-clean; ASCII-only; DFS names
  ≤7 uppercase; scratch discs for writes.

## RESOLVED design decisions

1. **Formal exit semantics**: exit status in A follows the manifest
   rule (caller ignores it) — the CONVENTION is: **0 = success;
   nonzero = failure class** (1 = refusal/error class, 2 = failed
   init, reserved for future classes). Failed-init reporting =
   **oswrch diagnostic + nonzero A** — the launcher refusal shape is
   the measured precedent (LAUNCH2 handoff: diagnostic + absence of
   side effects + nonzero C return). `_fini`/cleanup step: **restore
   any claimed vectors (BRKV) + I state BEFORE the RTS** — the
   "restore claimed vectors/workspace" requirement lands in crt0's
   `__exit_return` path as a fixture-observable convention (the
   platform itself claims nothing; callers that claimed must restore).
2. **BRKV policy formalization**: platform installs NOTHING (settled);
   caller obligation = **restore BRKV + I state after any armed
   phase** (mos.h contract). The CLOSE flip STRENGTHENS this: the
   handler's presence changes outcomes, so an UNRESTORED handler
   contaminates everything after it. Test: a deliberately-unrestored
   variant demonstrates the consequence (next phase's behavior
   changes) — evidence the obligation is real, not ceremonial.
3. **&B402 attribution — OPTIONAL P-item** (skip-sanctioned): routes
   (a) static pass — disassemble MOS init for writes to &0202/&0203
   (dis6502.py at artifacts/m2/diag-brk-static/); (b) runtime probe —
   beebjit trace of &0202 writes across boot. Value: documents what
   the default handler IS (feeds the MOS-BRK test expectation). If
   skipped, the MOS-BRK test records the observed behavior only.
4. **Reentrancy contract — SCOPED** (the provable subset; full async
   C reentrancy = recorded limitation unless cheaply provable):
   - (a) **Wrapper re-entry**: wrappers are tail-jmp/jsr to MOS — MOS
     is NOT reentrant during its own calls; a BRK/IRQ landing inside
     an OS call = death or undefined (measured precedent: error paths
     never return cleanly). Contract: **no C call may be in flight
     across an asynchronous event unless the window is proven** —
     probes measure what happens when a BRK/IRQ lands inside a wrapper
     call (beebjit IRQ injection: the 100 Hz sysVIA timer is the
     natural interrupt source; B-Em keyboard-scan finding: scan rides
     sysVIA IRQ, I=1 blocks it — V3 divergence candidate, EMU#3b).
   - (b) **Compiler static storage**: C statics are single-instance —
     non-reentrant by the C language model; documented, no probe
     needed (language fact).
   - (c) **Both stacks**: hardware-stack depth budget methodology
     EXISTS (LAUNCH2: 6 B caller frames measured); the dispatch adds
     an interrupt-nesting budget (IRQ entry depth vs stack.hw claim)
     and a software-stack headroom measurement.
   - (d) **Imaginary registers**: A/X/Y state at interrupt time —
     wrappers preserve NOTHING across an interrupt (documented
     limitation; the contract says: interrupt-sensitive code =
     assembly wrappers first, per PLAN §7:191).
   - (e) **Bank restoration**: tube disabled; display bank &3C00/&7C00
     via CRTC reg12 (video.c:946 chain, EMU#3b source work) — no bank
     claims landed; documented as "none claimed; if claimed, restore".
   - Deliverable shape: a documented contract (SPEC §7) + the measured
     provable subset (a/c probes) + (b/d/e) as documented facts.
5. **Disc-full (D7) — fill-loop recipe**: write a scratch disc
   (102,400 B: 40 tracks × 10 sectors × 256 B, docs/hardware/dfs-
   geometry.md) via OSFILE op-0 saves until DFS reports full; measure
   the error path (message + return/BRK/fatal?) on DFS 0.9; both
   emulators. The fill loop itself is a fixture (sequential saves of
   distinct names ≤7 uppercase; the DFS-full condition is the
   measurement trigger).
6. **Escape coverage**: RS423 paths ARE testable (IMPL#4 D2 pattern:
   ESC pass-through; OSRDCH blocking D1; OSWORD &00 C=1 semantics —
   OSWORD dispatch measures them; cross-reference its results).
   Keyboard path = DOCUMENTED GAP (EMU#3b: synthetic X events dead;
   real X session/hardware needed; harness parameterised for a future
   positive control). The dispatch covers RS423 escape paths + records
   the keyboard gap honestly.
7. **Repeated execution**: run the same image twice in sequence (state
   contamination check) — handle-allocation precedent from 5c2 (C0
   h=12/RO h=12 after close — reuse pattern); DFS dirty-after-rescue
   precedent (bank safe evidence before armed phases); test: run →
   exit → run again, both runs clean.

## Test scope (FINAL)

- **Normal exit**: fixture exits 0 via crt0 → MOS prompt; stream
  evidence (the round-trip pattern LAUNCH2 measured).
- **Failed init**: forced failure → diagnostic (oswrch) + nonzero-A
  convention + clean exit (no BRK storm) — launcher refusal shape as
  precedent.
- **MOS BRK**: unarmed BRK → "Bad program" termination (expectation
  documented; &B402 attribution feeds it if decision 3 runs).
- **Unarmed clean-name double-open control (CLOSE open question 1 —
  folded here)**: current binary, NO handler, clean names — isolates
  the armed-vs-default flip variable (binary/workspace vs handler
  state). Verdict either way is banked; this is the attribution
  experiment CLOSE recommended.
- **Vector/workspace restore**: armed fixture restores BRKV + I; a
  deliberately-unrestored variant demonstrates the consequence (the
  CLOSE flip makes this observable: next phase's double-open outcome
  changes) — evidence the obligation is real.
- **Missing files**: exit-path behavior after the measured fatal file
  errors (the BRK-trapable map above) — death IS the contract for
  those paths (documented); the test banks the map.
- **Disc-full (D7)**: fill-loop + error-path measurement (decision 5).
- **Escape**: RS423 paths (OSRDCH D2 pattern + OSWORD &00 C=1 from
  the OSWORD dispatch — cross-reference) + keyboard gap recorded.
- **Repeated execution**: two sequential runs clean (decision 7).
- **Reentrancy probes (the scoped subset)**: (a) BRK/IRQ landing
  inside a wrapper call — measured outcome; (c) interrupt-nesting
  depth vs stack.hw + software-stack headroom. (b/d/e) documented.

## Sequencing

- OSWORD (in flight, Strata): cross-reference for the escape test
  (OSWORD &00 C=1 semantics) — its results feed the escape-path
  expectations.
- Dispatch: **Basalt or Strata, whichever frees first after OSWORD**
  (tree overlap: tests/m2/ + targets/platform/bbc/). Trees:
  tests/m2/ (new fixtures + runner), targets/platform/bbc/ (crt0
  _fini convention IF needed — platform edit → bootstrap rc=0 +
  disclose), build/m2/, artifacts/m2/ (fresh evidence only).
- After: runtime core + optional-facility table (m2-plan items 1/5),
  then ABI freeze (item 6 — the freeze gate: every [P] → [M] +
  decision record; this dispatch converts the exit/BRK + reentrancy
  rows).

## Spec touchpoints when implemented

- SPEC §7: exit/BRK contract published (normal exit, failed init,
  MOS BRK, restore obligations, reentrancy contract scope — the
  provable subset + documented limitations).
- ABI.md: exit-status row + interrupt-safety annotations per binding
  (the proven-safe subset from decision 4).
- m2-acceptance-map: row 5 close-out + §7 items evidenced.