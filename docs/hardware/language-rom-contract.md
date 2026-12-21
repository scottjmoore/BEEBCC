# Language ROM contract — MOS language-processor interface (WP1)

Status: **REVIEWED — director ACCEPT 2026-12-19** (citations spot-checked: NAUG §17.6.2:14633+, NAUG:13264+ service &04, MRM P1:10326 bit-6 — all verified against references/; open items = the recorded GAP list) · date: 2026-12-19 · author: researcher subagent (WP1 of §13.3 Phase 3, decision 0014)

Purpose: extract the BBC MOS language-processor contract as the evidence base for language-ROM **tooling** only. BeebCC implements no language (decision 0014). Sources: local reference set only (`references/`), per §14 discipline; nothing from memory; gaps recorded as GAP, never filled by assumption.

Cross-reference: `docs/hardware/rom-image-format.md` holds the Phase 0 image-format evidence (header table, D1 type-flag measurements, beebjit flags). This document consumes it, does not duplicate it, and must not be used to edit it.

Tag legend: **[DOC]** documented claim (citation = document + section/lines into `references/`), **[MEASURED]** observed from a running configuration/ROM, **[GAP]** unresolved.

Reference set: NAUG = `references/New_Advanced_User_Guide.txt`; MRM P1 = `references/Master_Reference_Manual_Part_1.txt`; MRM P2 = `references/Master_Reference_Manual_Part_2.txt`; ARM = `references/Master_Reference_Manual.txt`.

## 1. Entry & enumeration

- All paged ROMs are addressed in the same memory range &8000–&BFFF; at power-on or hard break the MOS scans the fitted paged ROMs, stores their ROM types, and attempts to select a current language and filing system. [DOC] MRM P1:1963-1983 (esp. :1971-1974).
- Code in paged ROMs executes under MOS control immediately after a service call (one of several triggers). [DOC] MRM P1:1980-1983.
- **OSBYTE 142 (&8E) — enter language.** Enters the ROM at &8000 (or its relocation address) with A=1, sets &FD-&FE to a pointer to the copyright message, and provides no return path. [DOC] MRM P1:3324-3335; NAUG §17.6.2:14633-14647.
- Adjacent OSBYTE entries recorded during WP1 extraction: OSBYTE 252 (&FC) MRM P1:5059-5072; OSBYTE 253 (&FD) MRM P1:5076-5086. [DOC — lines cited; semantics not restated in this draft]
- **Enumeration:** `*ROMS` lists ROM names, sockets, versions, and supports UNPLUG/PLUG. [DOC] MRM P1:1215-1233; ARM:7318. `*ROMS` also indicates whether a slot holds ROM or RAM. [DOC] ARM:8527. `*INSERT` inserts ROM number n into the ROM map from reset. [DOC] ARM:7307.
- **OSBYTE 186 (&BA)** reads the ROM number active at the last BRK. [DOC] MRM P1:3878+ (title line :3878).
- The CLI can become the current language: disabling all languages (*UNPLUG) then resetting, or booting a disc with no !BOOT file. OSCLI (&FFF7, indirect &208/CLIV) passes *commands to the CLI. [DOC] MRM P1:6154-6168; NAUG §6.5.1:4555-4566 (*GO with no parameters, or disabling all language ROMs).

## 2. Hook protocol

**KEY NEGATIVE FINDING [GAP].** The brief's premise of page-2 "hook vectors (eval/edit/run/escape)" is **not supported by the local reference set**. Greps across all four reference documents for "hook", "eval", and "*LANGUAGE" return no relevant matches (the only "hook" hit is NAUG:17592, "hooked onto the slow peripheral bus" — unrelated). No `*LANGUAGE` command exists in any local document. The four-vector protocol is **not** asserted here and must not be cited as documented.

Documented mechanism (what the local docs do support):

