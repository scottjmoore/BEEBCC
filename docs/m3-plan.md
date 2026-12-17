# M3 plan — "Correctness" (CLOSED 2026-12-17 — QA#9 PASS, recommendation CLOSE)

**M3 CLOSED 2026-12-17**: final --all run m3-suite-20261217-094017 =
17 legs, 15 PASS + 2 PARTIAL (m2-files discrepancy recorded verbatim;
exitbrk P5-(a) injection UNAVAILABLE — measured ceiling) → suite
VERDICT PARTIAL "recorded, not passes" exit 3 = the honest exit state.
QA#9 audit: 4/4 checks PASS, 0 [P] findings, 4 INFO observations
(progress.md close record). No freeze ADR (M3 is not an ABI gate).
Exit evidence: artifacts/m3/m3-exit-evidence-summary-20261217-101542.txt
(five §8:197/§8:204 mappings). M3+ backlog: deferral ledger below +
M3-surfaced items (a)-(e).

Contract: PLAN.md §8:197 (M3 · Correctness — "Automated language, ABI,
runtime and negative tests") + §8:204 ("M3 consolidates tests written
from M0 onward. Run the relevant subset at every milestone.") + exit
evidence: **independent expected results, corruption checks,
deterministic failure replay and regression fixtures**.
Baseline: **M2 CLOSED 2026-12-17** (b6c4738; ABI frozen per ADR 0004;
QA#5-#8 audits passed; feature table published).

## Scope interpretation

M3 consolidates the M0-M2 fixture/evidence discipline into an
automated, replayable regression suite:

1. **Language tests** — layout probes (P01-P15), interop (I01-I09 +
   I05-I09 aggregate conventions), enum layout (canary matrix +
   ladder), struct/union/bitfield probes.
2. **ABI tests** — binding preservation tables (SPEC §5 + ABI §6),
   carry/_ex conversions, stack direction/addressing (m2-stack
   probes), zp-profile assertions (rc31=8f, zp LENGTH=0), HWSP
   headroom formula.
3. **Runtime tests** — rt-* fixtures (mem/str/printf/fmt/wide),
   feature-table assertions (strncat-deviation signature, atomics
   UNAVAILABLE probe, stdio-GAP link-failure probes), lib/ utoa/itoa
   + cost probes (m2-libcost-probes record).
4. **Negative tests** — zp-overflow refusal, launcher refusals
   (BIG/MID/MIS), BRK-map outcomes (armed/unarmed), file-lock FATAL
   paths, BUILD-FAIL probes (signal/__assert probe-form FIX
   candidates — they are avail=ok 8/8, only the call-probe forms fail).
5. **Infrastructure** — host-oracle harness (the discipline that
   caught the fixture bugs pre-target; extend to all fixtures),
   deterministic failure replay (bail-retry + dev-run pattern + §9
   metas), per-milestone SUBSET runner (§8:204: "run the relevant
   subset at every milestone"), corruption checks (evidence-integrity
   automation: fresh_rid + no-overwrite + tree-drift baselines — the
   QA#8 discipline, toolized).

## Dispatch plan (draft — refine at each dispatch)

| Dispatch | Scope | Tree(s) | Status |
|---|---|---|---|
| M3-1 suite scaffold + language/ABI legs | orchestrator + manifest + subset selection + integrity checks + replay recording + tests/host/ scaffold; language/ABI legs wired + verified | tests/m3/, tests/host/, artifacts/m3/, build/m3/ | **DONE (2026-12-17)**: 17 legs wired; fix re-run Run A 9/9 + Run B 11/11 PASS, manifest-parse 17/17, integrity CLEAN/INTACT(1551); P1 selection-truncation defect (stdin consumption — beebjit-via-m0run) director-diagnosed + fixed (ed026d4: stdin isolation + parse guard + signal-death tightening APPROVED); ghost-run/stale-read incidents preserved (§9-honest); report: /tmp/opencode/beebcc-check/m3-1-report.txt (29,484 B) |
| M3-2 runtime/negative legs + replay mode | wire + verify execution of the 6 m3-2-scope legs (m2-files/files5c/closeout/exitbrk/runtime + launcher; B-Em hygiene); --replay-leg check mode (byte-identical verdict diff); oracle coverage extension (rt-* fixtures) | tests/m3/, tests/host/ | **DONE (2026-12-17)**: P1 17 legs as-run 15 PASS / 1 FAIL (m2-files — by-design ADR 0003 discrepancy flag, signature-verified QA#8 F7, kept unmasked) / 1 PARTIAL (exitbrk injection UNAVAILABLE); post-fix re-verify (04f72ff discrepancy mode): suite exit 3 = honest M3 state; P2 8 demos (5 byte-identical PASS incl. cross-HEAD + PARTIAL-leg; 3 DRIFT exit 1 kept — incl. the semantic-change demo proving the contract notices classification changes); P3 6/6 oracles byte-exact (rt-mem/rt-str/rt-fmt read-only stubs; rt-printf/rt-wide deferred with reasons); B-Em prereqs verified pre+post; report: /tmp/opencode/beebcc-check/m3-2-report.txt (17,713 B) |
| M3-3 final evidence run | full-suite --all run into artifacts/m3 + M3 exit-evidence summary + report | tests/m3/, artifacts/m3/ | **DONE (2026-12-17)**: final --all run m3-suite-20261217-094017 @ HEAD 47d3406 — 17 legs: 15 PASS / 0 FAIL / 2 PARTIAL (m2-files discrepancy recorded verbatim + exitbrk injection UNAVAILABLE) / 0 MISSING → VERDICT PARTIAL "recorded, not passes" exit 3 = EXACT expected state, zero deviation; parse guard 17/17; integrity CLEAN / INTACT(1551 Δ0, RUNTIME2 triple hash-verified) / CLEAN; walls 27m51s (legs 1661.3s — all within estimates); exit-evidence summary (five §8:197/§8:204 mappings) m3-exit-evidence-summary-20261217-101542.txt (8,795 B); 3 replay demos FROM final-run records byte-identical exit 0 (cross-HEAD determinism @ e6e55ed); M4+ usage doc tests/m3/README.md (1caf8e3); QA#9 handoff index + M3+ backlog (11 items) in report Parts 4-5; report: /tmp/opencode/beebcc-check/m3-3-report.txt (23,386 B) |

(Note: the original 4-dispatch plan consolidated into 3 by practice —
the old M3-4 replay+corruption scope folded into M3-1 (replay-command
recording + integrity checks landed) and M3-2 (check mode).)

## M3+ backlog candidates (M2 deferral ledger — correctness-scope items)

- Double-open flip mechanism (handler-state attribution landed;
  mechanism unresolved — assume neither).
- Disc-full BRK-chain armed rescue (unmeasured).
- &B402 attribution; D9 OSCLI non-returning inventory; D7 OSGBPB-write
  half.
- strncat lib/ wrapper candidate (deviation ACCEPT+RECORD'd; upstream
  llvm-mos libc).
- enum-runner scratch hardening (QA#8 F9).
- signal/__assert probe-form fixes (BUILD-FAIL artifacts).
- bem-meta rom_sha256 normalization; gap-reason label determinism
  (QA#8 F5/F9 nuances).
- (Page-one stack budget: **M6** per the M2 triage — not M3.)

### M3-surfaced items (durable record, 2026-12-17 — from M3-3 report Part 4)

(a) FILEV &212 attribution (DFS vs MOS generic) — m2-files5c measured
    it (PASS in the final run); the NAUG:11680 blanket claim remains
    adjudicated-against-by-measurement (ADR 0003).
(b) Injection-capable emulator need — exitbrk P5-(a) stays PARTIAL
    until one exists; candidate route: B-Em debugger-based injection
    (M0/M1 paste/debugger flows prove B-Em automation works; NOT
    evaluated — candidate, not a claim). Do NOT re-dispatch M3 for it.
(c) legs.conf wall-estimate refinement (informational; final-run
    actuals recorded in tests/m3/README.md + the M3-3 report; any
    refinement keeps the manifest-hash story intact — edit
    post-evidence, note it).
(d) Replay-record `leg:` field hardening (optional; v2 writer; the
    header-comment fallback is proven in practice).
(e) --milestone validation vocabulary extension for M4 scope tags
    (the parser is suffix-generic; the whitelist is the bound;
    recorded in tests/m3/README.md M4+ section).

## Design decisions (RESOLVED 2026-12-17, director — at M3-1 dispatch)

1. **Suite structure**: ORCHESTRATING suite (tests/m3/run-m3-suite.sh +
   legs.conf) invoking the EXISTING per-milestone runners UNMODIFIED
   (QA#8 reproduced 10 legs byte-identically through them — rewriting
   risks regressions; the deliverable is consolidation, not
   replacement). Existing runners are READ-ONLY for M3 dispatches;
   a runner that can't be orchestrated as-is gets REPORTED, not edited.
2. **Execution pattern**: the QA#8-proven git-archive snapshot harness
   (snapshot HEAD + symlinked tools/build-toolchain/build-upstream +
   fresh build/artifacts) — runner writes are disposable; verdicts are
   extracted from the snapshot; suite evidence → artifacts/m3/. This
   dissolves the override gap (only run-m2-runtime.sh has M2RUN_*
   overrides; 12 of 13 runners write defaults — the snapshot makes
   that safe). Dev iterations may run runners directly (fresh_rid);
   NEVER the runtime runner against artifacts/m2 (AUD append-mode).
3. **Replay unit**: per-leg — every run records the exact command,
   snapshot manifest, evidence dir, verdict lines, wall ms; replay =
   re-execute in a fresh snapshot + diff verdicts byte-identically.
   (--replay-leg check mode = M3-2; recording starts M3-1.)
4. **Emulator coverage**: runner-native only (beebjit legs + the
   runners' own B-Em legs — FILEDEM, launcher); the suite adds no
   B-Em legs (M2 precedent: dual coverage for file/launcher legs only).
5. **Host-oracle harness**: tests/host/ (NEW) — the permanent home of
   the runtime-core pattern (gcc harness, stubbed oswrch, fixtures
   #included; caught 6 fixture bugs pre-target). Scaffold M3-1, full
   coverage extension M3-2/3.
6. **Domains**: language / abi / runtime / negative / infra (multi-tag
   legs allowed; mapping in the M3-1 brief, director-reviewed).