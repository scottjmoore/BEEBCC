# M2 plan — "Language, ABI and core SDK" (director)

Contract: PLAN.md §7 (+ §6 leftovers, ABI freeze rule, 0001 open item 6).
Baseline: **M1 CLOSED** (91765e7; all eight §5 acceptance items evidenced —
docs/m1-acceptance-map.md).

## Dispatch status (2026-12-16)

| Dispatch | Scope | Tree(s) | Status |
|---|---|---|---|
| IMPL#3 | OSBYTE binding + on-target &83/&84/&85 measurement (launcher dependency); layout probes (ABI [P]→[M] feed); C↔asm mixed-opt interop + link-time refusal negative | targets/platform/bbc/, tests/m2/, tools/ (new), build/m2/, artifacts/m2/ | **LANDED — PASS** (all 3 deliverables): OSHWM=&1900/HIMEM=&7C00/HIMEM7=&7C00 (launcher rule `>=` with equality; BYTEV not honoured — limitation); 15/15 layout probes ×3 levels; **PACKED layout found** (align 1, natural alignment refuted); ABI §1 corrections C-1/C-2/C-3 (save classes!); I01–I04 interop PASS; NEG-M2-1 lld refusal exact; pass-1 failures preserved (all fixture errors). Promotion draft → director integration (worksheet group B) |
| QA#4 | beebjit-half byte audit of M1 (7 runs): verdict re-derivation, meta fidelity, 2 independent re-runs, image facts | read-only + /tmp/opencode/qa-bjj-* | **LANDED — PASS**: 170/170 verdict re-derivations + 113 meta checks + 102/102 image facts; item 3 closed by director (re-runs byte-identical ×2: 5847e4c5…/2cf60501…); post-rerun disc/img hashes 12/12 OK (read-only proven); **new MEDIUM finding: beebjit ASLR-dependent startup bail** (1/3 attempts this host; 0/9 recorded runs) → pins.md note + retry-into-fresh-RUNDIR convention + IMPL#3 follow-up sent + researcher upstream investigation dispatched |
| RSR#1 | beebjit ASLR upstream research (fixes/issues since v0.9.8; host-side workarounds) | docs/hardware/ (researcher tree) | **LANDED — verified**: docs/hardware/beebjit-aslr.md (159 lines) + 39 evidence files; director re-verified PR #58 via GitHub API (open/dirty/unmerged; base 416aa90…; ~1% rate confirmed). No Linux fix upstream; pin bump pointless (master unfixed; baselines). `setarch -R` verified viable, zero timing impact → **M6 harness standard** (M2: retry suffices) |
| RSR#2 | MOS bindings reference extraction (OSRDCH-first; NAUG + MRM + ROM bytes) | docs/hardware/ | **LANDED — verified**: mos-bindings.md (593 lines); address corrections director-verified (OSRDCH=&FFE0/MRM:3574+NAUG:4072; OSGBPB=&FFD1/NAUG:4077 — brief had them swapped); **D1: OSRDCH no-char semantics ambiguous in NAUG** (on-target V2 decisive); 15 ambiguities + 32 V-items; OSCLI flags undefined at exit; OSFILE DFS not-found bypasses A=0 (BRK handler needed); OSGBPB handle in block XY+0 |
| IMPL#4 | Bindings dispatch: OSRDCH deep-dive (resolve D1/D2/D3, V2/V5/V6) + OSCLI + OSBYTE-0/VERPROB version probe | targets/platform/bbc/, tests/m2/, tools/ (new), build/m2/, artifacts/m2/ | **LANDED — run 4 PASS**: **D1 RESOLVED = OSRDCH BLOCKING** (RS423, interrupts enabled; C=1 ≠ empty-queue; -O0/-Os identical); D2 = ESC pass-through RS423 (keyboard untestable in harness); D3 = default RS423 (NAUG-consistent); OSCLI *FX2,1 effect measured; VERPROB: OS 1.20 runtime-confirmed. **A1 correction**: 16-bit args → __rc2/__rc3 (pointers = RS pairs; .td re-fetch confirmed; ABI §1 corrected). Run-1 violation owned+fixed (verdicts preserved, raw bytes lost). Runner run-m2-bindings.sh = evidence-safe pattern |
| QA#6 | Bindings evidence audit (IMPL#4): D1/D2/D3 re-derivation, wrapper proofs, A1 correction independent verification, run-1 violation + fix audit, NMOS/zp, §9 metas | read-only + /tmp/opencode/qa-m2-bindings-* | **LANDED — PASS**: all items verified; fresh rebuilds from committed fixtures BYTE-IDENTICAL to run-4 products (full PASS-state reproducibility); D1=BLOCKING deduction sound (caveat: no capture timestamps — feed-schedule deduction); run-1 violation forensically corroborated (dir-vs-file mtimes + trace excerpt); 5 unfinished checks completed by director: wrapper objdump ✓, A1 listing grep ✓ (tab format), NMOS 65C02-scan 0 hits ×5 ELFs ✓, −1 relocation addends ✓, **caller16/callerptr probe → i16 non-pointer → A(lo)/X(hi) (revised both prior claims; ABI §1 re-corrected; i32+ [P])**; .td retained at toolchain/refs/ |
| IMPL#5 | File-bindings dispatch: BRK-handler design first (D6/D7), then OSFIND (V30) → OSFILE → OSGBPB; run-m2.sh guard/deprecation | targets/platform/bbc/, tests/m2/, build/m2/, artifacts/m2/ | **STEP BUDGET — investigation-only** (zero deliverables; findings real + cross-checked: DFS "File not found\r\r"@0x142a, MOS@0x3676, error helpers don't return cleanly per NAUG §8.13, disassembler at artifacts/m2/diag-brk-static/dis6502.py). Narrowed re-dispatch as IMPL#5b/5c |
| IMPL#5b | BRK error-path probe (resume-vs-terminate) + OSFIND binding/fixture (V30) + run-m2-files.sh runner + run-m2.sh guard | targets/platform/bbc/, tests/m2/, build/m2/, artifacts/m2/ | **LANDED (Basalt, step-budget honest-partial: 1+3 complete, 2 complete + SYN1 instability)**: **BRK RESOLVED** — A=5 missing → plain A=00 (P1 adjudicated: measurement beats NAUG blanket; FAIL M by design); LOAD/double-open → DFS message + **trapable BRK, handler RESCUES** (longjmp PROVEN); OSFIND &FFCE landed (stub 6c 1c 02 director-verified); V30 partial (open/missing ✓, bad-syntax partial); runner + guard tested |
| IMPL#5c | OSFILE + OSGBPB bindings/fixtures (rescue contract per 5b; D4/D5/D7/D8/D10; SYN1 rerun; FILEV &212 attribution; close-specific via OSGBPB) | targets/platform/bbc/, tests/m2/, build/m2/, artifacts/m2/ | **LANDED (Basalt, step-budget substantial-partial: run-1 measured, run-2 pending)**: OSGBPB core measured (round-trip PASS; D10 EOF C=1 + block update; handle XY+0; far-past-EOF fatal "File read only"); OSFILE wrapper + ERROR-PATH CONTRACT landed (SV0 block death diagnosed + fixed, verification run-2); **P1 attribution resolved (vector level: MOS generic answered A=5; DFS via filing-system protocol)**; **5b probe defect found (SYN1 "instability" = name-pointer contamination; fix after QA#7)**; SYN1 rate 4/5 BRK measured; D7 deferred (exit/BRK dispatch) |
| EMU#3b | kb-inject-1 experiment execution + risk resolution (XSendEvent acceptance, F10 KEY_CHAR) + VERDICT.md/recipe + optional D2-keyboard/V3 probes | artifacts/bem-keyboard/ + read-only | **LANDED (fallback verdict FINAL)**: synthetic X events DEAD on rootless Xwayland — keys+mouse+F10, both routes, zero events (runs 1-2 FAILED exit 124 honest; run-3 kb-diag by director: clean, zero keyboard/mouse log lines). Keyboard injection needs real X session/hardware; harness machinery proven + parameterised for positive control. V3 divergence candidate (source): NMI FDC-only + scan=IRQ → I=1 blocks scan. VERDICT.md written |
| IMPL#5c2 | Runner fixes (syn1rep token specs + CRA presence-aware) + run-2 verification (SV0 full stream, CLS1/CRH/D8/D5, SYN1 tally, EFA/EFB) + D4 end-field confirmation | targets/platform/bbc/, tests/m2/, build/m2/, artifacts/m2/ | **LANDED (Basalt)**: fixes (a)+(b) verified + iteration-discovered decode fixes (honest FAIL-line disclosure: runs 2/3 carry one mislabeled line each — recorded evidence not rewritten); runs 2/3/4 exit 0; **run-4 clean PASS**; **D4 CONFIRMED** ([start,end), END +14..+15); **D10 fully resolved** (EOF clean C=1 + updates; at-EOF op-3 clean; far-past-EOF + closed-handle FATAL); **CLS1 released**; D5-write enforced ("File locked" — MOS error path); D8 returns (depth queued); SYN1 4/5 deterministic (byte-identical streams); mislabeled-line disclosure + decode fix from run-4 |
| LAUNCH | Launcher implementation (tools/launcher/ — load trigger: OSFILE op-255 CONFIRMED by 5c2; length: manifest-baked + directory cross-check; mode: verify+refuse) per docs/launcher-design.md | tools/launcher/, tests/, build/, artifacts/ | **LANDED (Basalt, step-budget substantial-partial — P1/P2/P4a SMOKE-level on beebjit, all exit 0)**: launcher.c/.ld + gen-launcher.sh + 3 payloads + §9 runner landed; **decisions settled: base &6400/extent 0x1800** (measured -O0 footprint 5606 B overflows &7000/3072; 538 B margin; max payload 0x4B00), **cross-check = op-5 catalogue probe BEFORE load** (measured C5E/C5M path from 5c evidence — *INFO probe skipped as unnecessary, director-endorsed deviation; op-255-missing unmeasured, never relied on), **JSR-via-trampoline** (portable C; "BEEBCC DONE" round trip; extent check enforces the survival precondition), synthetic oversized case (real payload_big.c correctly fails at LINK — M1 build-time refusal re-confirmed); smoke: passing stream + BIG/MID/MIS refusals (payload never written); **DEFECTS: smoke evidence NOT banked (report-level until formal run) + section-E call-site bug (RUN_EXPECTED env-prefix vs positional EXPECTED) + runner never run end-to-end + B-Em not executed + report unwritten** |
| LAUNCH2 | Launcher formalization: call-site fix + cfg guard + chmod; FORMAL end-to-end run (the evidence — supersedes smoke claims); B-Em half (OK+BIG, researched recipe); report (SPEC §6 closure + ABI §4 proposal) | tools/launcher/, tests/launcher/, build/launcher/, artifacts/launcher/ | **LANDED (Basalt) — COMPLETE (P1/P2/P3)**: 3 claimed defects fixed + **4 more the formal run exposed** (payload naming convention ×3→×1; **fail-OPEN extent decoder** → readelf-based fail-closed; `$?`-after-`if` rc capture; **D-7 streamcheck.py ASCII-column bleed** — out-of-tree, director root-fixed + verified); **formal run 3 = PASS exit 0** (`launcher-summary-3.txt`): beebjit OK/BIG/MID/MIS (zero smoke-claim disagreements; refusal payload-never-written proven) + B-Em OK/BIG (responder-check ×2, cfg verified before/after, streamcheck 6/6 + refusal @184 — offsets match assertion-copy exactly); runs 1-2 preserved as FAIL records; 14 run dirs banked, 0 ASLR bails; footprint 5606-5608 B declared/measured (margin 536-538 B); determinism hashes recorded; **SPEC §6 gap CLOSED + ABI §4 launcher row PROMOTED [P→M]** (director-integrated) |
| QA#7 | IMPL#5b evidence audit (committed 2f60ab6): BRK findings re-derivation, wrapper/stub verification, OSFIND values, runner evidence-safety + guard, run-history honesty, NMOS/zp, §9 metas, 5c-found brk_osfind_syntax clobber mechanism | read-only + /tmp/opencode/qa-m2-brk-* | **LANDED — verdict: evidence-honest + byte-reproducible; SYN/DP attribution contaminated (D1 HIGH)**: items 1-7 PASS (all four run-4 image hashes byte-reproduced from committed sources; stub bytes + ROM strings/offsets + NAUG citations exact; guard rc=1 independently re-tested; run-history honest through every failure; interp.c:225/log.c:94-95 interleaving mechanism independently substantiated against beebjit v0.9.8 source); **item 8: clobber mechanism CONFIRMED + EXTENDED** (__rc2/__rc3 held putstr's scratch residue — worse than "stale"; codegen-verified at all three call sites; runs 2/3 SYN1 comparison also cross-version — different binaries; 5b's SYN1-instability + double-open-rescued attributions DO NOT STAND; rescue mechanism + clean outcomes STAND); defects: D1 HIGH (fix = 5c raw-entry probes + clean armed re-measurement — closeout dispatch), D2 MED (committed state never ran under own rev — mitigated: hash-equality + byte-exact reproduction), D3 LOW (beebjit version/ROM-hash-in-meta/seed-note gaps — convention fix at closeout), D4/D5/D6 LOW/INFO (historical, recorded) |
| CLOSE | File-bindings closeout: D1 fix (brk_osfind_syntax clobber) + clean armed re-measurement (double-open + digit-initial with handler) + D3 runner conventions (beebjit version per-run, ROM hash in meta, seed note) + D5-delete (second locked file) + D8-depth (op-7 A value + catalogue) | tests/m2/, build/m2/, artifacts/m2/ | **LANDED (Strata) — COMPLETE (P1/P2/P3)**: probe fixed raw-entry (executable-verified: `jsr $FFCE`; continuity rebuild delta = one instruction); **double-open ARMED = PLAIN RETURN (third outcome — handler installed → input not an error; armed-vs-default flip measured, mechanism UNRESOLVED — unarmed control recommended at exit/BRK)**; SYN2 2/3 BRK+rescue (D01 h=13 plain pristine — non-zero-handle anomaly recorded); D5 CLOSED (delete FATAL "File locked"); D8 depth (op 7 plain a=0x21, NO catalogue entry); conventions landed (version/hash/seed per run+meta); runs 1-3 honest failures preserved (2 proof-check bugs + set -u crash); 15 existing evidence dirs intact; **file-bindings FULLY CLOSED at measurement level** |
| EMU#3 | B-Em keyboard-injection feasibility | artifacts/bem-keyboard/ + read-only | **LANDED — source COMPLETE**: no headless keyboard interface (GUI/Allegro/X11 path only; paste strictly RS423 — director-verified citations); FEASIBLE via xdotool synthetic X11 events (DISPLAY :1); V3 source finding: NMI FDC-only + keyboard scan = sysVIA IRQ (I=1 blocks it — divergence candidate vs real hardware). Experiment designed, NOT executed (budget) |
| QA#5 | M2 evidence audit (IMPL#3): layout verdicts re-derivation, packed-layout independent check, OSBYTE re-measurement, wrapper disassembly, pass-1 preservation, NMOS, §9 metas | read-only + /tmp/opencode/qa-m2-* | **LANDED — PASS** (all 9 items re-derived from committed 99894b9 fixtures; zero high/medium defects): osbyte-O2 re-run byte-identical (1ac7c318…); packed layout ×3 independent methods; pass-1 forensics decisive (same measured values pass 1 vs final — oracles were wrong, not the target); lld refusal + gc-sections caveat reproduced; NMOS 14/14 clean. Three low defects dispositioned (TYX comment fixed m0+m1; m0run.sh tree-state field added + smoke-verified; diag cwd historical) |
| RSR#3 | ROM version identification (D13: os12/dfs09/basic2 from local bytes; §7 error-expectation unblock) | docs/hardware/ | **LANDED — verified**: rom-versions.md (309 lines); both decisive byte claims director-verified ("OS 1.20"@0x2825; "DFS 0.90"@0x19d0 — filename DFS-0.9.rom); hashes match QA#5 records, zero mismatches, both sets byte-identical. D13 RESOLVED statically: MOS 1.20 / DFS 0.90 / BASIC 1982 (=II by inference). m0-inventory §9.1 corrected in place. §7: DFS 0.90 semantics apply; D6/D7 remain on-target-only. **New open item: vdfs (B-Em rom14) vs dfs09 claim order** |
| EMU#2 | vdfs-vs-dfs09 investigation: B-Em model_03 rom13/rom14 claim order, VDFS identity/semantics, M1-evidence impact, §7 disc-test implications | artifacts/vdfs/ + read-only | **LANDED — confirmed**: DFS 0.90 mediates; VDFS INERT at vdfsenable=false (source chain: config.c:215 + vdfs.c:5054-5056/5014-5027 + slot priority; director spot-verified). Director completed the two designed runtime runs: baseline (false) = "Acorn DFS" + disc catalog + SSD HELLO; contrast (true, flipped+restored) = HOST catalog + VDFS BRK error path — **gate proven both directions**. M1 B-Em evidence VALID/stands; §7 guard + metadata discipline recorded (bem-headless.md; artifacts/vdfs/VERDICT.md). Caveats: FC5E detector inconclusive; banner scrolled |

