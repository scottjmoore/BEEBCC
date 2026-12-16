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

| Property | Value | Tag |
|---|---|---|
| First argument | A | [M] (platform probe observation, -O0) |
| Second argument | X | [M] (same) |
| Further arguments | Compiler-defined (stack) | [P] |
| Return value | A | [M] (same) |
| Software stack pointer | `__rc0/__rc1` (`&70/&71`), loaded from `__stack` by crt0 | [M] |
| Zp imaginary registers | `__rc0..__rc31` = `&70..&8F`; caller-saved across calls (compiler spills live values around calls) | [M] at -O0; [P] at -O2/-Os |
| Decimal flag | Startup forces D=0 (CLD, `.init.050`) — REQUIRED by the runtime stack arithmetic (`clc; adc`). **Measured: MOS 1.20 leaves D=0 at entry** (route (a); `.init.040` PHP/PLA probe pre-CLD; `artifacts/m1/decimal-*`) — contract holds regardless of caller state | [M forced + measured] |
| Flag assumptions / clobbers across MOS calls | Documented per binding as bindings land (M2) | [P] |
| Structures, variadic calls, callbacks | Layout probes + documentation (M2) | [P] |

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
  mixed optimisation levels: M2 deliverable. [P]
- Inline-assembly clobber documentation: M2. [P]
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
- Runtime load boundary checks (§6:151): **M1 has no runtime launcher** —
  incompatible memory CONFIGURATIONS are refused at BUILD time (linker
  region/extent checks: `tests/m1/run-neg.sh` sections A/B/C, lld reports
  quoted) and the load preconditions are published (SPEC.md §6). Declared
  gap: no runtime refusal of an incompatible LOAD until the M2 launcher
  exists (design recorded: OSBYTE &83/&84/&85 boundary checks, refusal rule,
  launcher footprint + bootstrap caveats — M1 implementer draft,
  `artifacts/m1/neg-contract-drafts.txt` PART 3). [M build-time] / [P
  runtime, M2]
- Failed-initialisation and MOS BRK paths, vector/workspace restoration:
  M2. [P]

## 5. Data layout

- Integer widths, pointer size, endianness, plain-char signedness: see
  `SPEC.md` §2 ([M] rows there). Structure/union/bitfield layout probes:
  M2. [P]

## Freeze rule

Identical to `SPEC.md` §7: no binary-compatibility claim until every [P]
row is converted to [M] by target-verified probes, and the freeze is
recorded in `docs/decisions/` with probe evidence.