# tests/m3/ — M3 correctness-suite orchestrator

PLAN §8:197 (M3 · Correctness) + §8:204 (run the relevant subset at every
milestone). Design authority: docs/m3-plan.md (decisions RESOLVED
2026-12-17). M3-1 scope: orchestrator + leg manifest + language/ABI legs
wired and verified; runtime/negative legs wired in the manifest but executed
from M3-2; `--replay-leg` check mode IMPLEMENTED in M3-2 (suite v2).

## Run

    sh tests/m3/run-m3-suite.sh [--domains CSV | --legs CSV | --all]
        [--milestone m3-1..m3-3|m4-1..m4-3|m5-1..m5-5] [--evidence-dir DIR]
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
symlinks + conditional build/qual-venv symlink + fresh build/artifacts +
scratch pre-create), re-executes the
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
   `build/upstream` (no rebuilds), and `build/qual-venv` WHEN the live tree
   has it (M9.1 D-HIGH: the gitignored optional CPU venv must reach the
   headline `qual-pilot` leg; absence stays an explicit runner UNAVAILABLE,
   never a fake pass — fixture: `test-snapshot-provisioning.sh`); fresh
   `build/` + `artifacts/` inside the snapshot; `artifacts/{m2,launcher}/scratch`
   pre-created (QA#8 enum first-attempt gap — harness env, not a runner
   defect). Runner evidence writes land in the disposable snapshot; the suite
   extracts verdicts there and records its OWN evidence under `<evidence>/`
   (console/, verdicts/, replay/, integrity/).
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
   `artifacts/` EXCEPT `artifacts/m4` — the live M4 evidence dir; suite v3:
   `artifacts/m3` FROZEN, joined the RUNTIME2 triple as protected
   recorded evidence), contamination (`find -newermt <suite-start>`,
   pruning `.git`, `build/m3`, the evidence dir; must be 0).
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
2. **Milestone close** — the `--all` full-suite evidence run into the
   milestone's evidence dir (M3 precedent: m3-suite-20261217-094017 into
   artifacts/m3; M4 close per D6: full M4 scope `--milestone m4-3` + the
   M3 `--all` regression, both into artifacts/m4/ with fresh names).
   Suite v3 no-overwrite manifest: ALL recorded `artifacts/` evidence
   EXCEPT `artifacts/m4` (the live M4 evidence dir) — `artifacts/m3`
   joined `artifacts/m2` (RUNTIME2) as FROZEN evidence at M4-3, so
   accumulated M4+ evidence dirs are corruption-checked automatically.
3. **Exit conventions** (honoured by any CI/wrapper): 0 = all selected legs
   PASS + integrity CLEAN; 1 = any FAIL/MISSING leg, parse-incomplete
   manifest, or integrity VIOLATED; 3 = no FAIL but PARTIAL verdicts present
   (recorded, NOT passes — §9). A PARTIAL close is a valid honest state;
   exit 1 is never masked.
