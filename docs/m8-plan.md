# M8 plan — 1.0 release

Status: **PREP skeleton** (director, 2026-12-19) — owner go-ahead
given 2026-12-19 ("keep working through the night … once a phase is
completed, tests passed and committed move onto the next one").
Open owner decisions listed at the end.

**Owner directive 2026-12-19 (release publication):** the 1.0.0
release must be **fully documented and ready for public use** — but
the **GitHub repo stays PRIVATE until the owner explicitly permits
going public**. Publication (visibility change, GitHub release,
announcements) is a separate gated step: never performed without
explicit owner permission, even when everything else is ready.
Consequence: WP5's docs must be complete enough to publish as-is the
moment permission lands; the LICENSE decision (#5) is a hard
prerequisite of "ready for public use" (no licence → not publishable).

Contract: PLAN §8 M8 row ("Versioned distribution, compatibility
matrix and release evidence — all release criteria in section 12 pass
for each advertised configuration"), §12 (release criteria), §9 test
cadence ("Release candidates repeat clean builds, replay all failures,
run real-machine smoke tests and archive results"), §1 scope
(reproducible Linux x86-64 distribution, compatibility matrix).

## Current-state inventory (evidence, 2026-12-19)

- Milestones: M0–M7 CLOSED (README status line).
- Suite: 27 legs incl. the new `beebdisc` leg; baseline = four
  recorded PARTIALs (m2-files, m2-exitbrk, m5-sideways, m5-adfs), no
  FAILs (last runs: m3-suite-20261218-225722 + beebdisc run).
- Install: `tools/install.sh` offline, toolchain-as-prerequisite
  (M4 D1 resolved); m4-install + m4-clean-install legs PASS.
- Byte identity: M7 tube regression gate; mkssd/mkadfs default-build
  byte-identity (golden-verified, beebdisc work package).
- Toolchain: pinned — `toolchain/pins.md` (llvm-mos `a40207a3…` +
  SDK v23.4.0); pre-commit hook blocks non-open-source material.
- Makefile: help/doctor/bootstrap/smoke/test/install wired; **`bench`
  + `release-check` deferred** (Makefile:8, :37) — wire in WP3/WP4.
- Git tags: **none** — versioning starts at M8.
- LICENSE: **absent** — §12 requires licence notices (owner decision).
- ABI/SPEC freeze: M2 freeze gate EXECUTED (docs/m2-freeze-plan.md)
  but ABI.md header still reads DRAFT/PRE-FREEZE; live `[P]` row:
  SPEC §2:51 page-one stack budget ("RECORDED DEFERRAL → M6" — M6
  closed; confirm the stack reports landed, else convert or scope out
  of the 1.0 compat claim).
- Real hardware: master128 + tube-6502 owner-verified (M5/M7,
  docs/hardware/owner-hardware-facts.md); **Model B: owner hardware
  impossible** (deferred to post-release/community per M7 close).

## Work packages

### WP1 — Support matrix + profile labelling (owner decision)

- master128 + tube-6502: hardware-qualified (owner evidence M5/M7).
- model-b: no owner hardware → per §12 "emulator-only profiles remain
  labelled experimental" + §1 "publish the narrower support matrix
  with that profile marked experimental": label model-b experimental,
  or defer 1.0 until a community hardware run. OWNER DECISION.
- tube-6502 sub-matrix: which variants advertised (owner hw table:
  6502 / 65C102 / 65C02-JIT). OWNER DECISION.
- Deliverable: support-matrix table (README + this doc), labelling
  decision recorded in docs/decisions/.

### WP2 — ABI/SPEC freeze gate (binary-compat claim prerequisite)

- Enumerate live `[P]` rows: SPEC §2:51 (page-one stack budget —
  confirm M6 delivered stack reports; else convert via target probe or
  scope out of the 1.0 compat claim); ABI.md status header (update iff
  the freeze was recorded — check docs/decisions/ for the M2 freeze
  record).
- Freeze rule (ABI §7 / SPEC §7): every `[P]` row → `[M]` by
  target-verified probe; freeze recorded in docs/decisions/ with probe
  evidence.
- No binary-compatibility claim in 1.0 docs until this WP closes.

### WP3 — Versioning + distribution

- Version scheme + git tag (none exist; 1.0.0 proposed — OWNER).
- Release manifest: checksums for tools/headers/libraries + toolchain
  pins (reproducibility basis).
- Packaging: tarball + offline install.sh flow; install + removal
  instructions (§12).
- Wire `make release-check` + `make bench` (currently deferred);
  automate the two-clean-builds-byte-identical check (existing gate).

### WP4 — Release evidence (§9 cadence + §12:6)

- Full suite on the RC (baseline parity incl. beebdisc leg);
  **PARTIAL disposition review** — the four recorded PARTIALs must be
  accounted for in the release claim (fix-first vs document). OWNER.
- Benchmark report (M6 workloads; cycles/bytes/stack per §10); sample
  listing + symbol map + memory report for the release example.
- Real-machine runs: master128 + tube (owner evidence, refreshed on
  the RC image); model-b per WP1.
- Clean-install verification on the RC (m4 legs); archive artifacts/
  per §9 ("release candidates repeat clean builds, replay all
  failures, run real-machine smoke tests and archive results").

### WP5 — Docs + release ceremony

- Quick start (README), ABI reference (post-freeze ABI.md), memory
  guide (manifests + memory-report docs), troubleshooting (ROM
  prerequisites, emulator setup, tube-absent path, Gotek drive-0
  toggle quirk), migration policy (minimal — first release).
  **Publication-readiness standard (owner directive 2026-12-19):
  every doc complete enough to publish as-is — no TODOs, no private
  paths (hard rule 5), no stale status lines (hard rule 6).**
- Licence: **MIT — ALREADY IN PLACE** (`LICENCE` file, standard text,
  "Copyright (c) 2026 Scott Moore"; British spelling — the earlier
  "repo has none" claim was a scan miss, corrected 2026-12-19).
  Compliance audit passed: vendored `toolchain/refs/MOSCallingConv.td`
  = Apache-2.0-with-LLVM-exception, header preserved + attribution
  (`toolchain/refs/README.md`); no GPL code vendored; dependencies
  external-pinned. Remaining WP5 work: README licence section (added
  2026-12-19) + the full notice audit (attribution completeness).
- Public-readiness audit: repo visibility PRIVATE (owner directive —
  never change without explicit permission); no copyrighted material
  committed (pre-commit hook enforces; references/ gitignored); no
  hard-coded home dirs; clean-install leg green; checksums + version
  manifest complete.
- RC checklist run → tag → push. **Publication (visibility change /
  GitHub release / announcements) = GATED — owner permission only.**

## Open owner decisions

1. Model B labelling: experimental/emulator-only vs defer 1.0 to a
   community hardware run.
2. Version number + tag scheme (1.0.0?).
3. Distribution format (tarball? GitHub release? both?).
4. PARTIAL disposition: ship with the four recorded PARTIALs
   (documented) vs fix-first.
5. ~~LICENSE choice~~ — RESOLVED 2026-12-19: MIT already in place
   (`LICENCE`, holder "Scott Moore"); owner confirmed MIT intent;
   compliance audit passed; README section added.
6. tube-6502 variants advertised (6502 / 65C102 / 65C02-JIT).