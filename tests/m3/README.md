# tests/m3/ — M3 correctness-suite orchestrator

PLAN §8:197 (M3 · Correctness) + §8:204 (run the relevant subset at every
milestone). Design authority: docs/m3-plan.md (decisions RESOLVED
2026-12-17). M3-1 scope: orchestrator + leg manifest + language/ABI legs
wired and verified; runtime/negative legs wired in the manifest but executed
from M3-2; `--replay-leg` check mode IMPLEMENTED in M3-2 (suite v2).

## Run

    sh tests/m3/run-m3-suite.sh [--domains CSV | --legs CSV | --all]
        [--milestone m3-1|m3-2|m3-3] [--evidence-dir DIR]
        [--timeout-per-leg SECS] [--list]
    sh tests/m3/run-m3-suite.sh --replay-leg LEGID [--replay-record FILE]
        [--evidence-dir DIR]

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

## Replay-check mode (`--replay-leg`, M3-2 · suite v2)

Consumes the recorded `replay/<leg>.txt` of a PRIOR suite run, builds a
FRESH snapshot harness (git archive HEAD + tools/toolchain/upstream
symlinks + fresh build/artifacts + scratch pre-create), re-executes the
EXACT recorded command (env prefix + timeout + runner, `< /dev/null`), and
diffs the verdict byte-identically against the recorded verdict:

    sh tests/m3/run-m3-suite.sh --replay-leg m2-stack \
        [--replay-record FILE] [--evidence-dir DIR]

- Record source: `--replay-record FILE` explicitly, else the LATEST
  `$EVID_BASE/m3-suite-*/replay/<leg>.txt`. Check mode NEVER fabricates a
  record: with no record to consume it exits 2 with guidance (re-recording
  = a normal suite run).
- PASS ⇔ verdict_class match AND verdict_line byte-identical (cmp of the
  two extracted lines; `verdict-diff.txt` in the evidence dir). Exit-code
  drift surfaces through the §9 classification overlays (EXIT-MISMATCH /
  TIMEOUT / SIGNAL-DEATH prefix lines embed the rc), so it changes the
  verdict line and fails the byte-diff honestly.
- HEAD mismatch is RECORDED, not gating: the verdict diff is the contract,
  so determinism spanning a code change is a stronger demo than same-HEAD.
- Mutually exclusive with selectors/`--list` (rc 2); the record's `leg:`
  field must equal the requested leg; the record's runner path must match
  the manifest runner (rc 2 otherwise); no integrity checks in replay mode
  (the full-suite run owns those).
- Exit: 0 = byte-identical; 1 = DRIFT (§9: replay drift = FAILED replay,
  recorded never masked); 2 = usage/record problems (no verdict produced).
- Evidence: `$EVID_BASE/m3-replay-<leg>-<stamp>/` (record-consumed.txt,
  console/, verdict-recorded.txt, verdict-replayed.txt, verdict-diff.txt,
  replay-check-summary.txt).
- Classification is ONE shared implementation (`classify_leg_result`) used
  by both the suite run_leg path and check mode — no divergence risk
  between a recorded verdict and its replay diff.

## m2-files discrepancy treatment (director design decision 2026-12-17)

The m2-files runner carries a BY-DESIGN FAIL flag: probe M measures
OSFILE A=5 on a missing file → plain return A=00 (P1=RESUMED-PLAIN),
which contradicts NAUG:11680-11681's blanket "never returns 0 or 2".
The director adjudicated (docs/progress.md M2 file-bindings: measurement
on the pinned ROMs outranks the NAUG blanket claim; attribution DFS vs
MOS generic — FILEV &212 hook state — is a 5c measurement), QA#8 F7
recorded the flag as informational, and ADR 0003 §Consequences states
"Runner FAIL lines against reference claims are EXPECTED OUTPUT, not
defects". Root-cause verified by signature match: the runner's stable
wording "discrepancy recorded for the director" (run-m2-files.sh:445)
is present in the M2-era evidence (artifacts/m2/m2-files-summary-4.txt)
AND in the M3-2 suite run (085110 console + snapshot summary) — same
measurement, same flag.

