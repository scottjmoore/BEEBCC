# 16KB paged ROM image format — §13.3 Phase 0 evidence

Compiled 2026-12-19 (researcher evidence + director transcription after
step-budget ceiling; director spot-verified the NAUG §17.1 header table
(lines 12665-12685) and MRM Part 1 "ROM header information" (lines
10277-10300) anchors byte-for-byte against the citations below).
Evidence discipline (§14): every fact cited file:line; tags [DOC]
documented / [GAP] not found / [Q-OWNER] needs owner configuration.
Sources: references/New_Advanced_User_Guide.txt (NAUG),
references/Master_Reference_Manual_Part_1.txt (MRM P1),
references/Master_Reference_Manual_Part_2.txt (MRM P2),
references/Master_Reference_Manual.txt (ARM, Watford), beebjit/B-Em
sources (read-only), lib/src/bbc-sideways.c (measured repo facts).

## 1. Paged ROM image format (16KB, &8000–&BFFF)

- Size/mapping [DOC]: paged ROMs occupy &8000–&BFFF when selected —
  MRM P1:10277-10278; NAUG:6902. Emulator constants agree: beebjit
  `bbc.h:18,22` (`k_bbc_rom_size = 0x4000`, `k_bbc_num_roms = 16`);
  B-Em `mem.h:7-8` (`ROM_SIZE (16*1024)`, `ROM_NSLOT 16`).
- Header layout [DOC] (NAUG §17.1 table, lines 12667-12680; MRM P1
  10277-10322 corroborates):

  | Offset | Size | Field |
  |---|---|---|
  | 0 | 3 | language entry — 3-byte JMP (&4C + lo/hi), or three zeros for non-language ROMs |
  | 3 | 3 | service entry — 3-byte JMP |
  | 6 | 1 | ROM type flag — **bit 7 = has a service entry ("All ROMs should have this bit set", NAUG §17.1.3:12745-12746); bit 6 = is a language (§17.1.3:12738-12744); bits 3-0 = processor type (2 = 6502 code) — see D1.** MEASURED (beebjit MOS 3.20, 2026-12-19): MOS never offers user commands to a ROM whose bit 7 is clear — `*<cmd>` returns "Bad command" (service entry not entered); bit 7 set → the same image works. A BeebCC ROM always has a service entry, so type = 0x82 (bit7 \| 2). |
  | 7 | 1 | copyright-string offset (= 10 + t + v) |
  | 8 | 1 | version number (binary) |
  | 9 | [t] | title string (NUL-terminated; shown by *ROMS / language selection) |
  | 10+t | [v] | optional version string (NUL-terminated) |
  | 11+t+v | [c] | copyright string, must start "(C" (&28 &43) — NAUG/MRM P1:10296-10300 |
  | 12+t+v+c | 4 | **2nd-processor relocation address** (NAUG §17.1.9) |
  | 16+t+v+c | … | rest of ROM: code and data |

- Real-world confirmation [DOC]: NAUG §17.4.2 service-ROM example
  (13644-13720) assembles exactly this: `EQUB 0 ×3` (null language
  entry), `JMP service`, `EQUB &82` (type byte), `EQUB (copyr-romstrt)`,
  `EQUB 0`, title `EQUB &A "BUFFER"`.
- **No checksum/status byte in the paged-ROM header** [GAP → correction]:
  neither NAUG nor MRM documents one — the "status/checksum bytes"
  phrasing (owner brief / PLAN §13.3 original) is UNSUPPORTED and was
  corrected in PLAN §13.3 on 2026-12-19. CRC exists only in the **ROM
  filing-system data format** (NAUG 14336-14369: header CRC at 19+n,
  data CRC at 21+n+m, last-block marker &2B; MRM P1 RFS appendix I
  12600-12640). Closest "status" concept: OSBYTE &A4 (NAUG ~14810)
  checks the copyright string at offset 7 + processor-type byte at 6;
  bit 7 clear → BRK "This is not a language".
- EPROM [DOC]: 16K needs a 27128 (16K×8) — NAUG 12833-12837; blank
  EPROM = all &FF — NAUG 12828.

## 2. Selection / banking mechanics

- Hardware latch ROMSEL &FE30: bits 3-0 select 1 of 16 paged ROMs;
  bit 7 = private RAM (Master) / 12K mode (B+, via *FX142,128) — NAUG
  §12.3, 6890-6920. Direct writes discouraged; **MOS owns selection**
  [DOC].