1. **Header language-entry JMP (offset 0).** A 3-byte JMP (&4C lo/hi) at header offset 0; the MOS enters it with A=1 at init; the entry does not return to the caller — it reinitialises the stack and takes over as the current language; carry-clear on entry means BREAK reset. [DOC] NAUG §17.3.1:13048-13057; NAUG §17.3 chapter:13020-13152. Header layout: `docs/hardware/rom-image-format.md` (not duplicated here).
2. **Service-call route.** A language ROM's service entry should recognise an unknown *command to allow command-line entry. Service reason &04 (unrecognised *command): A=&04, X=ROM number, Y = offset added to &F2/&F3 points to the command text (asterisk and leading spaces stripped, CR-terminated); return A=0 if recognised. [DOC] NAUG:13043-13045; NAUG:13264-13283; full service protocol + call list MRM P1:10330-10509.
3. **BRK / error path.** BRKV (&202) is the error-handling vector. [DOC] NAUG §8.13:5526-5564. On BRK the MOS stores the active socket and error pointer at &00FD-&00FE, then indirects through BRKV; the language ROM is expected to initialise BRKV and JMP to its own error block. [DOC] MRM P2 Q.3:8795-8845. Service reason &06 offers a BRK to ROMs before indirection occurs. [DOC] NAUG:13299+; NAUG:5529. OSBYTE 186 reports the ROM number active at the last BRK. [DOC] MRM P1:3878+.
4. **Language ROM as editor.** The Master editor "pages out the current language ROM (ie the editor becomes the current language)" and "initialises as a language ROM" — confirming a language ROM is a full language processor, not a vector table. [DOC] MRM P2:9873-9879, :9928.

**&FD-&FE dual semantics — recorded, not reconciled.** NAUG §17.6.2: &FD-&FE point to the copyright message after &8E entry [DOC NAUG:14633-14647]. MRM P2 Q.3: the MOS stores active socket + error pointer at &00FD-&00FE on BRK [DOC MRM P2:8795-8845]. NAUG:13312: "&FD and &FE point to the error number which is not necessarily…" (service context). All three recorded; the documents are not silently reconciled.

## 3. Workspace

- Language workspace: &0400-&07FF. [DOC] NAUG §17.3.3:13112-13128; MRM P2:5560; MRM P2:5526 (WORK_START &0400).
- Language zero page: &00-&8F (144 bytes), reserved by the MOS for the current language. [DOC] NAUG §17.3.3:13112-13128; MRM P2:5541-5543.
- MOS reserves &0000-&008F for the current language; BASIC uses &0000-&006F and leaves &0070-&008F for the user; &0090-&00FF is out of bounds to the BASIC programmer. [DOC] MRM P2:5540-5547.
- Service code must not use the language workspace. [DOC] NAUG §17.3:13020-13152.
- Paged-ROM workspace: &D92-&DEF extended vector table; &DF0-&DFF ROM workspace bytes. [DOC] NAUG:4655-4659.
- **Dynamic workspace via service call &02:** the MOS offers each ROM a workspace byte at &DF0+ROM#. [DOC] MRM P1:10330-10509 (service-call list); worked example NAUG:13744+ ("Opportunity to claim private workspace").
- &F4 = copy of the ROM select register (read by ROM code, e.g. examples NAUG:13762, :13869). [DOC] NAUG:4739.
- &FC (FRED) / &FD (FLOC) special pages. [DOC] NAUG:6521.

**ZP-boundary tension — recorded, not reconciled.** Three documented positions coexist:
1. NAUG §6.6.1 MOS workspace regions start at &70. [DOC NAUG region map :4645-4784; §6.6.1]
2. NAUG §17.3.3 grants language ROMs ZP &00-&8F. [DOC :13112-13128]
3. MRM P2:5540-5547 — BASIC owns &0000-&006F, user &0070-&008F; MOS reserve &0000-&008F "for the current language".

BeebCC's FP Phase 0 finding (`docs/fp-phase0-evidence.md` §5): the ZP-safe subset is all of &0-&6F **only when gated on the §6 standalone-host contract** (PLAN.md §6:137+; no BBC BASIC ROM calls — PLAN.md:330). The language-ROM contract does not dissolve this tension: a language image may claim &00-&8F per NAUG §17.3.3, but that claim is safe only when the image is the current language and nothing else (BASIC/FS/MOS) is using those bytes. Feeds decision 0016.

## 4. The &8000-&BFFF constraint (user-doc wording)

