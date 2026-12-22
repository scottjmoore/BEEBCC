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
position-independent stub at the image END (owner directive 2026-12-21:
"place the stub at the end of the program"; see §3). The stub copies
the image L → E and jumps into the normal startup chain at the code
head E+0. Because the code is linked for E, NO relocation fixups are
required anywhere.

The stub is position-independent BY CONSTRUCTION: every operand it uses
is an immediate constant resolved at link time —

- source base L (manifest load.base),
- destination base E (`-mrelocate` argument),
- length = the TRIM(ram) image extent (linker symbol),
- resume target = `__bbc_crt0_init` (the .init.050 entry, crt0.S).

It uses no PC-relative addressing, no self-referential absolute
operands, no software stack (crt0 has not run), and no D-flag-sensitive
arithmetic (INC/DEC are D-independent). The copy loop is the NMOS-legal
indexed-indirect per-byte pattern LDA ($zp),Y / STA ($zp),Y — a 16-bit
indirect store (`sta (abs)`) is 65C02-only and the toolchain's NMOS
enforcement rejects it. JSR/RTS appear exactly once — the stub-entry
OSWRCH marker (§3) — balanced by RTS; the tail is a JMP.

## 2. Layout and control flow

- Stub section: `.bbc.reloc_stub` — placed at the END of the copied
  image (owner directive 2026-12-21). link.ld interleaves it between
  .data and .bss so its LMA follows the .data LMA (the last load-image
  section) with no gap; `_start` is now `__bbc_crt0_init` (.init.050) at
  the code head E+0. Default (non-reloc) builds: the section is empty —
  zero bytes, byte-identity holds.
- Disc metadata: load field = L, exec field = L + `__reloc_stub_off`
  (the stub's end-of-image location — driver-computed from the link
  symbol; *RUN jumps straight to the stub, no head trampoline). After
  the copy, the stub JMPs to the code head E+0 (`__reloc_dst` =
  `__bbc_crt0_init`); the chain (cld → stack init → data copy → BSS
  zero → main) runs unmodified. Everything downstream (data copy
  source, BSS, software stack) is E-linked and correct post-copy.
- Link symbols (link.ld): `__reloc_src` (= L), `__reloc_dst` (= E, the
  resume point), `__reloc_len` (TRIM extent INCLUDING the stub = stub
  LMA end − E), `__reloc_stub_off` (the stub's LMA offset from E → the
  disc EXEC address). The stub's assembler immediates are built from
  these symbols; nothing is hardcoded.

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
  before its destination address is ever written — the write head
  trails the read head by gap = L−E and never clobbers unread SOURCE.
- **Self-overwrite constraint (owner directive 2026-12-21: stub at the
  image END)**: the stub EXECUTES from its loaded position L +
  stub_off, not the head. The write head (E+i) reaches the source
  stub's first byte at i = gap + stub_off; the copy completes at
  i = extent = stub_off + stub_size, so the stub survives iff
  **gap ≥ stub_size** (~87 B measured) — true for essentially any real
  destination (Master &0D00 gap 256 qualifies). The earlier stub-at-
  HEAD layout instead required gap ≥ extent (918 B for the fixture),
  which the Master sweep measured failing at &0B00+; moving the stub to
  the END relaxes the constraint by the stub size. Stub-entry OSWRCH
  marker 'S' ($53) fires before any store ("always safe as the memory
  has not changed yet" — MOS intact pre-copy).
- Master destination sweep (stub-end re-run 2026-12-21, artifacts/
  self-relocation-impl/reloc-stub-end/; L=&0E00, extent 918, stub 87):
  &0800 FINDING (non-gating) COPY-RESUME-FAILED — gap 1536 ≥ stub-size,
  NOT self-overwrite (separate LIVE-&0D00 footprint clobber); &0900
  RELOC-OK (gap 1280); &0A00 RELOC-OK (1024); &0B00 RELOC-OK (768) ←
  flipped; &0C00 RELOC-OK (512) ← flipped; &0D00 RELOC-OK (256) ←
  flipped. Full `all` wave PASS (exit 0): identity/warnings/rejects/
  reset/reloc-bbc/reloc-master green; sweep-master non-gating (owner
  decision 2026-12-21 — exploratory report).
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
- **Correction (audit BEEBCC-Audit-1.0.4 finding 2, 2026-12-22)**: the
  original validation bounded only the destination (from E). The SOURCE
  image interval [L, L+file_size), the stub span + entry (L +
  `__reloc_stub_off`), and the destination footprint incl. BSS + stack
  are now independently bounded BEFORE packaging (driver imports the
  MODE-ceiling table from tools/memory-report.py — one table, one
  owner). The memory report emits both intervals (`source_interval` +
  destination footprint); FITS requires both in bounds; invalid images
  are rejected without promoting any bootable artefact. Acceptance:
  tests/reloc/run-reloc-audit.sh leg f2 (exact fit, one-byte excess,
  default/overridden L, modes, both machines; safe small cases stay
  green).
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
- Launcher (ABI §4): validates the disc metadata (exec field points at
  the stub — L + `__reloc_stub_off`, the stub now at the image END);
  refusal = diagnostic + load NOTHING (existing doctrine).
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