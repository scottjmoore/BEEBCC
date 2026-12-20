# Design — self-relocation (load/exec split + copy stub)

Owner directive 2026-12-20: "code is compiled as though it loads at the
lower address e.g. &0E00 but actually loads at &1900 or the default base
for the platform, then a small stub executes once loaded to copy from
the loaded base to the lower execution base." Targets: model-b +
master128. Tube-6502: OUT OF SCOPE (already at &0800 — the owner map
leaves nothing free below it; confirmed by owner).

Status: DRAFT — floors pending docs/hardware/self-relocation-recon.md
(researcher, 2026-12-20). Owner decisions recorded below once made.

## 1. Mechanism (owner-specified — no fixups)

The image is LINKED at the execution base E (e.g. &0E00), so every
absolute address the compiler/linker emits is correct at E. The disc
metadata loads the image at the platform load base L (manifest
load.base: &1900 model-b, &E00 Master) and MOS jumps into a small
position-independent stub at the image head. The stub copies the image
L → E and jumps into the normal startup chain at E. Because the code is
linked for E, NO relocation fixups are required anywhere.

The stub is position-independent BY CONSTRUCTION: every operand it uses
is an immediate constant resolved at link time —

- source base L (manifest load.base),
- destination base E (`-mrelocate` argument),
- length = the TRIM(ram) image extent (linker symbol),
- resume target = `__bbc_crt0_init` (the .init.050 entry, crt0.S).

It uses no PC-relative addressing, no self-referential absolute
operands, no software stack (crt0 has not run), and no D-flag-sensitive
arithmetic (the copy loop is LDA/STA/INX/BNE-class only; INC/DEC are
D-independent). JSR/RTS are not needed (pure loop + JMP).

## 2. Layout and control flow

- Stub section: `.init.000` — the SDK's SORT_BY_INIT_PRIORITY(.init.*)
  places it FIRST, so the stub IS `_start` (the SDK entry falls through
  the .init chain; the stub is the chain head).
- Disc metadata: load field = L, exec field = L (MOS *RUN jumps to the
  stub at the load base). After the copy, the stub JMPs to
  `__bbc_crt0_init` at E; the chain (cld → stack init → data copy →
  BSS zero → main) runs unmodified. Everything downstream (data copy
  source, BSS, software stack) is E-linked and correct post-copy.
- Link symbols (link.ld): `__reloc_src` (= L), `__reloc_dst` (= E),
  `__reloc_len` (TRIM extent), `__reloc_stub_end` (first byte after the
  stub — the resume point at E). The stub's assembler immediates are
  built from these symbols; nothing is hardcoded.

## 3. Copy safety

- Destination E < load base L always (the design is "move lower"; a
  higher destination is rejected at build time).
- Forward byte loop (src++, dst++): with dst < src, each byte is read
  before its destination address is ever written — safe EVEN WHEN the
  image extent overlaps the L−E gap (large images: the write head
  trails the read head by L−E and never clobbers unread source).
- No self-modifying code exists in lib/ (checked 2026-12-20: 0 hits) —
  the copied image is static instructions.

## 4. Flags and validation

- `-mrelocate=<0xHEX>` — execution base E. Link base = E (the existing
  `__bbc_load_base` defsym carries E); L = the manifest load.base.
  Bounds (loud rejection, §2:39 conventions):
  - E ≥ `reloc.floor` (new manifest key, per target — §5),
  - E < L (move lower only),
  - image extent at E fits the ram region (the linker already enforces
    E..ceiling — the region ORIGIN simply becomes E),
  - rejected for tube-6502 (out of scope) and with -S/-c/.rom (same
    geometry rules as -mload-base).
- Memory report: records the relocation plan (L, E, extent, stub bytes,
  floor compliance, `governed_by` breadcrumb).
- Launcher (ABI §4): validates the plan — E ≥ floor, extent fits,
  E < L — refusal = diagnostic + load NOTHING (existing doctrine).