A suite whose verdict is permanently FAIL carries no regression signal,
so the leg's expected stable state is "discrepancy flag recorded":
verdict-mode `discrepancy` (legs.conf, m2-files ONLY) — FAIL + the EXACT
signature in the summary → PARTIAL (recorded, NOT a pass; same semantics
as exitbrk's injection UNAVAILABLE; exit-3-on-PARTIAL convention). The
RAW verdict line is preserved verbatim; a `note:` field in the per-leg
records explains the downgrade. FAIL-SAFE: the downgrade requires the
exact signature (grep -qF) — runner wording change → no downgrade →
leg FAILs → suite notices. Unknown FAIL lines still FAIL (exit 1).
The runner is UNTOUCHED (read-only); the treatment lives in the suite.
This is NOT weakening an expectation: the expectation is documented
(QA#8 F7 + ADR 0003 §Consequences + the director adjudication above).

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
   snapshot + re-execute + byte-identical verdict diff) IMPLEMENTED M3-2 —
   see "Replay-check mode" above.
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
- `--replay-leg` check mode: IMPLEMENTED (suite v2) — see above. Remaining
  M3-2 item: wall-time refinement of legs.conf estimates (post-run, from
  P1 actuals).
- Defect fixed M3-2 (found by dev testing, §9 honest record): a value-taking
  option given WITHOUT its value made dash's `shift 2` fail without consuming
  the argument → the arg loop spun forever printing the error (observed with
  `--replay-leg`; same latent hang existed for --milestone/--domains/--legs/
  --evidence-dir/--timeout-per-leg since M3-1, never tested valueless).
  Fixed: every value-taking option guards `$# -ge 2` first (rc 2 with a
  clear message). The runaway dev process was killed by exact PID (never
  pkill -f).
- Wall actuals so far (M3-1 dev runs): host ~0.4s, m0-probes ~5s,
  m1-manifest ~0.02s, m1-build ~3s, m1-neg ~12s, m2-core ~76s.
- Wall actuals (M3-3 FINAL run 094017, all within manifest estimates):
  host-oracles 0.5s, m0-probes 4.3s, m1-manifest 0.02s, m1-build 2.6s,
  m1-neg 11.5s, m2-core 75.4s, m2-bindings 141.9s, m2-osword 201.7s,
  m2-stack 20.9s, m2-enum 61.9s, m2-agg 20.8s, m2-files 41.7s,
  m2-files5c 31.5s, m2-closeout 21.0s, m2-exitbrk 194.2s, m2-runtime
  782.8s, launcher 48.7s; legs sum 1661.3s, suite wall 27m51s. The
  legs.conf estimate refinement stays deferred (M3+ backlog: estimates
  are informational, not gates; the final-run manifest hash stays intact).

## M4+ usage — the suite IS the per-milestone subset runner (§8:204)

PLAN §8:204: "Run the relevant subset at every milestone." How M4+ invokes
this suite (documented at M3 close, 2026-12-17):

1. **Per-dispatch subset runs** — select the relevant legs:
   - `sh tests/m3/run-m3-suite.sh --domains <csv> --milestone <bound>`
     (scope gate: legs with scope <= bound whose domain tags intersect);
   - `--legs <csv>` for exact leg ids (scope gate BYPASSED — explicit
     override, recorded in the snapshot manifest);
   - dev iterations: `--evidence-dir /tmp/...` (artifacts/m3 stays for
     evidence runs only; fresh stamp names per run, never overwrite).
2. **Milestone close** — the `--all` full-suite evidence run into
   artifacts/m3 (M3 precedent: m3-suite-20261217-094017). Every run carries
   the integrity checks; the no-overwrite manifest covers ALL recorded
   artifacts/ evidence except the suite's own dir, so accumulated M4+
   evidence dirs are corruption-checked automatically.
3. **Exit conventions** (honoured by any CI/wrapper): 0 = all selected legs
   PASS + integrity CLEAN; 1 = any FAIL/MISSING leg, parse-incomplete
   manifest, or integrity VIOLATED; 3 = no FAIL but PARTIAL verdicts present
   (recorded, NOT passes — §9). A PARTIAL close is a valid honest state;
   exit 1 is never masked.
4. **New legs** — append to legs.conf (10 fields) with the new milestone's
   scope tag (m4-N); the `--milestone` validation vocabulary
   (m3-1|m3-2|m3-3) and the scope-suffix parser must be extended when the
   first M4 leg lands — recorded extension point (NOT done in M3 scope;
   the parser is suffix-generic, the validation whitelist is the bound).
5. **Replay** — every run records per-leg replay commands under
   `<evidence>/replay/<leg>.txt`; `--replay-leg LEGID [--replay-record
   FILE]` consumes them for the byte-identical verdict diff (exit 0/1/2).
   Replay drift = FAILED replay (§9), recorded never masked.
6. **Append-mode safety** — runners with append-mode audits (m2-runtime's
   AUD) stay safe through the snapshot harness (fresh EV per snapshot);
   NEVER re-run a real-tree runner against a recorded evidence dir. The
   M4+ runners follow the same snapshot pattern (suite decision 2).