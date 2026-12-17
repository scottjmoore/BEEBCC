# 0004 — M2 ABI freeze decision

Status: **PROPOSED — SKELETON** (2026-12-17, director — drafted as
freeze-gate prep; finalizes at the M2 close gate after RUNTIME2
final evidence + freeze-prep conversions + QA#8 audit. Sections
marked PENDING update at the freeze turn; the deferral/limitation
lists below are stable from the current record).

## Context

M2 (PLAN §7) is the ABI-contract milestone. State at skeleton time:

- Rows 1-4 (ABI docs, structs/callbacks, interop, language probes):
  DONE (QA#5 audited).
- Row 5 (six bindings + OSFIND): DONE — 6/6 closed (OSWORD run-6
  PASS, deterministic; preservation table = ABI §1 feed).
- Row 6 (runtime core + feature table): DONE — RUNTIME2 final run
  green (24 PASS / 0 FAIL, processed 2026-12-17; feature table
  integrated `docs/feature-table.md`; costs banked; strncat NUL
  deviation RECORDED — disposition ACCEPT+RECORD).
- Row 7 (exit/BRK + reentrancy): DONE with recorded limitations
  (SPEC §7.1 published; injection probe UNAVAILABLE).
- Launcher (SPEC §6 runtime half): DONE — §6 gap CLOSED, ABI §4 row
  promoted [P→M], dual-emulator evidence.

Freeze-gate open items resolved as of this skeleton:

- Per-binding flag/clobber table: ABI.md §6 LANDED (14 bindings,
  aggregated from measured verdicts; §1 row [P]→[M]).
- SPEC [P] triage: 9 tags inventoried + assigned (rows 20/39/40 →
  runtime-core P6 feature table; row 38 enum layout → freeze-prep;
  row 51 page-one budget → recorded M6 deferral; row 292 §7 split —
  interop DONE [M], asm-side aggregate residual → freeze-prep).
- HWSP adjudication: CLOSED (docs/hwsp-adjudication.md — manifest
  stack.hw claim STANDS; the "page 0 below floor" reading was a
  runner-formula artifact; SP is an index, stack top &01F1 in
  range; refinement: entry-chain consumption ≈12-14 B, effective
  budget ≈241 B).

PENDING at skeleton time: freeze-prep conversions (asm-side
aggregate interop, enum layout, stack direction/alignment, OSWORD
true-overlong fix, exit/BRK S9 formula fix); runtime-core final
evidence + feature-table integration (docs/feature-table.md from
the RUNTIME2 proposal); QA#8 M2 close audit; SPEC [P] row
conversions at integration.

## Decision (proposed)

Freeze the BeebCC ABI at the M2 state, conditional on:

1. RUNTIME2 final evidence run lands green (fresh names; 151
   preserved entries intact; tree-drift baseline verified).
2. Freeze-prep conversions land, or are recorded as deferrals with
   evidence.
3. QA#8 (M2 close audit, PLAN §11.6 contract + independent
   reproduction) passes — the audit precedes the freeze record per
   the M1 precedent.
4. SPEC [P] rows converted to [M] with evidence refs, or deferred
   with record.

The frozen contract = SPEC (published §§5-7.1) + ABI (§§1-6,
§6 = per-binding table) + manifest (targets/model-b/manifest.txt,
KEY=VALUE per ADR 0002) + feature table (docs/feature-table.md).
Post-freeze contract changes require a new ADR + an ABI revision;
no silent edits to frozen text (precedent: the D1 contamination
correction required a recorded explanation everywhere).

## Recorded deferrals (frozen as known-unknowns)

- Page-one stack budget detail → M6 (the HWSP &0100-floor question
  is CLOSED by adjudication; the budget methodology rides M6).
- Double-open flip mechanism (handler-state attribution landed;
  mechanism unresolved — assume neither) → M3+.
- Disc-full BRK-chain armed rescue (unmeasured) → M3+.
- &B402 attribution → M3+.
- D9 OSCLI non-returning-command inventory → M3+.
- D7 OSGBPB-write half (op-0 A-not-success settled; write-half
  armed rescue open) → M3+.

Each deferral becomes an M3+ backlog item with a measurement plan.

## Recorded limitations (frozen as measured facts)

- Injection probe UNAVAILABLE (beebjit 0.9.8 has no IRQ/BRK
  injection control) — the reentrancy contract is stated from
  measured non-reentrancy facts (SPEC §7.1).
- Keyboard escape = documented gap (EMU#3b; RS423 &7D simulation
  is the keyboard-free route).
- MOS service vectors (BYTEV/FINDV/FILEV/GBPBV/WORDV) NOT honoured
  — direct-entry convention (launcher-relevant: BYTEV interception
  would diverge).
- strncat pinned-libc deviation: omits the mandatory NUL when
  strlen(src) ≥ n (target-only, disassembly-confirmed; host glibc
  passes) — RECORDED, not passed (STRNCAT-DEV split preserves the
  conformant expectation). **Disposition: ACCEPT + RECORD** (no
  lib/ wrapper now — upstream llvm-mos libc; M3+ candidate if a
  conformant strncat becomes needed).
- Atomics UNAVAILABLE (backend crash "unable to legalize
  G_ATOMICRMW_ADD") — not a pass; feature-table row.
- stdio input-side GAP (6 routines: getchar/fgetc/fgets wrap
  undefined __getchar; fopen/fflush __sysremove; fclose
  __osmaperrno) — feature-table rows.
- RS423-tap CR/LF artifacts (beebjit -terminal tap: VDU cursor
  commands with known end-of-line artifacts — M0 finding).
- NAUG divergences recorded per ADR 0003 (OSWORD &00 Y = data-char
  count, CR not counted; op-5 A=00 missing-file plain vs NAUG
  blanket; osgpbp PB a=00 vs "A preserved").

## Rejected alternatives

- Freeze at the M1 state: rejected — M2 measurements supersede the
  M1 provisional ABI rows (the promotion ledger exists precisely to
  convert them).
- Freeze without QA#8: rejected — the M1 precedent has the
  independent audit precede the close record.
- Defer the freeze to M3: rejected — M2 is the ABI milestone
  (PLAN §11); deferring stalls M3's contract base.

## Consequences

- M3+ builds on the frozen ABI; contract changes are ADR-gated.
- Deferrals seed the M3+ backlog with measurement plans.
- QA#8 pass + this record finalizing = M2 CLOSES; M3 consolidation
  begins.

## Evidence index

- SPEC.md §§5-7.1 (published contracts); ABI.md §§1-6 (§6 = the
  per-binding table).
- docs/hwsp-adjudication.md (HWSP CLOSED); docs/m2-abi-promotion.md
  (freeze ledger); docs/m2-freeze-plan.md (pipeline);
  docs/m2-acceptance-map.md (rows).
- artifacts/m0/, artifacts/m1/, artifacts/m2/ (bindings, launcher,
  exit/BRK runs 1-4, OSWORD runs 1-6, CLOSE/5b/5c, runtime-core
  final evidence — PENDING at skeleton time).
- RUNTIME2 8-part report (PENDING at skeleton time).