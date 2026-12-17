# M4 plan — "Model B preview" (director skeleton, 2026-12-17)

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

Pre-dispatch (DIRECTOR): resolve design decisions D1-D7 below; optional
Strata-researcher lookups (LLVM-MOS SDK packaging/install conventions;
record findings in docs/decisions/ only if they change a decision).
Acceptance-map skeleton docs/m4-acceptance-map.md created at M4-1
dispatch (M3 pattern: map lands when the plan is resolved).

| Dispatch | Scope | Trees | Notes |
|---|---|---|---|
| M4-1 | Build interface + memory reports: beebcc CLI (model-b subset per D2) + DFS/raw packaging integration + memory-report generator (D3 format) + overflow diagnostics + stale-output discipline | driver/, tools/, targets/, tests/m4/ | First Basalt-routed implementer dispatch of M4 (routing policy live) |
| M4-2 | Examples + negative paths: MODE 7 file utility (D5) + MODE 2 sprite demo (D4) + oversized-build negative fixture (clear failure, element 6) | examples/, tests/m4/ | On-target runs reuse M3 emulator conventions |
| M4-3 | Install + clean-install verification + suite integration: install mechanism (D1) + clean-install reproduction offline-after-bootstrap + M4 legs into the suite (D6) + final evidence run into artifacts/m4/ | tools/, tests/m3/, tests/m4/, artifacts/m4/ | §8:204 subsets run through the suite; make commands per D7 |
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

## Design decisions (OPEN — resolve before M4-1 dispatch; proposals recorded)

- **D1 Install/packaging form.** Proposal: a standalone install script
  (tools/install.sh) + `make install` wrapper; PREFIX (default
  /usr/local); installs driver + tools + lib + examples + quickstart
  against the pinned toolchain (bootstrap stays separate — offline
  AFTER bootstrap, §3:78). Versioned tarball/distribution = M8
  (§12:287 full docs are M8; M4 = install mechanism + quickstart min).
- **D2 beebcc CLI surface for M4.** Proposal — MINIMUM (contract-bound):
  the §3:59-60 model-b invocation forms (-mtarget=model-b, -mmode=7|2,
  -Os/-O2 passthrough, -o *.ssd/*.bin) + §3:65 artifact rules for disk
  builds (symbol-bearing artifact, listing, raw image, disk metadata,
  memory report alongside) + unsupported options explained with nonzero
  exit + never leave stale output. The broader §3:65 support list
  (separate compilation, -S, -c, include paths, defines, dep files,
  warnings, -Werror, verbose, linker maps) = M4 stretch; anything not
  met by M4-3 is recorded as a deferral with reasons (M8 candidate),
  never silently dropped.
- **D3 Memory-report format.** Proposal: dual output — human summary on
  stdout + machine-readable JSON (memory-report.json) beside the
  artifact; sections per §6:153: file size vs runtime footprint (each
  counted once per address space, incl. alignment + simultaneous
  copies), per-section bytes, capacity vs the mode ceiling, and on
  overflow: failing interval + excess bytes + largest contributors.
  M6 consumer noted (cycle/stack reports extend this schema later).
- **D4 MODE 2 sprite demo scope.** Proposal: minimal — sprite byte
  array + render loop to the MODE 2 screen (VDU-based, no banking);
  acceptance = builds within 5,888 B, runs in emulator with a
  deterministic expected-output capture (screen tokens/checksum). §10's
  "cycles per frame / screen checksum" perf metrics stay M6.
- **D5 MODE 7 file utility scope.** Proposal: NEW user-facing example
  (examples/fileutil.c — catalogue + load + save utility derived from
  the filedemo.c OSFILE patterns, minus fixture scaffolding: no filler
  prefix, no debugger notes); filedemo.c STAYS as the M2/M3 test
  fixture (tests reference it — do not disturb frozen evidence chains).
- **D6 Suite integration.** Proposal: extend the existing suite —
  legs.conf scope tags (m4-1/m4-2/m4-3) + `--milestone` vocabulary
  extension (M3 backlog item (e)) + per-leg runners under tests/m4/;
  the suite remains THE subset runner (§8:204; tests/m3/README.md "M4+
  usage" documents exactly this pattern). M4 close runs: --milestone m4
  subset + relevant M3 subsets + full --all into artifacts/m4/ (M3
  pattern; fresh names; suite invariants inherited: stdin isolation,
  parse guard, exit-0/1/3 conventions).
- **D7 Repo commands (§3:67-78).** Proposal: `make smoke` + `make test`
  materialize at M4-3 (install verification needs them); `make doctor`
  at M4-1 if cheap (environment check serves install verification);
  `make bootstrap` stays the existing toolchain script (wrapped, not
  rebuilt); `make bench` = M6; `make release-check` = M8.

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