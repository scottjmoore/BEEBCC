# Tube client memory map & application model — Acorn 6502 Second Processor (M7 WP1)

Date: 2026-12-18 · Author: researcher (Strata) · Director spot-check corrections
incorporated 2026-12-18 (items marked †).

**Scope:** M7 WP1 — the client-side memory map and Tube application model for the
BeebCC `tube-6502` target. WP2 (linker design) consumes this document; §6 is a
**labelled PROPOSAL**, not evidence.

**Status:** evidence-complete. Items needing hardware confirmation are flagged
"Yes" in §1 column 5 and collected as exact probe commands in §4. Unverified facts
live in §4/§5 only — nothing unverified has been inferred into the map.

**Owner sequencing note:** the owner's hardware is a Master 128 + PiTube Direct
(hoglet67 firmware), 6502 @ 3 MHz, 65C102 @ 4 MHz, 65C02 JIT (n24) — all
hardware-verified this project (docs/hardware/owner-hardware-facts.md). The owner
will hardware-confirm PiTube-side facts **after** the emulation-side work; §1 flags
every fact needing that confirmation.

**Evidence discipline:** every row carries a citation (source + section/page/URL/line
where available). Measured facts (ROM byte-decode, B-Em live test) are separated from
documented claims (manuals, wiki) and hypotheses (§6 PROPOSAL). Document editions:
Acorn 6502 SP User Guide (part 408000, Issue 2, March 1984) = "UG"; Service Manual
(part 0408,003, Issue 1, May 1984) = "SM"; Master Reference Manual §12 = "MRM";
New Advanced User Guide ch18 = "NAUG". Page numbers marked `~` are approximate —
pdftotext extraction does not preserve reliable page boundaries.

Original Acorn and PiTube Direct facts are kept in separate columns wherever they
differ, per the task brief (PLAN.md names the ORIGINAL Acorn configuration as the
target; both are recorded).

---

## 1. Fact table

