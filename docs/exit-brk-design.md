# Exit/BRK design — normal exit, failure paths, interrupt contract (DRAFT)

Status: **DRAFT — director pre-digest 2026-12-16** (skeleton while CLOSE +
LAUNCH run; open decisions to be settled when CLOSE's clean armed
re-measurement lands — its BRK-trapable map is a test-scope input).
Contract: PLAN §7 (exit/BRK paths) + m2-plan sequenced item 4. Builds on:
IMPL#5b/5c BRK evidence (QA#7-audited), crt0 exit path, manifest claims.

## Scope (m2-plan item 4, verbatim)

"Exit/BRK paths (§7): normal exit, failed init, MOS BRK; restore claimed
vectors/workspace; test missing files, disk-full, Escape, repeated
execution. Interrupt-sensitive code: assembly wrappers first; async C
calls need a proven reentrancy contract (imaginary registers, compiler
static storage, both stacks, MOS restrictions, bank restoration)."

## Settled facts (measured/landed — rely on these)

### Exit mechanism (current, proven)

- crt0: `main` return → `__exit_return` (`_fini`; **RTS to the caller**)
  — proven in every M1/M2 fixture (runs terminate cleanly to the MOS
  prompt under `*RUN`).
- Manifest rules: `entry` — "OS *RUN command JSRs to exec.base; return
  address on the hardware stack"; `return` — "payload RTSes to the
  caller; exit status in A (caller ignores it)".
- Consequence: the clean-exit path EXISTS and works; the exit/BRK
  dispatch FORMALIZES it (documented contract + tests), it does not
  invent a new mechanism. Failed-init reporting (nonzero A + diagnostic
  via oswrch) is a convention to define, not new machinery.

### BRK facts (QA#7-corrected map)

- BRK traps ONLY when I=0 (entry I=0 measured on this stack: IFLAG=30,
  bit 2 clear; CLI-when-I=1 is the arming pattern).
- Default BRKV = **&B402** (measured header dump, 5c runs; attribution
  UNRESOLVED — see open decision 3; &B402 < &C000 → not ROM-mapped).
- Rescue mechanism PROVEN (mos.h ERROR-PATH CONTRACT): save SP (TSX/
  STX) + resume address; handler at BRKV (&0202, RAM): SEI; count;
  TXS; JMP (resume); I=0 gate; disarm after. On rescue A/X/Y are NOT
  preserved. Platform installs NO handler — caller policy.
- Error-path map (clean measurements only): OSFILE A=5 missing → plain
  A=00; LOAD-class/A=255 missing → FATAL ("File not found\r\r" @DFS
  0x142A + "Bad program" @basic 0x3EA2 + termination); double-open
  UNARMED → FATAL ("File open" DFS-composed + termination); empty name
  armed → 4/5 BRK+rescue, 1/5 plain-first-iteration (5c syn1rep,
  deterministic). 'Not found error' (NAUG:11278) NEVER appears.
  Double-open/digit-initial ARMED = CLOSE P1 re-measuring (pending).
- MOS BRK (unarmed) → "Bad program" termination path — measured; the
  MOS error path never returns.

### Workspace/vectors claimed so far (manifest + platform)

- Hardware stack &0100-&01FF: MOS/interrupt-owned; payloads budget
  JSR/RTS depth against it (manifest stack.hw).
- Software stack &0800, 2 KiB, .noinit (stack.S; manifest stack.ram).
- Zero page &70-&8F: __rc0..__rc31 portable profile; NO spare scratch;
  ASSERT __rc31 == &8F (manifest zero_page).
- Vectors: BRKV &0202 is the only soft vector touched (caller policy);
  no IRQV/IRQ claims landed so far.
- Display ceiling &7C00; load.base &1900; capacity &6300.

### Emulator + evidence conventions (standing)

- beebjit: cwd build/upstream/beebjit; ASLR bail-retry (toolchain/pins.
  md); **version per-run now required (QA#7 D3 — CLOSE P2 landing the
  convention: git rev-parse/describe; expect v0.9.8 @ 0921eda)**.
- B-Em: isolated HOME=/tmp/opencode/bem-home (cfg model=3,
  vdfsenable=false — responder-check "Acorn DFS" first; EMU#2 gate
  proven both directions); DFS ROM hash ea8230cf… per run; never the
  user's real ~/.config/b-em.
- §9 discipline: fresh RUNDIR on every path incl. retry; timeouts/
  crashes = FAILED (kept); NMOS scans; zp-clean; ASCII-only; DFS names
  ≤7 uppercase; scratch discs for writes.

## Open design decisions (settle at dispatch; inputs noted)

