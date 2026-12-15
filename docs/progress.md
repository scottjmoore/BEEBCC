# Progress log

Per PLAN.md §11.7 every work package records: milestone, changed files, exact
commands, passing/failing/unavailable cases, memory and cycle deltas, remaining
risks, and the next action. Oldest entries first. Check off PLAN.md items only when
evidence exists here.

---

## 2026-12-15 — Framework setup (pre-M0)

- Milestone: none (framework only).
- Changed files: `.opencode/agents/{researcher,implementer,emulator,qa,performance}.md`,
  `opencode.json`, `AGENTS.md`, `docs/decisions/0000-opencode-framework.md`,
  `.gitignore`, `docs/progress.md`.
- Verified: Strata endpoint `127.0.0.1:8280` serves `qwen4-35b-a3b-gsq-rco-iq3_xxs`
  (status `loaded`, context 262144). OpenCode model registry lists
  `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs` (variants: low, none, budget).
- Commands: `curl -s -H "Authorization: Bearer <configured key>" http://127.0.0.1:8280/v1/models`
  → model listed and loaded.
- Risks: an already-running session may not list the new agents in its sub-agent
  catalog until reload; new sessions pick them up automatically. Strata output cap
  is 32768 tokens per config — keep sub-agent briefs scoped.
- Owner directive (same day): legacy Ollama agents (`ollama-coder`, `ollama-qwen35`)
  removed from `~/.config/opencode/agent/`. Ollama shares the GPU with Strata and
  must never be invoked concurrently — recorded as AGENTS.md hard rule 2 and in
  decision 0000.
- Smoke test (same day): launched the `qa` sub-agent (session `ses_d8451c022ffemqD6vMJRS4qzMC`)
  with a read-only verification brief. Result: PASS — agent discovered, ran on Strata
  (endpoint served the session; agent file pins
  `strata/qwen4-35b-a3b-gsq-rco-iq3_xxs`), correctly reported role, single-concurrency
  rule, all five framework agents, and confirmed consistency with PLAN.md §11.6.
  No files modified, no shell commands run (permissions held).
  Observations: §11 calls QA "optional" while the framework defines it as a standing
  role (compatible); step budgets (40–60) require narrower re-dispatch for large
  briefs (already an AGENTS.md rule).
- Next action: M0 — repository/tool inventory (delegate to `researcher`), then the
  smallest LLVM-MOS probe and zero-page allocation measurement (PLAN.md §4).