# M2 plan — "Language, ABI and core SDK" (director)

Contract: PLAN.md §7 (+ §6 leftovers, ABI freeze rule, 0001 open item 6).
Baseline: **M1 CLOSED** (91765e7; all eight §5 acceptance items evidenced —
docs/m1-acceptance-map.md).

## Dispatch status (2026-12-16)

| Dispatch | Scope | Tree(s) | Status |
|---|---|---|---|
| IMPL#3 | OSBYTE binding + on-target &83/&84/&85 measurement (launcher dependency); layout probes (ABI [P]→[M] feed: widths, size_t/ptrdiff_t, char signedness, struct/union/bitfield, function pointers, static locals, multi-TU, conversions/shifts/division/indexing/pointer-differences); C↔asm mixed-opt interop + link-time refusal negative | targets/platform/bbc/, tests/m2/, tools/ (new), build/m2/, artifacts/m2/ | **in flight** |
| QA#4 | beebjit-half byte audit of M1 (7 runs): verdict re-derivation, meta fidelity, 2 independent re-runs, image facts | read-only + /tmp/opencode/qa-bjj-* | **LANDED — PASS**: 170/170 verdict re-derivations + 113 meta checks + 102/102 image facts; item 3 closed by director (re-runs byte-identical ×2: 5847e4c5…/2cf60501…); post-rerun disc/img hashes 12/12 OK (read-only proven); **new MEDIUM finding: beebjit ASLR-dependent startup bail** (1/3 attempts this host; 0/9 recorded runs) → pins.md note + retry-into-fresh-RUNDIR convention + IMPL#3 follow-up sent + researcher upstream investigation dispatched |
| RSR#1 | beebjit ASLR upstream research (fixes/issues since v0.9.8; host-side workarounds) | docs/hardware/ (researcher tree) | **LANDED — verified**: docs/hardware/beebjit-aslr.md (159 lines) + 39 evidence files; director re-verified PR #58 via GitHub API (open/dirty/unmerged; base 416aa90…; ~1% rate confirmed). No Linux fix upstream; pin bump pointless (master unfixed; baselines). `setarch -R` verified viable, zero timing impact → **M6 harness standard** (M2: retry suffices) |

## Sequenced remaining M2 work

1. **Runtime core** (§7): reuse tested memory/string routines; small
   console I/O, integer formatting, minimal file example; optional
   features removable + linked cost measured.
2. **Remaining MOS bindings** (§7): OSRDCH **first** — QA#3's return-
   detection scope note proved the M1 paste-ordering argument only holds
   because the contract fixture has no OSRDCH; input-reading programs
   need the binding before B-Em/beebjit input tests generalize. Then
   OSCLI, OSFILE, OSGBPB — register results, carry, control blocks,
   Escape, file errors, cleanup each.
3. **Launcher implementation** (§6:151 runtime half): needs IMPL#3's
   OSBYTE binding + measured values; design recorded in
   artifacts/m1/neg-contract-drafts.txt PART 3 (checks &83/&84/&85,
   mode-before-validation, 4-condition refusal rule, refuse-and-load-
   nothing, launcher footprint + bootstrap caveats). Tests must include
   ≥1 refusal case (oversized payload refused at load time, payload
   never written).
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