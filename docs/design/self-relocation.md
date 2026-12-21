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
  - **Measured limit (2026-12-21 Master destination sweep)**: the
    trailing guarantee protects unread SOURCE bytes, not the EXECUTING
    stub. The stub runs from L; when the gap L−E is smaller than the
    image extent, the write head (E+i) reaches L mid-copy and
    overwrites the stub's own code → crash. Safe destinations require
    **L−E ≥ image extent** (the copy extent `__reloc_len`, not the
    stack-inclusive footprint). The guidance range &0400-&07FF satisfies
    this for typical L (BBC B &1900, Master &0E00); destinations close
    to L do not (Master sweep, extent 918: &0900/&0A00 OK, &0B00+ fail).
- No self-modifying code exists in lib/ (checked 2026-12-20: 0 hits) —
  the copied image is static instructions.

## 4. Flags and validation

- `-mrelocate=<0xHEX>` — the **end user chooses** the destination
  execution base E (owner decision 2026-12-21: "the end user of the
  compiler decides where to relocate to"). Link base = E; L = the
  manifest load.base. Validation (loud rejection, §2:39 conventions):
  - E ≥ `reloc.floor` (&0400 — manifest key),
  - E < L (move lower only),
  - rejected for tube-6502 (out of scope) and with -S/-c/.rom.
- **Concave caveat warning (short + concise, owner directive)**: when
  the footprint [E, E+extent) overlaps a per-target caveat zone from
  the page-sweep/recon records, the driver emits ONE compact warning
  naming the zones, e.g. `warning: reloc footprint overlaps
  &0D00-&0DFF (NMI workspace — Break/NMI may crash)`. Zones (sweep +
  recon): LIVE pages (BBC B &0D00, &1000-&1200; Master &0D00),
  conditionally-released &0800-&0CFF (sound/RS423/soft-key/font/
  Econet — inert only if unused), &0E00 BBC B paged-ROM, &1300-&18FF
  live content. The warning informs; it never blocks (user decides).
- Memory report: records the relocation plan (L, E, extent, stub
  bytes, footprint zones, warnings emitted, `governed_by` breadcrumb).
- Launcher (ABI §4): validates the disc metadata (E field = L — the
  stub entry); refusal = diagnostic + load NOTHING (existing doctrine).
- Default builds: byte-identical (the stub exists only with
  -mrelocate; same discipline as -mstack-size / -mload-base).

## 5. Destination — page-sweep results 2026-12-21 (owner range decision pending)

The per-page safety sweep (recon: page-sweep section; evidence:
artifacts/self-relocation-probes/page-sweep/) tested every 256-byte
page &0400..below-default on both machines (MOS-free clobber+survival):

- **LIVE pages**: BBC B &0D00, &1000, &1100, &1200; Master &0D00
  (all reproduced on re-run).
- **Contiguous SAFE ranges**: BBC B &0400-&0CFF (2304 B, largest),
  &0E00-&0FFF (512 B), &1300-&18FF (1536 B); Master &0400-&0CFF
  (2304 B, only range).
- **CRITICAL caveat**: SAFE = survived this clobber, NOT released for
  use. The cleanly-released subrange on BOTH machines is
  **&0400-&07FF** (language workspace, 1024 B). &0800-&0CFF survived
  but is MOS-owned/conditionally-released (sound/RS423/soft-key/font/
  Econet — inert under the standalone contract); &0E00 BBC B =
  paged-ROM (false-safe); &1300-&18FF survived but carries live
  content (condition-dependent use).
- **Phase-2 verified**: code executed FROM &0400 returns cleanly
  (EXEC-OK both machines).
- **Exit contract** (§2): relocated programs exit by SOFT RESET
  (&FFFC), not RTS — run-and-reset artefact.

**Destination (owner decision 2026-12-21): the END USER chooses** —
`-mrelocate=<0xHEX>` accepts any E ≥ &0400 below L; the driver warns
(one compact line) on footprint overlap with caveat zones (the sweep
map above); warnings inform, never block. Sound guidance range
&0400-&07FF (cleanly released, phase-2 verified) documented, not
enforced. Manifest keys: `reloc.floor`=&0400 + per-target caveat-zone
table (warning source). Footprint (code+data+bss+stack) sizing is the
user's (-mstack-size).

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
4. **Destination: the END USER chooses** (owner, 2026-12-21 —
   "the end user of the compiler decides where to relocate to, the
   compiler can produce a warning if it wants to inform the user. The
   warning should be short and concise"): `-mrelocate=<0xHEX>` accepts
   any E ≥ &0400 below L; the driver warns (one compact line) when the
   footprint overlaps caveat zones (sweep/recon map); warnings inform,
   never block. The sound guidance range &0400-&07FF (cleanly released,
   phase-2 verified) is documented, not enforced.

Implementation proceeds when the re-probe verdicts land.