| Item | Original Acorn 6502 SP | PiTube Direct | Citation | HW-confirm? |
|---|---|---|---|---|
| Client CPU | 6502C @ 3 MHz (12 MHz crystal ÷ divider), 64K all-RAM | 65C02/65C102/JIT modes: n1=3 MHz, n3=4 MHz, n24=JIT (also n0/n2 fast, n16/n17 LIB65C02 64K/256K Turbo); CoPro selection `*FX 151,230,N` | SM §5.1 (~p9); PiTubeDirect wiki Home, CoPro table (live-fetched 2026-12-18; not preserved in artifacts/) | Owner modes already hw-verified this project |
| Client Tube OS | 2K boot ROM ("6502 BR") copied at power-up/BREAK to RAM &F800–&FFFF | Same ROMs shipped as C arrays in `tuberom_6502.c`: v1.10 ext/intern, v1.12 JGH, v1.20 ext/intern (all 2048 B, reset vector @&FFFC→&F800) | SM §3.2, §5.2; `artifacts/m7-tube/pitubedirect/tuberom_6502.c` (disassembly-verified via `artifacts/m7-tube/dis6502.py`) | Banner/PAGE probes needed (§4) |
| Client Tube registers | &FEF8–&FEFF (R1STATUS/R1DATA/R2STATUS/R2DATA/R3DATA/R4DATA); "The Tube can be put anywhere" in the parasite map — &FEF8–&FEFF is the Acorn example | Same (&FEF8–&FEFF referenced throughout the client ROM code) | MRM §12 "Register Addresses" (~p113; MRM text lines 4775–4778); ROM code refs $FEF8–$FEFB | No |
| Tube hardware read-sensitivity | &FEF8–&FEFF is 'read sensitive' — reading it can crash the system; indexed instructions based in this area also fault (e.g. `LDA &FEF8,Y` with Y=&FE touches both zero page and the Tube) | Same risk applies | UG ch9 warning (ug.txt lines 641–651, verbatim quoted above) | No |
| Language ROM on client | Rightmost host sideways ROM copied across the Tube: std BASIC→&8000–&BFFF; Hi-BASIC→&B800–&F7FF | PiTube loads the client language similarly (mechanism per MRM R4 protocol) | SM §3.3; MRM §12 startup protocol | **Yes** |
| PAGE / OSHWM | PAGE=&0800 always ("Unless you specify otherwise, PAGE will always be at &800"); client map shows OSHWM=&0800 | Owner note PAGE=&800 — consistent with Acorn; PiTube confirmation pending | UG ch5; NAUG §18.7 fig (~p337); owner-hardware-facts.md | **Yes — owner probe** |
| HIMEM | &8000 std BASIC / &B800 Hi-BASIC; &C000–&F800 (14K) assembly/data with std BASIC; 44K with Hi-BASIC | Same MOS logic | UG ch5–6; SM §3.3 | **Yes** |
| Zero page / low pages | "Zero page to page eight are used as follows: Page 0 to &EE is available; Page 1 = stack; Page 2 = OS indirections and user memory; Page 3 = error messages; Page 4–7 are available to the user, although not in BASIC; Page 8–&F7 available to the user" | Same (client MOS identical design) | UG ch10, ug.txt lines 674–680 (verbatim); corroborated by rendered page `artifacts/m7-tube/ugch10b-32.png` ("Pages 8–&F7 are available to the user") and NAUG §18.7 | No |
| Page-2 vectors | MOS uses page-2 indirections; ROM shows JMP($0210–$021C) indirect targets | Same | ROM disasm (vector table at &FC00+ region; `artifacts/m7-tube/dis6502.py`) | No |
| OSBYTE &82/&83/&84 | "&82 always returns 00 in X and 00 in Y. &83 always returns 00 in X and 08 in Y. &84 always gives the execution address of the currently running program; eg &8000 for standard BASIC and &B800 for Hi-BASIC." Also: low OSBYTEs (0–127) return only X | Same — **ROM-level confirmed**: `LDX#0/LDY#0/RTS` and `LDX#0/LDY#8/RTS` at the &82/&83 handlers | UG ch10, ug.txt lines 667–673 (verbatim); ROM disasm of `tuberom_6502.c` | No |
| OSBYTE &EA (Tube presence) | X=&FF present / 0 absent, via &FFF4 indirected through &20A | Same | NAUG §18.9; MRM §12 | No |
| OSWORD 5/6 (I/O-processor memory read/write) | Via &FFF1 indirected through &20C, 5-byte param block; XY+2=&FE, XY+3=&FF reads sideways RAM | Same | NAUG §18.9; UG ch9 BASIC example (ug.txt ~620–650: `OSWORD=&FFF1`, FNREADIO/PROCWRITEIO) | No |
| Tube claim/release protocol | MOS entry &0406; claim=&C0+6-bit caller ID, relinquish=&80+ID; caller IDs &0 cassette, &1 disc, &2/&3 Econet; further IDs: TFS=5, VFS=7, SRM=8, Z80=9, &F independent manufacturer | Same host-side protocol | NAUG §18.8; MRM §12 (identity table + claim/release sequences) | No |
| Startup protocol | OSWRCH banner + 0 byte via R1DATA; wait for data in R2DATA; byte=&80 → execute from R4 type-4 transfer address; host operates the Tube by polling, not interrupts | PiTube prints "Raspberry Pi Direct 65C02 (65tube) Client"-class banners | MRM §12 startup protocol (verbatim sequence); PiTubeDirect wiki (live-fetched; not in artifacts/) | **Yes** |
| Startup banner — ORIGINAL † | **"Acorn TUBE 6502 64K"** — the documented startup message on the extern (6502) SP | The extern ROM arrays print the same banner (data bytes, not merely documented) | UG ug.txt line 264 (startup message block) and line 272 ("If Acorn TUBE 6502 64K does not appear on your screen, first check that the DNFS ROM is…"); ROM data bytes verified by `dis6502.py` string scan of extern 1.10/1.20 | **Yes** (banner probe distinguishes variants) |
| ROM identity / version strings † | UG documents only the extern banner; the intern ROMs print "Acorn TUBE 65C102 Co-Processor" | `tuberom_6502.c` **source comments** label the arrays: "Acorn External 65C02 Second Processor (Version 1.10)" (line 1), "(Version 1.20)" (line 431); "Acorn Internal 65C102 Second Processor (Version 1.10)" (line 145), "(Version 1.20)" (line 572); "JGH's updated 6502 Tube ROM (Version 1.12)" (line 289). **Decoded ROM data strings** (byte-level, two independent scans): "Acorn TUBE 6502 64K", "Acorn TUBE 65C102 Co-Processor", "6502 TUBE 1.10", "6502 TUBE 1.20", "65C102 TUBE 1.10", "65C102 TUBE 1.12", "65C102 TUBE 1.20", plus "Escape", "This is not a language", "I cannot run this code", and (JGH 1.12 only) "This is not 6502 code" | `artifacts/m7-tube/pitubedirect/tuberom_6502.c` (comment lines cited above + byte decode via `artifacts/m7-tube/dis6502.py`); see discrepancy D6 for the string-set tension | **Yes** (banner probe) |
| Host-side with Tube active | Fonts fully exploded → host OSHWM &600 higher (e.g. &1F00 on BBC B with DFS only; read via OSBYTE &B4 — programs must interrogate, never assume a fixed OSHWM); host Tube software occupies what would be language workspace; DNFS copies Tube software down to host pages 4–7 (&400–&7FF) | Same (Master 128 host) | NAUG §18.7 (~p336); SM (DNFS 1K ROM copies Tube software to host language workspace pages 4–7) | No |
| 32-bit addressing | &FFFF0000–&FFFFFFFF = I/O processor top 64K; rest of the 4G space = 2nd processor; `*RUN` loads to SP (FF prefix = I/O processor); saving/loading from SP shows 00-prefixed addresses vs FF-prefixed on host | Same | NAUG §18.1; UG ch9 (ug.txt lines 593–625: `*INF0` address-prefix behaviour) | No |
| Interrupts / OS calls | Host-device interrupts are NOT serviceable by the SP; no OS calls are allowed inside event routines on the SP | Same | UG ch10, ug.txt lines 664–666 and 684+ (verbatim) | No |

