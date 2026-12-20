# Test-toolchain audit — 2026-12-20 (QA, rev 3a66d78)

Director verification: spot-checks of A1/B2/B3/D1/E1/E11 CONFIRMED against cited lines
(delegation protocol: report = evidence, verified before action). Raw QA report below
(artifacts/audit-tt/report.md, gitignored — this copy is the versioned record).

# AUDIT — ENTIRE TEST TOOLCHAIN (read-only)

- **Source revision:** 3a66d787a458ed1302f5dd9a8a37787a274939cb (tree clean at audit start)
- **Date:** 2026-12-20 · Auditor: independent QA subagent (PLAN §11.6) · Milestone: post-1.0 hygiene audit (owner directive 2026-12-20)
- **Toolchain (recorded for context):** llvm-mos a40207a3 / SDK v23.4.0 (toolchain/pins.md); beebjit v0.9.8 = 0921edac (build/upstream/beebjit, present); b-em pin a76c3655 (build/upstream/b-em, present)
- **Method:** STATIC INSPECTION ONLY. Executed (no emulator contention): `sh -n` on all 45 shell scripts (clean), `py_compile` on all Python tools/fixtures (clean), grep-pattern verification of check-manifest.sh/master128/tube checkers against current sources (all match; both extra checkers PASS live), ROM/binary presence checks. **No emulator legs run** (host-contention policy). No files modified; this report is the only output (artifacts/ is gitignored).
- **Scope:** tests/ (all runners incl. m3 suite + legs.conf, fp, host, launcher, beebdisc, m8), tools/ harness (m0run, mkssd/mkrom/mkadfs/mkbeebdisc, m1check, streamcheck, bootstrap-emulators, doctor, install, build-libfp, githooks), emulator deps (pins.md), bench/ entry points.

## Severity legend
HIGH = false pass / corruption risk · MEDIUM = robustness/hygiene · LOW = style/doc · INFO = verified-clean or known-absent (recorded, not a defect).

---

## Lens (a) — RELATIVE-PATH hazards

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| A1 | MEDIUM | bench/run-bench.sh:38, 377-378 | `BEM_ROOT="${BEEBCC_BEM_ROOT:-}"` is NOT normalized to absolute, then `( cd "$BEM_ROOT" && ... "$BEM_ROOT/b-em" ...)` — a relative BEEBCC_BEM_ROOT double-relativizes after cd. This is exactly the 2026-12-20 bug class fixed in 9 test runners (run-m2-runtime.sh:68, run-m5-1:50, run-m5-2:38, run-m5-3:66, run-m5-4:31, run-m5-5:54, run-m7-tube:43, run-m4-2:62, run-launcher:110). bench is the one emulator caller left exposed. Fails loudly (rc 127 → PARTIAL) but pollutes evidence with a non-reproducible command. | Normalize `BEM_ROOT=$(cd "$BEM_ROOT" && pwd)` when non-empty, same one-liner as the 9 runners. |
| A2 | LOW | run-m5-1.sh:70, run-m5-2.sh:55, run-m5-3.sh:85, run-m5-5.sh:72, run-m4-2.sh:74, run-m4-3-clean.sh:56, run-m8-release.sh:31, run-beebdisc.sh:39 | `$RUN` knob defaults (/tmp/opencode/beebcc-check/…) are not normalized when a RELATIVE override is passed; disc paths built from `$RUN` then depend on m0run's CWD. Contrast run-rom1.sh:39 / run-rom2.sh:39 which DO normalize (`case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac`). Suite impact is nil (run-m3-suite.sh:781-787 expands relative env values against the snapshot root) — manual invocations only; failure is loud. | Add the rom1/2 normalization case to the remaining runners for consistency. |
| A3 | LOW | tools/m0run.sh:51, 71 | m0run records CWD verbatim and cds to it; it neither requires nor normalizes an absolute CWD. All current callers pass ROOT-derived absolute paths ($BJJ/$BEM), so no live instance — defense-in-depth gap only. | Optionally record a resolved absolute cwd (`cd "$CWD" && pwd`) in meta.txt. |
| INFO | — | run-m3-suite.sh:298-300, 805-811 | Snapshot-harness cwd differences are handled: summary globs are `ls`'d inside `(cd "$SNAP")` but stored/greped as ABSOLUTE paths (the f30b13b fix); runners derive ROOT from `dirname $0` = snapshot; suite env values expanded to snapshot-absolute. No remaining cwd-divergence instance found. | — |

