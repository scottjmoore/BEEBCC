# BeebCC — OpenCode delivery framework

This repository implements PLAN.md: a C cross-compiler and SDK for the BBC Micro
family. PLAN.md is the contract; this file defines how the work is organised and
delegated. Read both, plus the latest state in `docs/progress.md`, before doing
implementation work.

## Pipeline

| Role | Model | Responsibility |
|---|---|---|
| Main agent — director/producer/programmer | **Basalt** `basalt/qwen4-35b-a3b` (5060 Ti) | Plans, integrates, fixes, owns `docs/progress.md` and milestone decisions. Delegates to sub-agents as needed. |
| `implementer` | **Basalt** `basalt/qwen4-35b-a3b` | Source code: `driver/`, `targets/`, `crt/`, `include/`, `lib/`, `tools/`, `tests/`, `examples/`, `bench/`. (HEAVY: code generation, multi-file edits.) |
| `qa` | **Basalt** `basalt/qwen4-35b-a3b` | Independent verification against the published contract; reproduces and reports failures; never edits. (HEAVY: contract/architecture review.) |
| `researcher` | Strata `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs` | Evidence gathering: inventory, upstream LLVM-MOS/SDK research, toolchain comparison, `docs/decisions/`, `docs/hardware/`. (LIGHT: search/recording.) |
| `emulator` | Strata `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs` | Execution automation: B-Em/beebjit cold boot, output capture, traces, screenshots, hardware evidence. (LIGHT/mechanical.) |
| `performance` | Strata `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs` | `bench/` workloads, cycle/byte/stack measurement, regression policy (PLAN.md §10). (LIGHT/mechanical.) |

Sub-agent definitions live in `.opencode/agents/` — **the .md `model` field is
the routing authority**. The project `opencode.json` restricts the main agent to
launching exactly these five sub-agents. Basalt = RTX 5060 Ti (16 GB,
`--max-running 2`, 384K context (reduced from 512K to save VRAM), vision; proxy socket 127.0.0.1:8080 → direct
engine 8095 — always use 8080, the proxy allows switching models/engines).
Strata = RTX 2070 (8 GB, 256K context, 127.0.0.1:8280).

## Hard rules

1. **Concurrency: Basalt ≤2, Strata 1, disjoint trees only.** Never spawn more
   than two concurrent Basalt-backed sub-agents (`implementer`, `qa`) — this
   protects the 5060 Ti's `--max-running 2` slots (owner policy, 2026-12-17).
   Strata-backed sub-agents (`researcher`, `emulator`, `performance`) run
   SINGLE concurrent — RTX 2070 (8 GB) capacity, never two Strata at once.
   Max total concurrent workers = 3 (2 Basalt + 1 Strata), and only when their
   editable trees are disjoint (e.g. `emulator` writing `artifacts/…` evidence
   alongside read-only `qa`). If a batch needs more parallel workers: route
   overflow lightweight tasks to Strata or run them in waves. While they run,
   the director keeps working (see "Director utilisation") — never idle between
   dispatches. Process each report before launching further work. Sub-agents
   cannot spawn sub-agents (enforced by permissions).
2. **Model routing policy (owner policy, 2026-12-17 — supersedes the
   2026-12-16 all-Strata policy).** The `.opencode/agents/*.md` `model` field
   is the routing authority:
   - **Basalt `basalt/qwen4-35b-a3b`** (RTX 5060 Ti, 16 GB, `--max-running 2`,
     384K context, vision): heavy reasoning, primary orchestration, multi-file
     edits, code generation, architecture/contract review, vision/screenshot QA
     → `implementer`, `qa`.
   - **Strata `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs`** (RTX 2070, 8 GB, 256K
     context): lightweight, high-frequency, text-only/mechanical subagent tasks
     (quick file/codebase searches, log parsing, commit summaries, formatting
     checks, boilerplate drafting, simple triage, capture/measurement
     verification) → `researcher`, `emulator`, `performance`.
   Never override an agent's model assignment at dispatch; never launch a
   built-in agent (`general`, `explore`) for this project's work. Never invoke
   Ollama agents or models (`ollama/*`): they share the 2070 with Strata and
   cannot run concurrently with it. Before dispatching a Strata-backed agent,
   confirm the Strata endpoint (127.0.0.1:8280) is reachable; if it is down,
   record the blocker in `docs/progress.md` instead of launching. Basalt-backed
   dispatches need no endpoint check (the main session's provider — up whenever
   the session runs; proxy 127.0.0.1:8080 → direct engine 8095, use 8080).
   History: the 2026-12-16 GPU incident (two Strata agents on the 2070) is why
   Strata stays single-concurrent.
