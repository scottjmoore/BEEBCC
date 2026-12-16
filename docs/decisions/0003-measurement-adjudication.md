# 0003 — Measurement adjudication policy (measurement beats reference claims)

Status: **Accepted** (2026-12-16, director — codification of practice
applied since IMPL#4/5b; no new behavior introduced).

## Context

The reference material (NAUG, MRM, and friends — PLAN §14 reference
register) describes MOS/DFS behavior across the whole BBC Micro family
and its OS/DFS version range. The project runs against PINNED ROMs
(MOS 1.20 / DFS 0.90 / BASIC 1982 — docs/hardware/rom-versions.md,
hashes recorded per run per PLAN §9). Reference claims and pinned-ROM
measurements have diverged repeatedly:

- NAUG:11680's blanket "never returns 0 or 2" vs OSFILE A=5 missing
  name plain-returning A=00 (IMPL#5b P1; runner FAIL M by design;
  vector-level attribution resolved by IMPL#5c: MOS generic answered,
  DFS via the filing-system protocol).
- NAUG:11227 "preserved A = action number" vs OSGBPB PB returning
  A=00 on DFS 0.9 (IMPL#5c).
- NAUG:11278 "Not found error" message — ABSENT from every capture
  (QA#7 audit; recorded in the mos.h ERROR-PATH CONTRACT).
- NAUG's OSRDCH no-character ambiguity vs D1=BLOCKING on target
  (IMPL#4 — the NAUG ambiguity settled by measurement).
- Attribute echo +14 = $0A (bit 3 written + bit 1 also set — DFS
  sets more than NAUG's "DFS only uses bit 3"); C=1 block-update
  next-addr quirk (+1..+4 rewritten — semantics unclear, observation
  recorded); the CLOSE armed-vs-default double-open flip (measured,
  mechanism unresolved).

Ad-hoc handling each time invites inconsistency: some sessions treat
the reference as authoritative, others the measurement, and verdict
lines can overstate (QA#7 D1: a contaminated probe produced a
"CONFIRMED+RESCUED" verdict line that the raw data did not support).

## Decision

1. **Measurement on the pinned ROMs outranks reference-document
   claims** for all behavior questions (return values, carry, flags,
   messages, error paths, termination semantics). The reference
   describes a family/range; the pinned ROMs are the execution target.
2. **Discrepancies are RECORDED, not hidden**: the runner flags them
   (FAIL/NOTE lines by design — e.g. FAIL M for NAUG:11680); SPEC/ABI
   entries cite BOTH the measured value and the reference claim with
   citations (NAUG line numbers; mos-bindings.md items).
3. **Attribution at the cheapest sufficient level**: vector-level
   where cheap (5c's FILEV/FINDV/GBPBV/BYTEV header dump), ROM-string
   offsets where the message matters (DFS composition evidence),
   static passes where they decide a test expectation. Unresolved
   mechanisms are recorded UNRESOLVED with candidates (the CLOSE
   flip), never papered over.
4. **Verdict lines track raw data**: a verdict may only claim what
   the capture supports (QA#7 D1 lesson — contaminated probes do not
   confirm anything); raw captures are the evidence, decoded summaries
   are interpretation.
5. **Reference corrections are proposals**: when measurement
   contradicts a reference reading, the correction is recorded in
   docs/hardware/ (mos-bindings.md items, rom-versions.md) — the
   reference register itself is never edited.

## Consequences

- Runner FAIL lines against reference claims are EXPECTED OUTPUT, not
  defects (the discipline working); QA audits check the honesty of
  the flags, not just the verdicts.
- New discrepancies found in any milestone follow the same path:
  measure → record both sides → cite → attribute where cheap.
- The ABI freeze gate (m2-plan item 6) consumes this: [P]→[M]
  conversions cite measurements; deferred rows cite the recorded
  discrepancy or deferral reason.
- Cost: reference claims require citation overhead in SPEC/ABI text
  (accepted — the citations are the audit trail).