## Lens (b) — DISHONEST VERDICT BRANCHES

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| B1 | MEDIUM | tests/m7-tube/run-m7-tube.sh:390-396 | No PARTIAL branch: `if [ "$fail" -eq 0 ]; then say "RUNNER VERDICT: PASS …"; fi; exit "$fail"` — a run with UNAVAILABLE legs (B-Em tube ROMs absent, beebjit Tube leg UNAVAILABLE by design) exits **0** with the PASS label. Sibling convention is PARTIAL→rc 1 (m5-1/2/3/5/6, m4-1/3, launcher, m8) or rc 3 (m5-2/4, m7-time, bench, fp-diffs). §9 "UNAVAILABLE ≠ pass" is honoured in the verdict TEXT but not in the exit code. | Add the PARTIAL branch (unavail counter → rc 1/3) like every sibling runner. |
| B2 | MEDIUM | tests/m2/run-m2-runtime.sh:1829-1834 | `elif [ "$fail" -eq 0 ]; then note "RUNNER VERDICT: partial …"; fi; exit "$fail"` — PARTIAL exits **0**. Outlier vs all siblings (exit 1 or 3). An exit-0 wrapper/CI treats a partially-unmeasured run as green. (The suite's runtime verdict-mode classifies the line correctly — the runner's own rc is the inconsistency.) | Exit 3 (or 1) on PARTIAL, matching run-m5-* convention. |
| B3 | MEDIUM | tests/m1/run-m1.sh:196-204, 208-214 | No `unavail` counter exists. If the independent second reader (info.pl) is absent, an UNAVAILABLE line is echoed but the verdict stays PASS + exit 0, and the verdict line still claims "discs built + dual-verified". §9 cadence: "Do not count skipped tests as passes." | Track info.pl absence in an unavail counter → PARTIAL rc, or qualify the verdict wording. |
| B4 | LOW | tests/m3/run-m3-suite.sh:333-338 | `probe` verdict-mode is fail-OPEN: `case $cl_lw in see) FAIL;; *) PASS` — ANY verdict line not starting with "see" classifies PASS. standard/runtime modes are fail-safe (unknown → MISSING). A future third verdict form (e.g. "INCONCLUSIVE") would silently count as PASS for m0-probes/m1-build legs. | Whitelist the exact PASS form (e.g. `all)`) and classify anything else MISSING. |
| B5 | LOW | tests/m5/run-m5-2.sh:337-339 | Residual D2-class shape: `emrc=0` + no 'ABS R aw=' token → "AGREES with beebjit" PASS. The 2026-12-20 fix covered emrc≠0 (:322-328) and "unable to open exec file" (:330-332), but an EMPTY/BROKEN dump (e.g. marker address drifted, dump filter mismatch) still reads absence-as-agreement with no positive control that the dump machinery worked. | Require a positive control token (e.g. a marker that IS expected on screen) before scoring absence as agreement. |
| B6 | LOW | tests/m5/run-m5-4.sh:185 | `[ "$BEM_RC" -ge 128 ] && [ "$BEM_RC" -ne 124 ]` — the `-ne 124` clause is dead code (124 < 128). The timeout-as-expected pattern for resident B-Em (:187-192) is documented and evidence-gated (ADFS-L load evidence required, else FAIL) — acceptable; clean the dead clause. | Drop the dead `-ne 124`. |
| B7 | LOW | tests/m2/run-m2-files5c.sh:440-451, 557-564 | NOTE branches: measured values contradicting documented expectations (C5E≠01, C5M, PB≠03) are recorded as NOTE without fail/PARTIAL — the run can still PASS. By design ("recorded, not asserted"; ADR 0003), consistent across the files family, but exit semantics never reflect a measured documentation contradiction. | Keep, but consider a PARTIAL/RECORDED exit class if the director wants contradictions visible in rc. |
| INFO | — | grep sweep of all runners | Verified HONEST: every beebjit/B-Em `rc != 0` branch sets fail=1 (run-m2-osword:715, exitbrk:455/472/505/538/579/613/662/718/759, closeout:427/527, enum:401, stack:388, rtin:352-355, files:469/504/538/635, files5c:477/585/625, m5-1:370/451, m5-3:295/392-396, m5-5:308/406-409, m5-6:228, m7-time:240, m4-2:473, m4-3-clean:215/246, launcher, run-m6-adfs-printf). Bail-retry keeps the FAILED run and retries into a FRESH dir everywhere. bench B-Em verdict logic gated on primary-verified (run-bench.sh:391-410). The D2 emrc=127 class is fixed where it existed. | — |

