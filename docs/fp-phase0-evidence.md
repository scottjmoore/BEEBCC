# FP §13.1 Phase 0 — evidence & freeze (no runtime code)

Status: **SCOPED, queued for implementer dispatch** (wave after §13.3 —
disjoint-trees + Basalt ≤2 owner policy). Owner confirmed **Plan A**
(2026-12-19): a minimal **stub `libfp.a`** is authorized as Phase 0
evidence — throwaway test harness defining 1-3 FP symbols (e.g.
`__addsf3`) with a *distinguishable* implementation, **no FP
algorithm** — purely to verify the override/linkage mechanism. This is
evidence gathering, NOT FP runtime implementation (owner constraint:
"planning/Phase 0 evidence only — do not write any implementation code
yet").

Contract: PLAN §13.1 (esp. :469-490 — LTO caveat + Phase 0 roadmap).
Phase 0 exit evidence (:490): frozen libcall list; ABI rows [M];
per-phase cost baseline; decision record.

## Evidence items (measurements — to be filled by the dispatch)

### 1. Full libcall enumeration
Probe TU(s), all operators/conversions, `-O0`/`-O2`/`-Os`, volatile
inputs. Baseline (:349-350, `-O0 -fno-lto`): `__addsf3 __mulsf3
__divsf3 __floatsisf __fixsfsi __adddf3 __muldf3`. Phase set mapping
(:460-467): P1 float↔int, P2 double arith + conv, conversions
`__extendsfdf2`/`__truncdfsf2`, shared helpers. Out of scope: half-
float extends, sqrt/libm, `fe_*` exception machinery.
- [ ] Frozen libcall list (per phase, per -O level): FILL

### 2. ABI slot measurement
float/double args/returns at the C↔asm boundary; libcall return shapes
(:380-388, :490). float (4B) ≤4B aggregate rule → register-pool
scalarization; double (8B) ≥5B → pointer RS1 by value, hidden sret
return. uint64-shaped returns: which register form clang expects
(A/X/`__rc2`..`__rc7`) — MEASURE.
- [ ] ABI rows [M] (arg/return slots per surface): FILL

### 3. Override-precedence verification (Plan A stub) — THE LTO CAVEAT
Does `libfp.a` (stub) override `libcrt.a`/`libclang_rt.builtins.a`
symbols via archive precedence, under **`-flto` (platform default,
mos-common.cfg) AND `-fno-lto`**? (:469-484). Under LTO, LLVM may
synthesise libcall references AFTER archive scanning → precedence may
fail. If it fails: decide linker ordering (`libfp.a` first) or symbol
retention (`-Wl,-u` / `--whole-archive`). Record the mechanism that
works under BOTH modes.
- [ ] Stub build (minimal, distinguishable `__addsf3`): FILL
- [ ] `-fno-lto` result (precedence works / fails): FILL
- [ ] `-flto` result (precedence works / fails): FILL
- [ ] Chosen mechanism (precedence / ordering / retention): FILL

### 4. Per-helper baseline cost
Feature-table method (nm/map on existing builds). Existing baseline:
**13,423 B** delta double-only (Os 12,962 B; docs/feature-table.md);
wider-arith di helpers 2,888 B (:361-362). Per-phase cost baseline
(P1 float core / P2 double / conversions / shared helpers).
- [ ] Per-helper / per-phase cost baseline: FILL

### 5. Mode ZP safe-subset determination
NAUG ch.12 memory usage + language-disabled emulator probes (:400-409).
`&0–&6F` = BASIC workspace, available to a machine code program ONLY if
BASIC is not required while the code runs (§6 standalone-host contract).
Exact safe subset of `&0–&6F` — PROBE, not assumed.
- [ ] Safe-subset determination (NAUG ch.12 + beebjit language-disabled
  probe): FILL

### 6. Scratch size freeze
`__fp_scratch` window (37 B layout :424-439; ceiling 48 B :397).
Mode RAM default (portable profile has zero spare ZP). Freeze the
size + placement.
- [ ] Scratch size freeze (37 B layout confirmed / adjusted): FILL

## Decision record (Phase 0 exit — to be filled)
PLAN:490 requires a decision record. Draft as
`docs/decisions/0013-fp-phase0-freeze.md` once measurements land:
override-precedence mechanism (:3), scratch size freeze (:6), frozen
libcall list (:1), ABI rows [M] (:2), cost baseline (:4). Status
ACCEPTED (director) pending owner review.

## Budgets (initial targets, Phase 0-calibrated — :498-501)
float-only runtime ≤ 2,048 B; float+double ≤ 5,120 B; per-routine
float add/sub ≤ 256 B, mul ≤ 384 B, div ≤ 512 B, comparison ≤ 96 B,
conversion ≤ 160 B; double ≈ 2× float. Existing baseline 13,423 B.
Phase 1 calibrates these against the frozen baseline.