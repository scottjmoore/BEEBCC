# M1 acceptance checklist map (director — dispatch/verification plan)

Contract: PLAN.md §5 acceptance checklist (+ §5.6 record-keeping, §6 memory
rules, §9 run discipline). Status as of 2026-12-16 (post-M0, commit
1d133f4). Owners: IMPL = implementer, EMU = emulator, QA = qa agent,
DIR = director. Evidence roots: artifacts/m1/ (runs), tests/m1/ (fixtures).

| # | Acceptance item (PLAN §5) | Verification method | Owner | Status |
|---|---|---|---|---|
| 1 | All six emulator × optimisation combinations complete at -O0/-O2/-Os | 6 recorded runs {beebjit, B-Em} × {-O0,-O2,-Os} | IMPL#1 → EMU | **DONE — 6/6**: beebjit ×3 (7 runs PASS, artifacts/m1/bjj-m1-*) + B-Em ×3 (bem-m1-hello-O0/O2/Os: exit 0, ~2 s, osnewl hits ×2, msg &7D40/&7D90, adjacency negative, director byte-verified; artifacts/m1/bem-stream-verdicts.txt) |
| 2 | Exact message + MOS newline observed once per invocation; next command completes | streamcheck byte-assert on "Hello from BeebCC!"; newline per tap caveat; return detection = next typed command completes | IMPL#1 (beebjit), EMU (B-Em) | **DONE** — beebjit: message+newline byte-exact ×3 opt + ×2 invocations; B-Em: message bytes both segments, newline = osnewl hit count (control bytes don't render), return + second command evidenced (2nd echo &7D68, probe run break 1914) |
| 3 | Startup fixtures verify initial values, BSS clearing, clean second invocation | tests/m1/ fixtures: multiple initialised objects; zero-filled arrays; second-invocation run recorded | IMPL#1 | DONE (beebjit): STARTUP OK ×2 with sentinel-BSS proof, negatives 0 (artifacts/m1/bjj-m1-startup*) |
| 4 | Executed instructions + decoded executable sections obey NMOS allowlist; embedded data excluded | run-probes.sh pattern extended to M1 images; listings retained | IMPL#1 | DONE: NMOS clean ×6 + cld present + wrapper jmp checks (artifacts/m1/build-summary.txt) |
| 5 | Application zero-page writes stay within declared range; normal MOS writes attributed separately | manifest declares zp range (&70–&8F portable profile); sentinel pattern from tests/m0/zp-pattern.asm; MOS coexistence evidence: M0 INTACT verdict (QA-reproduced ×3) | IMPL#1/#2 + M0 evidence | DONE: M0 INTACT + M1 listings show zp refs exclusively __rc0..31 (6 images) + heap policy formalised (run-neg.sh D: no allocator symbols in any product) |
| 6 | Linker rejects deliberate zero-page AND main-memory overflow fixtures | RAM: tests/m0/overflow-ram.c (QA-verified rejected). zp-overflow fixture: NEW (IMPL#2) | IMPL#2 | DONE: zp-overflow (lld: '.zp' region overflow 16 B) + M0 RAM fixture under M1 platform (5 failing sections) + footprint fixture (.noinit 1864 B over — small file, big footprint per §6:153) — all rejected, no image (run-neg.sh A/B/C; artifacts/m1/neg-*); director re-run PASS |
| 7 | Incompatible memory configuration refused BEFORE payload can overwrite live memory | §6:151: launcher outside payload range checks OS high-water mark + screen boundary (OSBYTE &83/&84/&85 — NAUG:6695–6725); mode set before final validation; entry-point check alone insufficient; published preconditions for preconfigured machines | IMPL#2 (contract draft from IMPL#1) | DONE (build-level + published): SPEC.md §6 = 10 published preconditions + declared gap; ABI.md §4 = M2 launcher pointer (OSBYTE &83/&84/&85 design, refusal rule); runtime refusal = M2 |
| 8 | Clean checkout reproduces disc + test report using documented dependencies | fresh clone → bootstrap.sh (pins.md) → build → mkssd → run matrix; compare two clean builds' outputs (§12 discipline) | QA#2, DIR ensures docs | pending |

Record-keeping (§5.6): every run retains map, listing, trace, exit status,
timings — tools/m0run.sh records cmd/cwd/env/timing/exit/stdout/stderr;
maps via -Wl,-Map; listings via beebasm -list / -v; traces per emulator
capability. IMPL/EMU own; QA audits.

Dispatch dependencies:
- IMPL#1: LANDED + verified (6ec24af; director spot-checks passed).
- EMU: matrix **DONE + director byte-verified** (report processed at step
  budget with complete results; verdict file written by director; recipe
  corrections integrated into docs/hardware/bem-headless.md).
- IMPL#2: LANDED + verified (`3dcf1ec`; director re-ran run-neg.sh: PASS;
  Q3 answered D=0).
- QA#2: **dispatched, in flight** — items 3–8 audit minus B-Em matrix
  halves (UNAVAILABLE-pending), record-keeping, docs consistency,
  clean-checkout attempt.
- DIR: ADR 0002 written; ABI.md §1/§3/§4 + SPEC.md §5/§6 integrated
  (launch/return contract, decimal decision, OSNEWL byte order);
  progress.md throughout.