4. **New legs** — append to legs.conf (10 fields) with the new milestone's
   scope tag (m4-N). DONE at M4-3 (suite v3, D6): the `--milestone`
   validation vocabulary is m3-1..m3-3|m4-1..m4-3|m5-1..m5-5 (M3 backlog
   item (e) ABSORBED; m5-N added at M5-5 close, director 2026-12-17; the
   parser is suffix-generic — scope comparison is numeric on the suffix,
   m3-N/m4-N/m5-N share the 1..5 scale). Suite v3 also expands
   RELATIVE legs.conf env values (evidence-dir knobs M41_RUN/M42_RUN/
   M43_RUN/M43C_RUN) against the snapshot root at invocation ("suite sets
   them to snapshot paths"); replay records keep the relative form and
   replay re-executes expanded — runners stay UNMODIFIED. Summary globs
   for knob legs are therefore snapshot-stable (e.g.
   `build/m41-leg/summary.txt`).
5. **Replay** — every run records per-leg replay commands under
   `<evidence>/replay/<leg>.txt`; `--replay-leg LEGID [--replay-record
   FILE]` consumes them for the byte-identical verdict diff (exit 0/1/2).
   Replay drift = FAILED replay (§9), recorded never masked.
6. **Append-mode safety** — runners with append-mode audits (m2-runtime's
   AUD) stay safe through the snapshot harness (fresh EV per snapshot);
   NEVER re-run a real-tree runner against a recorded evidence dir. The
   M4+ runners follow the same snapshot pattern (suite decision 2).

## Suite v3 — M4 legs wired (M4-3, D6 RESOLVED)

Version recorded in run manifests (`suite v3`; M3 records remain valid as
v2-era). legs.conf is a POST-M3-EVIDENCE edit per the backlog (c)
convention ("edit post-evidence, note it" — the M3 final-run
snapshot-manifest preserves 03fe5e5d... as history; noted here + the M4-3
report; docs/ records are director-owned — flagged, not edited).

M4 legs (scope tags + domains per the D6 mapping):

| legid | runner | domains | scope | emulator | knob |
|---|---|---|---|---|---|
| m4-build | tests/m4/run-m4-1.sh | infra | m4-1 | none | M41_RUN |
| m4-examples | tests/m4/run-m4-2.sh | runtime,negative | m4-2 | beebjit+B-Em | M42_RUN |
| m4-install | tests/m4/run-m4-3-install.sh | infra | m4-3 | none | M43_RUN |
| m4-clean-install | tests/m4/run-m4-3-clean.sh | infra | m4-3 | beebjit | M43C_RUN |

run-m4-2.sh covers examples AND neg-oversize in one runner —
"runtime,negative" on one leg (intersection matching, brief-sanctioned).

Verdict conventions (director decision 2026-12-17, B6 pattern):
run-m4-2.sh PASSes with its UNAVAILABLE line explicit in the captured
summary (evidence travels with the glob); suite exit semantics unchanged
(0/1/3). UNAVAILABLE is NEVER counted as pass anywhere — the M4 CLOSE
record (docs/, director-owned) carries the PARTIAL (map row 6). The other
M4 runners use the run-m4-1 convention: UNAVAILABLE => PARTIAL rc 1.

Repo commands (D7, M4-3): `make smoke TARGET=model-b MODE=7 OPT=-Os`
(driver build + example run through tools/m0run.sh/beebjit; UNAVAILABLE
if no test machine), `make test TARGET=model-b` (delegates to this suite:
`--milestone m4-3`, evidence build/test-evidence scratch — formal close
runs are dispatch-driven), `make install PREFIX=...` (wrapper on
tools/install.sh, D1 offline).

## Suite v4 — suite-speedup (f)+(g) (owner directive 2026-12-17)

Wall-time work package, implemented as specified in the dispatch brief
(/tmp/opencode/beebcc-check/suite-speedup-brief.md). Version recorded in
run manifests (`suite v4`). Sequential execution stays the DEFAULT and is
byte-for-byte the v3 behavior.

### (f) beebjit fast knob — env-gated, verification-gated, per-leg adoption

- Mechanism: `BEEBCC_BEEBJIT_FAST=1`. Suite-level: set in the SUITE
  environment, passed through to EVERY leg (gate runs; recorded in the
  replay command + manifest). Steady-state: per-leg adoption via the
  legs.conf env field, ONLY where the byte-identical capture gate passed.
- Runner translation (15 runners, every beebjit invocation line): the knob
  emits the fast TRIO `-fast -accurate -opt bbc:cycles-per-run=4000`, not
  bare `-fast`. Measured reason (smoke evidence
  /tmp/beebcc-live/suite-speedup/smoke/): beebjit 0.9.8 bare `-fast`
  (1) drops accurate mode — VIAs/CRTC/ADC become wall-clock-clocked
  (bbc.c:1537 "Accurate mode is implied if fast mode isn't selected") —
  and (2) runs housekeeping at 1M cycles/pass (500MHz/500Hz estimate)
  vs the normal 4000 (2MHz/500Hz), starving the per-pass RS423 service.
  Both shift guest observables (smoke: 2M-cycle boot banner LOST with
  bare -fast and with -fast -accurate alone). The trio keeps peripherals
  cycle-driven and housekeeping at the normal-mode rate: BYTE-IDENTICAL
  captures at 2M and 40M cycles, ~0.3s vs 20s wall at 40M.
- Default OFF: BJJFAST empty — every invocation byte-for-byte as before.
- Known incompatibility class: PACED-STDIN legs (wall-clock-slept feeds —
  m2-bindings, m2-osword, m2-exitbrk): under fast host speed the guest
  exhausts its cycle budget before the wall-paced feed delivers; the gate
  measures, such legs stay default.
- B-Em pacing: OUT OF SCOPE (video/event-loop coupled) — untouched.

### (g) leg parallelization — `--jobs N` / `BEEBCC_JOBS` (CLI wins; default 1)

- Design (recorded here per the brief; progress.md flag is director-owned):
  per-slot resource isolation — dedicated git-archive snapshot per slot
  (make_snapshot, shared with the replay path), dedicated B-Em HOME per
  slot when the selection includes B-Em legs (runner knob
  `BEEBCC_BEM_HOME`, base `BEEBCC_BEM_BASE` defaulting to the documented
  local prerequisite /tmp/opencode/bem-home; fresh CMOS per B-Em run is
  the runners' own convention), LPT scheduling on wall-est (descending,
  legid tiebreak). Legs within a slot run sequentially = v3 per-leg
  semantics. Discs/scratch/run-dirs live inside each slot's snapshot
  (relative env knobs expand per snapshot) — no cross-slot sharing.
- Replay preserved: records stay per-leg; `snapshot_dir` points at the
  slot snapshot; --replay-leg builds its own fresh snapshot unchanged.
- Sequential default kept: jobs=1 takes the v3 code path (inline SUMMARY
  lines + counters). Parallel merge: workers write per-leg records only;
  the parent merges SUMMARY lines in manifest order after `wait`.
- Slot count: brief proposes min(cores/3, 8) = 8 with engines idle; the
  2026-12-17 gating runs used 4 (host load ~27 from the GPU engines'
  thread pools at dispatch time; legs are single-threaded — 4 slots keep
  director/GPU headroom while still cutting wall-time ~4x on the
  representative set). N is explicit per invocation; no auto-sizing.
- Gate: byte-identical verdicts + captures vs the sequential baseline
  (compare tool: /tmp/beebcc-live/suite-speedup/compare-runs.sh —
  verdict_class/verdict_line byte-compare + snapshot capture hashes with
  timestamp normalization, m0run meta.txt excluded by design).

### Gate results (2026-12-17, measured)

Representative set: m4-build, m4-examples, m4-install, m4-clean-install,
m2-bindings (--legs; evidence /tmp/beebcc-live/suite-speedup/
{base,fast,par,comb}/m3-suite-*; HEAD 94443a4, tree clean, sampler
stopped 15:37:37Z–16:06:46Z, all four runs integrity CLEAN per their
records). Suite walls: base 417s, fast 204s, par(--jobs 4) 283s,
combined 165s. Per-leg wall_ms in each run's verdicts/.

(f) byte-identical gate (base vs fast):
- m4-build, m4-install: IDENTICAL (no beebjit — knob is a no-op).
- m4-examples, m4-clean-install: verdicts IDENTICAL; guest-observable
  layer IDENTICAL (stdout-assert.txt byte-equal; m1check diffs were
  snapshot-path embedding only); RAW beebjit stdout shifted by ONE host
  diagnostic line `info:jit:JIT handled fault (log every 10k)` in
  bjj-fileutil-1 (fast mode drops the accurate-mode memory-written sync
  callback, bbc.c:1255-1273 — fileutil-workload-specific; the sprite
  beebjit leg was byte-identical). Strict gate per the brief → both
  legs stay DEFAULT; shift recorded.
- m2-bindings: verdict DIFF (PASS→FAIL) — PACED-STDIN class confirmed:
  wall-slept feed cannot deliver before the fast guest exhausts its
  cycle budget. Stays DEFAULT.
- ADOPTION: zero beebjit legs adopted on the representative set. The
  knob stays available for future gating of plain-run legs.

(g) determinism gate (base vs par, --jobs 4, no knob):
- ALL 5 legs: verdicts IDENTICAL + captures IDENTICAL except
  b-emlog.txt ×2 (m4-examples) — proven run-varying WITHOUT the knob:
  the runner copies the shared append-only B-Em host log, and the base
  copy is a strict PREFIX of the par copy (18750 ⊂ 18812 lines,
  timestamp+path-normalized). Excluded with that recorded evidence.
- GATE: PASS. Parallelization is determinism-neutral on this set.
- Wall: 417s → 283s (−32% suite wall; leg critical path 242s → 142s).

Combined (fast + jobs 4): 165s (−60%); same shift classes as (f) alone
(parallelism adds no new shifts). NOT the steady-state recommendation:
(f) legs are not adoptable — steady-state opt-in is --jobs.

## Audit follow-up WP3 — audit regression suites integrated (2026-12-23)

The three standalone audit regression runners (BEEBCC-Audit-1.0.4
follow-ups; docs/audits/2026-12-20-test-toolchain.md F1) joined the
manifest. Scope m5-5 = the beebdisc/m2-rtin precedent (latest wired
vocabulary — `--milestone m5-5+` / `--all` select them; the m4-3-gated
count stays 21, total 34). Post-evidence edit per backlog (c)
convention. BEEBCC_BEEBJIT_FAST NOT adopted (default-off rule — no
byte-identical capture gate measured for these workloads).

| legid | runner | domains | scope | emulator | knob |
|---|---|---|---|---|---|
| alias-preflight | tests/driver/run-alias-preflight.sh | negative | m5-5 | none | ALIAS_RUN |
| release-gate-test | tests/m8/test-release-gate.sh | infra | m5-5 | beebjit | — |
| reloc-audit | tests/reloc/run-reloc-audit.sh | negative | m5-5 | none | — |
| fs-safety | tests/driver/run-fs-safety.sh | negative | m5-5 | none | FS_RUN |

- alias-preflight (WP1): 20 alias cases + negative controls, builder-only
  filesystem fixtures. Evidence via the runner's OWN ALIAS_RUN knob
  (suite-v3 relative→snapshot expansion) → `build/alias-leg/summary.txt`;
  the /tmp default never fires inside the suite. Standard verdict mode
  (RUNNER VERDICT: PASS/FAIL/PARTIAL).
- release-gate-test (WP2): release-gate verdict-propagation harness —
  unit + hide/restore mechanism + fixture e2e. Fixture-isolated
  (per-invocation mktemp root; sources cp -RL copied; build/toolchain
  symlinked ONLY behind a bootstrap-skip-condition mirror): the live tree
  AND the live emulator installation are never written (matrix 5 symlinks
  live beebjit read-only — dev-run verified byte-identical live-install
  sha256). Emulator beebjit = the matrix-5 runs where a fully-configured
  live install exists; otherwise SKIP recorded, never a pass (§9). No
  summary file → verdict-mode `exit` over the console (`RESULT:` line +
  rc). Never recursively invokes the suite (fixture runs tools/smoke.sh,
  tools/release-gate.sh + make smoke/release-check* targets only).
- reloc-audit (PR #6): audit findings 1+2 (stale-output preflight +
  relocation bounds; 34 checks; builder-only — beebjit never launched).
  Evidence stays at the runner's own declared dir
  `artifacts/self-relocation-impl/reloc-audit` (fresh inside each
  snapshot; the live dir is only touched by standalone runs). Standard
  verdict mode; the runner's UNAVAILABLE (prereq-failure) line maps to
  MISSING = fail-CLOSED (never a pass; raw line preserved verbatim).
- fs-safety (v1.0.12, audit of v1.0.11 @ 2e37e5f): driver filesystem-
  safety suite — the three HIGH data-loss defects (F-11 dependency
  outputs over inputs, F-12 -include/-imacros files deletable, F-13
  lexical '..' collapse through symlink parents) + the option-sweep
  rejections, with negative controls proving the defects on the pre-fix
  impl in an isolated /tmp root (repo never written). Builder-only.
  Evidence via the runner's OWN FS_RUN knob (suite-v3 relative→snapshot
  expansion) → `build/fs-safety-leg/summary.txt`; the /tmp default never
  fires inside the suite. Standard verdict mode (RUNNER VERDICT:
  PASS/FAIL/PARTIAL). Leg count 34 → 35 (m4-3-gated count stays 21);
  README.md/Makefile count updates are director-applied (rule 6).