3. **Contract first.** PLAN.md and the target manifests govern. Sub-agents never
   edit PLAN.md, AGENTS.md, or framework files; only the director does.
4. **Evidence, not claims.** Check off PLAN.md items only when recorded evidence
   exists. A timeout, crash, or missing output fails a run. Unavailable is not
   passed; skipped tests do not count as passes.
5. **Keep the build local; never commit non-open-source material.** No unpinned
   network dependencies, no hard-coded home directories. Copyrighted manuals,
   ROMs, and disk images (`references/`, `*.pdf`, `*.rom`, `*.ssd`, `*.dsd`,
   `*.uef`) are gitignored and additionally blocked by the versioned
   pre-commit hook (`tools/githooks/pre-commit`; activate a fresh clone with
   `git config core.hooksPath tools/githooks`); keep such material outside
   version control entirely. Generated files stay out of source directories
   (`build/`, `artifacts/` are ignored).
6. **README currency before push (owner directive 2026-12-17).** The root
   README.md is the project front door: before EVERY `git push`, the
   director verifies it reflects current reality — status line (which
   milestones are closed/in progress), install/setup steps (bootstrap,
   emulator + ROM prerequisites, doctor/install), toolchain usage (driver
   flags, make targets, suite/bench entry points, emulator invocations),
   and the repo map. Any change to user-facing surface (driver flags,
   tools, targets, build steps, milestone state) updates README.md in the
   same work package; a push that leaves the README stale is a mistake.
7. **Pre-launch path validation (owner directive 2026-12-20).** Every
   test-runner emulator launch (beebjit/b-em via m0run or direct) must
   validate the referenced disc/image/ROM paths BEFORE launching:
   fail-fast loud (FAIL/UNAVAILABLE + skip the launch) — never consume
   emulator time on a missing/empty/broken path ("a missing disc must
   never be run as if it were evidence", run-neg.sh `disc_ok` pattern).
   Self-built images with read-back verification count as validated.
8. **Suite-run integrity discipline (2026-12-20 — after two measured
   VIOLATED runs).** While a suite run is active (run-m3-suite.sh in
   flight), NOBODY — director included — commits, edits tracked tree
   files, or runs anything that writes artifacts/ or build/. Director
   parallel work is limited to read-only investigation and drafting
   OUTSIDE the tree; otherwise wait. Integrity VIOLATED = suite FAIL
   (§9) — never waived; leg outcomes from the frozen snapshot remain
   valid as data, the verdict stays FAIL until a clean rerun.

## Engineering discipline (owner directive 2026-12-26 — M9 audit corrective, ADR 0020)

Root cause of the escaped qualification defects (F01–F07, ADR 0020): green
results were treated as sufficient, oracles echoed implementation assumptions,
and missing evidence read as pass. Permanent requirements:

1. **Requirements before implementation.** Every non-trivial package states the
   precise requirement, its authoritative source/specification, pre/post-
   conditions, explicit invariants, valid and invalid inputs, expected failure
   behaviour, boundary conditions, independent acceptance criteria, and the
   evidence that establishes completion. Keep traceability requirement →
   implementation → test → evidence.
2. **Test-first defect correction.** Reproduce against the original revision,
   establish an independent expected result, write a regression that FAILS
   against that revision, implement the fix, show the regression passes,
   exercise neighbouring valid/invalid cases, preserve the original failure
   evidence. A regression that cannot distinguish the defective from the
   corrected implementation is inadequate.
3. **Independent oracles.** A reference evaluator must not silently reproduce
   the assumptions of the implementation it verifies. Use authoritative C
   semantics, the established target ABI, hand-derived examples, independently
   implemented reference logic, and direct pinned-compiler experiments. Host C
   semantics are NOT assumed to match the 16-bit BeebCC target. Disagreement
   with an oracle is investigated on both sides — never resolved by changing an
   expected result to obtain green.
4. **Negative and mutation testing.** Every material qualification mechanism
   must demonstrate that it detects incorrect behaviour: inject disposable
   mutations (C/asm fixtures, evaluator operations, target execution, result
   aggregation, evidence records, configuration manifests, completion
   conditions, summary generation) before AND after the observation boundary;
   record mutation, expected detector, actual detector, diagnostic produced,
   detected?, and every surviving mutation with its explanation. Never mutate
   the real compiler installation or permanent golden evidence.
5. **Independent QA.** Implementer and QA remain separate roles. QA establishes
   its own expectations and devises boundary cases BEFORE reviewing the
   implementer's conclusions, and actively hunts false-positive PASS. The
   director independently verifies material claims and inspects code paths. At
   most ONE delegated worker at a time.
6. **Evidence integrity.** A PASS requires positive evidence that every required
   operation completed correctly. Missing, malformed, incomplete, stale or
   contradictory required evidence never produces PASS. Count distinct logical
   checks, executed corpus records, configurations, compiler invocations, target
   executions, individual observations, negative controls, replays and
   unavailable routes SEPARATELY; repeated configurations are not new coverage.
7. **Honest claims.** No unsupported absolutes ("fully verified", "no possible
   failures", "complete compatibility", "exhaustively tested",
   "production-ready") unless the evidence establishes that exact scope. State
   limitations and residual risks explicitly.

Prioritise correctness, simplicity, maintainability, reproducibility and honest
evidence over development speed and test counts.

## Release and branch governance (owner directive 2026-12-24 — supersedes 2026-12-21; plan §2.1/§2.2)

Milestone integration model (BEEBCC-Development-Plan.md is the companion
plan; root PLAN.md remains the contract):

- **One persistent integration branch per milestone** (`milestone/m9` …
  `milestone/m17`). Create/resume from verified main; record the fork
  SHA + intended minor. Keep it until owner acceptance + merge to main;
  never reset shared history; delete only with authority.
- **Packages develop on short-lived work branches** (`work/mN/...`) off
  the live milestone tip. EVERY intermediate PR targets that milestone
  and advances it by EXACTLY +0.0.1 (both mirrors: driver BEEBCC_VERSION
  + Makefile VERSION). Refresh the destination tip + retest if the base
  moved (concurrent PRs: the second re-bumps and reruns).
- **Final PR is milestone/mN → main** (promotion: +0.1.0, patch zero, in
  a dedicated release-preparation commit). Explicit OWNER acceptance of
  the tested candidate SHA is required before that merge. Next milestone
  starts from the accepted, merged main. M9→1.1.0 … M17→1.9.0; no
  automatic 2.0.0.
- **CI enforcement (§2.2)**: `.github/workflows/version-bump.yml`
  (check name retained for main protection) triggers on main +
  milestone PR targets; verifies the event's exact base/head (actual
  head, not the synthetic merge), both mirrors at both ends, pair policy
  (intermediate=patch, promotion=minor patch-zero, approved
  maintenance=patch; direct feature PRs to main rejected), and fails a
  stale target (base != destination tip). Fixtures:
  `tests/ci/test-version-bump.sh` (46 cases; run locally on any change
  to the checker/workflow/contract). Until enforcement is demonstrated
  on a live PR, record the manual equivalent (plan Appendix C) for every
  PR.
