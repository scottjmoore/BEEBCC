# FP §13.1 Phase 0 — evidence & freeze (no runtime code)

Status: **P1 MEASURED + DIRECTOR-VERIFIED (2026-12-19); P2 pending**
(P1-1 libcall list + P1-2 override mechanism frozen & re-verified; P1-3
per-phase deltas measured, per-helper bitcode costs partial; P2-4 ABI /
P2-5 ZP-subset / P2-6 scratch-freeze NOT STARTED — follow-up wave).
Owner confirmed **Plan A**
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
- [x] **Frozen libcall list — MEASURED 2026-12-19 (director re-verified:
  `mos-bbc-clang -O0 -fno-lto -c probe-libcalls.c` + nm = exactly 36
  undefined FP libcalls, identical across -O0/-O2/-Os with volatile
  inputs).** 36 symbols:
  - float arith (4): `__addsf3 __subsf3 __mulsf3 __divsf3`
  - float cmp (6): `__eqsf2 __nesf2 __ltsf2 __lesf2 __gtsf2 __gesf2`
  - float↔int (6): `__floatsisf __floatunsisf __fixsfsi __fixunssfsi
    __floatdisf __fixsfdi`
  - double arith (4): `__adddf3 __subdf3 __muldf3 __divdf3`
  - double cmp (6): `__eqdf2 __nedf2 __ltdf2 __ledf2 __gtdf2 __gedf2`
  - double↔int (8): `__floatsidf __floatunsidf __floatdidf __floatundidf
    __fixdfsi __fixunsdfsi __fixdfdi __fixunsdfdi`
  - conversions (2): `__extendsfdf2 __truncdfsf2`
  - Phase mapping: P1 float core = 14; P2 double + conversions = 20;
    shared di = 2 (`__floatdisf __fixsfdi`). NO `__negsf2/__negdf2`
    emitted (sign flip inlined as `eor #128`); no unordered forms.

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
- [x] **Stub build** — `tests/fp/stub-addsf3.S`: `__addsf3` = `lda #$5A /
  ldx #$A5 / rts` (5-byte distinguishable marker, NMOS-legal, NOT float
  arithmetic — Plan A linkage test only); archived `libfp.a` via `ar rcs`.
- [x] **`-fno-lto` result** — libfp.a(stub-addsf3.o) PROVIDES `__addsf3`
  (vA.map); linked-elf marker bytes `a9 5a a2 a5` confirmed at the symbol.
- [x] **`-flto` result** — libfp.a(stub-addsf3.o) PROVIDES `__addsf3`
  (vB.map); marker bytes confirmed. Control vC (no stub): `libcrt.a
  (addsf3.S.obj)` provides (706 B) — precedence is real, not vacuous.
- [x] **Chosen mechanism — archive precedence via USER-POSITION ordering**
  (`libfp.a` on the link line BEFORE the implicit platform libs). Works
  under BOTH `-flto` and `-fno-lto`. Fallbacks verified viable but NOT
  required: `-Wl,-u,__addsf3` (vD) and `--whole-archive libfp.a` (vE) both
  also pick the stub. **Key finding:** libcrt.a C members are **bitcode
  (LTO IR)** — extracted members run the LTO pipeline even under
  -fno-lto; asm members (`.S.obj`) are plain ELF. Director re-verified
  vA/vB/vC maps + marker bytes 2026-12-19.

### 4. Per-helper baseline cost
Feature-table method (nm/map on existing builds). Existing baseline:
**13,423 B** delta double-only (Os 12,962 B; docs/feature-table.md);
wider-arith di helpers 2,888 B (:361-362). Per-phase cost baseline
(P1 float core / P2 double / conversions / shared helpers).
- [~] **Per-phase cost baseline — PARTIAL (2026-12-19).** Per-phase
  linked-image deltas (feature-table method; bare = 83 B O0-fno-lto):

  | Phase | O0 delta | Os delta |
  |---|---|---|
  | p1-arith | 2,555 B | 2,526 B |
  | p1-cmp | 1,491 B | 1,267 B |
  | p1-conv | 2,879 B | 2,723 B |
  | p2-arith | 20,447 B | 20,285 B |
  | p2-cmp | 2,177 B | 1,953 B |
  | p2-conv | 6,769 B | 6,463 B |
  | p2-xconv | 2,248 B | 2,219 B |
  | di-shared | 3,016 B | 2,987 B |

  Per-helper raw section sizes (O0, p1-arith map): `__addsf3` 706 B,
  `__subsf3` 11 B (tail-call), `__mulsf3` 710 B, `__divsf3` 791 B (asm).
  Cross-check caveat: xcheck-dbl O0 delta 12,953 B vs historical 13,423 B
  (M2 probe source not preserved; helper sets differ) — recorded, not
  masked. REMAINING: per-helper in-image cost for bitcode helpers
  (comparesf2, conversions) not fully extracted (script complexity).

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