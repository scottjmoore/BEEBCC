# 0004 — M2 ABI freeze decision

Status: **ACCEPTED — M2 CLOSED** (2026-12-17, director — finalized after:
RUNTIME2 final evidence (green 24/0) + freeze-prep (all 4 probes landed,
5 conversions) + QA#8 M2 close audit (evidence base SOUND; 10/10 legs
byte-identical) + freeze-integration pass (residual [P] rows converted/
deferred) + fix-first list cleared (F1-F4)).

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

PENDING at skeleton time — **ALL LANDED + processed 2026-12-17**:
freeze-prep conversions (asm-side aggregate interop I05-I09, enum
layout canary, stack direction/alignment + exit/BRK S9 formula fix,
OSWORD true-overlong run-7); runtime-core final evidence (green
24/0) + feature table integrated (docs/feature-table.md); QA#8 M2
close audit (evidence base SOUND); SPEC [P] conversions at the
freeze-integration pass (rows 20/39/40/296 + ABI:105; row 51
recorded deferral).

## Decision (final)

Freeze the BeebCC ABI at the M2 state. Conditions — ALL SATISFIED:

1. ✅ RUNTIME2 final evidence run green (RUNNER EXIT 0; 13 fresh /
   151 preserved provably intact via find -newermt; NO tree drift).
2. ✅ Freeze-prep conversions landed (all 4 probes: OSWORD
   true-overlong run-7; stack direction/alignment + S9 formula fix;
   enum layout canary; asm-side aggregate I05-I09) — 5 conversions
   + row-51 recorded deferral.
3. ✅ QA#8 passed (evidence base SOUND; 10/10 reproduction legs
   byte-identical; report: /tmp/opencode/beebcc-check/qa8-report.txt)
   — audit preceded this record per the M1 precedent.
4. ✅ SPEC [P] rows converted or deferred with record (five
   freeze-prep conversions + SPEC 20/39/40/296 + ABI:105 at the
   freeze-integration pass; row 51 RECORDED DEFERRAL → M6).

The frozen contract = SPEC (published §§5-7.1) + ABI (§§1-6,
§6 = per-binding table) + manifest (targets/model-b/manifest.txt,
KEY=VALUE per ADR 0002) + feature table (docs/feature-table.md).
Post-freeze contract changes require a new ADR + an ABI revision;
no silent edits to frozen text (precedent: the D1 contamination
correction required a recorded explanation everywhere).

## QA#8 verdict + freeze-rule fulfillment (2026-12-17)

QA#8 (M2 close audit, PLAN §11.6): **EVIDENCE BASE SOUND** — 10/10
reproduction legs PASS (runtime override-only per the AUD append-mode
constraint; OSWORD/stack/enum/agg/bindings/closeout/launcher/exitbrk;
negative zp-overflow refusal re-derived; manifest check PASS); every
reproduced verdict, disc hash, image size, and probe line byte-identical
to the committed record; zero evidence overwrite, zero contamination;
tree clean. Findings F1-F4 (fix-first) CLEARED: F1 (MEDIUM) probe
breakdown banked to artifacts/m2/m2-libcost-probes.txt (persistent
evidence store); F2 freeze-plan citation fixed; F3 SPEC §5 citation
+= summary-7; F4 SPEC §7.1 header cites summary-5 §C (post-HWSP
text). F5/F7/F8/F9 informational — recorded, no action.

**Freeze rule** (SPEC "Freeze rule"): the §2–§3 [P] rows are ALL
converted to [M] by target-verified probes EXCEPT row 51 (page-one
stack budget), which carries a RECORDED DEFERRAL → M6 — a known-unknown
in the deferral ledger, not a layout-verification gap (the HWSP stack
claim is resolved by adjudication, docs/hwsp-adjudication.md; stack
direction/alignment measured, m2-stack-summary-4.txt). The
binary-compatibility claim proceeds on the converted rows; row 51
rides M6. This record satisfies the rule's "recorded in
docs/decisions/ with the probe evidence" requirement.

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
  **ERRATUM (2026-12-19, external review wave 2 — frozen text preserved
  above)**: corrected by disassembly (bytes:
  docs/hardware/mos-vector-table.md): BYTEV/WORDV honoured at entry on
  BOTH ROMs; GBPBV/FINDV/FILEV honoured on os12, bypassed at entry on
  MOS 3.20 (absolute stubs). Launcher caveat survives reframed: the
  wrappers do not inspect vector state.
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
  exit/BRK runs 1-5, OSWORD runs 1-7, CLOSE/5b/5c, runtime-core
  final evidence + freeze-prep evidence: m2-osword-summary-7,
  m2-stack-summary-4, m2-exitbrk-summary-5, m2-enum-summary,
  m2-agg-summary{,-2,-3}; lib/ cost-probe record
  artifacts/m2/m2-libcost-probes.txt — F1 fix).
- RUNTIME2 8-part report: /tmp/opencode/beebcc-check/runtime2-report.txt
  (transcribed); freeze-prep report: freeze-prep-report.txt
  (director-transcribed); QA#8 report: qa8-report.txt (verdicts +
  findings recorded above).