- **Never** bypass protection, push directly to main, force-update
  shared history, delete milestone branches early, tag, or publish —
  only authorised remote operations. Main stays protected (PR-only,
  required check `version-bump`).
- Hotfix route: separate reviewed patch PR against main (patch +0.0.1);
  bring the fix into the active milestone via an intermediate patch PR.

## Delegation concurrency (owner directive 2026-12-24 — overrides hard rule 1's ceiling)

At most ONE delegated worker at a time. Independent QA in a separate
turn; when independent review is unavailable, record it clearly (plan
§4.2/Appendix B). Provider/endpoint rules (Basalt 8080 proxy, Strata
8280 proxy) unchanged.

## Owner interaction — question formatting (owner directive, 2026-12-20)

- ANY information required from the owner — decisions, approvals,
  preferences, clarifications, confirmations, direction choices,
  owner-side pending items surfaced in status reports — MUST be asked
  through opencode's `question` tool, formatted as explicit questions
  with concrete options. Never leave a required information need as a
  prose list at the end of a turn.
- Recommended option first, suffixed "(Recommended)" where the
  evidence supports one. Multiple independent needs → ONE `question`
  call with multiple questions. Free-form ("type your own") stays
  available via the tool.
- Decisions recorded from an answer land in the owning record
  (decision record / progress.md) in the same work package.

## Throughput & concurrency rules (owner policy, 2026-12-17)

1. **Protect Basalt's 2 slots** (`--max-running 2`): never spawn more than two
   concurrent Basalt-backed sub-agents. Overflow lightweight tasks → Strata
   (serial) or run them in waves. The director shares Basalt: while two
   Basalt sub-agents run, the director's own turns compete for slots — keep
   director turns concise while sub-agents run.