- MOS routes [DOC]: OSBYTE 142 (&8E) enters a language ROM by socket
  number (*FX142) — MRM P1:3324; OSBYTE 252 (&FC) reads/writes the
  current language ROM — MRM P1:5059; *ROMS lists sockets — MRM
  P1:1220; *UNPLUG ignores a ROM.
- Master socket map [DOC] (NAUG §17.2.3, 12944-13000; MRM P1
  9128-9175): 15 = MOS extras/cassette FS, 14 = VIEW, 13 = ADFS,
  12 = BASIC, 11 = EDIT, 10 = Viewsheet, 9 = DFS, **8 = vacant 16K
  socket (IC27)**, 7-4 = four 16K sideways RAM banks (IC41/IC37 32K
  sockets), 3-0 = cartridge. Permanent ROM in IC41/IC37 precludes
  sideways RAM.
- Service-call protocol [DOC]: MOS pages ROMs highest-number-first,
  enters the service entry with A = reason code (&00-&0B per MRM P1
  10354-10444), X = ROM number, Y = parameter; ROM returns RTS,
  clears A to claim.

## 3. Language-ROM contract (Phase 3 scoping)

- Init [DOC] (NAUG §17.3.1, 13048-13057): entered via the language
  entry with A=&01, **JMP (no return)**; stack must be reinitialised;
  carry clear = BREAK reset; type checkable via OSBYTE &FD.
- Workspace [DOC] (NAUG 13112-13128): pages &400-&7FF plus zero page
  &00-&8F; **service code must NOT use these** (runs in the I/O
  processor).
- Error handling [DOC] (MRM P2 ~8820-8860): language initialises BRKV;
  MOS stores the active ROM socket + error pointer at &00FD-&00FE;
  the language JMPs to its error block in its own ROM. OSBYTE 186
  (&BA) = ROM number active at last BRK; OSBYTE 187 (&BB) = BASIC ROM
  socket (MRM P1 ~3870-3900).

## 4. Emulator load + run

- **beebjit v0.9.8** (commit 0921eda; docs/hardware/beebjit-aslr.md:85)
  [DOC]: `-rom <hex> <f>` loads a 16K ROM file into a bank (main.c:167,
  help 355); `-swram <hex>` marks a bank as sideways RAM (main.c:245,
  help 354; `-swram 4` in EXILE example 3); `-os` sets the OS ROM;
  `-extended-roms` disables slot aliasing (line 318); headless via
  `-terminal -headless` (EXAMPLES ex. 4). `roms/README` records
  provenance + sha256 (os12.rom, basic.rom, DFS ROMs). NOTE:
  `make_test_rom.c` builds a 16K ROM with vectors at 0x3FFA-0x3FFD —
  a test-ROM generator, **not** a paged-ROM image builder with header.
- **B-Em** [DOC, config-file route only]: `mem.c:130 mem_loadrom
  (slot,name,path,use_name)`, `cfg_load_rom`; `b-em.cfg` model_10 =
  Master 128: `os=mos320`, `romsetup=master`, `rom08=vdfs` (lines
  152-165); `mem_romsetup_master` mem.c:290; ROMSEL emulation 6502.c:473
  (`case 0xFE30`), `page_rom` line 599. 50 ROMs hashed in
  docs/hardware/m0-inventory.md §6.2. **No `-rom` CLI flag found in
  main.c** — config-file route only [observation].
- **beebasm 1.10** [GAP]: no ROM-image output — `--help` shows only
  disc-image options; source grep found no ROM-image code
  (beebasm — stardot upstream, user workspace).

## 5. Deployment targets

