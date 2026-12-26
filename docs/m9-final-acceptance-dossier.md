# M9 final acceptance dossier — F09–F11 corrective round (PR-E…PR-I)

Integrated into `milestone/m9` @ `6400825` (v1.0.43) on 2026-12-26,
per owner conditional acceptance. **STOP: no promotion to `main`,
no v1.1.0 release preparation, no tags, no M10.** External
independent audit remains outstanding. M9 acceptance for promotion
still requires a separate owner acceptance of the tested SHA.

## 1. Exact revisions

| Package | Branch tip | Version | Content |
|---|---|---|---|
| PR-E | `dffd6ef` | 1.0.39 | F09 completeness (evidence-validate.py) |
| PR-F | `c9ca4bc` | 1.0.40 | F10 replay provenance (manifest v3) |
| PR-G | `29bba11` | 1.0.41 | F11 exit propagation |
| PR-H | `44e8080` | 1.0.42 | Residual debt (batching, N3P, U2b/U2c, AR157–180) |
| PR-I | `76cde71` | 1.0.43 | Full qualification + QA follow-ups |
| Integrated | `6400825` | 1.0.43 | Merge of PR-E…PR-I into milestone/m9 |

Defective base: `da3ce79` (v1.0.38). `main` @ `fa05147` (v1.0.18),
unchanged. Integrated tree verified byte-identical to the tested
candidate `76cde71` (`git diff --quiet` clean). Version advanced
exactly +0.0.1 per intermediate PR (both mirrors each time).

## 2. Defects corrected and their evidence

- **F09** (completeness): empty evidence produced PASS 0/0. Fix:
  shared fail-closed `evidence-validate.py`; manifest-required
  summarizer. Regression `regression-m9f09-completeness.sh` 20/20.
- **F10** (replay provenance): linker/work/batch substitutions
  accepted; first-fixture attribution. Fix: manifest schema 3,
  per-batch attribution, v2 labelled LEGACY-V2. Regression 12/12.
- **F11** (exit propagation): frame-comparator `frc` captured but
  unused. Fix: nonzero `frc` → FRAME-CMP-FAIL. Regression 6/6.
- **Residual debt**: shared batching constant 120 (random-1000
  seeds 20261226/20261227 PASS 2000/2000); N3P promote-only mutant
  detected 6/6 (F06-39..44); U2b/U2c diagnostic+phase pins;
  24 distinct arrays cases AR157–AR180 (unique AST 2,429,
  executed 2,515, append-only verified).

## 3. Independent QA (Qwen4, independent-qa) — defects found

QA was restored after the owner fixed the subagent API key. QA
verified, at the candidate SHAs: 12-config matrix PASS 30,180/30,180
+ replay IDENTICAL (be59ce6); F01 30/30, F02 28/28, random-1000
2000/2000 + replay IDENTICAL, D4 re-confirmed (01c3315); F-QA1/F-QA2
discriminatingly verified (29c1d18); D-A/D-B fixes verified
(ae67645). Defects found independently by QA and their disposition:

| Finding | Severity | Disposition |
|---|---|---|
| D1 identity gap (evidence pinned pre-bump) | MEDIUM | Closed by QA direct candidate re-run |
| D2 evidence persistence (tmpfs only) | MEDIUM | Candidate evidence persisted to artifacts/qual-corpus600/qa-candidate-* |
| D3 stale header numbers | LOW | Fixed (2515/15,090) |
| D4 NC source hardcoded O0-flto | LOW | Derived from first $CONFIGS entry; verified |
| F-QA1 recorded replay command bare | LOW | Full-argv record in run-random.sh |
| F-QA2 programs=1 hardcoded | LOW | Derived from manifest batch_count × configs |
| D-A fixes unpinned | MEDIUM | regression-m9fqa1fqa2-recorded-evidence.sh 5/5 |
| D-B same class in 5 runners | MEDIUM | Full-argv pattern extended to all six runners |
| D-C progress records missing | MEDIUM | Recorded |
| D-D persisted summary programs=1 | LOW | Annotated in dossier; evidence never rewritten |
| L-1/L-2 argv quoting (spaces) | LOW | POSIX single-quoting in all six records; P3 pin (6/6) |
| L-3 merge governance | — | Merged one +0.0.1 step per PR, in dependency order |

## 4. Verification evidence (integrated tree)

- 12-config promotion matrix: PASS 30,180/30,180, NC 7/7,
  replay IDENTICAL 30,180 records × 33 stable fields (v3 VERIFIED).
- Regression battery: 13 scripts green (coverage-accounting 15/15,
  F01 30/30, F02 28/28, F03 14/14, F04 17/17, F05 32/32, F06 13
  legs/44 cases, F07 46/46, F08 7/7, F09 20/20, F10 12/12,
  F11 6/6, FQA1/FQA2 6/6).
- Pilots: run-random 200/200 + replay, random-1000 2000/2000 +
  replay, sweeps 8 checks, optlevels 12 configs, corpus150 447/447,
  qual-eval 174/174, qual 18/18.
- Corpus: 2,515 executed records, 2,429 distinct AST signatures
  (≥ 2,400 target), duplicate surplus 86 (57 cross + 29 within),
  append-only vs da3ce79 (0 missing, 0 changed, +24 added).

## 5. Outstanding limitations

1. **Promotion to main is NOT authorised** — requires a separate
   owner acceptance of the tested SHA; no v1.1.0 preparation, no
   tags, no M10.
2. **External independent audit remains outstanding.**
3. **Owner deferrals unchanged:** A1–A10, O-1, physical BBC
   machine verification; level-R routes never run (no physical
   claims). All evidence is py65 CPU route.
4. QA did not re-execute the full 12-config matrix in the final
   follow-up passes (covered by direct summarizer reproduction and
   unchanged comparison logic).
5. Per-category accounting — RECOMPUTED 2026-12-26 (D-4, PR-K): under
   the mandated distinct-checks primary-allocation semantics
   (coverage-account.py), conversions 250/250 and pointers 200/200 —
   ALL 15 category goals met (arrays surplus +24; aggregate distinctness
   2,429 ≥ 2,400 target; global surplus +29). The earlier v1.0.43 line
   ("conversions 248/250, pointers 196/200") conflated EXECUTED RECORDS
   with DISTINCT CHECKS and is superseded by this entry; the external
   audit's recomputation (250/250, 200/200) is CONFIRMED by the
   authoritative tool. Historical results elsewhere (v1.0.38 report,
   earlier progress entries) are kept clearly identified and unchanged.

## 6. Recommendation

`milestone/m9` @ `6400825` is the integrated, independently
verified acceptance candidate. The owner should decide separately
whether to accept it for promotion to `main` (1.1.0); until then
the milestone branch is held, with no tags and no M10 work.