PiTubeDirect-specific ROM modification † (discrepancy D2): PiTubeDirect's `tuberom_6502.c`
Note 1 records a byte change at **&F818: F0→E0** for compatibility with the bank-switch
hardware using locations &FEE0–&FEE7 (code `f817: LDX #E0 / LDA FDFF,X / STA FDFF,X /
DEX / BNE`), plus Note 2 pointing to JGH's later bugfix versions. Any BeebCC assumption
of bit-identical Acorn ROM behaviour must exclude this.

---

## 2. Sources used (incl. dead ends)

**Used (in artifacts/ unless noted):**

1. **Acorn 6502 SP User Guide** (part 408000, Issue 2, March 1984) — primary
   original-Acorn source. Full text `artifacts/m7-tube/ug.txt`; PDF
   `artifacts/m7-tube/6502sp-ug.pdf`. Fully read. Figure 2 (client memory map) rendered
   `artifacts/m7-tube/ugfig-19.png`/`ugfig-20.png` (PDF pp 19–20) — matches NAUG §18.7
   exactly. Ch10 zero-page page rendered `artifacts/m7-tube/ugch10b-32.png`.
2. **Acorn 6502 SP Service Manual** (part 0408,003, Issue 1, May 1984) — full text
   `artifacts/m7-tube/sm.txt`; PDF `artifacts/m7-tube/6502sp-sm.pdf`. TOS boot ROM →
   &F800–&FFFF; DNFS 1K ROM behaviour; 3 MHz 6502C.
