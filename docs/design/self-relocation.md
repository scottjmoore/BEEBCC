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

**Exit contract (owner directive 2026-12-21): a relocated program
exits by RESETTING the machine (soft reset via the &FFFC reset vector),
NOT by RTS.** Rationale: the relocated program's footprint occupies
MOS-owned live structures BY DESIGN (NMI workspace &0D00-&0DFF, etc.)
and its standalone run leaves hardware in an unknown state — RTS-ing
back to BASIC/MOS returns control with memory in an unsafe state
(corrupted NMI workspace → Break/NMI crash later; unknown VIA/VDU
state). Reset = clean MOS re-initialization, no residue. Consequence:
a relocated program is a RUN-AND-RESET artefact — it does not return
to BASIC; the crt0 exit path for relocated builds must reset-exit
(not `__exit_return` RTS), e.g. via a relocated-crt0 variant or an
explicit `__bbc_relocate_exit()`. Documented in the feature contract.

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

## 5. Floors — owner window decision 2026-12-21: &0400-&06FF (re-probe pending)

Probe wave (docs/hardware/self-relocation-recon.md) contradicted the
&0400-floor hypothesis for the clobber case: BBC B &0800-&18FF
destructive (live: NMI &0D00-&0DFF, paged-ROM &0E00-&0EFF, RS423 o/p
&0900-&09FF; &0800 pattern-resistant bytes; probe reported via OSWRCH —
a MOS call — so the pure standalone case wasn't isolated); Master
&0400-&0D7F destructive (NMI/Econet &0D00-&0D7F live; fill superset of
&0400-&07FF — not isolated); &0F00-&18FF live content confirmed (not
font RAM); page-1 deltas promoted (ARM p77).

**Owner decision 2026-12-21: destination window &0400-&06FF (768 B),
BOTH machines** — the Master-clobber-survived range (I04-I06 clean in
probe2), applied conservatively to BBC B.

- **Re-probe (pending)**: contract-compliant — NO MOS service calls in
  the probe (clobber window + readback + RTS-exit; the boot chain's
  trailing `PRINT "RET-"+"OK"` proves survival; a reset = no RET-OK +
  re-boot banner). Phase 2 (stronger): copy a tiny routine INTO the
  window, JSR into it, verify clean return + RET-OK — execution from
  the window, not just clobber-tolerance.
- **Sizing consequence**: the FULL footprint (code+data+bss+stack)
  must fit 768 B — the software stack (.noinit, normally 2 KiB) must
  shrink via -mstack-size (min 0x40); tiny-program scope (owner:
  "size the relocation design around what survives").
- **NMI caveat stands structurally**: NMI is non-maskable — a Break
  key during a relocated run hits the NMI handler reading clobbered
  workspace; recorded, not tested (probe avoids Break).
- Mechanism (§§1-4: link-at-exec-base + copy stub, zero fixups)
  unchanged; destination window-governed (`reloc.floor`=&0400,
  `reloc.ceil`=&0700 — manifest keys pending re-probe).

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
4. **Destination space: ANY address &0400 up to below the default
   base** (owner, 2026-12-21, superseding the single &0400-&06FF
   window): a per-page safety sweep (256-byte boundaries, &0400..
   &1800 BBC B / &0400..&0D00 Master, contract-compliant clobber
   tests) defines the safe ranges; the design picks a destination
   base whose full footprint (code+data+bss+stack) fits within a
   contiguous safe range (stack via -mstack-size); NMI caveat
   structural. Sweep dispatched (emulator agent).

Implementation proceeds when the re-probe verdicts land.