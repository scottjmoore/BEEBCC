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

1. **At most two sub-agents, disjoint trees only.** The director may run up
   to two sub-agents concurrently (owner policy change, 2026-12-16), and
   only when their editable trees are disjoint (e.g. `emulator` writing
   `artifacts/…` evidence alongside read-only `qa`). While they run, the
   director keeps working (see "Director utilisation") — never idle between
   dispatches. Process each report before launching further work. Sub-agents
   cannot spawn sub-agents (enforced by permissions).
2. **Model policy.** All sub-agent work runs on the Strata model above. Never
   override a sub-agent's model, and never launch a built-in agent (`general`,
   `explore`) that would inherit the main session's model. Never invoke Ollama
   agents or models (`ollama-coder`, `ollama-qwen35`, any `ollama/*` model):
   they share the same GPU as Strata and cannot run concurrently with it.
   **Owner policy change (2026-12-16, second change today — GPU topology):
   Strata runs on the RTX 2070 (8 GB) — NEVER two Strata sub-agents at the
   same time.** When two agents are needed, the second runs on **Basalt**
   (RTX 5060Ti, 16 GB): pass `model: basalt/qwen4-35b-a3b` (verified via
   the models tool 2026-12-16; standard tier) to the sub-agent tool. This
   explicit owner instruction is the ONLY exception to "never override a
   sub-agent's model", and applies only when a second concurrent agent is
   needed; single dispatches stay on Strata. The Strata endpoint check
   (127.0.0.1:8280) applies to Strata dispatches. [Compliance note: when
   this rule landed, two Strata agents were in flight; the newer (IMPL#5b,
   minutes old) was interrupted and re-dispatched on Basalt — the 2070
   returned to a single agent.]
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

## Director utilisation

The main agent (Basalt) is director, producer, and programmer — and must stay
productive while the one sub-agent runs. Report idle only when every pending
work item is genuinely blocked on the sub-agent's output.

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
- **Two-sub-agent ceiling.** Hard rule 1 still applies: at most two
  sub-agents concurrent, only with disjoint editable trees; the director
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

- `docs/progress.md` — running milestone log (start here).
- `docs/decisions/` — decisions and rejected alternatives (0000 = this framework).
- `docs/hardware/` — ROM references and unresolved discrepancies.
- `build/`, `artifacts/` — ignored local products: logs, maps, traces, evidence.