## Sequenced remaining M2 work

1. **Runtime core** (§7): reuse tested memory/string routines; small
   console I/O, integer formatting, minimal file example; optional
   features removable + linked cost measured.
2. **Remaining MOS bindings** (§7): OSRDCH **LANDED** (IMPL#4 — D1
   blocking, D2/D3 RS423), OSCLI **LANDED** (IMPL#4 — caveats
   recorded), OSFIND **LANDED** (IMPL#5b + QA#7 audit + IMPL#CLOSE
   clean armed re-measurement), OSFILE/OSGBPB **LANDED** (IMPL#5c/
   5c2 + CLOSE — D4/D5/D8/D10/CLS1 all resolved; **file-bindings
   FULLY CLOSED at the measurement level**). Remaining: **OSWORD**
   (brief pre-drafted: /tmp/opencode/beebcc-check/osword-brief.md —
   dispatch on the free Strata slot; tests/m2/ freed by CLOSE).
3. **Launcher implementation** (§6:151 runtime half): **LANDED +
   FORMALIZED (LAUNCH/LAUNCH2, 2026-12-16)** — `tools/launcher/` +
   `tests/launcher/`; formal evidence `artifacts/launcher/
   launcher-summary-3.txt` (PASS exit 0, BOTH emulators: beebjit
   OK/BIG/MID/MIS + B-Em OK/BIG); design + decisions resolved at
   **docs/launcher-design.md** (op-255 trigger; &6400 base/6144-B
   extent; op-5 cross-check; verify+refuse mode; escape = documented
   gap); SPEC §6 gap CLOSED + ABI §4 row PROMOTED [P→M]. Remaining
   M2: OSWORD (brief pre-drafted), exit/BRK (design DRAFT at
   docs/exit-brk-design.md), runtime core, optional-facility table,
   ABI freeze.
