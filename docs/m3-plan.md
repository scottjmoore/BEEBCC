# M3 plan — "Correctness" (director skeleton, 2026-12-17)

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
| M3-1 suite scaffold | regression-runner skeleton + subset selection + host-oracle harness integration | tests/ (new m3/ or runner consolidation), tools/ | **next** |
| M3-2 language+ABI fixtures | consolidate M2 language/ABI probes into the suite + regression fixtures | tests/ | queued |
| M3-3 runtime+negative fixtures | consolidate rt-*/negative probes; feature-table assertions | tests/ | queued |
| M3-4 replay+corruption | deterministic failure replay + evidence-integrity automation | tests/, tools/ | queued |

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

## Open questions (resolve at M3-1 dispatch)

- Suite structure: consolidate the existing per-milestone runners
  (m0run.sh, run-m1-*.sh, run-m2-*.sh) vs a new tests/m3/ suite that
  orchestrates them? (§8:204's deliverable is the SUBSET runner; the
  per-milestone runners remain the implementations.)
- Host-oracle harness location (tools/ vs tests/host/).
- Deterministic failure replay unit: single fixture vs full runner
  leg (the dev-run/bail-retry pattern suggests per-leg).
- Emulator coverage per leg: beebjit-only vs dual (B-Em legs are
  expensive; M2 precedent = dual for file/launcher legs only).