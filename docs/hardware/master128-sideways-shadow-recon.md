# Master 128 Sideways RAM + Shadow Screen Recon (M5-RECON)

Date: 2026-12-17. HEAD e1fca6e. Author: researcher subagent (M5-RECON brief
`/tmp/opencode/beebcc-check/m5-recon-brief.md`); sections 1-7 INTEGRATED BY
THE DIRECTOR from the session's cited evidence after the session hit its
step budget with the sections unwritten (text report preserved:
`/tmp/opencode/beebcc-check/m5-recon-report-text-only-20261217.txt`).
Design authority: `docs/m5-plan.md` D4/D5; PLAN.md §8 M5 notes 1–6 (§14 register).

Evidence classes: **[D]** documented claim (citation given), **[S]** source
fact (code citation), **[H]** hypothesis (needs runtime measurement),
**[F]** locally measured fact. DOCUMENTED vs HYPOTHESIS kept strictly apart;
nothing in §"open questions" is treated as fact.

## Sources (with naming caveats)

| Source | Path | Identity | Caveat |
|---|---|---|---|
| Watford ARM | `references/Master_Reference_Manual.txt` (504,452 B, sha256 4cdc5e0b…, m0-inventory §6.3) | *Advanced* Reference Manual for the BBC Master, Watford Electronics, ISBN 0 948663 05 7, ©1988 | File is named "Master_Reference_Manual" but IS the Watford ARM — not the retrosix "Master Reference Manual, Part 1" (m0-inventory §6.3/§9.11). Citations below say "ARM:" with line numbers into this file. |
| MRM Part 1 | `references/Master_Reference_Manual_Part_1.txt` (673,449 B, 400 pp, pdftotext -layout from owner-provided PDF 2026-12-17) | **Master Reference Manual, Part 1** (retrosix) — the manual PLAN:310 cites for sideways RAM addressing / OSBYTE 68-69 / shadow. GITIGNORED (copyrighted). | Was NOT in local references/ until owner supplied it 2026-12-17 (closes the §3 *SR*/OSWORD &42 gap). Cite as "MRM Part 1:". |
| MRM Part 2 | `references/Master_Reference_Manual_Part_2.txt` (520,685 B, 324 pp, pdftotext -layout from owner-provided PDF 2026-12-17) | **Master Reference Manual, Part 2** (retrosix). GITIGNORED (copyrighted). | Owner-supplied 2026-12-17. Cite as "MRM Part 2:". |
| NAUG | `references/New_Advanced_User_Guide.txt` (811,268 B, sha256 abc13b00…) | The New Advanced User Guide for BBC Master/Compact/B/B+/Electron, Adder Publishing, ISBN 0 947 929 05 3, ©1987 Holmes & Dickens | Edition beyond first/NAUG not established (m0-inventory §9.11). Cite as "NAUG:". |
| beebjit | `build/upstream/beebjit/` @ 0921eda ("Prepare version v0.9.8") | local read-only clone; `roms/mos3.20/` complete Master set (mos.rom, adfs.rom, …) | Source facts only; runtime behaviour needs measurement. |
| B-Em | B-Em (stardot upstream), user workspace @ fb059ce | local read-only clone; provenance caveat m0-inventory §9.7 (one unpushed 2021 commit) | Source facts only. |
| m5-plan | `docs/m5-plan.md` | D4 (sideways), D5 (shadow) | Design authority. |

## 1. OSBYTE &44 (68) — sideways bank discovery

[D] MOS writes a byte to page &80 after selecting a bank via latch &FE30;
X bits 0–3 report RAM present in ROM numbers 4, 5, 6, 7. Master series +
B+ only. [NAUG:6822–6845]

[D] Four 16K sideways segments link-selected into ROM slots 4–7; ROMSEL
bit "RAM" redirects &8000–&8FFF to ANDY; ROM slots 4–7 inactive when RAM
selected. [ARM:1100–1102, 1236–1240]

M5-2 requirement (PLAN §8 note 3): test missing / occupied /
non-contiguous bank configurations; respect the existing owner's
allocation (&45, §2) — never assume all four banks disposable.

## 2. OSBYTE &45 (69) — sideways allocation modes