## Lens (c) — STALE CHECKERS

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| C1 | INFO (clean) | tests/m1/check-manifest.sh:52-77 vs targets/platform/bbc/{link.ld,stack.S,clang.cfg} | All 11 grep patterns verified to match CURRENT sources (live check this audit); arithmetic self-check (capacity == ceiling-load) intact; check-manifest-master128.sh + check-manifest-tube.sh PASS live. No stack.S-class drift found. | — |
| C2 | INFO | bench/run-bench.sh:290 | `-test-map -expect 434241` is workload-independent by design (the &FEE2 exit value 0x434241 convention — bench/workloads/probe/probe.c:24-25, bench/README.md:112-116), not a stale per-workload number. Mismatch handling is honest (:301-306 gate UNAVAILABLE). | — |

## Lens (d) — EVIDENCE DISCIPLINE (§9)

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| D1 | MEDIUM | bench/run-bench.sh:178 | Per-workload meta records `mos.rom sha256` of `roms/mos3.20/mos.rom` for EVERY workload — but model-b workloads (the majority; WB_TARGET=model-b) load beebjit's default os12.rom + DFS-0.9.rom, not mos3.20. Wrong-ROM hash recorded for most runs; no DFS ROM hash recorded at all. §9 requires the ROM hashes of the run. | Record the ROMs actually loaded per target (os12+dfs09 for model-b; mos3.20+DFS for master) or drop the line for non-master targets. |
| D2 | LOW | run-m2-agg.sh:279-283, run-m2-runtime.sh:1275-1281 vs run-m2-bindings.sh:342-353, run-m2-files5c.sh:322-328, tests/m1/run-neg.sh:242-246 | Per-run §9 meta (beebjit version + ROM sha + seed) is appended by m2-agg/m2-runtime only; bindings/files5c/run-neg record ROM hash on the summary line or header only. tools/m0run.sh:48-68 records command/cwd/rev/tree/exit/timing but no toolchain/ROM/flags/seed fields. Uneven — headers cover most, per-run convention does not. | Standardise the rt_meta-style per-run append across emulator runners (or extend m0run with optional ROM/seed fields). |
| D3 | INFO (positive) | run-m2-bindings.sh:64-83, all fresh_rid users | ASLR retry-once convention uniform (BAILING → fresh dir, failed run KEPT); two historical overwrite violations are documented in-runner and fixed (fresh_rid on primary+retry); UNAVAILABLE≠pass doctrine stated in every runner header; ADR 0003 discrepancy mapping wired via suite `discrepancy` mode (run-m3-suite.sh:349-376, fail-safe exact signature). | — |
| D4 | LOW | tools/m0run.sh:66 | Env capture whitelist (SDL_*/DISPLAY/TERM/LANG) omits PATH/HOME — acceptable since recorded commands are absolute; noted for completeness. | — |