3. **Master Reference Manual** §12 dual-processor systems (text lines ~4099–4830) +
   Part 1 host-side OSBYTE &82/&83 (~lines 3140–3230) — `references/Master_Reference_Manual.txt`,
   `references/Master_Reference_Manual_Part_1.txt`. Tube register table (lines 4775–4778),
   startup protocol, identity codes, 16 Tube protocol sequences.
4. **New Advanced User Guide** ch18 (text lines ~14857–16000) —
   `references/New_Advanced_User_Guide.txt`. §18.1 32-bit addressing; §18.2 OS calls
   identical from 2nd processor; §18.7 host AND client memory maps; §18.8 Tube protocol;
   §18.9 OSBYTE &EA / OSWORD &05/&06 call paths.
5. **PiTubeDirect** (hoglet67/PiTubeDirect, branch `master`, tree sha a524731f…) —
   13 source files pulled to `artifacts/m7-tube/pitubedirect/`: `tuberom_6502.c/.h`,
   `tube-defs.h`, `tube-env.h`, `tube-client.c/.h`, `tube-lib.c`, `copro-defs.c/.h`,
   `copro-65tube.c`, `copro-65tubejit.c`, `lib6502.c`, `tuberom_6502_turbo.c`.
6. **stardot/b-em** — local repo/binary `/home/scottmoore/Workspace/github/stardot/b-em`
   (`b-em` binary; `src/model.c` tube_defaults[]; `README` lines 369/405 `-tx` flag;
   `roms/tube/` ROM inventory). Upstream README quotes recorded in §7.
7. **Scratch tooling:** `artifacts/m7-tube/dis6502.py` — minimal 6502 disassembler +
   C-array ROM parser (written because no 6502 tooling was available; see dead ends).

**Live-fetched, NOT preserved in artifacts/ (documented claims — re-fetch from upstream):**

- PiTubeDirect wiki Home / "Using (or testing) each CoPro core" / "Under the hood":
  CoPro table and `*FX 151,230,N` mode numbers; client banner "Raspberry Pi Direct
  65C02 (65tube) Client"; host interface 2 MHz, nTUBE ~100 ns into bus cycle, FIQ
  handler latency 80–120 ns (Pi Zero) / 100–120 ns (Pi 3); 65tube core ~9 KB;
  Pi Zero emulates a 6502 SP "at 274 MHz".
- stardot/b-em upstream README (tube emulation quotes) — the local repo copy exists,
  so these are locally re-resolvable.

**Dead ends (recorded, not dropped):**

- PiTubeDirect README/wiki on branch `main` → 404; default branch is `master`.
- MRM Part 2 grep for &82/&83 hit the TERMINAL chapter (irrelevant context).
- `pdftotext` misses UG Figures 1–2 (graphics) — solved with `pdftoppm -png -r 150`.
- First ch10 page render captured ch9 instead (correct renders: PDF pp 31–32 →
  `ugch10b-31.png`/`ugch10b-32.png`).
- `capstone`, `6502ex`, `6502dis`, `dasm`, 6502 objdump support: all unavailable →
  wrote `dis6502.py` instead. Two bugs fixed during development (operand slice
  off-by-one; f-string paren). Decode is reliable for the boot region but drifts past
  ~&F843 in extern 1.10 (data/code alignment) — treat deep disassembly as indicative,
  not authoritative.
- `pypdf` not installed (PDF work done via pdftotext/pdftoppm).

**Citations that could not be resolved to an exact page from artifacts:** SM §5.1
(~p9), MRM §12 register table (~p113), NAUG §18.7 figures (~p336–337). All are marked
`~` in §1; text-line citations are exact where given.

---

## 3. Discrepancies — original Acorn vs PiTube Direct (all retained)