[D] X bits 0–3 report ROMs 4–7 in use for extended/pseudo addressing.
[NAUG:6847–6866]

## 3. Sideways RAM interface — *SRDATA vs *SRROM (RESOLVED) + OSWORD &42 (open)

**RESOLVED 2026-12-17 (owner-provided source):** Master Reference Manual
**Part 1** (retrosix) Appendix G.7 — the manual PLAN:310 already cites for
"sideways RAM addressing" — was NOT in local references/ (only the Watford
ARM was). Owner supplied G.7; stored gitignored at
`references/Master_Reference_Manual_Part1_G7_sideways.txt`. This closes the
*SR* command-semantics gap that §3 previously flagged as one-line-ARM-only.

[D-MRM] Two addressing modes: **absolute** (page referenced by <rom id>,
paged at &8000–&BFFF) vs **pseudo** (one or more pages treated as a
contiguous block, referenced by pseudo addresses). [MRM G.7]

[D-MRM] Pseudo-address map (contiguous across the four 16K banks; each
bank's data span is &3FF0 = 16368 B because **16 bytes at the start of
each bank are reserved for ROM header info** — full four-bank data use =
**65472 B, not 65536**): bank 4/W &0–&3FEF, 5/X &3FF0–&7FDF, 6/Y
&7FE0–&BFCF, 7/Z &BFD0–&FFBF. <rom id> 4–7 are Master-specific; W/X/Y/Z
are machine-general. [MRM G.7-1]

[D-MRM] The *SR* interface is **OSCLI commands** (code lives in the DFS
ROM, **ROM 9 (&09)** — unavailable if ROM 9 is *UNPLUGged; beebjit/B-Em
master configs have ROM9=dfs.rom, so available): *SRDATA <rom id>
(allocate bank for pseudo/data; must be issued per bank; *ROMS then shows
"ROM n RAM FF"), *SRROM <rom id> (allocate for absolute/ROM; all banks are
ROM on power-up; *ROMS shows "ROM n ROM FF"), *SRLOAD, *SRREAD (sideways→
main), *SRWRITE (main→sideways), *SRSAVE. Each takes <sideways start> as
absolute (&8000–&BFFF, <rom id> required) OR pseudo (&0–&FFBF, implicit
bank). Q parameter = buffer speedup (overwrites RAM OSHWM→screen bottom).
[Mrm G.7-2..6]

**Consequence for M5-2 (D4):** the documented primary interface is the
*SR* commands via OSCLI — the API should be built on these (pseudo vs
absolute now documented, not a gap). Boundary tests get EXACT bounds:
per-bank data span &3FF0 (16-byte header), pseudo block contiguous
&0–&FFBF, 65472 B total.

**OSWORD &42/&43 + OSBYTE 68/69 — NOW DOCUMENTED (closes the last gap):**
MRM **Part 1** "Using sideways RAM from assembly language" (G.7-7/G.7-8,
local `references/Master_Reference_Manual_Part_1.txt` ~:11689-11760, owner-
provided 2026-12-17) documents the assembly interface:
- **OSBYTE 68 (&44)** Test RAM presence — X bits 0-3 = banks 4-7 present
  (standard machine returns &0F); **OSBYTE 69 (&45)** Test pseudo/absolute
  use of bank. (Also NAUG:6822-6866; recon §1-§2.)
- **OSWORD 66 (&42)** Block transfer to/from sideways RAM = *SRREAD +
  *SRWRITE. Param block 10 B: XY bit7 clear=read-from-sideways/set=write-
  to-sideways, bit6 clear=absolute/set=pseudo, bits0-5=0; then start
  address, block length (LSB/MSB), <rom id> (absolute only; W/X/Y/Z =
  &10-&13), sideways address (LSB/MSB). **EXACT LAYOUT MEASURED
  (M5-2, ~20 variant runs, /tmp/opencode/m52-recon/) — the MRM Part 1
  typeset table is a TYPESETTING ARTIFACT (its "+2 . +3 . +4 MSB" start
  field is garbled); measurement wins:** +0 ctrl; +1/+2 start LE; +3/+4
  len LE; +5 romid; +6/+7 side LE; +8/+9 zero. Round-trips (pseudo mode).