All paged ROMs are addressed at &8000-&BFFF. [DOC MRM P1:1971] Owner decision (0014): a correctly formatted image works in BOTH sideways RAM and an EEPROM/socket; an image that uses its own &8000-&BFFF page as working storage is SIDEWAYS RAM only — documented, not enforced.

Proposed user-facing wording (verbatim, from the WP1 report):

> An image that uses its own &8000-&BFFF page as working storage (.data init-copy targets, .bss zeroing, software stack) is SIDEWAYS RAM only. In a read-only EEPROM/socket those writes fail. For EPROM-safe images, specify a RAM workspace with `-mrom-workspace=<base>:<size>` (decision 0016); the MOS-sanctioned language RAM region is &0400-&07FF (NAUG §17.3.3; MRM P2:5526 WORK_START).

Supporting: 0016 defect description (`docs/decisions/0016-rom-eprom-workspace-proposal.md`) — `targets/platform/bbc/link-rom.ld` places `.data`, `.bss`, `.noinit` (2 KiB stack) inside the &8000-&BFFF window; that works only in writable sideways RAM.

## 5. Sideways-RAM deployment

- **Extended vectors** allow pointing at sideways ROM/RAM rather than non-paged memory: (a) read the start of the extended vector space with OSBYTE 168 (`<evs start>`); (b) at (`<evs start>` + 3*`<vector>`) place entry-point LSB, entry-point MSB, ROM slot number; (c) the relevant vector is then changed to indirect through the extended vector space. [DOC] ARM:3546-3620. NAUG cross-reference: a graphics extension is a service ROM initialised via the unknown-*command service call, with the actual extension done by intercepting the VDU extension vector directed at ROM code via an extended vector (§17.4.3); warns against corrupting Tube routines in the language workspace. [DOC] NAUG:13165-13181.
- Extended vector table location &D9F-&DEF. [DOC] NAUG:4657.
- `*ROMS` indicates whether a slot is ROM or RAM. [DOC] ARM:8527.
- Owner banking config (`docs/hardware/owner-hardware-facts.md` §13.3): banks 4-7 = sideways RAM, banks 0-3 = cartridge ROM; *SRLOAD loads absolutely; images are bank-agnostic. mkrom.py builds bank-agnostic 16K images placeable in ANY bank (header comment tools/mkrom.py:1-9). [DOC]
- 0016 cross-ref: EPROM-safe images require `-mrom-workspace=<base>:<size>` (option (a), ACCEPTED owner 2026-12-19; no silent default; building without it keeps the own-page layout WITH a loud sideways-RAM-only warning; **IMPLEMENTED 2026-12-19** — link-rom-ws.ld + driver flag + rom1 e2-e4 evidence, docs/progress.md review-wave-3 entry). [DOC] docs/decisions/0016-rom-eprom-workspace-proposal.md.

## 6. Type flags, &A4, and bits 6/7

- Type byte at header offset 6. NAUG §17.1 header fields:12665-12756.
  - **Bit 6 (language):** clear → the ROM is not a language and is not considered for hard-reset language init; on the Master the MOS "will not allow any type of language entry if this bit is not set". [DOC] NAUG §17.1.3:12738-12744.
  - **Bit 7 (service):** set → the ROM has a service entry. [DOC] NAUG §17.1; MRM P1 bit table (cited at tools/mkrom.py:20-21).