- **D1 — MOS 2K copy vs Tube hardware window.** SM says the 2K ROM is copied to
  &F800–&FFFF, but the Tube registers occupy &FEF8–&FEFF inside that range. How the
  original hardware resolves the overlap (skip vs hardware-decode-wins) is NOT
  documented in the extracted text. Open.
- **D2 — PiTubeDirect is not bit-identical.** &F818 F0→E0 patch + &FEE0–FEE7
  bank-switch usage (`tuberom_6502.c` Note 1). Any assumption of Acorn-identical ROM
  behaviour must exclude this. †
- **D3 — Banner coverage.** UG documents only the extern banner ("Acorn TUBE 6502
  64K"); the intern ROMs print "Acorn TUBE 65C102 Co-Processor". Which ROM variant
  PiTube loads for each CoPro mode (n1/n3/n24) is not yet traced in the copro code.
  Open. †
- **D4 — Tube location is a designer's choice.** MRM: "The Tube can be put anywhere"
  in the parasite map — &FEF8–&FEFF is the Acorn example only. A third-party client
  could differ (not our target, but recorded).
- **D5 — JGH v1.12 guard string.** The JGH 1.12 ROM adds "This is not 6502 code"
  (verified in data) — a behaviour difference vs Acorn 1.10/1.20, undocumented. Open.
- **D6 † — Banner/version string-set tension (director spot-check, 2026-12-18).** The
  director's correction stated the "6502 TUBE 1.10/1.20" / "65C102 TUBE …" strings
  "were not found in the file" and directed use of "Acorn External/Internal … Second
  Processor (Version …)". Artifact verification finds BOTH string sets in
  `tuberom_6502.c`: the director's strings exist as C **source comments** (lines 1,
  145, 289, 431, 572 — ROM-provenance labels), while "Acorn TUBE 6502 64K", "Acorn
  TUBE 65C102 Co-Processor", "6502 TUBE 1.10/1.20", "65C102 TUBE 1.10/1.12/1.20"
  exist as **decoded ROM data** (two independent scans: `dis6502.py` array parse and a
  direct hex-run scan). Likely cause of the miss: plain-text grep cannot see strings
  encoded inside `0x` byte arrays. Both sets are recorded in §1 with provenance; this
  entry is retained for director adjudication rather than silently resolved.

---

## 4. Open questions + owner hardware probe commands

**Open:**

- (a) Exact boot-copy semantics of the &F800 loop set — the first loop
  `LDX #00 / LDA $FF00,X / STA $FF00,X / DEX / BNE` is a self-addressing pattern whose
  purpose is unresolved from disassembly alone.
- (b) Which `tuberom_6502` variant PiTube loads for each CoPro mode (n1/n3/n24) —
  not yet traced in copro code (see D3).
- (c) PiTube client PAGE/HIMEM/OSHWM values — to be confirmed by owner probes below.
- (d) ~~B-Em local 6502-Tube ROM presence + boot test~~ — **RESOLVED
  2026-12-18 (emulator agent, final; supersedes the director's earlier
  live-test note)**: AVAILABLE, execution-verifiable headlessly — NOT
  UNAVAILABLE. The earlier null result was a harness defect: `-tx`
  never enables a tube in b-em fb059ce (src/main.c:277 numeric-only
  parse + src/model.c:264-266 `model_check` clobber) — the prior
  "boot no-crash" runs were TUBE-LESS host boots. Working route:
  config `tube=6` (isolated HOME), cwd=clone root, `DISPLAY=:1`
  (SDL_VIDEODRIVER ignored in fb059ce). Decisive runB
  (artifacts/m7-tube/bem/VERDICT.md + runB.stdout, md5
  86236ce57a6f6a65d61e08fb95b2e228): tube debugger traps at
  **PC=&F800** (6502Tube.rom reset vector, tuberom[0x7FC..0x7FD]=
  `00 f8`), disasm/256-byte dump match the ROM byte-for-byte, step-10
  advances PC to &F805 (A=D9 X=FE) — **ROM loaded AND executing**;
  banner "Acorn TUBE 6502 64K" visible at &F863 (cross-validates the
  §1 banner row / ug.txt:264 and the D6 data-vs-comment split); clean
  rc=0. Boot-copy now partly visible in the dump: page-2 vector copy
  `LDX #36 / LDA FF80,X / STA 0200,X` (&FF80-&FFB6 -> &0200-&0236,
  corroborating the &0210-&021C vector observation); the &FF00,X
  self-address loop remains open (item (a)). Cosmetic anomaly: no
  tube-ROM-load log line despite the load working — recorded,
  non-blocking. Scope: execution-verifiable headlessly; hardware
  confirmation remains authoritative for M7 exit.
