# tests/m3/ — M3 correctness-suite orchestrator

PLAN §8:197 (M3 · Correctness) + §8:204 (run the relevant subset at every
milestone). Design authority: docs/m3-plan.md (decisions RESOLVED
2026-12-17). M3-1 scope: orchestrator + leg manifest + language/ABI legs
wired and verified; runtime/negative legs wired in the manifest but executed
from M3-2; `--replay-leg` check mode is M3-2 (M3-1 records the commands).

## Run

    sh tests/m3/run-m3-suite.sh [--domains CSV | --legs CSV | --all]
        [--milestone m3-1|m3-2|m3-3] [--evidence-dir DIR]
        [--timeout-per-leg SECS] [--list]

- `--domains CSV` — legs whose domain tags intersect CSV, gated by
  `scope <= --milestone` (default m3-1 → 9 legs for `language,abi`).
- `--legs CSV` — exact leg ids; scope gate BYPASSED (explicit override,
  recorded in the snapshot manifest).
- `--all` — every wired leg regardless of scope (M3-3 final run).
- (no selector) — every leg with `scope <= --milestone` (11 legs at m3-1).
- `--evidence-dir` — suite evidence base; default `artifacts/m3`. DEV runs
  use /tmp dirs; the final evidence run is M3-3.
- Exit: 0 = all selected legs PASS + integrity CLEAN; 1 = any
  FAIL/MISSING leg, parse-incomplete manifest, or integrity VIOLATED;
  3 = no FAIL but PARTIAL verdicts present (recorded, NOT passes — §9).

## Design (summary)

1. **Orchestrates the existing runners UNMODIFIED** (read-only; QA#8
   reproduced 10 legs byte-identically through them). The suite adds no
   emulator coverage beyond the runners (decision 4).
2. **QA#8-proven git-archive snapshot harness**: snapshot committed HEAD,
   symlink `tools/` (so `m0run.sh` records the real HEAD), `build/toolchain`,
   `build/upstream` (no rebuilds); fresh `build/` + `artifacts/` inside the
   snapshot; `artifacts/{m2,launcher}/scratch` pre-created (QA#8 enum
   first-attempt gap — harness env, not a runner defect). Runner evidence
   writes land in the disposable snapshot; the suite extracts verdicts there
   and records its OWN evidence under `<evidence>/` (console/, verdicts/,
   replay/, integrity/).
3. **Replay unit = per leg**: exact command (env + runner + args), snapshot
   manifest sha256, HEAD + tree state, evidence dir, verdict lines, wall ms,
   exit — recorded under `<evidence>/replay/<leg>.txt`. Check mode (fresh
   snapshot + re-execute + byte-identical verdict diff) is M3-2.
4. **Verdict extraction** — first word after the verdict keyword, lowercased
   (substring matching breaks: exitbrk's PASS line contains "failed init").
   Modes: `standard` (pass/partial/fail keyword), `probe` (two-form runners:
   "see FAIL/FLAGGED/DEFECT" = FAIL else PASS), `exit` (rc==0 + PASS keyword
   on the console line), `runtime` (run-m2-runtime.sh's three exact forms).
   §9 overlays: rc 124 (timeout) = FAIL; rc >= 128 (signal death) = FAIL;
   PASS verdict + nonzero exit = PARTIAL (exit mismatch, honest); missing
   summary/verdict = MISSING (a failure).
5. **Integrity checks on every run**: tree-drift baseline (mtime+sha256 of
   tracked files, pre/post), no-overwrite spot-manifest (sha256 of ALL
   `artifacts/` except `artifacts/m3` — the RUNTIME2 triple included),
   contamination (`find -newermt <suite-start>`, pruning `.git`, `build/m3`,
   the evidence dir; must be 0).
6. **Selection-truncation guard (director fix B)**: `n_manifest` counted
   before the leg loop; `n_total != n_manifest` after → suite FAIL
   "manifest parse incomplete — stdin consumption suspected". Runner chains
   are invoked with `< /dev/null` (fix A) so no child can consume legs.conf
   via the loop's inherited fd 0 (beebjit -terminal reads stdin — the M3-1
   dev-run defect).

## m2-core legacy hatch (director-accepted)

`run-m2.sh` is deprecated + guard-blocked (exit 1) by default; it is wired
via its OWN documented escape hatch `BEEBCC_M2_LEGACY_RUN=1`, recorded in
the exact replay command. Inside the snapshot `artifacts/m2` is fresh, so
the overwrite hazard (fixed RUNIDs + m2-summary truncation) is structurally
absent. It is the sole coverage of layout P01-P15 + osbyte static
measurement (run-m2-agg.sh superseded interop I01-I04 but NOT layout/osbyte).
NEVER re-run the real-tree runner against `artifacts/m2` (AUD append-mode;
the RUNTIME2 triple is THE evidence set).

## M3-2 handoff

- Runtime legs (m2-runtime, launcher): B-Em at the runners' hardcoded path +
  isolated HOME hygiene (cfg model=3 + vdfsenable=false, responder-check);
  m2-exitbrk P5-(a) injection stays UNAVAILABLE (beebjit 0.9.8) — expect
  PARTIAL, record as measured.
- `--replay-leg` check mode + wall-time refinement of legs.conf estimates.
- Wall actuals so far (M3-1 dev runs): host ~0.4s, m0-probes ~5s,
  m1-manifest ~0.02s, m1-build ~3s, m1-neg ~12s, m2-core ~76s.