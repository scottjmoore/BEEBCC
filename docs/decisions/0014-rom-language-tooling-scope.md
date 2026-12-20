# 0014 — §13.3 Phase 3 scoping: language-ROM tooling (owner decisions)

Status: **SCOPED + FINALISED — owner decisions recorded 2026-12-19;
WP1 (contract doc) + WP2 (v2 verdicts + B-Em cross-check) evidence
landed 2026-12-20; WP3 scope confirmed against it (next section).
WP3 in progress.** PLAN §13.3 (:671+).

## Owner decisions (2026-12-19)

1. **Ambition level — TOOLING ONLY**: BeebCC builds the tools that let
   the end user construct a ROM image from C code. The actual language
   implementation is up to the end user — BeebCC does not implement (or
   ship) any language.
2. **Target language surface**: irrelevant (follows from 1).
3. **Deployment target**: a correctly formatted ROM image works in BOTH
   sideways RAM and from an EEPROM/socket. **Edge case**: an image that
   wants to use its own `&8000-&BFFF` page as working storage must be
   used in SIDEWAYS RAM only (a socket/EEPROM page is read-only). This
   constraint is documented, not enforced by tooling.
   **NOTE (2026-12-19, decision 0016 option (a), owner)**: the tooling
   surface now includes `-mrom-workspace=<base>:<size>` — an EPROM-safe
   ROM build moves the writable sections (.data VMA/.bss/stack) to a
   user-specified main-RAM workspace below the window; without it the
   own-page layout is kept WITH a loud sideways-RAM-only warning (the
   edge case above, surfaced at build time). The constraint itself is
   unchanged: deployment correctness remains the deployer's contract.
4. **Verification**: emulator first; **no hardware testing currently**
   (owner-hardware spot checks deferred, §12 discipline noted).

## Scope boundary

IN (Phase 3 tooling):
- Image-format/builder extension for language ROMs: language vector
  (header offset 0 JMP), type-flag bit 6 (is-a-language) handling in
  `tools/mkrom.py` (currently `--lang-entry` exists but `DEFAULT_TYPE
  = 0x82` has no bit-6 logic), read-back gate over the language vector.
- C→ROM-image path for language ROMs: driver `-o FILE.rom` + a
  documented hook contract so end-user C can wire its entry points into
  the header vectors (minimal ABI/header, e.g. a `bbc-rom` convention —
  exact shape a WP3 decision).
- Contract documentation: `docs/hardware/language-rom-contract.md`
  (WP1 extraction — hooks/enumeration/workspace/entry/error, §14
  discipline: cited sources only).
- Emulator-verified recipe (WP2: beebjit language-ROM probes; B-Em
  probe given the known `page_rom` slot-mapping gap) + deployment
  recipe (sideways RAM via M5 API/*SRLOAD; EEPROM = image-level only).
- The `&8000-&BFFF` working-storage caveat documented (owner edge
  case → sideways RAM only).

OUT:
- BeebCC implementing/shipping any language (owner: up to the end user).
- Hardware testing (owner: deferred; emulator first).
- Client-ROM / 0006 `&F800` mechanisms (unchanged — out of §13.3 scope).
- MMB images (unchanged from 0012).

## Phase plan (work packages)

- **WP1 (researcher)**: language-processor contract extraction →
  `docs/hardware/language-rom-contract.md`. Targets: entry protocol
  (OSBYTE 142/&8E + enumeration + the "This is not a language" BRK
  path), hook protocol (eval/edit/run/escape vectors, init NAUG
  §17.3.1, error/BRKV MRM P2 ~8820-8860, OSBYTE 186), language
  workspace (incl. `&0-&6F` interaction with the §6 standalone
  contract + FP ZP findings), the `&8000-&BFFF` read-only-vs-sideways
  edge case, sideways-RAM extended vectors (ARM ~3546-3620), type-flag
  bit 6 semantics + D1 status.
- **WP2 (emulator)**: beebjit language-ROM probes (does its MOS
  enumerate/enter language ROMs via `-rom N`? *ROMS/*LANGUAGE/OSBYTE
  142 behaviour with a `--lang-entry` stub image); B-Em language probe
  (page_rom gap risk). Emulator-first per owner.
- **WP3 (implementer, after WP1+WP2 evidence)**: mkrom language
  type-flag + read-back; driver language-ROM path; `tests/rom/`
  language fixture; recipe docs (README/QUICKSTART surface).
- This record finalised once WP1+WP2 evidence lands (WP3 scope
  confirmed against it).

## Evidence confirmation (2026-12-20 — WP1+WP2 landed; record FINALISED)

1. **mkrom**: bit-6 logic ALREADY LANDED (`--lang-entry` sets bit 6;
   `--service-entry` clears bit 7; measured WP2 behaviour: MOS 3.20
   &A4 does NOT discriminate bit 7 — 0x42/0xC2 both enumerate/enter,
   no "This is not a language" BRK; the 3-byte `"(C)"` gate is
   WP2-measured). WP3 mkrom scope reduces to the **read-back gate over
   the language vector** + validation against measured behaviour.
2. **Driver language-ROM path**: NOT present in `driver/beebcc.py` —
   WP3 builds it on the 0016(a) `-o FILE.rom` precedent (hook contract
   documented for end-user C; BeebCC ships no language — owner
   decision 1).
3. **Recipe docs** must incorporate the WP2 v2 rules: BRKV init before
   any BRK; BRK-terminate probes (never self-loop); `*FX3,5` output
   gate; workspace &0400-&07FF placement (0016 guidance); &FD-&FE
   context-dependent caveat (erratum 2); `-swram` power-on-wipe
   gotcha (erratum 3 — RAM-side via `*SRLOAD` post-boot); &A4
   bit-7 documentation discrepancy (erratum 1 — ROM-intrinsic,
   cross-checked).
4. **Verification** (owner decision 4, emulator-first): beebjit +
   in-project B-Em (`BEEBCC_BEM=build/upstream/b-em`) legs available.

## Rejected alternatives

- **(a) BeebCC implements a language** — rejected: owner decision 1
  (tooling only; implementation up to the end user).
- **(b) Hardware-first verification** — rejected: owner decision 4
  (emulator first; no hardware testing currently).
- **(c) Wait for P2 (deployment recipes + owner hardware) before P3**
  — rejected: owner proceeds emulator-first; P2 hardware spot checks
  remain a separate deferred item.
- **(d) Tooling-enforced `&8000-&BFFF` working-storage checking** —
  not in scope: documented constraint (owner decision 3), enforcement
  is the end user's concern.