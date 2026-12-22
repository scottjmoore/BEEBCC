# BeebCC 1.0.1–1.0.4 release notes

> Release arc after v1.0.0 (tagged 2026-12-21 at the activation commit
> `4e89d79`). **Hygiene/verification releases — no product-surface
> changes from v1.0.0**: SDK, driver, targets, libraries, tools and test
> fixtures are unchanged. What changed: a CI action bump, documentation
> sanitisation for the public repo, owner sign-offs, and the verification
> records that close the post-activation suite cycle. 1.0.4 = the
> release-notes merge itself (governance: every merge bumps +0.0.1).

## 1.0.1 — post-v1.0.0 hygiene (PR #2, `f6c4312`)

- CI: `actions/checkout` v4 → v7 (latest that works: v7.0.1; node24
  runtime supported by `ubuntu-latest`).
- Spotless tree (owner directive — nothing outside the repo referenced):
  three doc-level host fingerprints sanitised — beebjit-aslr.md kernel
  version, bem-headless.md user-log size note, m0-inventory.md
  `localhost:8081` ×2. Functional `b-emlog.txt` refs (isolated `$BEMHOME`
  runner copies, evidence quotations, repo-local `artifacts/` paths)
  untouched; whole-repo grep clean.
- Repo visibility: PUBLIC (owner decision: no serious risks).

## 1.0.2 — sign-off + records (PR #3, `1a1f148`)

- **FP §13.1 Phase 1 declared-delta owner sign-off**: P1 float core
  +1,686 B over the 2,048 B target (1.8×; 28.7% under the libcrt
  same-set); P2 double+conversions +5,979 B over 5,120 B (2.2×; 64%
  under the libcrt same-set); scratch 37→48 B sanctioned. FP Phase 1
  fully closed.
- PLAN.md Rev 5 status sync (sign-off + re-tag, branch governance live,
  review waves 1–3 complete, `-mrelocate` landed, paged ROM + language
  tooling delivered).

## 1.0.3 — verification cycle closed (PR #4, `ac7ca5c`)

- Full-suite verification cycle: first rerun (`m3-suite-20261221-214236`
  @ `b05c48b`) VERDICT FAIL — integrity CONTAMINATED (1 stray beebjit
  frame file). **Attribution closed**: external `../BEEBCC-Test` ad-hoc
  beebjit `-frame-cycles` runs with CWD in this tree (session timestamps
  match the file mtime); suite legs exonerated by negative evidence
  (62+1 invocations, zero frame flags; beebjit v0.9.8 saves frames only
  when `frame_cycles > 0` — empirically verified on the pinned binary).
  Resolution: BEEBCC-Test moves to its own private BEEBCC copy.
- Clean rerun (`m3-suite-20261221-234201` @ `4099ee1`): **21 PASS /
  0 FAIL / 10 PARTIAL** (31 legs), **M3 INTEGRITY CLEAN** (tree-drift
  CLEAN / no-overwrite INTACT 21348/21348 / contamination CLEAN, 0
  files). Delta vs baseline fully explained: 5 B-Em-home legs back to
  PASS; 6 baseline dispositions stand (m2-files, m2-exitbrk,
  m5-sideways, m5-adfs, m8-release, rom1 —
  `docs/m8-partial-dispositions.md`); 4 INFO_PL legs PARTIAL **by
  design** (`BEEBCC_INFO_PL` override-only — the external tool is not
  referenced on a clean public tree; §9 UNAVAILABLE ≠ pass).

## 1.0.4 — release notes + governance sync (this merge)

- This document; PLAN.md status sync; stale withdrawal banner in
  `docs/release-notes-1.0.0.md` updated (the tag was re-created at
  sign-off 2026-12-21; version strings are merge-tracked).

## Governance (live since v1.0.0 activation)

- Branch model: development on feature branches; main locked (branch
  protection: strict `version-bump` required check, enforce_admins, no
  force-push/delete); merges via PR only.
- Version strings merge-tracked: +0.0.1 minor per merge (CI-enforced).