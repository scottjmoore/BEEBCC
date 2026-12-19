# M8 WP4 — release evidence map (§12 criteria → evidence)

Status: assembled 2026-12-19 (overnight M8 execution); RC-FILL items
completed at the RC pass (2026-12-19) — suite verdict, release-check,
manifest, and tag recorded below.

## §12 criterion-by-criterion

| §12 criterion | Evidence | Status |
|---|---|---|
| 1. Per-profile exact conditions; experimental/unsupported published separately | `targets/*/manifest.txt` (CPU/MOS/FS/display/load/exec/ZP/stack per profile); `docs/m8-support-matrix.md` (0010 labels) | DONE |
| 2. All required tests pass on the declared matrix; no known unresolved defects | RC suite `artifacts/m3/m3-suite-20261219-015406` (HEAD ea158b0, tree clean): 29 legs — 24 PASS, 5 PARTIAL, 0 FAIL, integrity CLEAN. 4 baseline PARTIALs (m2-files/m2-exitbrk/m5-sideways/m5-adfs; dispositions `docs/m8-partial-dispositions.md` — no product defects in 3 legs; m5-sideways scoped per D7) + m8-release (0 failed; manifest checks C/D/E git-less-snapshot UNAVAILABLE by design — manifest verified standalone 11/11 + `mkrelease.py --check` at RC). Compat exclusions: 0009 | DONE |
| 3. Real-machine run per supported profile; emulator-only labelled experimental | `docs/hardware/owner-hardware-facts.md`: master128 (M5 sideways/shadow/ADFS; D10 photo 3 20/20; printf %d @ 2 MHz) + tube-6502 (M7: hello identity, Tube-absent negative, mandel7 MODE 4, TIME 11320 ms @ 3 MHz). model-b = experimental (emulator-only, §12) | DONE |
| 4. Independent clean Linux install builds+runs offline; two clean builds identical | m4-install + m4-clean-install legs PASS (RC suite); `tools/install.sh` offline (M4 D1); byte-identity gates (M7 tube regression; mkssd/mkadfs golden sha256 — the two-clean-build reproducibility evidence); `make release-check` VERDICT PASS (fast offline gate: version/doctor/bootstrap/smoke/manifest) | DONE |
| 5. Versioned tools/headers/libraries, checksums, source revisions, licence notices, install/removal, quick start, ABI reference, memory guide, troubleshooting, migration | `LICENCE` (MIT, "Copyright (c) 2026 Scott Moore"); README quick start; ABI.md (frozen 0004/0009); `docs/memory-guide.md`; `docs/troubleshooting.md`; migration N/A (first release, release notes); `toolchain/pins.md`; checksums + source revision: `tools/mkrelease.py` manifest (381 tracked files, sha256, `--check` verified on the release tree) + tag `v1.0.0` | DONE |
| 6. Sample listing, symbol map, memory report, benchmark report, reproduction instructions, bug-report minimum info | M6 bench report (`bench/`, 17 workloads, `bench/README.md` protocol); memory report = every build's report output (`tools/memory-report.py`); sample listing/map = ELF+map byproducts (link.ld auto-emits `<output>.elf`); reproduction = README + suite + `make release-check`; bug-report minimum = §9 record fields + troubleshooting | DONE |

## §9 RC cadence

- "Release candidates repeat clean builds" — RC suite clean-window run
  `m3-suite-20261219-015406` (29 legs, integrity CLEAN, HEAD ea158b0).
- "replay all failures" — run histories preserved (e.g. rt-in runs
  3/4/5; suite 234837 contamination record + corrective rerun;
  20261219-004649 baseline + this RC run).
- "run real-machine smoke tests" — owner-hardware evidence above
  (M5/M7/D10). Optional owner refresh on the RC image = morning
  question, not blocking.
- "archive results" — `artifacts/m3/m3-suite-20261219-015406/` +
  evidence dirs committed/ignored per repo policy.

## RC pass sequence (executed 2026-12-19)

1. `make release-check` → VERDICT **PASS** (version/doctor/bootstrap/
   smoke/manifest); RC suite `m3-suite-20261219-015406` → 29 legs,
   24 PASS / 5 PARTIAL / 0 FAIL, integrity CLEAN; `tools/mkrelease.py`
   manifest (381 files) + `--check` verified on the release tree;
   RC-FILL slots + release-notes markers filled.
2. Commit (docs-only RC-FILL fill on top of ea158b0 — product surface
   identical to the suite-verified tree); tag `v1.0.0`; push (repo
   PRIVATE — publication gated, owner directive 2026-12-19; tag push
   to the private repo is not publication).
3. Morning report: RC verdict + the owner-decision list (model-b
   label override, large-transfer fix-first, §2:51 conversion,
   publication permission, D10 photo archival, D7 real-hw test).