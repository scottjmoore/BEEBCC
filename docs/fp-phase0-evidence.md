# FP §13.1 Phase 0 — evidence & freeze (no runtime code)

Status: **P1 + P2 MEASURED + DIRECTOR-VERIFIED (2026-12-19); P2-5 dynamic
probe DEFERRED** (P1-1 libcall list, P1-2 override mechanism, P1-3
per-phase + per-helper costs, P2-4 ABI rows, P2-6 scratch freeze all
frozen & re-verified; P2-5 ZP-subset static-done, dynamic beebjit probe
deferred — recorded, not passed). Decision 0013 records the frozen
items. Phase 0 exit evidence (:490) complete.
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
- [x] **ABI rows [M] — MEASURED 2026-12-19 (clang 24 llvm-mos a40207a3,
  bbc target int=16/long=32/LL=64; director cross-checked vs frozen
  ABI.md:50/66).** Pool order: A(byte0), X(byte1), `__rc2`, `__rc3`, …
  little-endian; **Y never a slot.**
  - **Libcalls** (callee-confirmed via `addsf3.S.obj` relocs: saves
    A→`__rc11`, X→`__rc12`, reads `__rc2/3` + `__rc4..7`): float
    `__addsf3/__subsf3/__mulsf3/__divsf3` a=A/X/`__rc2`/`__rc3`,
    b=`__rc4..7` → ret float A/X/`__rc2`/`__rc3`; cmp `__eqsf2` family
    → ret 4B scalarized int A/X/`__rc2`/`__rc3`; double `__adddf3`
    family a=A/X/`__rc2..__rc7`, b=`__rc8..__rc15` → ret double
    A/X/`__rc2..__rc7`; `__floatsisf`/`__floatunsisf` (si=32) A/X/
    `__rc2`/`__rc3`; di (64) A/X/`__rc2..__rc7`; `__extendsfdf2`/
    `__truncdfsf2` float↔double. **uint64-shaped return = the
    A/X/`__rc2..__rc7` REGISTER form — no pointer, no hidden buffer
    (answers PLAN:384).**
  - **C↔asm boundary** (-O2 clean): float arg/ret = A/X/`__rc2`/`__rc3`;
    **double arg/ret = A/X/`__rc2..__rc7` — SCALARIZED, no hidden sret,
    no pointer.** **AMENDMENT to PLAN:383**: the "double ≥5B → pointer
    RS1 / hidden sret" rule is **aggregate-only** (struct-by-value ≥5B
    arg → hidden pointer `__rc2`/`__rc3`; struct return ≥5B → sret
    pointer `__rc2`/`__rc3`, scalar args shift to `__rc4`/`__rc5`).
    Consistent with frozen ABI.md:50/66 (uint64 = register form).
  - Pointers never use A/X (first pointer arg = `__rc2`/`__rc3`);
    int = A/X; long = A/X/`__rc2`/`__rc3`; long long = A/X/`__rc2..__rc7`.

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
- [x] **Per-phase cost baseline — MEASURED 2026-12-19.** Per-phase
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
  masked.

