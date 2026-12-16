# ABI.md — BeebCC assembly interoperability contract

Status: **DRAFT / PRE-FREEZE** — per PLAN.md §7 this freezes only after M2
layout probes run on target. Tags:

- **[M]** measured — verified on the pinned toolchain / bbc platform
  (evidence: `docs/decisions/0001-toolchain.md`, `artifacts/m0/`).
- **[P]** pending — planned or expected, awaiting target verification.

Adopts the pinned LLVM-MOS ABI unless M0 demonstrates a specific blocker
(PLAN §7). Compiler/SDK pair of record: llvm-mos-sdk v23.4.0 + llvm-mos
`a40207a3…` (`toolchain/pins.md`).

## 1. Registers and calling convention

Adopted convention: **CC_MOS** (pinned LLVM-MOS; upstream
`MOSCallingConv.td` @ `a40207a3`, fetch-verified twice — 2026-12-16
IMPL#3 + director re-fetch).

**Argument slots (A1 CORRECTED — IMPL#4 measurement,
`artifacts/m2/m2-diag-abi-a1-correction.txt` + .td rules):**

- i8 values: A, X, `__rc2`..`__rc15` in order [MEASURED — stable
  atomic slot; IMPL#4 osbyte].
- **Pointers (16-bit): RS pairs starting at RS1 — the first pointer
  argument goes to `__rc2`(lo)/`__rc3`(hi), up to 7 pointers (RS1–RS7
  = `__rc2`..`__rc15`), overflow → stack** [MEASURED: oscli/putstr/
  callerptr call sites; .td `CCIfPtr<CCAssignToReg<[RS1..RS7]>>` —
  pointers are "preferentially assigned to imaginary registers so
  indirect addressing modes work without additional copying"]. The
  draft missed the pointer behaviour entirely (run-1 "Bad string"
  root cause: the wrapper read A/X for a pointer argument).
- i16/i32/i64 NON-POINTER value arguments: **compiler-internal and
  context-dependent — NO fixed table** [MEASURED-NEGATIVE, 2026-12-16
  probe series: i16 alone → A(lo)/X(hi); i16 after an i8 → X(lo)/
  `__rc2`(hi) — the pool advances across arguments; i32 alone
  (constant/tail-jmp form) → A/`__rc2`/`__rc3`/X; i32 frame/param
  forms → different again; i64 alone → A/X/`__rc2`..`__rc7`. The .td's
  literal rule list doesn't even cover i16.] **Consumer rule: never
  hand-write wide-value argument passing — check the per-TU listing
  (M0 compile-inspection rule); shape MOS bindings as i8 / pointer /
  return-value (the stable classes).**
- 8-bit direct-page pointers (addrspace 1): 8-bit pool (.td).

**Return slots [MEASURED — IMPL#4 confirms]**: uint16 → A(lo)/X(hi);
uint32 → A/X/`__rc2`/`__rc3`; uint64 spans A/X/`__rc2`..`__rc7`
(IMPL#3). Values may be returned on the soft stack if registers are
insufficient — callers reserve (.td).

Interrupt entry: MOS_Interrupt_CSR saves A, X, Y, `__rc2`..`__rc31`
(all except the stack pointers + flags — .td) — the basis for the §7
reentrancy contract. Evidence: IMPL#3 + IMPL#4 measurement +
pinned-source verification (`artifacts/m2/abi-promotion-draft.txt` §A
+ correction note); corrections C-1/C-2/C-3 below supersede the pre-M2
text.

| Property | Value | Tag |
|---|---|---|
| First argument | A | [M] (platform probe observation, -O0; CC_MOS slot 1) |
| Second argument | X | [M] (same) |
| Further arguments | i8: `__rc2`..`__rc15` (slots 3–13 after A/X); **pointers: RS pairs from `__rc2`** (header — NOT A/X); i16/i32/i64 non-pointer: **context-dependent — no fixed table** (header rule: per-TU listings; shape bindings as i8/pointer/return); stack = overflow only (C-1) | [M] (probe series 2026-12-16: caller16/32/64/ptr + mix1/mix2 + var-forms; call-site listings -O0/-O2/-Os; .td; IMPL#4 + director) |
| Return value | A (uint8); same pool for wider returns (uint16 = A lo/X hi … uint64 = A/X/`__rc2`..`__rc7`) | [M] (§A2) |
| Y register | **NOT an argument slot** — caller-saved scratch; the compiler uses it as a materialization temporary at call sites; asm writers must never assume Y holds a C argument (C-3) | [M] (§A5) |
| Software stack pointer | `__rc0/__rc1` (`&70/&71`), loaded from `__stack` by crt0; RS0 = **callee-saved** | [M] |
| Zp imaginary registers | `__rc0..__rc31` = `&70..&8F`. **Save classes (C-2)**: CALLER-SAVED = A/X/Y/C/N/V/Z + `__rc2`..`__rc19` (RS1–RS9); CALLEE-SAVED = `__rc0/__rc1` (RS0, software SP) + `__rc20`..`__rc31` (RS10–RS15). Code relying on clobbering the full zp range across calls **corrupts the software stack pointer** | [M] (upstream .td §A5 + measurement at -O0/-O2/-Os) |
| Aggregates | Passed by pointer; returned through an implicit hidden pointer argument (function returns void) | [M] (§A3; exercised indirectly by layout.c P09) — **asm-side** aggregate interop NOT exercised [P follow-up] |
| Variadic calls | Fixed args per the slots above; the ellipsis list is stack-passed; **variadic functions must be called only if prototyped** (.td — the variadic and regular conventions differ) | [M] (§A4 + layout.c P15 measured ×3 levels; .td) |
| Callbacks / function pointers | 16-bit pointers; indirect call via `__call_indir` | [M] (layout.c probe, `artifacts/m2/`) |
| Decimal flag | Startup forces D=0 (CLD, `.init.050`) — REQUIRED by the runtime stack arithmetic (`clc; adc`). **Measured: MOS 1.20 leaves D=0 at entry** (route (a); `.init.040` PHP/PLA probe pre-CLD; `artifacts/m1/decimal-*`) — contract holds regardless of caller state. D is **callee-saved** across C calls (upstream .td §A5) | [M forced + measured] |
| Flag assumptions / clobbers across MOS calls | Documented per binding as bindings land (M2); **carry is NOT part of the C contract** (caller-saved; inline-asm only — IMPL#3 E-4) | [P per-binding] |
| Stack direction / alignment | Not yet probed | [P residual] |

## 2. Zero page

- Portable profile owns only `&70–&8F`; `-mlto-zp=0` (no spare zp
  allocation); link-time `ASSERT(__rc31 == 0x8F)`. [M]
- MOS coexistence with `&70–&8F`: **verified INTACT** in both NAUG §2.10
  scenarios on beebjit 0.9.8 (MOS 1.20, DFS 0.90, BASIC II) — 2026-12-16,
  `artifacts/m0/emulator/M0-RESULTS.txt`. [M]

## 3. C ↔ assembly interoperability

- Bare tail-jump MOS wrappers (e.g. `jmp $FFEE` for OSWRCH) are
  compile-time-correct under the caller-saved zp convention — observed at
  -O0; the -Os-built zp-mos image ran correctly on beebjit (INTACT, wrapped
  OSNEWL call included). On-target wrapper verification at all three opt
  levels landed with M1: hello/startup × {-O0,-O2,-Os} — linked wrappers
  `jmp $FFEE`/`jmp $FFE7` in all 6 images, call-site listings show zp
  references exclusively `__rc0..__rc31`, on-target runs PASS (2026-12-16,
  `artifacts/m1/`). [M @ -O0, -O2, -Os on target]
- C-calls-assembly and assembly-calls-C across separately compiled files at
  mixed optimisation levels: **DONE (IMPL#3, 2026-12-16)** — probes I01–I04
  PASS on target (C→asm 2-arg; asm→C 1-arg; 3-arg `__rc2` slot validated in
  BOTH directions; multi-TU externs incl. initialised data); TUs at mixed
  opt levels (main -O0 / cfuncs -O2 / tu2 -Os + hand-written asm TU), all
  `-fno-lto -c` — no cross-TU inlining, every check a genuine ABI-boundary
  call. Evidence: `artifacts/m2/bjj-interop/` + promotion draft §C. [M]
- Link-time refusal of incompatible ABI/target metadata: **DONE** —
  NEG-M2-1 (asm .zp overflow) rejected with the exact lld report
  (`artifacts/m2/neg-zp-asm/lld-report.txt`); gc-sections caveat measured
  (unreferenced zp section silently dropped — fixture needs the
  companion symbol reference); rejected alternatives recorded (promotion
  draft §D). [M]
- Inline-assembly clobber documentation: save classes documented in §1
  (C-2); per-binding clobber tables land with the bindings dispatch. [P]
- Aggregates across the asm boundary (asm reading/writing C struct fields
  at packed offsets): NOT exercised — C-side struct pass/return covered by
  layout.c P09 only. Follow-up dispatch. [P]
- Hand-written assembly fixtures use the beebasm workflow (PLAN §3);
  instruction-set legality per target manifest (NMOS allowlist for
  model-b). [M — M0 beebasm fixtures + allowlist scan
  (`tests/m0/run-probes.sh`); every M1 runner image NMOS-scanned
  (`run-m1.sh`/`run-neg.sh`); promoted 2026-12-16,
  `docs/m2-abi-promotion.md`]

## 4. Startup and exit

- crt0 library members are pulled on demand: `__do_init_stack`,
  `__do_copy_data`, `__do_zero_bss`, exit-return. [M]
- `_fini` is a section-chain marker defined by `text-sections.ld`, not a
  library symbol. [M]
- **Launch/return contract** (M1, integrated 2026-12-16; verified across 6
  linked images + on-target runs, `artifacts/m1/`):
  - **Launch.** The caller is the OS `*RUN` command (typed at the BASIC
    prompt, or issued from the disc's !Boot chain — the boot file sets
    language and mode explicitly per MRM:7931: `*BASIC / MODE 7 / *RUN
    <name>`). `*RUN` loads the file at its load address (&1900, model-b
    MODE 7 profile) and **JSRs to the execution address** (`_start`). The
    caller's return address is pushed by the JSR onto the hardware stack
    (&0100–&01FF, MOS/interrupt-owned). [M]
  - **Payload state at entry.** Decimal flag state is **not assumed** —
    startup forces D=0 (CLD, `.init.050`, first in link order via
    SORT_BY_INIT_PRIORITY). This is *required* by the runtime's stack
    arithmetic (`clc; lda __rc0; adc #$fc` — `adc` with D=1 would compute
    in BCD and corrupt the pointer). **Measured: MOS 1.20 leaves D=0 at
    program entry** on the tested route (`.init.040` PHP/PLA probe before
    CLD; ordering proof `_start == probe < __bbc_crt0_init`; evidence
    `artifacts/m1/decimal-*`; 2026-12-16). The contract is independent of
    the caller state either way. Hardware stack pointer is whatever the caller
    left (MOS-owned region) — the payload must not assume it is empty.
    Zero page &70–&8F belongs to the payload (portable profile); MOS
    workspace/vectors/display RAM are independent owners. [M forced +
    measured — D=0 at entry measured 2026-12-16, `artifacts/m1/decimal-*`]
  - **Startup chain** (link order after `_start`): `.init.050` CLD →
    `.init.100` software-stack init (`__rc0/__rc1 = __stack`; hardware SP
    saved by the common init) → `.init.200` copy-data / zero-BSS (pulled on
    demand; the raw image has LMA==VMA so data is in place and the copy is
    a self-copy) → `.call_main` JSR main → `.after_main` `__exit_return`
    (runs `_fini`) → **RTS**. [M — disassembly-verified in all 6 M1 images;
    `cld` is the first `_start` byte in every image]
  - **What the payload must preserve.** Hardware-stack balance (every JSR
    matched by RTS; SP restored to its entry value — verified: clean
    returns, MOS/DFS healthy after exit); no writes outside the declared
    interval (linker-enforced); no reliance on D being set by anyone; C
    locals live on the RAM software stack, not page one. [M]
  - **Return detection.** RTS pops the caller's address; A holds the exit
    status (callers ignore it). On the tested paths the BASIC `>` prompt
    returns and the next typed command completes (byte-exact assertions on
    beebjit captures, `artifacts/m1/stream-verdicts.txt`). [M]
- Budgets (separate, per PLAN §6): page-one hardware stack — JSR/RTS depth
  + nested MOS calls + interrupt headroom (shallow for the M1 fixtures;
  instrumented measurement = M2/M6). RAM software stack — 2 KiB provisional
  (manifest-fixed `stack.ram = 0x800` for MODE 7; MODE 2 re-qualification
  may reduce it). Heap — disabled by construction (no malloc symbols in any
  image; formalised check = M1 follow-up). [M absence]
- OSNEWL byte order (observation for the M2 MOS-binding docs): MOS 1.20's
  OSNEWL emits **LF CR (`0a 0d`)** on the beebjit RS423 tap, while explicit
  OSWRCH CR+LF shows CR LF. On B-Em teletext captures the newline control
  bytes do not render as characters — the osnewl call count is the evidence
  there. [M observation]
- Runtime load boundary checks (§6:151): **LANDED + MEASURED (M2
  LAUNCH/LAUNCH2, 2026-12-16)** — the runtime launcher (tools/
  launcher/) implements the §6:151 runtime half; check order OSHWM
  (`>=`, equality holds at &1900) → mode verify (&84 == &85(mode 7)
  boundary; shadow &8000 refused) → HIMEM bound (32-bit, no wrap) →
  excl intervals + own extent → op-5 catalogue presence/length
  cross-check; refusal = diagnostic (`BEEBCC LOAD REFUSED: <reason>`)
  + **load NOTHING** (absence of load tokens + payload markers proven
  in all 3 refusal cases, both emulators) + nonzero C return; transfer
  = JSR-via-trampoline (JMP &1900, NMOS `4c 00 19`) with observable
  round trip (PAYLOAD-DONE → BEEBCC DONE proves clean return); return
  via the EXISTING crt0 exit only (no new exit machinery — exit/BRK
  dispatch handoff: the launcher refusal shape is a measured data
  point). Declared extent [&6400, &7C00) = 6144 B; measured 5606-5608
  B end-to-end (margin 536-538 B); max legitimate payload 0x4B00.
  Evidence: `artifacts/launcher/launcher-summary-3.txt` (PASS exit 0)
  + bjj-lnc-{ok,big,mid,mis} + bem-lnc-{ok,big} run dirs. Build-time
  half re-confirmed (lld region report). Escape/interactive path =
  documented gap (EMU#3b). [M build-time] / [M runtime]
- Failed-initialisation and MOS BRK paths, vector/workspace restoration:
  **MEASURED (EXIT/BRK dispatch, run-4)** — exit convention (0/1/2
  classes), absolute-I restore obligation (the armed handler's SEI is
  a claim), unrestored-handler consequence demonstrated, MOS BRK
  never returns, double-open handler-dependent (assume neither).
  Reentrancy contract scoped: injection probe UNAVAILABLE (beebjit
  0.9.8) — stated from measured non-reentrancy facts; HWSP=&F1 vs
  stack.hw &0100 floor = ABI-freeze open question (highest
  priority). SPEC §7.1 = published contract. [M with recorded
  limitations]

## 5. Data layout

- Integer widths, pointer size, endianness, plain-char signedness: see
  `SPEC.md` §2 ([M] rows there — endianness + ptrdiff_t promoted with
  IMPL#3, 2026-12-16).
- **Structure/union/bitfield layout: PACKED — alignment 1, no padding**
  (IMPL#3 measurement + compiler DataLayout `a:8`, both ×3 opt levels;
  natural-alignment hypothesis REFUTED). struct {u8,u16,u32,u8}: size 8
  (a@0 b@1 c@3 d@7); {u16,u8}: size 3; union {u8,u16,u32}: size 4 (LE
  overlap; partial write preserves other bytes); bitfield struct
  {u8:3,u8:5,u16:4,u16:12}: size 3 (u16 bitfields occupy 2-byte storage
  at offset 1, no alignment). **Hand-written asm accessing struct fields
  MUST use these packed offsets.** Full table: `SPEC.md` §2 +
  `artifacts/m2/abi-promotion-draft.txt` §B. [M]

## Freeze rule

Identical to `SPEC.md` §7: no binary-compatibility claim until every [P]
row is converted to [M] by target-verified probes, and the freeze is
recorded in `docs/decisions/` with probe evidence.