- **Sideways RAM (documented recipe)** [DOC] (MRM P1 G.7 ~11560):
  `*SRLOAD <object> 8000 <rom id> [Q]` — "ROM images so loaded will
  not be initialised until a hard break (CTRL+BREAK)". Also *SRROM/
  *SRDATA (allocation mode), *SRREAD/*SRWRITE/*SRSAVE; rom ids 4-7 =
  W/X/Y/Z; absolute (&8000-&BFFF) vs pseudo (&0-&FFBF) addressing
  (11437-11660). SRAM commands live in DFS ROM 9 — unavailable if
  *UNPLUGged.
- **Measured repo constraint (reconcile with the recipe)** [DOC —
  measured, not documented]: `lib/src/bbc-sideways.c` — the M5 API
  uses OSWORD &42 **pseudo mode only** (absolute reads rejected in DFS
  SRAM 1.04, measured v5/v6/v8/v12); pseudo window bound to bank 4
  (v13); conservative window [0x0010, 0x3F40) skipping the 16-byte
  ROM-header region. The *SRLOAD recipe and the OSWORD &42 pseudo-mode
  constraint are two routes to the same banks — Phase 1 must pick per
  use case (and note: the 16-byte header skip matches the §1 header
  layout).
- **EEPROM** [Q-OWNER]: image-level only per owner directive; no
  programmer documented.
- Extended vectors to sideways ROM/RAM [DOC] (ARM ~3546-3620): OSBYTE
  168, evs start, 3-byte entries (entry lo, hi, ROM slot number),
  vector at &FF00+(vector-&0200)*3/2.

## 6. Discrepancy D1 (recorded, not dropped)

ROM type flag bits 3-0 [DOC conflict]: NAUG:12715-12722 says value 1 =
"6502 Turbo code", 1101 = "ARM code"; MRM P1:13014/13022 says both are
"Reserved". Bit 4: NAUG = Electron firm keys; MRM = "not used".
Resolution path: owner hardware probe (read back a known type byte) —
non-blocking for Phase 1 (a 6502-code ROM uses value 2, agreed by both).

Bit 6 vs bit 7 "language" [NAUG-internal conflict, recorded 2026-12-19]:
§17.1.3:12738-12744 says **bit 6** = is-a-language (clear → not a
language, no language entry on Master); but §17.6.9 OSBYTE &A4
("Check for 6502 code", ~14810) BRKs "This is not a language" when
**bit 7** is clear. The two NAUG sections disagree on which bit marks a
language. MEASURED resolution (beebjit MOS 3.20): **bit 7** is the
load-bearing bit for a service ROM — MOS never offers user commands
(`*<cmd>`) to a ROM with bit 7 clear ("Bad command"); bit 7 set → the
service entry runs. §17.1.3:12745-12746 ("bit 7 = has a service entry;
All ROMs should have this bit set") + the measurement govern the P1
service-ROM build (type 0x82); the &A4 bit-7 language check is noted,
not resolved (owner hardware probe would settle it).

## 7. Reference-identity facts

- `artifacts/m7-tube/ug.txt` = **6502 Second Processor User Guide**
  (part 408000, issue 2, Mar 1984), NOT the BBC Micro User Guide →
  BBC Micro User Guide ch11 (sideways ROMs) genuinely absent from
  references/ [GAP].
- MRM Part 1 = "Reference Manual Part One, Master Series" (part
  0443,001, issue 1 Mar 1986, 2nd revision Mar 2023); MRM Part 2 =
  part 0443,002; Master_Reference_Manual.txt = "Advanced Reference
  Manual for the BBC Master 128" (Watford Electronics); NAUG = "The
  New Advanced User Guide" (Holmes & Dickens).

## 8. [Q-OWNER] list — RESOLVED 2026-12-19 (owner banking config)

Owner supplied the banking layout (owner-hardware-facts.md
"§13.3 ROM / banking configuration"):

1. **RESOLVED** — banks: **4 sideways RAM (4-7)** + **4 banked ROM via
   2 cartridge slots (0-3)** = 8 addressable banks. P1 deployment =
   **sideways RAM via *SRLOAD** (`*SRLOAD <file> 8000 <rom-id>`,
   rom-id 4-7). The image is **bank-agnostic** (bank chosen at build
   / run time — owner requirement).
2. **PARTIALLY RESOLVED** — deployment route = *SRLOAD/sideways RAM
   (P1). EPROM burning = image-level only (owner tooling); programmer
   availability moot for P1.
3. **OPEN** — Phase 3 language-ROM-in-C scope (separate scoping per
   PLAN §13.3; not a P1 blocker).

Addressing: *SRLOAD recipe = **absolute** (&8000-&BFFF) — P1 target.
The bbc-sideways.c OSWORD &42 pseudo-mode API (bank 4 window) is a
separate route, not the P1 path.

## 9. Gaps (explicit)

- No checksum/status byte in the paged-ROM header (PLAN §13.3
  corrected 2026-12-19 — the concept was unsupported; OSBYTE &A4 +
  RFS data CRC are the real mechanisms).
- beebasm: no ROM-image output (GAP).
- BBC Micro User Guide ch11 absent from references/ (GAP).
- B-Em exact config-key syntax detail (`rom08=` vs `[rom_nn]`
  sections) — not confirmed beyond the cited b-em.cfg lines.