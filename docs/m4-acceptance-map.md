# M4 acceptance map — "Model B preview" (skeleton, 2026-12-17; fill at each dispatch's processing)

Contract: PLAN.md §8:198 — deliverable "Installable Linux SDK with DFS
packaging and memory reports"; exit evidence "Clean installation builds
and runs a MODE 7 file utility and a MODE 2 sprite demo. A deliberately
oversized build fails clearly." Supporting: §3:56-78 (developer
interface + artifact rules + repo commands), §6:139-165 (memory rules),
§8:204 (subset at every milestone), §12:286 (clean-install criterion,
M8 full form). Plan: docs/m4-plan.md (D1-D7 RESOLVED 2026-12-17).
Baseline: M3 CLOSED (QA#9 PASS); M2 ABI frozen (ADR 0004). M4 close =
acceptance-map + progress record; NO freeze ADR (M4 is not an ABI gate).

## Deliverable rows

| # | Deliverable | Evidence (fill per dispatch) | Status |
|---|---|---|---|
| 1 | Installable SDK (D1): offline installer, deterministic, disposable-prefix verification; toolchain = prerequisite | M4-3 WP1: install.sh offline/deterministic (two-prefix diff byte-identical)/21-path tree/quickstart; install leg PASS rc 0; commit 77d6c5d | CLOSED |
| 2 | beebcc CLI — D2 MUST list (canonical spellings, target/mode validation, artifact rules, failure clarity, command echo, clang.cfg wrapping) | M4-1 report Part 1 D2 (legs A/C/D/G verbatim probes) + run-m4-1.sh ALL PASS; director rerun 12:46:54Z rc=0; commit 9c3dd9c | CLOSED |
| 3 | DFS packaging: .ssd via mkssd integrated; catalogue verified with an independent reader (§5:120 precedent) | M4-1 build+readback (opt=3, HELLO @ sector 2, 208 B) + M4-3 clean-install leg (installed driver builds fileutil.ssd, 6-artifact set, meta FILEUTI) | CLOSED |
| 4 | Memory reports (D3): schema v1 complete, byte-stable (golden-testable), overflow diagnostics (interval/excess/contributors, §6:153 verbatim) | M4-1 report Part 1 D3 (leg E byte-identical golden, leg F both overflow paths, leg I schema walk) + director rerun rc=0; commit 9c3dd9c | CLOSED |
| 5 | MODE 7 file utility (D5): examples/fileutil.c — builds, runs, streamcheck-captured; filedemo.c untouched (frozen fixture) | M4-2a dual-emulator PASS + M4-2b leg A + M4-3 clean-install (builds AND runs offline via installed tree, beebjit m1check); filedemo.c frozen throughout | CLOSED |
| 6 | MODE 2 sprite demo (D4): examples/sprite-demo.c — ≤5,888 B ceiling (shrink sprite, never the check), builds, runs, captured; §2:32 tight-budget probe | M4-2a/2b/3: footprint 3,883 ≤ 5,888 MEASURED (ceiling governs; check never relaxed), beebjit stream PASS, B-Em run-health PASS, clean-install offline build+run; RECORDED PARTIAL: B6 B-Em stream capture UNAVAILABLE (M4-2a Q1 routed — permanent until resolved; never a pass; M3-close pattern) | CLOSED (w/ recorded PARTIAL) |
| 7 | Deliberately oversized build fails clearly (element 6): diagnostics + nonzero exit + NO stale output looking successful (§3:65) | M4-1 diagnostics + M4-2b leg C (rc=1, report-only, excess 2,864 .noinit-top) + M4-3 clean-install leg D (installed driver rejects clearly) + suite wiring (m4-examples leg green in both close runs) | CLOSED |
| 8 | Clean-install verification (§8:198 acceptance verbatim): disposable-prefix install → both examples build+run offline after bootstrap | M4-3 WP2: run-m4-3-clean.sh PASS rc 0 (both examples build AND run offline via disposable-prefix tree; neg-oversize fails clearly; M8 two-clean-build binary-diff boundary recorded, not pre-empted) | CLOSED |
| 9 | Suite v3 integration (D6): M4 legs + scope tags + --milestone vocabulary (backlog (e) absorbed); artifacts/m3 frozen into no-overwrite; M4 close = m4 scope + M3 --all regression into artifacts/m4/ | M4-3: SUITE_VERSION=3, 21 legs, m4-N vocab (m4-4 rejected rc 2), env expansion suite-side (runners UNMODIFIED), m3 FROZEN (39276/39276 both runs), legs.conf sha 03fe5e5d→2684eee3 noted (post-evidence edit); close runs artifacts/m4/{140404 exit 3, 143841 exit 3} + attempt-1 132720 exit 1 PRESERVED | CLOSED |
| 10 | Make interface (D7): doctor + bootstrap (M4-1), smoke/test/install (M4-3); bench=M6, release-check=M8 deferrals recorded | M4-1 doctor+bootstrap (director rerun rc=0); M4-3 smoke PASS rc 0 / test delegates / install wraps (doctor/bootstrap byte-identical targets) | CLOSED |
| 11 | QA#10 M4 close audit (§11.6, symmetric to QA#5-#9) | qa10-report.txt (15,301 B): CLOSE-WITH-RECORDED-PARTIALS — 6/6 checks PASS, 4/4 replays byte-identical vs isolated 98a806f worktree, no [P1]/[P2], 2 [P3] nits dispositioned no-action | CLOSED |

## Close criteria

- Rows 1-10 evidenced with final-run records (fresh names, artifacts/m4/).
- QA#10 passed (or fix-first list cleared + re-audited).
- M4+ backlog recorded: deferrals from M4 (D2 stretch/defer items, if any)
  + anything M4 surfaces.
- NO freeze ADR (M4 is not an ABI gate). ABI-affecting discovery routes
  to a deferral + ADR process, never a silent change.