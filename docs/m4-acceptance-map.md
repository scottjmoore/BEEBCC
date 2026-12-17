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
| 1 | Installable SDK (D1): offline installer, deterministic, disposable-prefix verification; toolchain = prerequisite | M4-3 clean-install record | OPEN |
| 2 | beebcc CLI — D2 MUST list (canonical spellings, target/mode validation, artifact rules, failure clarity, command echo, clang.cfg wrapping) | M4-1 report Part 1 D2 (legs A/C/D/G verbatim probes) + run-m4-1.sh ALL PASS; director rerun 12:46:54Z rc=0; commit 9c3dd9c | CLOSED |
| 3 | DFS packaging: .ssd via mkssd integrated; catalogue verified with an independent reader (§5:120 precedent) | M4-1 build+readback recorded (report Part 2: opt=3, HELLO @ sector 2, 208 B, load/exec &1900); M4-3 clean-install pending | OPEN |
| 4 | Memory reports (D3): schema v1 complete, byte-stable (golden-testable), overflow diagnostics (interval/excess/contributors, §6:153 verbatim) | M4-1 report Part 1 D3 (leg E byte-identical golden, leg F both overflow paths, leg I schema walk) + director rerun rc=0; commit 9c3dd9c | CLOSED |
| 5 | MODE 7 file utility (D5): examples/fileutil.c — builds, runs, streamcheck-captured; filedemo.c untouched (frozen fixture) | M4-2a dual-emulator PASS (commit 33eb300: beebjit m1check byte-exact + B-Em streamcheck; director product-path build rc=0, 6-artifact set); wiring M4-2b/M4-3; clean-install M4-3 | OPEN |
| 6 | MODE 2 sprite demo (D4): examples/sprite-demo.c — ≤5,888 B ceiling (shrink sprite, never the check), builds, runs, captured; §2:32 tight-budget probe | M4-2a (commit 33eb300): fit PASS both build configs (4,037 direct / 3,883 driver+flto; headroom ≥1,851); beebjit stream PASS PX=144; B-Em run-health PASS; B-Em MODE 2 stream capture UNAVAILABLE (recorded, 5 experiments, MODE 7 control) — Q1 routed; wiring M4-2b/M4-3 | OPEN |
| 7 | Deliberately oversized build fails clearly (element 6): diagnostics + nonzero exit + NO stale output looking successful (§3:65) | M4-1 diagnostics recorded (Part 2 verbatim: lld rejection excess 2,864 + mode-2 ceiling excess 2,350 + stale discipline leg D); negative-leg suite wiring M4-3 | OPEN |
| 8 | Clean-install verification (§8:198 acceptance verbatim): disposable-prefix install → both examples build+run offline after bootstrap | M4-3 record | OPEN |
| 9 | Suite v3 integration (D6): M4 legs + scope tags + --milestone vocabulary (backlog (e) absorbed); artifacts/m3 frozen into no-overwrite; M4 close = m4 scope + M3 --all regression into artifacts/m4/ | M4-3 records | OPEN |
| 10 | Make interface (D7): doctor + bootstrap (M4-1), smoke/test/install (M4-3); bench=M6, release-check=M8 deferrals recorded | M4-1 doctor+bootstrap recorded (director: make doctor rc=0, 9 OK/0 UNAVAILABLE/0 FAIL; bootstrap dry-run delegation); smoke/test/install M4-3 | OPEN |
| 11 | QA#10 M4 close audit (§11.6, symmetric to QA#5-#9) | brief at M4-3 handoff | QUEUED |

## Close criteria

- Rows 1-10 evidenced with final-run records (fresh names, artifacts/m4/).
- QA#10 passed (or fix-first list cleared + re-audited).
- M4+ backlog recorded: deferrals from M4 (D2 stretch/defer items, if any)
  + anything M4 surfaces.
- NO freeze ADR (M4 is not an ABI gate). ABI-affecting discovery routes
  to a deferral + ADR process, never a silent change.