- Other header fields: title string is printed when the OS enters the ROM as a language (§17.1.6:12765-12767); version string → error pointer, falls back to the copyright string if absent (§17.1.7:12770-12777); copyright string is essential for OS recognition of a paged ROM, preceded by a zero byte, must start with "(C)" (§17.1.8:12780-12783); Tube relocation address (§17.1.9:12786-12788). [DOC] NAUG:12765-12794.
- OSBYTE &A4 (164) — check processor type: X=LSB, Y=MSB of code address; used by filing systems to determine whether code to be *RUN is suitable for execution in an I/O processor; X, Y undefined on exit. [DOC] MRM P1:3586-3593. On language ROMs: bit 7 clear → BRK "This is not a language"; non-6502 code → "I cannot run this code". [DOC] NAUG §17.6.9:14812-14825; error strings MRM P1:1402-1415.
- **NAUG-internal conflict — recorded per rom-image-format.md D1:** bit 6 gates language entry on the Master (NAUG:12738-12744), but the &A4 check uses bit 7 to decide "This is not a language" (NAUG:14812-14825). The two bit semantics overlap and the documents do not reconcile them; rom-image-format.md D1 records this. [MEASURED] beebjit MOS 3.20: bit 7 is load-bearing for service (rom-image-format.md Phase 0 evidence — not duplicated here).
- mkrom.py derived type bytes: 0x82 (default service), 0x02 (no entries), 0xC2 (lang+svc). **Verdict [VERIFIED 2026-12-19]:** mkrom.py keeps bits 3-0 = 2 = "6502 code other than BASIC" (NAUG+MRM agree; tools/mkrom.py:20-23, 95-96) and derives the entry bits — bit 7 (0x80) set iff a service entry, bit 6 (0x40) set iff a language entry — unless --type overrides the whole byte (tools/mkrom.py:60-63, 96-103, 205-216; the REVIEW FIX 2026-12-19 removed the old unconditional 0x82 that made `--service-entry none` emit a lying header). Derived values match the expected 0x82/0x02/0xC2; bit 6/7 semantics match NAUG §17.1.3:12738-12744 and the MRM independently (MRM P1:10326: language-entry field &0000 and "bit 6 of the ROM type flag should be clear" when the ROM is not a language). GAP 6 closed.

## 7. GAP list (verbatim from the WP1 report)

1. Page-2 eval/edit/run/escape hook vectors — undocumented in local reference set.
2. `*LANGUAGE` — absent from all docs.
3. &FD-&FE dual semantics: NAUG §17.6.2 copyright pointer vs MRM P2 Q.3 socket+error-pointer — record both.
4. ZP boundary tension (§6.6.1 vs §17.3.3 vs MRM P2 BASIC layout).
5. NAUG bit-6/bit-7 Master-gating internal conflict.
6. ~~mkrom.py type-bit derivation check incomplete~~ — CLOSED 2026-12-19: derivation verified against NAUG §17.1.3 + MRM P1:10326 (see §6 verdict).
7. B-Em ROM-scan/language-selection behaviour unverified (source located in user workspace — B-Em, stardot upstream — unread; binary/config not located; no b-em/beebjit on PATH).
8. CMOS config row "d4-7 Default language ROM number" — NAUG:16268+ table read truncated before the row.
9. *SRLOAD exact semantics cited from owner-hardware-facts §13.3, not re-verified against ARM lines this session.

Emulator inventory for WP2: beebjit binary + full source at `build/upstream/beebjit/` (source grep for "language" → only miniz hits; ROM handling is generic); `roms/mos3.20/` contains mos.rom, basic4.rom, dfs.rom, edit.rom, terminal.rom, view.rom, viewsht.rom, adfs.rom; provenance hashes in `roms/README`.

## 8. WP2 probe design (proposal)

Build a `--lang-entry` stub via mkrom.py; run under beebjit (`-rom <hex> <file>`, `-swram <hex>`, `-os` mos3.20, `-extended-roms`, `-terminal -headless`, per rom-image-format.md §4):

1. `*ROMS` shows stub name/type.
2. OSBYTE 142 (&8E), X=rom# → stub logs A (expect 1), checks &FD-&FE → copyright string.
3. OSBYTE &A4 on stub address → BRK iff bit 7 clear (NAUG:14812).
4. `*<unknown-cmd>` → service &04 reaches stub, returns A=0.
5. BRK inside stub → BRKV routed; MOS stores socket+error pointer at &00FD-&00FE; OSBYTE 186 returns ROM#.
6. Workspace probe: stub writes &0400-&07FF and ZP &00-&8F; verify BASIC/FS unaffected.
7. RAM-vs-EEPROM: same image via `-swram` vs cartridge ROM; confirm own-page writes fail read-only (0016 edge case).

Cross-check against B-Em (stardot upstream, user workspace) once built.

## 9. Suggested 0014/0016 additions