- (e) ~~`*INF0` vs `*INFO` spelling~~ — **RESOLVED 2026-12-18 (owner
  hardware)**: `*INFO` is the correct command — owner ran `*INFO
  MANDEL7` on the Master 128 + Tube, which displayed the file info
  (load/exec/length/start-sector). The UG's `*INF0` (ug.txt lines
  593, 624-625) is a typo/OCR artefact; `*INFO` (ug.txt line 596) is
  right. Also the owner's diagnostic idiom for file length (vs *CAT).

**Owner hardware probe commands** (Master 128 + PiTube Direct; run AFTER
emulation-side work, per owner sequencing):

1. Host, select CoPro modes and record the SP banner after each BREAK:
   - `*FX151,230,1` (65C02 3 MHz) → BREAK → record banner
   - `*FX151,230,3` (65C102 4 MHz) → BREAK → record banner
   - `*FX151,230,24` (65C02 JIT) → BREAK → record banner
   Expected original-class banner: "Acorn TUBE 6502 64K" (ug.txt:264); PiTube-class
   banner: "Raspberry Pi Direct 65C02 (65tube) Client"-class (wiki claim — verify).
2. Host: `*INFO` (UG ch9 — displays addresses; note FF vs 00 prefixes per ug.txt:593–625).
3. Enter SP language: `*GO 8000`; back to `*`: `*GO F800`; reload language: `*FRED`
   or `*BASIC`.
4. On the SP (std BASIC), OSBYTE probes via the UG-documented BASIC idiom
   (`A%=&84: CALL &FFF4` style, cf. UG ch9 OSWORD example at ug.txt ~630–650):
   - &82 → expect X=00, Y=00
   - &83 → expect X=00, Y=&08 (corroborates OSHWM=&0800)
   - &84 → expect execution address &8000 (std BASIC) / &B800 (Hi-BASIC)
   - &B4 → host OSHWM (expect &600 higher than no-Tube baseline, e.g. &1F00 class)
   - &EA → expect X=&FF (Tube present)
5. On the SP: confirm `PRINT ~PAGE` = &800 and `PRINT ~HIMEM` = &8000 (std BASIC) /
   &B800 (Hi-BASIC).

---

## 5. Proposed disjoint linker regions — **PROPOSAL for WP2, NOT evidence**

Derived from §1 facts (zero-page list, language ROM placement, MOS window); the
region choices below are a design proposal for WP2, not documented Acorn behaviour:

| Region | Use | Basis |
|---|---|---|
| &0000–&00EE | User-available low memory | UG ch10 "Page 0 to &EE is available" |
| &0100–&01FF | Stack (page 1) | UG ch10 "Page 1 = stack" |
| &0200–&02FF | Page 2: OS indirections — **avoid observed vectors &0210–&021C** | UG ch10; ROM disasm |
| &0300–&03FF | Error messages (page 3) | UG ch10 |
| &0400–&07FF | Language workspace (pages 4–7) — usable when no language running | UG ch10; NAUG §18.7 |
| &0800–&7FFF | User program/data (PAGE=OSHWM=&0800) | UG ch5; NAUG §18.7 |
| &8000–&BFFF | Language ROM reserved (std BASIC) | SM §3.3; UG Fig 2 |
| &C000–&F7FF | Free with std BASIC (14K assembly/data workspace) | UG ch5–6; UG Fig 2 |
| &F800–&FDFF | Tube MOS reserved | SM §3.2/§5.2 |
| &FEF8–&FEFF | Tube hardware — NEVER touch (read-sensitive) | UG ch9 warning |