- **OSWORD 67 (&43)** Load/save to/from sideways RAM = *SRLOAD + *SRSAVE.
  Param block 12 B (file-name address, rom id, start address, file length,
  buffer start/length).
M5-2 MEASURED BEHAVIOUR (beebjit -master, MOS 3.20 + DFS SRAM 1.04):
OSBYTE &44 presence 0x0F, &45 pseudo-use mask (results in X, A echoes
call number -> use osbyte16). *SRDATA K allocates bank K pseudo; RE-ISSUE
on an allocated bank KILLS the program; *SRROM after *SRDATA survived.
PSEUDO mode (ctrl bit6=1, rid=0) is the ONLY working read path (single-
bank); multi-bank pseudo broken in DFS 1.04. ABSOLUTE mode: writes
accepted, reads DECISIVELY DEAD in every combination (DFS 1.04 — B-Em
confirmation pending). Pseudo boundary (measured): len==1 side<=&3F60 OK;
len>1 side<=&3F3F OK; conservative library rule skip header &0000-&000F,
side+len<=&3F40. MOS errors are FATAL to the caller (no resume).
M5-2: build the API PSEUDO-FIRST on the measured &42 layout; absolute
mode secondary (document write-only-and-risky pending B-Em/hardware);
runtime testing confirms against the pinned MOS 3.20.

**M5-2 FURTHER MEASURED (3rd-session resume; /tmp/opencode/m52-recon/):**
- **v13 bank binding: the pseudo window is HARDWIRED to bank 4** —
  *SRDATA 5-only / 6-only -> "Illegal parameter" at &0010; bank 4
  allocated -> works (any order). Banks 5-7 => EBUSY in the API. The
  sideways pseudo data path is effectively SINGLE-BANK (bank 4), window
  [0x0010, 0x3F40).
- **DFS 1.04 first-transfer quirk (dbg3-8):** after *SRDATA, the first
  transfer pair MUST be WRITE then READ at &0010 — write-only, read-only,
  or first-transfer-at-&0100+ leaves LATER offsets reading ZEROS silently
  (no MOS error, no self-heal). Library reserve() primes with 1-byte W+R
  at &0010 (safe: just-allocated bank has no user data; EALLOC guard
  enforces order).
- **ROM byte-identity:** B-Em mos320.rom slot 9 == beebjit dfs.rom
  BYTE-IDENTICAL (dea28edb); MOS bytes identical (3ddd234b) — same ROM
  set, so a B-Em behaviour difference isolates EMULATOR HARDWARE, not ROM.