- [x] **Per-helper in-image costs — MEASURED 2026-12-19 (P2 wave;
  `tests/fp/map-helper-costs.py` — director re-ran: exit 0, output
  reproducible; evidence `build/fp-phase0/helper-costs.txt`).** O0
  in-image bytes per phase (bitcode helpers = `.text.__sym` sections of
  the LTO object; asm = `(.text)` of libcrt.a members; all totals ≤ the
  phase deltas above):

  | Phase | helpers (O0, B) | total |
  |---|---|---|
  | p1-arith | add 706, sub 11, mul 710, div 791 (asm) | 2,218 |
  | p1-cmp | lesf2/eqsf2/ltsf2/nesf2 **345 merged** + gesf2/gtsf2 404 | 749 |
  | p1-conv | fixsfsi 225, fixunssfsi 137, floatsisf 999, floatunsisf 911 | 2,272 |
  | p2-arith | adddf3 6,753, subdf3 11, muldf3 5,517, divdf3 7,237, fe_getround 3 | 19,521 |
  | p2-cmp | ledf2 531, gedf2 663 | 1,194 |
  | p2-conv | fixdfsi 196, fixunsdfdi 239, fixdfdi 313, floatsidf 747, floatdidf 2,087, floatundidf 1,814 | 5,396 |
  | p2-xconv | extendsfdf2 863, truncdfsf2 1,115 | 1,978 |
  | di-shared | floatdisf 2,037, fixsfdi 399 | 2,436 |

  Notes: (1) the p1-cmp merged sections mean per-symbol cost of the 4
  lesf2/eqsf2/ltsf2/nesf2 helpers is 345 B SHARED — directly relevant to
  the ≤96 B comparison budget (they must stay merged/compact). (2)
  `__fe_getround` (3 B) appears in the p2-arith image — a
  libm-adjacent symbol to watch in Phase 2 dead-strip fixtures.

### 5. Mode ZP safe-subset determination
NAUG ch.12 memory usage + language-disabled emulator probes (:400-409).
`&0–&6F` = BASIC workspace, available to a machine code program ONLY if
BASIC is not required while the code runs (§6 standalone-host contract).
Exact safe subset of `&0–&6F` — PROBE, not assumed.
- [x] **Safe-subset determination — STATIC DONE; DYNAMIC PROBE DEFERRED
  (2026-12-19, honest record — no pass claimed).** NAUG §2.10 (:860-868):
  `&0-&6F` = BASIC zero-page workspace, "available to the machine code
  program if BASIC is not required while the code is running"; §6.6.1:
  every MOS-owned region starts at `&70` (`&90` Econet, `&A0` NMI, `&A8`
  OS temp, `&B0` FS temp, `&C0` filing, `&D0` VDU, `&E4+` general,
  `&FC-&FF` interrupt storage). mos-bindings.md §1.5 concurs. link.ld
  cross-check (director re-verified): `__rc0=&70`, ASSERT `__rc31=&8F`,
  zp region empty by design (LENGTH=0) — the toolchain allocates
  nothing below &70. **Proposed row: safe subset = ALL of `&0-&6F`
  (112 B), gated on the §6 standalone-host language contract** (BASIC
  not required while the code runs). Caveats: Electron `&0-&F` is ULA
  hardware (excluded if the profile ever covers Electron); MOS-version
  variance (os12 vs 3.20) untested; BREAK/ESC abort to command prompt =
  outside contract. A dynamic beebjit probe (fill pattern → CLI →
  VSYNC/keyboard-event busy loop → verify → OSWRCH verdict) is
  DESIGNED but NOT EXECUTED — deferred to an emulator-agent wave;
  recorded, not passed (§9). Not a Phase 1 blocker: the frozen scratch
  placement is Mode RAM (§6 below); the ZP subset matters only for the
  optional standalone-native variant.

### 6. Scratch size freeze
`__fp_scratch` window (37 B layout :424-439; ceiling 48 B :397).
Mode RAM default (portable profile has zero spare ZP). Freeze the
size + placement.
- [x] **Scratch size freeze — FROZEN 2026-12-19 (P2 wave;
  `tests/fp/check-scratch-layout.py` — director re-ran: exit 0, 4× OK).**
  37 B frozen: layout tiles `[0,37)` contiguously; ≤48 B ceiling with
  11 B spare; `mant_r` 8 B carry headroom confirmed; placement = Mode
  RAM `.bss` window in the manifest ram region (zp region empty by
  design — portable profile has zero spare ZP, link.ld). Field
  semantics stay provisional until Phase 1 measurement (PLAN
  :441-442) — the SIZE + PLACEMENT contract is frozen now; Phase 1
  measures actual use.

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