- fs-safety v1.0.13 expansion (audit of v1.0.12 @ fa47c19): F-14
  (implicit dep dests are OUTPUT-derived — the source-derived prediction
  deleted unrelated .d files and allowed symlinked-dest clobbers) and
  F-15 (search-path-resolved forced includes unprotected) + the @file
  response-file escape. Corrections: output-derived implicit dests +
  explicit -MF forwarding (planned == actual); compiler-native -M
  closure discovery protects the full resolved read-closure. Suite
  65 → 117 cases; negctl re-keyed to the fa47c19 reference (v1.0.11-era
  negative controls retired with QA-confirmed justification — their
  defects do not reproduce against fa47c19; positives + RE-* retained).
  Same leg `fs-safety` (leg count stays 35; m4-3 gate stays 21).
- fs-safety v1.0.14 expansion (audit of v1.0.13 @ f2f8c86): F-16
  (failed dependency discovery authorised input deletion — discovery rc
  ignored, empty/partial closure unprotected the resolved includes) and
  F-17 (Makefile dep decoding: `$$` undecoded; backslash/TAB names
  unrecoverable — fail closed). Corrections: fail-closed discovery
  protocol (every failure layer dies before any destructive op);
  measured-escaping decoder; `-MG` kept in discovery. Suite 117 → 165
  PASS lines / 156 case IDs; negctl re-keyed to f2f8c86 (N-F16/N-F133/
  N-F17a/N-F17b reproduce; N-F70/71/100 retired per precedent, RE-*
  retained; f90i re-keyed — QA-scrutinised, not a weakening). Same leg
  `fs-safety` (leg count stays 35).
