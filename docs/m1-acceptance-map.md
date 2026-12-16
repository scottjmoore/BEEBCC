# M1 acceptance checklist map (director — dispatch/verification plan)

Contract: PLAN.md §5 acceptance checklist (+ §5.6 record-keeping, §6 memory
rules, §9 run discipline). Status as of 2026-12-16 (post-M0, commit
1d133f4). Owners: IMPL = implementer, EMU = emulator, QA = qa agent,
DIR = director. Evidence roots: artifacts/m1/ (runs), tests/m1/ (fixtures).

| # | Acceptance item (PLAN §5) | Verification method | Owner | Status |
|---|---|---|---|---|
| 1 | All six emulator × optimisation combinations complete at -O0/-O2/-Os | 6 recorded runs {beebjit, B-Em} × {-O0,-O2,-Os}; beebjit half in IMPL#1, B-Em half after injection recipe lands (EMU) | IMPL#1 → EMU | recipes ready BOTH emulators (B-Em: docs/hardware/bem-headless.md); matrix runs pending IMPL#1 artifacts |
| 2 | Exact message + MOS newline observed once per invocation; next command completes | streamcheck byte-assert on "Hello from BeebCC!"; newline handled per tap caveat (CR/LF = VDU on RS423 tap — assert separately or B-Em teletext capture; UNAVAILABLE ≠ pass); return detection = next typed command echoes/completes | IMPL#1 (beebjit), EMU (B-Em) | pending; B-Em teletext route VERIFIED (bem-m3-boot-2/-paste-3) |
| 3 | Startup fixtures verify initial values, BSS clearing, clean second invocation | tests/m1/ fixtures: multiple initialised objects; zero-filled arrays; second-invocation run recorded | IMPL#1 | pending |
| 4 | Executed instructions + decoded executable sections obey NMOS allowlist; embedded data excluded | run-probes.sh pattern extended to M1 images; listings retained | IMPL#1 | pending |
| 5 | Application zero-page writes stay within declared range; normal MOS writes attributed separately | manifest declares zp range (&70–&8F portable profile); sentinel pattern from tests/m0/zp-pattern.asm; MOS coexistence evidence: M0 INTACT verdict (QA-reproduced ×3) | IMPL#1/#2 + M0 evidence | partially evidenced (M0) |
| 6 | Linker rejects deliberate zero-page AND main-memory overflow fixtures | RAM: tests/m0/overflow-ram.c (QA-verified rejected). zp-overflow fixture: NEW (IMPL#2) | IMPL#2 | RAM done; zp pending |
| 7 | Incompatible memory configuration refused BEFORE payload can overwrite live memory | §6:151: launcher outside payload range checks OS high-water mark + screen boundary (OSBYTE &83/&84/&85 — NAUG:6695–6725); mode set before final validation; entry-point check alone insufficient; published preconditions for preconfigured machines | IMPL#2 (contract draft from IMPL#1) | pending |
| 8 | Clean checkout reproduces disc + test report using documented dependencies | fresh clone → bootstrap.sh (pins.md) → build → mkssd → run matrix; compare two clean builds' outputs (§12 discipline) | QA#2, DIR ensures docs | pending |

Record-keeping (§5.6): every run retains map, listing, trace, exit status,
timings — tools/m0run.sh records cmd/cwd/env/timing/exit/stdout/stderr;
maps via -Wl,-Map; listings via beebasm -list / -v; traces per emulator
capability. IMPL/EMU own; QA audits.

Dispatch dependencies:
- IMPL#1 (in flight, ses_d8355e0f…): items 1–4 core + beebjit half of 1/2.
- EMU: B-Em injection recipe DELIVERED + verified (docs/hardware/
  bem-headless.md, 2026-12-16) → M1 B-Em matrix unblocked; agent hit
  step budget mid-task, director completed the resolution.
- IMPL#2 (queued): items 6 (zp overflow) + 7 (launcher checks) + heap
  policy confirmation (§6:165 heap disabled initially).
- QA#2 (queued, after IMPL#1 + EMU): full checklist audit + item 8.
- DIR: SPEC.md/ABI.md integration (launch/return contract, decimal mode,
  stack budgets), ADRs for manifest decision, M0 disc rebuild + re-runs
  after EMU releases ctlA.ssd, progress.md throughout.