## Lens (e) — ISOLATION / HYGIENE

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| E1 | MEDIUM | tools/doctor.sh:38 (+ header claim :12-13) | B-Em default `$HOME/Workspace/github/stardot/b-em` is STALE: owner directive 2026-12-19 (bootstrap-emulators.sh:21-40) moved B-Em in-project to build/upstream/b-em ("don't reference anything in my home folder outside this project"); README.md:99 documents `BEEBCC_BEM=build/upstream/b-em`. With BEEBCC_BEM unset, doctor checks the dead home path → misleading UNAVAILABLE/FAIL for the actual tree; header claims "no hard-coded home dirs" — self-contradiction. | Default to `$ROOT/build/upstream/b-em` (keep BEEBCC_BEM override). |
| E2 | MEDIUM | tools/doctor.sh:60-69 vs tools/bootstrap-emulators.sh:80-85, pins.md:93-96 | doctor FAILs on beebjit BINARY sha mismatch against the host-specific reference build; bootstrap/pins declare the binary sha informational ("binary bytes can vary with the host toolchain"; source pin authoritative). A legitimate rebuild on any other host → spurious doctor FAIL. | Downgrade binary-sha mismatch to UNAVAILABLE/informational (keep source-pin check as FAIL). |
| E3 | LOW | tools/doctor.sh:78 | BEMCFG hardcoded `/tmp/opencode/bem-home/.config/b-em/b-em.cfg`; runners honour the `BEEBCC_BEM_HOME` knob (run-m2-runtime.sh:72 etc.) — doctor inspects the wrong file when the knob is used. | Honour BEEBCC_BEM_HOME in doctor. |
| E4 | LOW | tools/bootstrap-emulators.sh:58, 61 | DEST/BEM_DEST are cwd-relative and the script has no repo-root anchor — running it from outside the repo root installs emulator trees in the wrong place. `make bootstrap`-style invocation (repo root) is unaffected. | Anchor to `$(dirname $0)/..`. |
| E5 | LOW | tests/m5/run-m5-4.sh:179-181; tests/m7-time/run-time.sh:226 | Outer `> "$RID/stdout.txt" 2>&1` on the m0run invocation collides with m0run's own capture file (tools/m0run.sh:71 writes $RUNDIR/stdout.txt). Works only because m0run's stdout is empty — two writers on one path is fragile and misleading. | Remove the redundant outer redirection. |
| E6 | LOW | run-m5-1:70, run-m5-2:55, run-m5-3:85, run-m5-5:72, run-m4-2:74, run-m4-3-clean:56, run-m8:31, run-beebdisc:39, run-m6-adfs-printf:35 (hardcoded, NO knob), bench/run-bench.sh:32 | Default evidence under /tmp/opencode/… (documented dev convention; bench has BEEBCC_BENCH_EV knob). /tmp evidence is ephemeral — measurement runs (bench) and m6-adfs-printf (no override knob at all) risk losing evidence on cleanup. | Add an EV knob to m6-adfs-printf; consider persistent defaults for bench evidence. |
| E7 | INFO (positive) | run-m3-suite.sh:963-974, run-m7-tube.sh:343-349, all B-Em legs | B-Em HOME isolation is uniform: per-slot home copy in parallel suite, fresh CMOS rm per run, cfg verify/restore (model=3/vdfsenable=false) before+after, b-emlog copied into run dir. The m7-tube config write-back leak class is fixed (explicit comment). | — |
| E8 | LOW | bench/run-bench.sh:431 (find -printf), tools/m0run.sh:70 + run-m3-suite.sh:556 (date +%N/%s%3N), cfg-restore sed -i, m7-time bc | GNU-only tooling assumptions (fine on this host; noted for portability records). | — |
| E9 | LOW | tools/install.sh:122 | `for f in $( find … )` word-splits on whitespace (documented assumption: repo install paths contain none). set -f guards globs only. | — |
| E10 | LOW | tools/githooks/pre-commit:6; .gitignore (`/*.adl` root-only) | The hook's blocked-extension list (rom/pdf/ssd/dsd/uef) predates decision 0007 ADFS: a force-added `tests/**/*.adl` slips past BOTH hook and gitignore (root-level only). Generated ADFS discs are self-authored (not copyrighted material), but captured real ADFS images would not be blocked. | Add `adl` to the hook pattern (and a non-root `*.adl` ignore if the director wants parity with *.ssd). |
| E11 | MEDIUM | tests/m2/run-m2-runtime.sh:109-113 | `BEEBCC_BEM` unset → `exit 3` BEFORE sections I–VI — an emulator prerequisite kills the HOST-ONLY availability audit + beebjit sections too. Under the suite this leg is a permanent PARTIAL whenever BEEBCC_BEM is unset, and the host audit (the leg's bulk) never runs. | Move the B-Em check down to section V (B-Em leg) so host/beebjit sections run regardless. |

## Lens (f) — COVERAGE GAPS

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| F1 | INFO | tests/m3/legs.conf (31 legs) | Not wired into the suite (standalone runners): m5-6-shadowmodes, m6-adfs-printf, m7-tube, m7-time, fp run-p1/run-p2/run-phase0/run-p1-diff/run-p2-diff. Suite scope vocabulary stops at m5-5. May be deliberate (phase-gate/standalone runners) — director's call. | If these should regress with the suite, extend the scope vocabulary + legs.conf. |
| F2 | INFO | run-m2-exitbrk.sh:816, run-rom1.sh:16, fp runners, decision 0010 | Known-absent confirmed in code: IRQ/BRK injection (beebjit 0.9.8 has no injection surface — P5-(a) UNAVAILABLE recorded); FP B-Em legs (fp runners are beebjit-only); hardware paths (D7 deferred, 0010 override); rom1 B-Em socket-8 UNAVAILABLE by design. All honestly recorded, not passed. | — |
| F3 | LOW | bench/run-bench.sh:102-126 | Bisect: `marker_present` ignores the beebjit rc of intermediate probes — a crashed/bailed run is indistinguishable from "marker not reached", silently biasing the cycle window (initial-probe rc is noted at :116; bisection steps are not). | Check BEEB_BJJ_RC per bisection probe; abort the window on crash. |
| F4 | INFO | tests/beebdisc/run-beebdisc.sh:347-350 | beebdisc leg is builder-level only; boot execution explicitly not claimed. Honest. | — |

## Lens (g) — DOC CURRENCY

| ID | Sev | Evidence | Finding | Recommendation |
|---|---|---|---|---|
| G1 | LOW | README.md:46 vs tests/m3/legs.conf (31 legs) | Status line says "RC suite 29 legs (24 PASS / 5 recorded PARTIAL / 0 FAIL)" — historical RC-run claim, but the manifest has since grown to 31 legs (m8-release, rom1, rom2 wired after). Readers comparing README to legs.conf see a mismatch. | Refresh the count or tag it explicitly as the RC-run snapshot. |
| G2 | LOW | README.md (grep: no mention) | Standalone runners undocumented in the front door: m7-tube, m7-time, fp (run-p1/p2/phase0/diffs), m5-6-shadowmodes, m6-adfs-printf. Suite + bench + make targets ARE documented (README:256-268); hard-rule-6 front-door gap for the rest. | Add a one-line-per-runner test-entries block. |
| G3 | INFO (positive) | tests/m3/README.md, bench/README.md, tests/host/README.md, tools/githooks/README.md, legs.conf comments | Per-area docs exist and are current; legs.conf is extensively self-documenting (design decisions, verdict modes, speedup gate). | — |

---

## Summary counts

| Severity | Count | IDs |
|---|---|---|
| HIGH | **0** | — |
| MEDIUM | **8** | A1, B1, B2, B3, D1, E1, E2, E11 |
| LOW | **18** | A2, A3, B4, B5, B6, B7, D2, D4, E3, E4, E5, E6, E8, E9, E10, F3, G1, G2 |
| INFO / verified-clean | **9** | C1, C2, D3, E7, F1, F2, F4, G3, (a-INFO) |

No HIGH-severity findings: no false-pass path found in live code — the proven D2/emrc=127 class is fixed everywhere it existed (run-m5-2.sh:322-332), and every emulator rc≠0 branch audited sets fail=1. The MEDIUM cluster is verdict-exit-code inconsistency (§9 "UNAVAILABLE≠pass" honoured in text but not in rc for 3 runners), stale doctor defaults contradicting the 2026-12-19 in-project emulator directive, one remaining relative-path instance in bench, and one wrong-ROM-hash evidence line.

## Top-5 priority list

1. **E1+E2 — tools/doctor.sh stale host-dependent checks** (doctor.sh:38, 60-69): default B-Em path is the dead `$HOME/Workspace` tree (contradicts owner directive 2026-12-19 + README:99) and the beebjit binary-sha FAIL is host-specific (bootstrap says informational). `make doctor` — the environment gate users run first — misreports the healthy in-project setup.
2. **B1+B2+B3 — verdict/exit-code inconsistency** (run-m7-tube.sh:390-396 exit 0 w/ UNAVAILABLE legs; run-m2-runtime.sh:1834 PARTIAL→exit 0; run-m1.sh:208-214 PASS without second reader): §9's "UNAVAILABLE is not a pass" is not enforced in exit codes for 3 runners; exit-0 consumers count them green.
3. **A1 — bench/run-bench.sh:38,377-378 unnormalized BEEBCC_BEM_ROOT**: the last remaining instance of the 2026-12-20 relative-path bug class (fixed in 9 test runners, missed in bench).
4. **D1 — bench/run-bench.sh:178 wrong-ROM-hash meta**: model-b workloads record the mos3.20 hash (not loaded); no DFS hash recorded — §9 evidence integrity for every bench measurement.
5. **B5+B4 — residual false-pass shapes**: m5-2 D2 absence-as-agreement lacks a positive control (run-m5-2.sh:337-339); suite probe-mode classification is fail-open on unknown verdict forms (run-m3-suite.sh:333-338).

## Runs performed during this audit (static-only policy)

- `sh -n` × 45 shell scripts (tests/, tools/, bench/) — all clean.
- `python3 -m py_compile` × all tools/*.py + test python helpers + expected-gen.py — all clean.
- grep-pattern verification of check-manifest.sh (11 patterns), check-manifest-master128.sh, check-manifest-tube.sh against current sources — all match; both checkers PASS live (no emulator involved).
- Presence/hash checks: beebjit + b-em binaries, DFS-0.9.rom (both trees) present.
- **No emulator legs executed** (host-contention policy; brief directive).
