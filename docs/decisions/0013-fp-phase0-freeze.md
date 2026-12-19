# 0013 — FP §13.1 Phase 0 freeze (override, libcall list, ABI, scratch)

Status: **P1 + P2 ACCEPTED (2026-12-19, director; owner Plan A
go-ahead; owner may override); P2-5 dynamic ZP probe DEFERRED (honest
record — recorded, not passed, §9).** Evidence:
`docs/fp-phase0-evidence.md` (all items measured + director
re-verified). Toolchain pin: **clang 24 llvm-mos a40207a3** (bbc
target; int=16/long=32/LL=64). Phase 0 exit evidence (PLAN:490)
complete. PLAN §13.1 (:469-501).

## Context

FP §13.1 Phase 0 = "Evidence & freeze (no runtime code)" (PLAN:490).
Owner constraint (Plan A): a minimal **stub `libfp.a`** is authorized as
Phase 0 evidence ONLY — a throwaway linkage test (distinguishable
`__addsf3` marker, NOT float arithmetic). No FP runtime implementation
code. Phase 0 exit evidence: frozen libcall list; ABI rows [M];
per-phase cost baseline; decision record.

## Decision — frozen (2026-12-19)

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

### 3. Per-phase + per-helper cost baseline (PLAN:361-362, :498-501)

Per-phase linked-image deltas + per-helper in-image costs measured
(evidence doc tables; `tests/fp/map-helper-costs.py`, director re-ran:
reproducible). Highlights: p1-arith 2,218 B (add 706/sub 11/mul 710/
div 791 asm); p1-cmp 749 B with the lesf2/eqsf2/ltsf2/nesf2 helpers
**merged at 345 B shared** — they must stay merged/compact to meet the
≤96 B comparison budget; p2-arith 19,521 B (adddf3 6,753, divdf3
7,237, muldf3 5,517). Cross-check caveat recorded: xcheck-dbl O0 delta
12,953 B vs historical 13,423 B (M2 probe source not preserved; helper
sets differ) — not masked. Watch item: `__fe_getround` (3 B) appears in
the p2-arith image — libm-adjacent, to watch in Phase 2 dead-strip
fixtures.

### 4. ABI rows [M] (P2-4; PLAN:380-388) — measured, with an AMENDMENT

Pool order A(byte0), X(byte1), `__rc2`, `__rc3`, … little-endian;
**Y never a slot**. Libcalls (callee-confirmed via addsf3.S.obj
relocs): float ops a=A/X/`__rc2`/`__rc3`, b=`__rc4..7` → ret float
A/X/`__rc2`/`__rc3`; cmp family → ret 4B scalarized int; double ops
a=A/X/`__rc2..__rc7`, b=`__rc8..__rc15` → ret double A/X/`__rc2..__rc7`;
si conversions A/X/`__rc2`/`__rc3`; di conversions A/X/`__rc2..__rc7`;
extends/trunc float↔double. **uint64-shaped return (PLAN:384) = the
A/X/`__rc2..__rc7` REGISTER form — no pointer, no hidden buffer.**

**AMENDMENT to PLAN:383** (measured, -O2 clean; director cross-checked
vs frozen ABI.md:50/66): boundary **double arg/ret is SCALARIZED
(A/X/`__rc2..__rc7`) — no hidden sret, no pointer**. The "≥5B → pointer
RS1 by value / hidden sret" rule is **aggregate-only**: struct-by-value
≥5B arg → hidden pointer `__rc2`/`__rc3`; struct return ≥5B → sret
pointer `__rc2`/`__rc3`, scalar args shift to `__rc4`/`__rc5`. Consistent
with ABI.md (uint64 = register form). Pointers never use A/X (first
pointer arg = `__rc2`/`__rc3`); int = A/X; long = A/X/`__rc2`/`__rc3`;
long long = A/X/`__rc2..__rc7`.

### 5. Scratch size freeze (P2-6; PLAN:397, :424-442)

**37 B frozen; placement = Mode RAM `.bss` window** (manifest ram
region; zp region empty by design — portable profile has zero spare
ZP). Ceiling 48 B with 11 B spare; `mant_r` 8 B carry headroom
confirmed (`tests/fp/check-scratch-layout.py`, director re-ran: 4× OK).
Field semantics stay provisional until Phase 1 measurement (PLAN
:441-442) — size + placement contract frozen now.

### 6. Mode-ZP safe subset (P2-5; PLAN:400-409) — gated option

Static determination: safe subset = **all of `&0-&6F` (112 B)**, gated
on the §6 standalone-host language contract (BASIC not required while
code runs; NAUG §2.10/§6.6.1; mos-bindings §1.5; link.ld allocates
nothing below `&70`). Caveats: Electron `&0-&F` is ULA hardware;
MOS-version variance untested; BREAK/ESC abort outside contract.
Dynamic beebjit probe designed, NOT executed — deferred (emulator-agent
wave candidate). **Not a Phase 1 blocker**: the frozen scratch
placement is Mode RAM; the ZP subset matters only for the optional
standalone-native variant.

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