2. **Preserve prefix-cache hit rate**: keep system prompts, repository context,
   and instructions stable across turns; don't inject volatile timestamps or
   unnecessary boilerplate at the top of prompts; group shared codebase reads
   so Basalt's prefix cache stays hot.
3. **Minimize uncached prefill contention**: don't fire large, fresh, unrelated
   prompts at Basalt simultaneously. Stagger big context reads; delegate quick
   lookups to Strata-backed agents.
4. **Keep thinking/output concise**: prefer structured diffs, targeted edits,
   and direct answers over verbose re-reads or rewriting entire files.

## Delegation protocol

- Every task brief states: goal, milestone, the relevant PLAN.md sections (the
  public contract), constraints, reproduction steps, and the expected report format.
- QA briefs follow PLAN.md §11.6: give the contract and reproduction steps; QA
  tests independently and reports failures; the director owns fixes and retesting.
- Sub-agent reports are evidence for the director, not truth: verify before acting
  on them, and integrate the results yourself.
- If a sub-agent report is truncated or a task exceeds its step budget, re-dispatch
  with a narrower scope rather than assuming completion.
- Before delegating to a Strata-backed agent (`researcher`/`emulator`/
  `performance`), confirm the Strata endpoint (127.0.0.1:8280) is reachable; if
  it is down, record the blocker in `docs/progress.md` instead of launching.
  Basalt-backed dispatches (`implementer`/`qa`) need no endpoint check (the
  main session's provider).

## Director utilisation

The main agent (Basalt) is director, producer, and programmer — and must stay
productive while sub-agents run (up to three per hard rule 1: Basalt-backed ≤2
+ Strata-backed 1). Report idle only when every pending work item is genuinely
blocked on sub-agent output.

While a sub-agent is active, the director works in parallel on:

1. **Next-dispatch preparation** — draft the brief, gather exact paths,
   versions, and inputs, and pre-verify prerequisites (the B-Em check before
   the emulator dispatch is the model example).
2. **Director-owned trees** — `docs/progress.md`, `docs/decisions/`,
   `AGENTS.md`, and framework files: record findings, draft decision records,
   keep the log current.
3. **Non-overlapping research** — read-only investigation of `references/`,
   `artifacts/`, upstream sources, and the web that does not touch the active
   sub-agent's editable trees.
4. **Downstream artefacts** — SPEC.md/ABI.md inputs, test plans,
   acceptance-checklist mappings, and next-milestone skeletons.
5. **Integration and hygiene** — verifying sub-agent claims, committing and
   pushing finished evidence, reviewing results against the contract.

Hard constraints on parallel work:

- **No file conflicts.** The director never edits anything inside the active
  sub-agent's editable trees while it runs (e.g. never touch targets/,
  toolchain/, build/, artifacts/ while `implementer` is active). Needed
  changes there are queued for after the sub-agent completes.
- **Concurrency ceiling.** Hard rule 1 still applies: Basalt-backed sub-agents
  ≤2 concurrent (5060 Ti `--max-running 2`), Strata-backed single (2070
  capacity) — max three total, only with disjoint editable trees; the director
  keeps working alongside them.
- **Prompt turnover.** When a sub-agent report lands: spot-verify, record in
  `docs/progress.md`, commit evidence, dispatch the next sub-agent — no gap
  between completion and the next dispatch.
- **Idle is a decision, not a default.** Before ending a turn with no
  sub-agent running, inventory pending work (queued briefs, draftable docs,
  open research questions, hygiene items). Only then may the director go
  idle — and say so explicitly.

## Milestone workflow (PLAN.md §11)

1. Read the repository instructions, PLAN.md, current contracts, and the last
   milestone report (`docs/progress.md`). Inspect existing tools and fixtures
   before creating replacements.
2. Work the earliest incomplete milestone. Make the smallest runnable change with
   a test. Keep architecture changes separate from unrelated cleanup.
3. Run the relevant commands and log actual outcomes. If a tool is missing, record
   the gap, use another valid route where possible, and continue independent checks.
4. Preserve failing cases. Change an expected result only with independent evidence
   and a recorded explanation.
5. Update `docs/progress.md` after every work package: milestone, changed files,
   exact commands, passing/failing/unavailable cases, memory and cycle deltas,
   remaining risks, and the next action.

## Records

- `README.md` — project front door (status, install, toolchain usage);
  kept current before every push (hard rule 6).
- `docs/progress.md` — running milestone log (start here).
- `docs/decisions/` — decisions and rejected alternatives (0000 = this framework).
- `docs/hardware/` — ROM references and unresolved discrepancies.
- `build/`, `artifacts/` — ignored local products: logs, maps, traces, evidence.