4. **Exit/BRK paths** (§7): normal exit, failed init, MOS BRK; restore
   claimed vectors/workspace; test missing files, disk-full, Escape,
   repeated execution. Interrupt-sensitive code: assembly wrappers
   first; async C calls need a proven reentrancy contract (imaginary
   registers, compiler static storage, both stacks, MOS restrictions,
   bank restoration).
5. **Optional-facility table** (§7): floating point, VLAs, atomics,
   wider arithmetic — actual support + link costs; feature table
   distinguishing frontend acceptance vs runtime helpers vs tested
   support; no full conformance claim; zp placement via tested SDK
   attribute/macro; explicit handles for banked data (M5 preview).
6. **ABI freeze** (§7 freeze rule): only after every [P] row converted
   to [M] by on-target probes + decision record in docs/decisions/.

## Carry-over backlog (recorded, not lost)

- VERPROB hex-emission variant (M0 P3 completeness — OSBYTE 0 raw bytes
  as ASCII; folds naturally into the bindings dispatch once OSBYTE
  exists).
- lld overflow-report translation (0001 open item 6 — driver tree; raw
  forms recorded in artifacts/m1/neg-*/lld-report.txt).
- Cycle-exact measurement via beebjit -test-map -expect fixtures (M6).
- Probe output wrappers on target (optional — compile-time evidence
  complete).
- Startup-fixture non-foldable variant (QA#2 D1 — init-object checks
  fold at -O2/-Os; disclosure in place; enhancement here or M3).
- Hardware-stack high-water instrumentation (M2/M6 boundary).
- B-Em rev fb059ce is a local unpushed commit (0001 caveat) — B-Em
  stays a documented LOCAL prerequisite (pins.md emulator section).
- **M6 harness**: adopt `setarch $(uname -m) -R` as the standard beebjit
  invocation (RSR#1-verified, zero timing impact; record in run env
  fields; keep retry as fallback — a bail under -R would falsify the
  mechanism model → report as a new discrepancy, don't absorb). Watch
  PR #58 (Linux band fix, open/dirty). Evidence:
  docs/hardware/beebjit-aslr.md.

## M3 consolidation note (PLAN §8)

M3 consolidates tests written from M0 onward; the relevant subset runs
at every milestone. M2 fixtures (tests/m2/) must therefore keep the M0/M1
runner patterns (standing runners, count-based byte-safe assertions,
NMOS scans, §9-honest verdicts) so consolidation is assembly, not rewrite.