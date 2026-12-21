# 0000 — OpenCode delivery framework

Status: accepted · 15 December 2026

## Context

PLAN.md defines milestones M0–M8 for BeebCC and working rules for OpenCode (§11),
including an optional single QA sub-agent and a progress-log discipline. The project
needs an agent framework that can carry the plan to 1.0 under two constraints from
the project owner:

1. Sub-agents must run on the Strata model (`strata/qwen4-35b-a3b-gsq-rco-iq3_xxs`,
   "Qwen4-35B-A3B-256K (Strata)"); the main director runs on Basalt
   (`basalt/qwen4-35b-a3b`).
2. At most one sub-agent may be active at a time; one Strata sub-agent may run
   concurrently with the main agent.

## Decision

- Five sub-agents in `.opencode/agents/`, all pinned to the Strata model with
  `mode: subagent`: `researcher`, `implementer`, `emulator`, `qa`, `performance`.
  Roles map to plan workstreams: §4/§14 evidence, §5–§8 implementation, emulator and
  hardware automation, §9/§11.6 independent QA, §10 performance.
- The main agent (Basalt) remains director, producer, and programmer: it plans,
  integrates, fixes, and owns `docs/progress.md`.
- Project `opencode.json` denies the main agent's `subagent` action for every
  resource except the five framework agents. This enforces the model policy
  technically: built-in `general`/`explore` would inherit the main session's model
  and are blocked.
- Every sub-agent denies the `subagent` action, so nested spawning is impossible;
  serialisation reduces to "the director launches at most one at a time"
  (AGENTS.md hard rule 1).
- Per-role edit permissions keep writers out of other roles' trees and away from
  PLAN.md, AGENTS.md, and framework files. QA has no edit permission at all (§11.6).
- Step budgets cap each sub-agent run (40–60 steps); truncated work is re-dispatched
  with narrower scope rather than assumed complete.

## Rejected alternatives

- **Built-in `general`/`explore` sub-agents**: they inherit the parent model
  (Basalt) unless overridden per launch; that violates the all-Strata rule and they
  carry no role prompts.
- **More granular agents** (separate test author, release manager, documentation
  agent): serialisation makes handoffs expensive, and the five roles cover M0–M8
  cleanly. Revisit at M3 (test volume) or M8 (release process) if needed.
- **Plugin-enforced concurrency lock**: unnecessary; spawn permissions already
  prevent nesting, and a single-director launch rule is simpler and auditable.
- **V1-style agent files** (the opencode agent config dir, `permission:` map):
  deprecated; V2 `.opencode/agents/*.md` with `permissions` lists is used instead.
- **Ollama agents (`ollama-coder`, `ollama-qwen35`)**: legacy V1 definitions; the
  Ollama runtime shares the same GPU as Strata, so the two cannot run
  concurrently. Removed from the opencode agent config dir on 2026-12-15 at the
  owner's direction, and banned from invocation by AGENTS.md hard rule 2.

## Consequences

- Framework files (`.opencode/`, `opencode.json`, `AGENTS.md`) are director-owned;
  changes go through the main agent, never a sub-agent.
- Every sub-agent session starts with fresh context plus AGENTS.md; task briefs must
  be self-contained.
- The Strata endpoint (127.0.0.1:8280) must be up for any delegation; the director
  checks it before launching. PLAN.md §3's `make doctor` becomes the automated
  inventory once M0 delivers it.
- Director utilisation is codified in AGENTS.md (owner directive, 2026-12-15):
  the main agent works concurrently with the single active sub-agent —
  next-dispatch prep, director-owned docs, non-overlapping research,
  downstream artefacts, integration/hygiene — and may idle only when every
  pending item is blocked on the sub-agent's output.