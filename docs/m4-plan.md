# M4 plan — "Model B preview" (D1-D7 RESOLVED 2026-12-17 — pre-dispatch; M4 NOT started per owner instruction)

Contract: PLAN.md §8:198 — M4 · Model B preview: deliverable
"**Installable Linux SDK with DFS packaging and memory reports**"; exit
evidence: "**Clean installation builds and runs a MODE 7 file utility and
a MODE 2 sprite demo. A deliberately oversized build fails clearly.**"
Supporting sections: §3:56-78 (developer interface — the two acceptance
invocations ARE §3:59-60's model-b forms; artifact rules; repo commands),
§6:139-153 (memory rules: per-mode capacity ceilings, file size vs
runtime footprint, overflow reporting), §8:204 (run the relevant subset
at every milestone), §12:286 (clean-install criterion, M8 preview),
§9 (run discipline), §10 (M4 = memory reports ONLY; cycle/benchmark
reports are M6). Baseline: **M3 CLOSED 2026-12-17** (QA#9 PASS; 17-leg
suite = the per-milestone subset runner, tests/m3/README.md "M4+ usage");
**M2 ABI frozen** (ADR 0004).

## Scope interpretation (the six elements of §8:198)

1. **Installable Linux SDK** — the `beebcc` build interface (§3:56-63,
   model-b subset) plus an install mechanism and the offline-after-
   bootstrap story (§3:78; §12:286 preview). NOTE: no unified driver
   exists yet (inventory-verified) — M4 is where the driver CLI
   materializes as a product surface.
2. **DFS packaging** — `.ssd` outputs via the existing tools/mkssd.py
   (NAUG-geometry builder, M0/M1-proven); raw `.bin` output per §3:60.
3. **Memory reports** — machine-readable report alongside disk builds
   (§3:65); file size reported separately from runtime footprint
   (§6:153); capacity vs mode ceilings (§6 table: MODE 7 ceiling &7C00
   = 25,344 B; MODE 2 ceiling &3000 = 5,888 B); overflow prints the
   failing interval, excess bytes and largest contributors (§6:153);
   count-each-byte-once rule incl. alignment and simultaneous copies.
4. **MODE 7 file utility example** — user-facing example built from the
   filedemo.c OSFILE round-trip patterns (save → catalogue → load →
   compare), packaged for the clean-install acceptance.
5. **MODE 2 sprite demo** — NEW build: no sprite fixtures exist
   anywhere (grep-verified 2026-12-17; M5's "existing sprite fixtures
   as controls where available" — they are not available). MODE 2
   capacity is only 5,888 B (§6 table) — keep the demo minimal.
6. **Deliberately oversized build fails clearly** — the negative path:
   capacity overflow diagnostics (element 3) + §3:65 "Never leave a
   stale output looking like a successful build" + unsupported options
   explained with nonzero exit.
Plus §8:204: run the relevant M3-suite subsets during M4 and add M4 legs
(scope-tag + `--milestone` vocabulary extension = M3 backlog item (e)).

## Current state (inventory-verified 2026-12-17 — facts, not guesses)

PRESENT: examples/filedemo.c (MODE 7 round-trip, fixture-style: filler
prefix + B-Em debugger notes); tools/mkssd.py (DFS builder);
tools/launcher/ (gen-launcher.sh, launcher.c, launcher.ld — M2 close,
HWSP adjudicated docs/hwsp-adjudication.md); toolchain/bootstrap.sh +
pins.md (pinned LLVM-MOS clang 24.0.0git); lib/include/bbc + lib/src/
(M2 feature table published with linked costs); targets/model-b/
manifest.txt; tests/{host,launcher,m0,m1,m2,m3} + suite runner v2
(snapshot harness, replay, integrity); SPEC.md + ABI.md (ABI frozen).

ABSENT (verified): driver/ directory and any unified beebcc CLI (no
option parsing anywhere — builds happen inside per-test runners calling
pinned clang directly); memory-report / report-generator code (§3:50
lists a report generator under tools/ — not built); sprite fixtures
(zero grep hits in examples/ tests/ bench/ tools/); make interface
(§3:67-78 commands all unimplemented; toolchain bootstrap exists only
as a script); installer/packaging of any kind.

## Dispatch plan (draft — refine at each dispatch)

Pre-dispatch (DIRECTOR): design decisions D1-D7 RESOLVED 2026-12-17
(below) — no external research needed (every decision grounded in
PLAN.md + verified repo state). M4 NOT started per owner instruction.
On resume, the next step = M4-1 dispatch prep: brief + acceptance-map
skeleton docs/m4-acceptance-map.md (M3 pattern) + GPU-sampler relaunch
(perf-measurement continuity).

| Dispatch | Scope | Trees | Notes |
|---|---|---|---|
| M4-1 | Build interface + memory reports: beebcc CLI (model-b subset per D2) + DFS/raw packaging integration + memory-report generator (D3 format) + overflow diagnostics + stale-output discipline | driver/, tools/, Makefile, targets/, tests/m4/ | First Basalt-routed implementer dispatch of M4 (routing policy live); Makefile materializes here (doctor + bootstrap per D7); driver wraps targets/platform/bbc/clang.cfg (D2) |
| M4-2 | Examples + negative paths: MODE 7 file utility (D5) + MODE 2 sprite demo (D4) + oversized-build negative fixture (clear failure, element 6) | examples/, tests/m4/ | On-target runs reuse M3 emulator conventions |
| M4-3 | Install + clean-install verification + suite integration: install mechanism (D1) + clean-install reproduction offline-after-bootstrap + M4 legs into the suite (D6) + final evidence run into artifacts/m4/ | tools/, tests/m3/, tests/m4/, artifacts/m4/ | §8:204 subsets run through suite v3 (D6); make smoke/test/install wrappers land here (D7); artifacts/m3 frozen into the no-overwrite protection set (D6) |
| QA#10 | M4 close audit | read-only | Symmetric to QA#5-#9 (§11.6); brief drafted at M4-3 handoff |

M4 close record: acceptance-map + progress.md; no freeze ADR (M4 is not
an ABI gate — ABI stays frozen per ADR 0004; any ABI-affecting discovery
routes to a deferral + ADR process, not silent change).

## Backlog absorption review (M2 deferral ledger vs M4 scope)

NO deferral is forced into M4: double-open flip mechanism, disc-full
BRK-chain rescue, &B402 attribution, D9 OSCLI inventory, D7 OSGBPB-write
half, strncat lib/ wrapper, enum-runner scratch hardening, signal/
__assert probe forms, bem-meta normalization — all correctness-scope,
they STAY deferred (m3-plan backlog section is their durable home;
M3-surfaced items (a)-(e) likewise). Page-one stack budget stays M6.
M4-relevant adjacencies (recorded, not absorbed): the memory-report
infrastructure (element 3) will be the measurement basis M6's
byte/cycle/stack reports build on — D3 must keep that consumer in mind;
strncat wrapper touches lib/ only if M4 packaging restructures the lib
surface (it should not — M2 froze the feature table).

## Design decisions (RESOLVED 2026-12-17, director — pre-dispatch pass)

Owner instruction (2026-12-17): resolve D1-D7 ONLY, then stop — M4 is
NOT started. Each decision carries Decision + grounding + boundary.
FOUND during grounding (record hygiene; NOT fixed in this pass per the
scope instruction): ABI.md's status header (line 3) still reads "DRAFT /
PRE-FREEZE" although the ABI is FROZEN (ADR 0004 ACCEPTED — M2 CLOSED;
progress.md QA#8 entry; ABI §6 in-file integration status). The header
is a status RECORD, not frozen contract text; a one-line correction
with the ADR 0004 citation is proposed for the next record pass
(owner-gated). Grounding reads for the resolution: PLAN §1:9/§1:22,
§2:28/32/39, §3:54-78, §4:89, §5:120-133, §6:139-165, §8:198-204,
§10:254, §12:286-287.

- **D1 Install/packaging form — RESOLVED.** Decision: standalone
  POSIX-sh installer `tools/install.sh` (offline; ZERO network fetches
  — hard rule 5 / §11.4), `--prefix` flag or PREFIX env (default
  /usr/local); installs driver + tools (mkssd, streamcheck, launcher
  gen, report generator) + lib/ + targets/ (manifests + platform files
  incl. clang.cfg) + crt/ + include/bbc + examples/ + minimal
  quickstart. The toolchain is a PREREQUISITE, never installed or
  fetched (pinned bootstrap stays separate — toolchain/bootstrap.sh;
  the installer checks and reports missing tools/ROMs/machines as
  EXPLICIT unavailable results, §3:78). Acceptance verification
  installs to a DISPOSABLE prefix (no root; QA runs --prefix
  /tmp/...). Uninstall at M4 = documented removal note; the
  `make install` wrapper lands at M4-3 (D7). Versioned
  tarball/distribution + full install/removal documentation = M8
  (§12:287; §1:20). Grounding: §1:22 "Ship Model B previews as soon as
  they are useful"; §3:78; §12:286 — the FULL clean-install criterion
  (incl. two-clean-build binary-diff comparison) is recorded as M8,
  not M4. Boundary: the installer is deterministic (same prefix +
  inputs → same tree); ROMs are never copied (user-supplied, outside
  version control).
- **D2 beebcc CLI surface — RESOLVED.** MUST (contract-bound minimum;
  every item exercised by an M4 leg): (1) canonical spellings per
  §3:59-63 + §2:39: `-mtarget=model-b` is the ONLY supported target
  (master128→M5, tube-6502→M7; unsupported target → explained +
  nonzero exit); `-mmode=0..7` per the §6 ceiling table (§2:32:
  "Start with MODE 7. Add MODE 2 to expose tight memory budgets" —
  acceptance exercises 7+2); `-O0/-O2/-Os` passthrough (§10:254; NO
  implicit default optimisation — no -O flag → nothing passed,
  documented; other -O* values pass through to clang, and the DEFAULT
  optimisation choice is the M6 measurement decision, §10); `-o`
  accepts `.ssd` (DFS via mkssd) or `.bin` (raw image, §3:60) —
  other extensions → explained error, nonzero exit, never guessed.
  (2) CPU derived from the target; incompatible overrides REJECTED
  with explanation (§2:39) — no CPU escape hatch at M4. (3) Artifact
  rules (§3:65 + §1:9 "inspect exactly where the program fits"): disk
  builds place alongside the .ssd — ELF (symbol-bearing), listing, raw
  image, disk metadata, memory report (D3); `.bin` builds — ELF +
  listing + raw image + memory report (disk metadata is
  disk-build-only per the §3:65 wording). (4) Failure clarity
  (§3:65 + §8:198): unsupported options explained + nonzero exit;
  NEVER leave stale output looking successful (temp staging → promote
  on success → cleanup staging + partials on failure; M1 precedent
  §5:131 — the linker already rejects deliberate overflow fixtures;
  M4 productizes that with the §6:153 diagnostics). (5) Command echo
  on by default (§3:54 "each can be diagnosed in isolation";
  satisfies §3:65 "verbose commands" without an extra flag). (6) The
  driver wraps the established platform invocation:
  targets/platform/bbc/clang.cfg forced flags (-mlto-zp=0,
  -Wl,-u,__bbc_crt0_init, per tests/m1/check-manifest.sh) + pinned
  clang from the bootstrap; the target manifest sha is recorded in the
  report (§2:28). PASSTHROUGH (tested, cheap): -S, -c, -I, -D,
  -Werror, dependency files, multiple input TUs (separate compilation
  = multi-TU link — the §3:65 minimum reading). STRETCH (land if
  cheap; else recorded deferral WITH REASONS — never silent):
  -Wl,-map linker maps (§3:65 list + §3:50 map validator). DEFER
  recorded (M8 candidates): curated warnings polish, response files,
  other targets.
- **D3 Memory-report format — RESOLVED.** Decision: dual output —
  human summary on stdout + `memory-report.json` (machine-readable,
  beside the artifact, §3:65). Schema v1 (versioned field for additive
  M6 extension): provenance (source revision + dirty state, toolchain
  clang/llvm-mos revisions per toolchain/pins.md, target manifest
  path + sha256, mode, flags); capacity (mode exclusive ceiling per
  the §6 table, capacity_bytes, load base — manifest-governed; the
  §6:141 &1900 convention); sizes (file_size_bytes per output
  SEPARATE from runtime_footprint_bytes per §6:153; per-section table
  name/start/end/size/address-space — code, data, bss, heap
  (declared-disabled per the M2 feature table), reserved software
  stack; zero-page ownership status per §6:157-163; alignment
  padding + simultaneous copies counted once per address space,
  §6:153); checks (link-time non-overlap assertions per reservation
  per §6:153; status FITS | OVERFLOW); overflow-only fields
  (failing_interval start/end, excess_bytes, contributors[] top-N
  name+bytes — the §6:153 verbatim requirements). Lineage: the M0
  measurement categories (§4:89 — loaded bytes, runtime overhead,
  BSS, zero-page ownership, stack high-water): the M4 report covers
  the link-time-measurable items + DECLARED budgets; measured
  high-water and cycles stay runner/M6 territory (the report never
  fabricates a measurement). Determinism: same input + toolchain →
  byte-stable report (golden-testable as an M4 leg; the M3 replay
  discipline extends to reports). M6 consumer recorded (§8:200
  byte/cycle/stack reports extend schema v1 additively).
- **D4 MODE 2 sprite demo — RESOLVED.** Decision: minimal
  `examples/sprite-demo.c` — a small embedded sprite pattern (byte
  array ≤16×16; NO external assets — offline) + a VDU-based render
  loop (MOS GCOL/PLOT-class calls; NO direct screen-memory poking, no
  banking); builds to `.bin` (the §3:60 form). Acceptance: FITS
  within the MODE 2 capacity 5,888 B (ceiling &3000, §6 table — the
  memory REPORT proves it, D3); runs on the dual-emulator convention
  (beebjit + B-Em); deterministic expected-output capture via the
  streamcheck marker convention (<<<BC-START>>>/<<<BC-END>>>;
  tools/streamcheck.py reuse — §5:121 capture discipline). The demo
  doubles as §2:32's "Add MODE 2 to expose tight memory budgets"
  probe. NO perf metrics (§10 graphics row — cycles per frame, screen
  checksum — stays M6). Boundary: if the budget is too tight for a
  meaningful demo, SHRINK THE SPRITE — never relax the ceiling check
  (the ceiling governs, §6); no fixture scaffolding (filler prefix /
  debugger notes belong to filedemo.c's fixture role, D5).
- **D5 MODE 7 file utility — RESOLVED.** Decision: NEW user-facing
  `examples/fileutil.c` — a deterministic BATCH utility: catalogue
  the disc + save a fixed pattern file + load it back + byte-compare
  verdict, using the M2-proven OSFILE control-block patterns
  (filedemo.c / tests/m2/osfile.c precedent: blk field setters,
  CR-terminated ≤7-uppercase DFS names, osfind_close(0) hygiene,
  well-formed-op sequence only — LOAD-class ops can terminate on
  malformed input per SPEC §5); output via oswrch/osnewl (M1-proven),
  streamcheck-capturable, `.ssd` disk build (§3:59 form).
  `filedemo.c` is NOT touched — it is a frozen M2/M3 test fixture
  (test references + frozen evidence chains cite it; the §9
  preserve-failing-cases culture extends to fixtures). The quickstart
  (D1) features fileutil.c; filedemo stays documented as a fixture.
  Boundary: batch-only (interactive/CLI arguments recorded out of M4
  scope); §7:188's "minimal file example" role remains filedemo's —
  the M4 acceptance asks for the utility-level example, shipped fresh,
  not by mutating frozen evidence.
- **D6 Suite integration — RESOLVED.** Decision: extend the existing
  suite in place as SUITE v3 (version recorded in run manifests; M3
  records remain valid as v2-era): legs.conf gains the M4 legs with
  scope tags m4-1/m4-2/m4-3 + domain assignment (install /
  clean-install = infra; examples = runtime; oversized negative =
  negative; memory-report golden = infra). The legs.conf sha change
  is a POST-M3-EVIDENCE edit per the backlog item (c) convention
  ("edit post-evidence, note it" — the M3 final-run
  snapshot-manifest preserves 03fe5e5d... as history). The
  `--milestone` whitelist extends with m4-1|m4-2|m4-3 = M3 backlog
  item (e) ABSORBED here (the parser is suffix-generic; the README
  M4+ section governs). New per-leg runners under tests/m4/ (the
  M1/M2/M3 runner pattern + inherited suite invariants: stdin
  isolation `< /dev/null`, parse-completeness guard, rc>=128=FAIL,
  fresh names, snapshot harness). Integrity: the no-overwrite
  protection set is EXTENDED — artifacts/m3/ joins artifacts/m2
  (RUNTIME2) as frozen evidence; the baseline covers all recorded
  artifacts/ except artifacts/m4. M4 close runs: `--milestone` full
  M4 scope + the M3 `--all` regression (§8:204 relevant subset + the
  M3 close pattern) into artifacts/m4/ with fresh names; exit 0/1/3
  conventions inherited.
- **D7 Repo commands (§3:67-78) — RESOLVED.** The top-level Makefile
  materializes at M4-1 and grows at M4-3 ("Implement commands as
  their milestones arrive", §3:78): M4-1 — `make doctor` (environment
  check: pinned toolchain presence + version, ROM hashes, emulator
  binaries, B-Em cfg guard, X1 sockets, git state; missing
  tools/ROMs/machines reported as EXPLICIT unavailable results,
  §3:78 — never silent) + `make bootstrap` (wrapper delegating to
  toolchain/bootstrap.sh — no rebuild; offline check). M4-3 —
  `make smoke TARGET=model-b MODE=7 OPT=-Os` (the §3:72 form: driver
  build + example run through the established emulator runner),
  `make test TARGET=model-b` (delegates to the suite per D6),
  `make install` (wrapper on tools/install.sh per D1). DEFERRED with
  recorded reasons: `make bench` = M6 (§10 — M4 must not pre-empt
  measurement work), `make release-check` = M8 (§12).

## Notes (inherited discipline)

- §9 run discipline on every M4 run: source revision, toolchain
  versions, target manifest, ROM hashes, flags, emulator version, seed,
  expected/observed, execution limit. Timeout/crash/missing = FAILED;
  skipped ≠ pass; unavailable ≠ pass.
- Emulator conventions inherited: beebjit cwd build/upstream/beebjit +
  ASLR bail-retry (keep bailed dirs, fresh RUNDIR); B-Em isolated HOME
  /tmp/opencode/bem-home + cfg guard (model=3, vdfsenable=false) +
  DISPLAY=:1 + responder-check.
- AUD append-mode lesson: demo/example runs NEVER touch artifacts/m2
  (the RUNTIME2 triple is frozen evidence); snapshot-only patterns
  inherited from M3.
- Fresh-name evidence everywhere (artifacts/m4/); no overwrites.
- Keep architecture changes separate from cleanup (§11.2); smallest
  runnable change with a test per dispatch.