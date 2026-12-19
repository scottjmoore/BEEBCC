# 0013 — FP §13.1 Phase 0 freeze (override mechanism + libcall list)

Status: **PARTIAL — P1 decisions ACCEPTED (2026-12-19, director; owner
Plan A go-ahead; owner may override); P2 items PENDING** (ABI rows, Mode-ZP
safe-subset, scratch-size freeze, per-helper bitcode costs — follow-up
wave). Evidence: `docs/fp-phase0-evidence.md` (P1 measured + director
re-verified). PLAN §13.1 (:469-501).

## Context

FP §13.1 Phase 0 = "Evidence & freeze (no runtime code)" (PLAN:490).
Owner constraint (Plan A): a minimal **stub `libfp.a`** is authorized as
Phase 0 evidence ONLY — a throwaway linkage test (distinguishable
`__addsf3` marker, NOT float arithmetic). No FP runtime implementation
code. Phase 0 exit evidence: frozen libcall list; ABI rows [M];
per-phase cost baseline; decision record.

## Decision — frozen now (P1)

### 1. Override mechanism (the LTO caveat, PLAN:469-484)

**Archive precedence via USER-POSITION ordering** — `libfp.a` on the
link line BEFORE the implicit platform libs (`libcrt.a` /
`libclang_rt.builtins.a`) — makes libfp.a win `__addsf3` (and any
provided symbol) under **BOTH `-flto` (platform default) and
`-fno-lto`**. Verified with the Plan A stub (vA/vB maps: libfp.a provides
the symbol; marker bytes in the linked elf; control vC: libcrt.a provides
when no stub). Fallbacks verified viable but **NOT required**:
`-Wl,-u,__addsf3` (vD) and `--whole-archive libfp.a` (vE).

**Key finding:** libcrt.a **C members are bitcode (LTO IR)** — extracted
members run the LTO pipeline even under `-fno-lto`; asm members
(`.S.obj`) are plain ELF. This is why user-position ordering (not mere
archive listing) is the reliable mechanism.

### 2. Frozen libcall list (PLAN:349-352, :460-467)

**36 symbols**, identical across -O0/-O2/-Os with volatile inputs
(director re-verified: compile `probe-libcalls.c` + nm = exactly 36):
float arith `__addsf3 __subsf3 __mulsf3 __divsf3`; float cmp
`__eqsf2 __nesf2 __ltsf2 __lesf2 __gtsf2 __gesf2`; float↔int
`__floatsisf __floatunsisf __fixsfsi __fixunssfsi __floatdisf __fixsfdi`;
double arith `__adddf3 __subdf3 __muldf3 __divdf3`; double cmp
`__eqdf2 __nedf2 __ltdf2 __ledf2 __gtdf2 __gedf2`; double↔int
`__floatsidf __floatunsidf __floatdidf __floatundidf __fixdfsi
__fixunsdfsi __fixdfdi __fixunsdfdi`; conversions `__extendsfdf2
__truncdfsf2`. Phase mapping: **P1 float core = 14; P2 double +
conversions = 20; shared di = 2** (`__floatdisf __fixsfdi`). NO
`__negsf2/__negdf2` emitted (sign flip inlined as `eor #128`); no
unordered comparison forms.

### 3. Per-phase cost baseline (PARTIAL — PLAN:361-362, :498-501)

Per-phase linked-image deltas measured (evidence doc table); per-helper
asm sizes (`__addsf3` 706 B, `__mulsf3` 710 B, `__divsf3` 791 B,
`__subsf3` 11 B). Cross-check caveat recorded: xcheck-dbl O0 delta
12,953 B vs historical 13,423 B (M2 probe source not preserved; helper
sets differ) — not masked. Per-helper bitcode-helper costs REMAIN.

## Pending (P2 — Phase 0 not complete until these land)

- **ABI rows [M]** (P2-4): float/double arg/return registers at the
  C↔asm boundary; libcall return shapes (uint64-shaped return register
  form). Needed before Phase 1 (the runtime must match what clang emits).
- **Mode-ZP safe-subset** (P2-5): NAUG ch.12 + language-disabled beebjit
  probe for the exact safe subset of `&0–&6F`.
- **Scratch-size freeze** (P2-6): confirm/adjust the 37 B `__fp_scratch`
  layout (ceiling 48 B).
- **Per-helper bitcode costs** (P1-3 remainder).

## Budgets (initial targets, Phase 0-calibrated — PLAN:498-501)

float-only runtime ≤ 2,048 B; float+double ≤ 5,120 B; per-routine float
add/sub ≤ 256 B, mul ≤ 384 B, div ≤ 512 B, comparison ≤ 96 B, conversion
≤ 160 B; double ≈ 2× float. Existing baseline 13,423 B (double-only).
Phase 1 calibrates against the frozen baseline.

## Rejected alternatives

- **(b) Implement the FP runtime now** — rejected: owner constraint
  ("planning/Phase 0 evidence only — no implementation code yet").
- **(c) Rely on archive listing alone (no user position)** — rejected:
  measured unreliable under LTO (bitcode members); user-position ordering
  is the verified mechanism.
- **(d) `--whole-archive` / `-Wl,-u` as primary** — viable fallbacks,
  not chosen: user-position ordering suffices under both LTO modes and
  keeps libfp.a dead-strippable (modularity constraint (3)).