- **0014:** add WP2 results section; record the hook-vector GAP (protocol = header JMP + service calls only, per local docs); add the §4 constraint wording verbatim for user docs.
- **0016:** note that `-mrom-workspace` should default/place within the documented language workspace &0400-&07FF (minus stack) or document any deviation; note &00-&8F ZP is language-reserved and service-call &02 grants &DF0+ROM# workspace bytes.

## 10. WP2 v2 measured results (2026-12-20) — ERRATA & REFINEMENTS

Evidence: docs/hardware/wp2-verdicts-v2.md (446 lines; runs/ + meta.txt
in artifacts/wp2/, local). Original sections above preserved (frozen);
this section carries the measured corrections.

1. **&A4 bit-7 discrimination (§6, NAUG §17.6.9) — CONTRADICTED
   [MEASURED, beebjit MOS 3.20]**: identical captured streams for type
   0x42 (bit7 clear) and 0xC2 (bit7 set); the documented BRK "This is
   not a language" does NOT occur on the probed route (&A4 with X/Y =
   stub address). The stub's own terminating BRK (brkH) fired before
   the &A4 result print — a BRK from &A4 would have preceded `A4:R=`.
   Bit-7-vs-bit-6 conflict (§6/D1) remains OPEN as a documentation
   discrepancy. **B-Em cross-check verdict (2026-12-20): ROM-INTRINSIC** —
   B-Em (pin a76c365) with byte-identical MOS 3.20 (mos320.rom first
   16 KiB = 3ddd234b…) reproduces the SAME &A4 behaviour for both types
   (A4:R=3D, no "This is not a language" BRK; P1/P4 sanity probes match
   beebjit: *ROMS enumeration + service &04 routing). beebjit v2's
   finding stands; NAUG §17.6.9's documented BRK is contradicted by
   measured MOS 3.20 on the &A4 route. Evidence:
   artifacts/wp2/bem-crosscheck/ (runs/{P3a,P3b,P1,P4}/meta.txt; screen-
   dump capture path, control-char-loss caveat recorded).
2. **&FD-&FE "copyright pointer" (§1/§2, NAUG §17.6.2) — REFINED
   [MEASURED]**: context-dependent — after language entry (&8E):
   &FD-&FE = &800C (the offset-7 target, a zero byte before "(C";
   reads EMPTY); during service &04: &800E ("C" of "(C)2026 …"; reads
   "C)2026 BeebCC"). A single "pointer to the copyright message" model
   does NOT hold. GAP 3 confirmed and refined.
3. **P7b RAM-side read-back — EMULATOR LIMITATION [MEASURED]**:
   beebjit `-swram <bank>` zeroes the bank at power-on reset
   (bbc.c:1788-1794 — correct volatile-RAM emulation); `-rom N -swram N`
   loads-then-wipes → MOS sees an empty bank. RAM-vs-EEPROM write
   discrimination: ROM side PROVEN (P7a PASS — own-page write
   discarded, read-back &FF); RAM side requires *SRLOAD post-boot
   (WP3 route), not -swram.
4. **BRK never returns to CLI [MEASURED]**: CLIV `jmp ($208)` re-enters
   the BRK handler in a loop; post-BRK liveness checks are
   UNAVAILABLE via CLI resume (probe via a non-BRK route — service
   call — in WP3). Default BRKV = &B278; a language ROM must
   initialise BRKV (&202) to its own handler (TXS + JMP reset entry,
   not RTS) — brkH pattern proven (186=08, EP=6680:ERRMSG captured).
5. **Confirmed as documented [MEASURED]**: *ROMS enumeration (P1);
   service &04 unknown-*command routing + A=0 claim (P4); BRK → BRKV
   routing + OSBYTE 186 ROM# (P5 core); workspace &0400-&07FF write/
   read-back (P6a partial — RB=A55AA5); ZP &00-&8F write/read-back
   (P6b partial — RB=A5A55A; boundary outcomes inconclusive); MOS
   prints the title/language name on &8E entry (the "WP2^@" prefix);
   `*FX142,<socket>` = OSBYTE &8E equivalent.
6. **WP3 tooling rules** (from v2): probes BRK-terminate, never
   self-loop (output lost); initialise BRKV before any BRK; keep probe
   bytes far from the payload (0x9000 proven); `*FX3,5` is the
   load-bearing output-stream gate; bare-CR boot lines.