- Default builds: byte-identical (the stub exists only with -mrelocate;
  same discipline as -mstack-size / -mload-base).

## 5. Floors — recon VERIFIED 2026-12-20 (docs/hardware/self-relocation-recon.md)

Owner fact: "below &0E00 usable down to &0400 once loaded — especially
if no MOS routines are called and the code writes directly to the
hardware." Assumption-check verdicts (full citations in the recon):

- **Two-tier floor (A3) VERIFIED**: MOS-calling programs → floor =
  OSHWM = the CURRENT manifest design (BBC B &1900, Master &E00) —
  relocation is a STANDALONE-MODE feature (no MOS calls during the
  relocated run; the stub itself calls nothing).
- **Master: &0400 floor SUPPORTED (conditional)** — the Watford ARM
  releases most of &0400-&0D7F under exactly the contract conditions
  (buffers "if not used", Econet "if not connected", &D80-&D91 user).
  Holes recorded: &0840-&087F (sound buffers), &0D92-&0D9E
  (trackerball), &0D9F-&0DEF (extended vectors), &0DF0-&0DFF (paged
  ROM) — inert under the contract (unused), documented.
- **BBC B: &0400 floor PARTIALLY SUPPORTED** — &0400-&07FF = language
  workspace, free under two conditions that hold (BASIC absent per
  ADR 0005; no Tube). **&0800-&18FF has NO recorded release** (NAUG:
  sound/CFS/RS423/speech/soft-soft/char-defs/NMI/Econet/paged-ROM
  workspace; OSHWM=&1900 claims it all) — the floor there rests on the
  no-MOS CONTRACT argument (physically inert), not a recorded grant.
  The key asymmetry vs the Master.
- **Below &0400**: MOS/OS-owned on both machines (ZP, page-1 stack +
  error buffer, vectors, &0300-&03FF VDU/CFS/keyboard) — never claimed.
- **A2 contract SUPPORTED**: every recorded release is conditional on
  MOS features unused — exactly the contract. NAUG §2.10 is recorded
  only for &0-&6F; the page-level extension is supported by ARM grants
  + NAUG §17.3.3 + one physical measurement (wp2 P6a: &0400-&07FF
  writes landed) — post-clobber OS consistency UNAVAILABLE (BRK probe).
- Original "&0E00 destination" on BBC B: CONTRADICTED by the recorded
  map (&0E00 page = paged-ROM workspace; OSHWM=&1900) — superseded by
  the &0400 ask; recorded in recon §7.
- Manifest governance: `reloc.floor` key (&0400 candidate) under the
  standalone contract; `memory.excl.low` stays as the load-base
  contract. Four measurement probes (recon §9) would close the BBC B
  &0800-&18FF gap + related unknowns — director/owner decision.

## 6. Test plan (when implemented)

- Relocation fixture: program that relocates, then checksums its own
  code at the new base + runs normally (beebjit model-b leg; B-Em
  secondary).
- Overlap case: image extent > L−E gap (forward-loop safety).
- Master leg per the floor outcome (or recorded UNAVAILABLE).
- Byte-identity gate: non-relocate builds unchanged (golden hashes).
- Launcher validation leg: bad floor/extent/E≥L → refusal, no load.
- Suite integration: new runner under tests/ (builder-only legs +
  emulator legs), exit conventions 0/1/3.

## 7. Owner decisions (2026-12-20 — recorded via question tool)

1. **BBC B &0800-&18FF gap: RUN THE PROBES FIRST** (recon §9) — close
   the gap + related unknowns with recorded evidence BEFORE the design
   commits.
2. **Flag shape: `-mrelocate=<0xHEX>`** (confirmed).
3. **Master scope: PROCEED both machines** under the standalone
   contract; Master holes (&0840-&087F sound, &0D92-&0D9E trackerball,
   &0D9F-&0DEF extended vectors, &0DF0-&0DFF paged ROM) documented as
   inert-under-contract.

Design commits to implementation when the probe results land.