1. **Formal exit semantics**: what the exit status in A means
   (convention: 0 = success, nonzero = failure class?); how failed
   init reports (oswrch diagnostic + nonzero A — same shape as the
   launcher refusal?); whether `__exit_return` needs a formal
   _fini/cleanup step (workspace/vectors restored BEFORE the RTS —
   the "restore claimed vectors/workspace" requirement).
2. **BRKV policy formalization**: platform installs nothing (settled);
   caller obligation = restore BRKV + I state after any armed phase
   (already in the contract); the dispatch tests the obligation
   (fixture that fails to restore → next run's behavior = the test).
3. **&B402 attribution** (optional, skipped twice — decide here):
   routes: (a) static pass — disassemble MOS init for writes to
   &0202/&0203 (dis6502.py exists at artifacts/m2/diag-brk-static/);
   (b) runtime probe — beebjit trace of &0202 writes across boot.
   Value: documents what the default handler IS (matters for the
   "MOS BRK" test expectations). Low priority; skip-sanctioned.
4. **Reentrancy contract scope** (the big design item): what is
   PROVABLE on this stack for async/interrupt-sensitive C calls —
   imaginary registers (A/X/Y state at interrupt time — wrappers
   preserve nothing across an interrupt); compiler static storage
   (no reentrancy; C statics are single-instance); both stacks
   (hardware &0100 depth + software &0800 — interrupt nesting budget);
   MOS restrictions (MOS not reentrant during its own calls — a BRK
   landing inside an OSBYTE/OSFILE call: what's safe?); bank
   restoration (via page registers — display bank &3C00/&7C00 per
   CRTC reg12; tube disabled). Deliverable shape: a documented
   contract (docs/ or SPEC §7) + assembly-wrapper-first rule + the
   subset of C calls proven safe by probe.
5. **Disc-full (D7) — owned here** (deferred from 5c): fill-loop
   recipe — write a scratch disc (102,400 B: 40 tracks × 10 sectors ×
   256 B) until DFS reports full; measure the error path (message +
   return/BRK/fatal?) on DFS 0.9. Test on both emulators.
6. **Escape coverage**: DOCUMENTED GAP for B-Em keyboard (EMU#3b:
   synthetic X events dead — real X session/hardware needed; harness
   parameterised for a positive control). RS423-path ESC IS testable
   and measured (IMPL#4 D2: ESC pass-through on RS423; D1 blocking
   OSRDCH) — the dispatch covers the RS423 escape paths + records the
   keyboard gap honestly.
7. **Repeated execution**: run the same image twice in sequence
   (state contamination check) — handle-allocation precedent from
   5c2 (C0 h=12/RO h=12 after close — reuse pattern); DFS state
   dirty-after-rescue precedent (bank safe evidence before armed
   phases); test: run → exit → run again, both runs clean.

## Test scope (draft — refine at dispatch)

- Normal exit: fixture exits 0 via crt0 → MOS prompt; stream evidence.
- Failed init: forced failure → diagnostic + nonzero-A convention +
  clean exit (no BRK storm).
- MOS BRK: unarmed BRK → "Bad program" termination (expectation
  documented; &B402 attribution feeds the expected message).
- Vector/workspace restore: armed fixture restores BRKV + I; a
  deliberately-unrestored variant demonstrates the consequence
  (next-phase behavior) — evidence the obligation is real.
- Missing files: exit-path behavior after the measured fatal file
  errors (5b/5c map) — does the program reach a documented exit, or
  is death the contract? (Map from CLOSE P1.)
- Disc-full (D7): fill-loop + error-path measurement (decision 5).
- Escape: RS423 paths (measured D2 pattern) + keyboard gap recorded
  (decision 6).
- Repeated execution: two sequential runs clean (decision 7).
- Reentrancy probes: the subset chosen by decision 4 (assembly
  wrapper + interrupt-window probes; beebjit-only first if B-Em
  timing is uncooperative).

## Dependencies / sequencing

- CLOSE (in flight): P1 clean armed re-measurement feeds the
  BRK-trapable map (test scope: missing-files + MOS-BRK expectations).
- LAUNCH (in flight): the launcher's refusal/exit shape should
  CONFORM to whatever formal exit semantics decision 1 settles — if
  CLOSE/LAUNCH land first, reconcile before this dispatch (the
  launcher uses the crt0 exit; no conflict expected, but the
  failed-init diagnostic convention should match).
- OSWORD dispatch (queued): independent; can run in parallel slots
  when free.

## Spec touchpoints when implemented

- SPEC §7: exit/BRK contract published (normal exit, failed init,
  MOS BRK, restore obligations, reentrancy contract scope).
- ABI.md: exit-status row + interrupt-safety annotations per binding
  (the proven-safe subset from decision 4).
- m2-acceptance-map: row 5 close-out + §7 items evidenced.