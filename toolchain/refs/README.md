# toolchain/refs/ — retained upstream reference files

Versioned reference copies of upstream files that ABI/toolchain claims
depend on, so a fresh clone can verify them offline (QA#6 retention
gap, 2026-12-16). These are OPEN-SOURCE upstream files (committable per
repo policy); the pinned revisions live in `toolchain/pins.md`.

## MOSCallingConv.td

- Source: https://github.com/llvm-mos/llvm-mos — `llvm/lib/Target/MOS/MOSCallingConv.td`
- Pinned revision: `a40207a371b60ff787ece46817d9c0f62eada719` (pins.md;
  the copy here was fetched from that exact revision's raw URL on
  2026-12-16 and is verbatim).
- Licence: Apache License v2.0 with LLVM Exceptions (header preserved).
- Why retained: the ABI.md §1 argument/return/save-class claims cite
  this file (CC_MOS rules, RS-pair pointer assignment, save classes,
  variadic rules, interrupt CSR). QA#6 noted the .td was not retained
  anywhere verifiable from a fresh clone.
- IMPORTANT — reading rule (earned 2026-12-16): the .td's literal rule
  list (i8 pool + pointer RS pairs + stack fallback) does NOT fully
  predict compiler behaviour. MEASURED: i16 non-pointer arguments are
  lowered into the A(lo)/X(hi) pair (`caller16` probe:
  `lda #42; ldx #0; jmp take16`), even though no .td rule matches i16.
  Source reading narrows the hypothesis space; measurement decides
  (PLAN discipline: evidence, not claims). Probes + listings:
  `artifacts/m2/m2-diag-abi-a1-correction.txt` (IMPL#4) + the
  caller16/callerptr probe (director, 2026-12-16, QA#6 check 5).