- fs-safety v1.0.15 expansion (audit of v1.0.14 @ 5891af8): F-19
  (CRITICAL — unconditional discovery rejected legitimate operations:
  the README object-only link and plain .s assembly died rc=2 "produced
  no dependencies") and F-20 (HIGH — existence ≠ verified identity:
  clang's lossy Makefile representation let a backslash-normalised /
  TAB-split dep token resolve to a DIFFERENT existing file, authorising
  deletion of the real include). Corrections: MEASURED input
  classification (discovery runs only where inputs are preprocessed;
  empty is legitimate only when no dep source exists) + GENERAL
  ambiguity detection (pre-normalisation variants — backslash positions,
  TAB-joined fragment runs — checked against a conservative candidate
  set before any destructive op) + best-effort .include/.incbin literal
  protection + proper -x parsing. Suite 165 → 194 PASS lines; negctl
  adds the 5891af8 reference block (N-F19a/N-F19b/N-F20a/N-F20b
  reproduce; RE-F19*/RE-F20* fixed-impl coverage). F141/F142 diagnostic
  fragment 'does not resolve' → 'AMBIGUOUS' (documented expected-value
  change — detection moved to the stronger ambiguity check; acceptance
  REJECT + full preservation UNCHANGED). Same leg `fs-safety` (leg
  count stays 35 at this expansion).