- **Absolute mode (beebjit):** absolute write aw=42 accepted, absolute
  read -> fatal "Illegal address" (beebjit side confirmed; B-Em probe
  pending M5-2 resume). *SRREAD/*SRWRITE commands -> "Bad command".
- Library fixed: offset>=MAX wrap bug (was fatal at MOS), prime ordering,
  const-correctness; fixture stack collision fixed (buffers -> &5000+).

## 4. LYNNE / shadow screen (&3000–&7FFF)

[D] ACCCON &FE34 Master bits: D=bit0 (CRTC displays LYNNE), E=bit1
(VDU-driver-region access redirected), X=bit2 (all &3000–&7FFF
redirected), Y=bit3 (HAZEL 8K at &C000–&DFFF). Confirmed by beebjit
constants + b-em `write_acccon_master`. [NAUG:6920–7030; ARM:1136–1190]

[D] MOS 3.x shadow: modes 128–135; *SHADOW / OSBYTE &72(114); &EF(239)
shadow flag at &27F — **MOS 1.2 always returns 0 there (must detect MOS
version first)**; OSWRSC/OSRDSC (&FFB3/&FFB9) shadow rules; OSWRSC does
NOT write &8000–&AFFF sideways. [ARM:7015–7103]

[D] OSBYTE &6C(108) / &70(112) / &71(113) main/shadow switch; &FA(250) /
&FB(251) read/write memory-area flags. [ARM:7382–7440; NAUG:6739–6820]

M5-3 requirement (PLAN §8 note 2): distinct main/shadow patterns over
&3000–&7FFF; the switching routine, its callees, active stack, data and
interrupt dependencies accessible throughout the transition; CRTC-display
vs CPU/MOS-VDU-access separation proven independently.

**M5-3 MEASURED (beebjit -master, MOS 3.20; lib/src/bbc-shadow.c +
tests/m5/shadow/ fixtures, smoke GREEN):** ACCCON baseline &18 (Y=1 HAZEL
+ ITU=1); &EF -> OFF default (**closes §7-5 for MOS 3.20** — the &27F
shadow flag reads 0 by default here); OSBYTE &6C path ≡ direct ACCCON X
path; **D-bit display set does NOT redirect CPU access**; VDU &70=2 +
X=1 -> OSWRSC lands in the shadow view, main view untouched; full
restoration exact; MOS healthy post-restoration (PRINT 6*7 -> 42).
TRB/TSB are **CMOS-only** — excluded from the manifest NMOS cpu.list, so
the library uses NMOS-equivalent ACCCON read-modify-write.

**PHA-LEAK BUG (M5-3 find — corrects the MRM E.4-8 skeleton as a C-call
template):** the MRM E.4-8 switch (`LDA &FE34 / PHA / TRB &FE34 / … /
PLA / TSB &FE34`) CANNOT split save/restore across a C call — a PHA that
outlives its RTS makes the caller's RTS pop the leaked byte (measured:
run killed). Fix used: **absolute save slot < &3000 + both-direction
restore** (saved=1 -> set/TSB-dir, saved=0 -> clear/TRB-dir); the MRM's
TSB-only trick works only because their switch clears. Also: lib code
must not pull __umodsi3/__memset + a >2 KiB stack reservation above
&3000 (placement violation — hand-written output + -Os keeps all symbols
< &3000, asserted via llvm-nm). The E.4-8 pattern is valid for INLINE
assembly switch routines, not as a C-callable save/restore split.

## 5. MOS 3.20 vs 1.20 zero-page differences

[H] NAUG §6.6.1 ZP map is MOS 3.x-era; the MOS-1.2-specific deltas are
NOT locally documented (mos-bindings.md flags MOS-version detection as
open, D13). Hypothesis-grade — **measurement item for D1 validation**
(M5-1 recon scope; &70-&8f rc-region contract on MOS 3.20).

## 6. Emulator support facts (beebjit, B-Em)

[S] beebjit: `-swram <hex>` marks a bank sideways RAM;
`config_apply_master_128_mos320` sets banks 4–7 as sideways RAM +
mos3.20 ROMs; `bbc_set_acccon` swaps LYNNE↔main (**copy-not-paging**)
with a documented HAZEL/E quirk. [main.c:245,354; config.c:1–45;
bbc.c:821–900]

[S] B-Em: `model_10` "BBC Master 128" with `os=mos320`,
`romsetup=master`, `mem_romsetup_master` sets slots 4–7 swram;
`write_acccon_master` / `write_romsel` / `vidbank` implement shadow +
sideways. [b-em.cfg:152–165; mem.c:252–287; 6502.c:649–706; video.c
vidbank]

[S] B-Em Master numbering: **model_10 / -m10** (NOT model 5 — corrected
in plan/map/brief 2026-12-17 from the provisioned cfg + model.c).

## 7. Open questions / runtime-measurement needs (M5-2/3 will measure)

1. OSWORD &42 control block: fields, lengths, boundary behaviour —
   EXPERIMENTAL mapping against the pinned MOS 3.20 ROM + dedicated
   test banks (PLAN §8 note 4; §3 gap above).
2. *SRDATA/*SRROM/*SREAD/*SRWRITE semantics (pseudo vs absolute) —
   experimental (§3 gap).
3. MOS 3.20 vs 1.20 zero-page deltas — measurement (§5, D1 validation).
4. ACCCON quirks: beebjit `bbc_set_acccon` HAZEL/E quirk + copy-not-
   paging swap vs B-Em `write_acccon_master` — verify both emulators
   agree on observable behaviour (§6).
5. &EF shadow-flag MOS-detection requirement — measure on MOS 3.20
   (§4).
6. **Do NOT treat M5-2/M5-3 as unblocked on documentation alone**
   (recon-session caveat, recorded): the sideways API exposure is gated
   on items 1–2 measured; the shadow work on items 4–5.