# 0012 — §13.3 ROM image Phase 1 scope (bank-agnostic 16K image, *SRLOAD)

Status: **ACCEPTED** — director, 2026-12-19, under the owner's §13.3
go-ahead ("This should be enough to start…"; owner supplied the banking
configuration + the *SRLOAD requirement same day; owner may override
any line). PLAN §13.3 Phase 1. Phase 0 evidence:
`docs/hardware/rom-image-format.md`; owner config:
`docs/hardware/owner-hardware-facts.md` "§13.3 ROM / banking
configuration".

## Context

PLAN §13.3 (16KB paged ROM image support) Phase 0 evidence is landed.
The owner supplied the deployment surface (2026-12-19): the Master 128
has **4 sideways RAM banks (4-7)** + **4 banked ROMs via 2 cartridge
slots (banks 0-3)** = 8 addressable banks — "enough to start." The
owner requirement: **"build a valid 16K image which could then be
placed in any available bank with *SRLOAD"** — the bank is decided by
the user building with the tools, or at run time by the program
checking what's available.

## Decision — Phase 1 scope

1. **Bank-agnostic 16K image.** `tools/mkrom.py` + the driver ROM mode
   produce a **valid 16KB paged ROM image**: the NAUG §17.1 header at
   offset 0 (language-entry JMP / service-entry JMP / type flag /
   copyright offset / version / title / version string / copyright
   "(C" / 4-byte 2nd-processor relocation addr) followed by code/data,
   mapped `&8000–&BFFF` when selected. **No hard-coded bank number** —
   the image is placeable in any bank (the bank is a load/run-time
   choice).
2. **Deployment = *SRLOAD (sideways RAM).** The P1 path is
   `*SRLOAD <file> 8000 <rom-id>` (rom-id 4-7 = W/X/Y/Z), **absolute**
   addressing (&8000-&BFFF) per the MRM P1 G.7 recipe. The
   `lib/src/bbc-sideways.c` OSWORD &42 pseudo-mode API (bank-4 window)
   is a **separate route, not the P1 path**. Cartridge-slot banked ROM
   (banks 0-3) = physical ROM deployment (owner hardware tooling,
   image-level only).
3. **Driver spelling: `-o FILE.rom`** (extension-driven output format,
   consistent with the disc `.ssd`/`.adl` pattern; the ROM-profile
   linker configuration activates on a `.rom` output extension). One
   canonical spelling (§2:39). Code legality (NMOS/CMOS) is
   target-derived per the manifest (a ROM image is code — §5 allowlist
   scans apply); the **image format is target-independent** (0007
   pattern).
4. **ROM-profile linker configuration**: load base `&8000` + header
   emission — a sibling of the current `link.ld` disc raw-image
   configuration (which emits at `__bbc_load_base`), target-independent
   per 0007.
5. **Runtime = generic correctly-formatted image first** (P1 scope).
   Runtime-as-ROM-service API vs program+runtime bundle is a later
   phase (not P1).
6. **Header field defaults** (mkrom.py parameters with documented
   defaults): type flag = **2** (6502 code — NAUG+MRM agree; D1
   discrepancy is other bits only); title = program name; version =
   build version; copyright = "(C" + holder (LICENCE). Language entry =
   three zeros for a non-language (service) ROM (NAUG §17.4.2).
7. **Verification**: a minimal test ROM that emits via OSWRCH
   (service-entry path) verified headlessly in **beebjit (`-rom` +
   `-swram`)** and **B-Em**; **read-back gate** on every build
   (mkrom.py build + independent read — the mkssd/mkadfs pattern; a
   malformed ROM never passes silently); NMOS/CMOS instruction legality
   per target manifest.

## Consequences

- `tools/mkrom.py` (builder + read-back) + driver `-o FILE.rom` mode +
  ROM-profile linker config + a test ROM + emulator verification
  (beebjit/B-Em) = the Phase 1 deliverable.
- Phase 2 (deployment recipes: sideways-RAM load via the M5 API /
  owner hardware) and Phase 3 (language-ROM-in-C, separate scoping)
  remain post-P1.
- The [Q-OWNER] EPROM-programmer item is moot for P1 (image-level
  only); Phase 3 language-ROM scope stays open.

## Rejected alternatives

- **(a) Bank-specific image** (hard-code a bank number) — rejected: the
  owner requirement is a bank-agnostic image placeable in ANY bank;
  the bank is a load/run-time choice.
- **(b) Pseudo-mode (OSWORD &42) as the P1 path** — rejected: the owner
  named *SRLOAD (the absolute &8000 recipe); the bbc-sideways.c
  pseudo-mode API is a separate route for a later phase.
- **(c) `-mrom` mode flag** — not chosen: `-o FILE.rom` (extension-
  driven) is consistent with the disc `.ssd`/`.adl` pattern and keeps
  one canonical spelling without a new mode flag.
- **(d) Language ROM for the P1 test** — rejected for P1: a minimal
  **service** ROM (no language contract) is the simplest verifiable
  image; language ROM is the Phase 3 ambitious sub-project.