- pubif (v1.0.15 WP3): PUBLIC-INTERFACE regression suite
  (tests/driver/run-pubif.sh) — README.md is the contract: quick-start
  VERBATIM (build + the exact beebjit 10M-cycle run, guest output
  asserted), separate compilation, object-only linking, plain .s, .S,
  mixed C+asm, .a archive, real Makefile project + incremental rebuild,
  explicit/implicit dep generation (-MF/-MT/-MQ/-MD/-MMD/-M/-MM),
  BIN/SSD/ADL/ROM, installed-SDK build outside the source tree, all
  three targets, -O/LTO routes. Artifact validity VERIFIED (llvm-nm,
  beebdisc, beebjit guest output, ROM size, -master container, B-Em
  responder) — zero exit code insufficient. Tube emulator execution:
  beebjit has no Tube (m7-tube precedent) → explicit UNAVAILABLE, never
  a pass → leg verdict PARTIAL (exit-3 doctrine, m4/m5 precedent).
  Leg count 35 → 36 (m4-3-gated count stays 21); README.md/Makefile
  count updates director-applied (rule 6).
- fs-safety v1.0.17 expansion (audit of v1.0.16 @ 8116e91): F-23
  (HIGH — no-whitespace separator bypass: the pin accepts
  `.incbin"app.img"` / `.include"app.img"` and C-comment-separated
  forms, MEASURED; the v1.0.16 `\s+` requirement let a colliding asset
  bypass protection → DELETED) and F-24 (HIGH — CPP-expanded text
  invisible: .S / -x assembler-with-cpp inputs are preprocessed before
  the assembler reads them; the raw-text scan missed macro-generated
  filenames/directives, -D names, #if-selected literals → DELETED).
  Corrections: the scan separator pattern covers exactly the
  MEASURED-accepted grammar; CPP-class inputs are scanned through the
  compiler's own '-E' expansion in the build's include context
  (zero-write verified; rc!=0 fails closed before any destructive op);
  D-1 macro policy applies to the expanded text. NEW quarantine
  lifecycle coverage (Q1..Q5, ADR 0019 draft): failed build retains a
  recoverable per-target quarantine (§3:65 stale-absence unchanged),
  success supersedes, overflow retains, user-modified bytes preserved,
  preflight rejections zero-mutation. Suite 255 → 311 PASS lines;
  negctl adds the 8116e91 reference block (N-F23/N-F23I/N-F24A/N-F24B
  reproduce; RE-f23/RE-f24a/RE-f24b fixed-impl coverage). pubif P16
  expected-value change carried in-suite (F141 precedent): the
  staging-residue assertion now excludes `.beebcc-quarantine-*` and
  the quarantine retention is asserted (WP3 contract); §3:65
  stale-absence UNCHANGED. Same legs `fs-safety`/`pubif` (leg count
  stays 36 at this expansion).
- PRE-EXISTING RISK (WP2 note 3, recorded not fixed): make_snapshot
  symlinks build/upstream wholesale, so any leg running
  toolchain/bootstrap.sh inside a snapshot rewrites into the live SDK
  clone. The release-gate harness avoids it by fixture isolation
  (skip-path mirror); no new bootstrap-running legs were added.

No-duplication check (verified at wiring time): audit-3 string
conformance rides m2-runtime (rt-str section); audit-5 boot preservation
+ atomicity rides the beebdisc leg (opt4 round-trip + atomic write
coverage) — neither re-added here.

## v1.0.18 — quarantine ownership fix (audit of v1.0.17 @ e6a9185, F-26)

The fs-safety leg's quarantine block was extended (same legs
`fs-safety`/`pubif` — leg count stays 36): Q2 carries a DOCUMENTED
contract change (F141/F142 precedent): the v1.0.17 stem-wide prune on
success is REMOVED (F-26 HIGH — prefix matching deleted other targets'
quarantines, user dirs matching the naming pattern, and
same-stem-different-extension recoveries), so a successful rebuild now
RETAINS the previous failure's quarantine (sha-verified in-suite);
only this invocation's own recorded quarantine is discarded, after
content validation. New coverage Q10..Q26 (extension-distinct targets,
naming-convention collisions, symlinks, injected files, legacy
quarantines, repeated failures, cross-directory independence,
concurrent builds, fail-closed partial-move interruption + recovery,
white-box ownership-validation harnesses) + negctl18 @ e6a9185
(N-Q10/N-Q12/N-Q14 reproduce the F-26 shapes; RE-* closes them on the
fixed driver). pubif P16 unchanged (failure retention — same contract
under both policies). Suite 334 → 357 PASS lines.