BeebCC bare-metal option (WP2 to decide): code at &8000+, data above it, stack
top-down below &F800. Hi-BASIC variant shifts the free window to &C000–&F7FF→
(&B800–&F7FF free, 44K) — WP2 must pick one language configuration or make it a flag.

---

## 6. Emulator verdict

- **beebjit: UNAVAILABLE for Tube.** Tube is not emulated (established earlier in the
  project; recorded explicitly per task brief).
- **B-Em: SUPPORTS Tube (boot-verified), with an explicit limitation.** †
  - Upstream README: "Emulates the external and internal 6502 tube processors with the
    correct ROMs and speeds"; tubes include 6502/65816/Z80/32016; "Debug Tube"
    debugger; savestate works for tube processors (except 32016).
  - Tube selection flag is `-tx "<name>"` (README lines 369/405: "-tx - enable tube,
    where x is:"), NOT `-t0/-t6` as earlier notes recorded. Tube names come from
    `tube_defaults[]` (`src/model.c:95–104`): **"6502 External"** (bootrom
    `6502Tube`, speed multiplier 3), **"6502 Internal"** (`6502Intern`, 4),
    **"6502 Turbo"** (`6502Turbo`, 4). Struct fields: `{name, cpu, rom_size,
    bootrom, speed_multiplier}` — the 6502 entries carry rom_size 0x0800 (2K).
  - Local ROMs present: `/home/scottmoore/Workspace/github/stardot/b-em/roms/tube/`
    contains `6502Tube.rom`, `6502Intern.rom`, `6502Turbo.rom` (2048 B each; verified
    by directory listing 2026-12-18). **ROM presence: CLOSED.**
  - Director live test 2026-12-18:
    `SDL_VIDEODRIVER=dummy ./b-em -tx "6502 External" -disc test.ssd -autoboot`
    → boots WITHOUT crash (rc=0). **Boot test: PASS (no crash).** Limitation: the
    dummy video driver yields NO stdout banner/execution evidence, so headless
    execution capture is **UNestablished** — a stdout-capturing run is still open
    (§4 item (d) placeholder).
  - Local binary: `/home/scottmoore/Workspace/github/stardot/b-em/b-em`.
  - Verdict: **SUPPORTS (boot-verified); hardware confirmation authoritative.**
    Note B-Em's 6502 tube defaults use the Acorn-class ROMs (2K, 3–4 speed
    multipliers), which pairs naturally with the original-Acorn map in §1.

---

## 7. Handoff notes for the director

- ~~Nothing under `docs/decisions/` was written~~ — **0006 written**
  (WP2 region choice; PROPOSED, hw-confirm pending). Next free: 0007.
- WP2 landed (decision 0006 + docs/m7-plan.md): §5 proposal adopted as
  the working map (code &C000 0x3000, stack top &F800). Remaining
  waits from the original note: owner hardware probes (§4) at M7
  completion; ~~stdout-capturing B-Em tube boot~~ RESOLVED (§4(d)).
- All scratch material is under `artifacts/m7-tube/` (PDFs, extracted text, rendered
  figures, `dis6502.py`, `pitubedirect/` sources, `wp3/` ROM scans,
  `bem/` tube-evidence runs + VERDICT.md). No source trees, PLAN.md,
  AGENTS.md, or `docs/decisions/` were touched.