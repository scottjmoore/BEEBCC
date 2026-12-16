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
| Decimal flag | MOS contract state at entry; startup manages it (M1 work) | [P] |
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
  OSNEWL call included); -O2 on-target re-verification pending. [M@-O0, -Os
  on target] / [P]
- C-calls-assembly and assembly-calls-C across separately compiled files at
  mixed optimisation levels: M2 deliverable. [P]
- Inline-assembly clobber documentation: M2. [P]
- Hand-written assembly fixtures use the beebasm workflow (PLAN §3);
  instruction-set legality per target manifest (NMOS allowlist for
  model-b). [P]

## 4. Startup and exit

- crt0 library members are pulled on demand: `__do_init_stack`,
  `__do_copy_data`, `__do_zero_bss`, exit-return. [M]
- `_fini` is a section-chain marker defined by `text-sections.ld`, not a
  library symbol. [M]
- Launch/return contract, decimal-flag setup, OSNEWL: M1 startup work. [P]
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