## M9.1 — qual-pilot leg wired (work/m9/01-pilot, v1.0.20)

New leg `qual-pilot` (tests/qual/run-qual.sh — Appendix A pilot
productionised): ONE-COMMAND CPU qualification regression, 6
configurations (Model B MODE 7; -O0/-O2/-Os × explicit -flto/-fno-lto;
whole-program compilation) × 3 target-width expressions = 18
independent observation records against the INDEPENDENT oracle
(tests/qual/oracle.py — expected stream outside the program under
test), 7 negative controls with pre-declared diagnostics (§3.1;
corrupt expected nibble / truncate observed / duplicate frame /
deliberate step-limit timeout / expected trailing newline / expected
short / expected extra byte — each on a disposable copy, golden data
untouched), clean replay via --replay-of (stable-field diff). CPU
adapter: py65 1.2.0 NMOS MPU (BSD-3-Clause; pinned; prepared venv
build/qual-venv; offline route in tests/qual/README.md). The shared
snapshot harness symlinks build/qual-venv WHEN the live tree has it
(fixture: test-snapshot-provisioning.sh) — missing py65 still gives
exit 3 PARTIAL (explicit UNAVAILABLE, never a pass). Evidence
via QUAL_EV/QUAL_BUILD knobs (suite-v3 relative→snapshot expansion) →
build/qual-pilot-leg/qual-summary.txt; per-run evidence under
artifacts/qual/<run-id>/ (observations.jsonl + summary + controls +
replay command). The MACHINE route (tests/qual/run-machine.sh, beebjit,
evidence level E, normal-return validated) is SEPARATE and NOT part of
this leg — CPU and machine results are never conflated. Leg count
36 → 37 (m4-3-gated count stays 21); README.md/Makefile count updates
are director-applied (rule 6).

## M9.2 — qual-eval leg wired (work/m9/02-evaluator, v1.0.21)

