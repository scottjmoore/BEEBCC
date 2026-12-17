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
| NAUG | `references/New_Advanced_User_Guide.txt` (811,268 B, sha256 abc13b00…) | The New Advanced User Guide for BBC Master/Compact/B/B+/Electron, Adder Publishing, ISBN 0 947 929 05 3, ©1987 Holmes & Dickens | Edition beyond first/NAUG not established (m0-inventory §9.11). Cite as "NAUG:". |
| beebjit | `build/upstream/beebjit/` @ 0921eda ("Prepare version v0.9.8") | local read-only clone; `roms/mos3.20/` complete Master set (mos.rom, adfs.rom, …) | Source facts only; runtime behaviour needs measurement. |
| B-Em | `~/Workspace/github/stardot/b-em/` @ fb059ce | local read-only clone; provenance caveat m0-inventory §9.7 (one unpushed 2021 commit) | Source facts only. |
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

## 3. OSWORD &42 (66) — sideways control block; *SRDATA vs *SRROM

**DOCUMENTATION GAP — confirmed twice**: OSWORD &42 is absent from both
local manuals (NAUG Appendix B jumps &0F→&7A; ARM has no &42 entry).
PLAN §8 note 4 already mandates establishing the mapping EXPERIMENTALLY
against the selected MOS + dedicated test banks → **M5-2 must measure
it, not document it**. [D-gap: NAUG Appendix B; ARM index]

[D-gap] *SRDATA / *SREAD / *SRROM / *SRWRITE: one-line ARM entries only
— full semantics (pseudo vs absolute addressing) NOT documented locally.
[ARM:7323–7326] → runtime-measurement gap.

Consequence: the sideways API (D4) must not be exposed before the
experimental mapping + boundary behaviour are measured (zero length,
final byte, 16 KiB crossing, rejected overflow, restoration after
errors — PLAN §8 note 5).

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