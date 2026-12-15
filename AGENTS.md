# BeebCC — OpenCode delivery framework

This repository implements PLAN.md: a C cross-compiler and SDK for the BBC Micro
family. PLAN.md is the contract; this file defines how the work is organised and
delegated. Read both, plus the latest state in `docs/progress.md`, before doing
implementation work.

## Pipeline

| Role | Model | Responsibility |
|---|---|---|
| Main agent — director/producer/programmer | Basalt `basalt/qwen4-35b-a3b` | Plans, integrates, fixes, owns `docs/progress.md` and milestone decisions. Delegates to sub-agents as needed. |
| `researcher` | Strata | Evidence gathering: inventory, upstream LLVM-MOS/SDK research, toolchain comparison, `docs/decisions/`, `docs/hardware/`. |
| `implementer` | Strata | Source code: `driver/`, `targets/`, `crt/`, `include/`, `lib/`, `tools/`, `tests/`, `examples/`, `bench/`. |
| `emulator` | Strata | Execution automation: B-Em/beebjit cold boot, output capture, traces, screenshots, hardware evidence. |
| `qa` | Strata | Independent verification against the published contract; reproduces and reports failures; never edits. |
| `performance` | Strata | `bench/` workloads, cycle/byte/stack measurement, regression policy (PLAN.md §10). |

Sub-agent definitions live in `.opencode/agents/`. The project `opencode.json`
restricts the main agent to launching exactly these five sub-agents; every sub-agent
runs on `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs` ("Qwen4-35B-A3B-256K (Strata)").

## Hard rules

1. **One sub-agent at a time.** Launch a single sub-agent, wait for its completion
   report, then launch the next. Never have two sub-agents active concurrently.
   Sub-agents cannot spawn sub-agents (enforced by permissions).
2. **Model policy.** All sub-agent work runs on the Strata model above. Never
   override a sub-agent's model, and never launch a built-in agent (`general`,
   `explore`) that would inherit the main session's model. Never invoke Ollama
   agents or models (`ollama-coder`, `ollama-qwen35`, any `ollama/*` model):
   they share the same GPU as Strata and cannot run concurrently with it.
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

## Delegation protocol

- Every task brief states: goal, milestone, the relevant PLAN.md sections (the
  public contract), constraints, reproduction steps, and the expected report format.
- QA briefs follow PLAN.md §11.6: give the contract and reproduction steps; QA
  tests independently and reports failures; the director owns fixes and retesting.
- Sub-agent reports are evidence for the director, not truth: verify before acting
  on them, and integrate the results yourself.
- If a sub-agent report is truncated or a task exceeds its step budget, re-dispatch
  with a narrower scope rather than assuming completion.
- Before delegating, confirm the Strata endpoint (127.0.0.1:8280) is reachable; if
  it is down, record the blocker in `docs/progress.md` instead of launching.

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

- `docs/progress.md` — running milestone log (start here).
- `docs/decisions/` — decisions and rejected alternatives (0000 = this framework).
- `docs/hardware/` — ROM references and unresolved discrepancies.
- `build/`, `artifacts/` — ignored local products: logs, maps, traces, evidence.