New leg `qual-eval` (tests/qual/run-qual-eval.sh — frozen mixed-type
corpus CPU regression): ONE-COMMAND regression over the FROZEN initial
corpus (tests/qual/corpus30.json v1, 2026-12-24: 30 records = 29
target-executed + 1 evaluator-only shift-rejection S5), 6
configurations (Model B MODE 7; -O0/-O2/-Os × explicit -flto/-fno-lto;
whole-program compilation) × 29 executed cases = 174 comparisons
against the INDEPENDENT evaluator stream (tests/qual/evaluator.py
--frame; typed-operation evaluator, expected values outside the program
under test fixtures/corpus30.c), schema-2 observation records (§3.3;
per-case type/value/rule; schema != 2 rejected by the M9.2 parsers).
STARTUP GATES (fail-closed, §3.1): target width assertion
(fixtures/widths-assert.c compiled with the pinned mos-bbc-clang —
mismatch = FAIL, evaluator refuses to run), evaluator self-test (rule
checks + 10-item acceptance deck + corpus cross-check), ledger sanity
(impl-defined/UB cases LD1–LD6 still classify as recorded —
tests/qual/impl-defined-ledger.md). 7 negative controls with
pre-declared EVAL-DIAG diagnostics (§3.1; corrupt expected nibble /
truncate observed / duplicate frame / deliberate step-limit timeout /
expected trailing newline / expected short / expected extra byte — each
on a disposable copy, golden data untouched; expected-side length
checked against the CANONICAL frame length — M9.1 QA D-MED
discipline), clean replay via --replay-of (replay-check-eval.py,
schema-2 stable fields; 29 fields × 174 records). CPU adapter: py65
1.2.0 NMOS MPU (shared with qual-pilot; prepared venv build/qual-venv;
missing py65 ⇒ exit 3 PARTIAL, never a pass). Evidence via
QUAL_EVAL_EV/QUAL_EVAL_BUILD knobs (suite-v3 relative→snapshot
expansion) → build/qual-eval-leg/qual-eval-summary.txt; per-run
evidence under artifacts/qual-eval/<run-id>/ (observations.jsonl +
summary + controls + replay command + startup-gates.txt). SEPARATE and
NOT part of this leg: the host-divergence demonstration
(tests/qual/run-host-divergence.sh, evidence level H — host C vs
evaluator target answers, compatible-subset boundary) and the machine
route (run-machine.sh, level E). Leg count 37 → 38 (m4-3-gated count
stays 21); README.md/Makefile count updates are director-applied
(rule 6).
## M9.3a — qual-corpus leg wired (work/m9/03-corpus-abi, v1.0.22)

New leg `qual-corpus` (tests/qual/run-corpus.sh — M9.3a corpus widening,
STAGE-150 scope per director narrowing; the 600-record corpus, exhaustive
sweeps and optimisation-level matrix are DEFERRED to M9.3a-ii as
standalone runners, not legs): BOUNDED CPU regression — 3 configurations
(Model B MODE 7; O0-flto / O2-noflto / Os-noflto; whole-program) ×
corpus150.json (schema v2: frozen 30 verbatim + 120 widened records,
stable IDs, generated by tests/qual/gen_corpus.py — deterministic, one
source per case: typed AST → expr_c + fixture) = 447 comparisons against
the INDEPENDENT evaluator stream (evaluator.py v2, --corpus; startup
gates: target-assert + self-test + ledger, fail-closed). 7 negative
controls with pre-declared EVAL-DIAG diagnostics (§3.1; disposable
copies only, golden data untouched; expected-side length checked against
the CANONICAL frame length), clean replay via --replay-of
(replay-check-eval.py, schema-2 stable fields; 29 fields × 447 records).
CPU adapter: py65 1.2.0 NMOS MPU (shared with qual-pilot/qual-eval;
prepared venv build/qual-venv; missing py65 ⇒ exit 3 PARTIAL, never a
pass). Evidence via QUAL_CORPUS_EV/QUAL_CORPUS_BUILD knobs (suite-v3
relative→snapshot expansion) → build/qual-corpus-leg/qual-corpus-
summary.txt; per-run evidence under artifacts/qual-corpus/<run-id>/
(observations.jsonl + summary + controls + replay command +
startup-gates.txt). Payload measured 8.7–11.5 KB vs ~23 KB budget
(single image, no batch split). Leg count 38 → 39 (m4-3-gated count
stays 21); README.md/Makefile count updates are director-applied
(rule 6).
