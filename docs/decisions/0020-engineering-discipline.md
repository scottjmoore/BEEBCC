# 0020 — Engineering discipline after the M9 qualification audit

Status: **ACCEPTED — established 2026-12-26 (owner corrective directive;
branch work/m9/10-oracle-replay-hardening, M9 PR-A).** Provenance: external
independent audit of the M9 qualification system reproduced defects F06/F07
and confirmed the coverage-accounting gap, on top of the earlier F01–F05
series. The audit's core finding: green results are insufficient — a suite
that cannot reliably identify incorrect behaviour cannot establish compiler
correctness.

## Root-cause analysis — why these defects escaped implementation + QA

The escaped defects (F01 sweep-accumulation loss, F02 crashed-program PASS,
F03/F04 branch governance, F05 replay validation, the evaluator unary `!`
inversion, F06 conditional type/value coupling, F07 replay-manifest
completeness, and executed-records-taken-as-distinct-coverage) share five
root causes:

1. **Oracles echoed the implementation.** The reference evaluator both
   computed expected values and embodied the implementation's assumptions, so
   a wrong evaluator (`!` inverted; `cond` deriving type by executing the
   unselected branch) produced wrong "expected" output that the corpus matrix
   happily matched. QA reviewing the same oracle inherited the same
   assumptions. PLAN §5 M9.2 already warned: agreement among compiler options
   is a cross-check, not a correctness proof.
2. **Missing evidence read as pass.** Validators checked presence/counts, not
   positive evidence that every required operation completed — empty replays,
   substituted configurations, and crashed programs reached PASS.
3. **No test-first gate.** Defects were found by external audit, not by the
   project's own regressions; fixes lacked a regression that failed against
   the original revision at the time the defect was introduced.
4. **Negative/mutation testing was ad hoc.** Mechanisms were not proven to
   detect injected wrong behaviour; surviving mutations were not systematically
   sought or explained.
5. **Coverage accounting conflated counts.** Executed records were tallied as
   distinct logical checks; the per-category guard missed cross-category
   duplicates, inflating the "distinct" claim.

## Decision

Adopt the seven engineering principles — requirements-before-implementation,
test-first defect correction, independent oracles, negative/mutation testing,
independent QA, evidence integrity, honest claims — as permanent repository
requirements. They are codified in AGENTS.md "Engineering discipline" and
reinforced role-specifically in `.opencode/agents/implementer.md` and
`.opencode/agents/qa.md`. Automated checks are added where practical (replay-
manifest validation, coverage-accounting regressions, mutation fixtures);
procedural overhead is deliberately kept low to avoid documentation churn.

## Consequences

- Every future defect correction is test-first and mutation-proven.
- Every material qualification mechanism must demonstrate detection of
  incorrect behaviour before its PASS is trusted.
- Distinct logical checks, executed records, configurations, compiler
  invocations, target executions, observations, negative controls, replays and
  unavailable routes are counted SEPARATELY; repeated configurations are not
  new coverage.
- Unsupported absolutes ("fully verified", "complete compatibility",
  "exhaustively tested", "production-ready") are prohibited unless the evidence
  establishes that exact scope.
- Owner acceptance of the M9 candidate remains gated on this corrective
  package; M9 promotion to 1.1.0 stays suspended until then.