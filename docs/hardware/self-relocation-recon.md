# Self-relocation recon — owner assumption-check (Q1)

Date: 2026-12-20 · Gathered by the `researcher` sub-agent (Strata).
Scope: RECON only — read-only for source; findings recorded here per the
output rules. No design decision is made here; this is the evidence base
for the post-1.0 self-relocation design (PLAN §13.4).

## 0. Owner facts (authoritative, 2026-12-20, verbatim)

1. "the memory map below &0E00 can be used down to &0400 once loaded —
   especially if no MOS routines are called and the code writes directly
   to the hardware itself."
2. Focus confirmation: deliverable = explicit ASSUMPTION-CHECK against the
   recorded sources (A1–A4, per machine, VERIFIED / CONTRADICTED /
   UNAVAILABLE with citations). Question 2 (toolchain fixup enumeration)
   is DEPRIORITIZED — owner settled the mechanism (link-at-exec-base +
   copy stub, zero fixups). Q2 was NOT started; see §8.

Machine set: BBC Model B (MOS 1.20 + DFS 0.9, model-b manifest) and
Master 128 (MOS 3.20, master128 manifest). Tube out of scope (owner;
already at &0800 — owner-hardware-facts.md §4).

## 1. Method and evidence tags

- **[F]** measured fact (on target or in a local artifact).
- **[D]** documented claim (recorded source cited; not re-verified here).
- **[S]** source fact (repo source/manifest text).
- **[H]** hypothesis (explicitly unverified).
- **UNAVAILABLE** = not established by any recorded source (§9: never
  guess). Contradictions are recorded, never smoothed over (§7).

Primary recorded sources used (provenance per docs/hardware/m0-inventory.md):
- NAUG = references/New_Advanced_User_Guide.txt (BBC Micro New Advanced
  User Guide — MOS 1.x era; §6.6 map is the shared/basic arrangement).
- ARM = references/Master_Reference_Manual.txt (Watford Advanced Reference
  Manual — Master series; its "Address space map" §3201 is the Master-
  specific authority, with explicit "not available / available if unused"
  grants the NAUG diagram lacks).
- ARM-1 = references/Master_Reference_Manual_Part_1.txt.
- manifests: targets/model-b/manifest.txt, targets/master128/manifest.txt.

## 2. Verdict summary (A1–A4 × machine)

| # | Assumption | BBC B (MOS 1.20) | Master 128 (MOS 3.20) |
|---|---|---|---|
| A1 | "Memory below &0E00 usable down to &0400 once loaded" | **PARTIALLY SUPPORTED** — &0400-&07FF conditional grant recorded; &0800-&18FF is MOS-LABELED with NO recorded release (gap); below &0400 MOS-owned (consistent) | **SUPPORTED (conditional)** — grants recorded for nearly all of &0400-&0D7F; holes at &D92-&0DFF; conditions enumerated in §5 |
| A2 | "Especially if no MOS routines are called + direct hardware writes" | **SUPPORTED** — contract is the governing condition; recorded releases are all conditional on MOS features being unused; BUT post-clobber OS consistency UNAVAILABLE (wp2 P6a) | **SUPPORTED** — same; plus two recorded exceptions (§5.2: NMI-claim route, sound workspace recommendation) |
| A3 | Floor for a program that DOES call MOS (two-tier) | **VERIFIED** — floor = OSHWM = **&1900** [F measured]; = current manifest load.base; excl.low &0000-&18FF | **VERIFIED** — floor = OSHWM = **&E00** [D "normally &E00"] [F owner-verified]; = current manifest load.base; excl.low &0000-&0DFF |
| A4 | &0400 as the floor itself | **PARTIALLY SUPPORTED** — &0400-&07FF conditional; &0800-&18FF not released by any recorded source for BBC B | **SUPPORTED (conditional)** — conditions: no sound/print/cassette/RS423/speech/Econet/trackerball use; &D92-&0DFF excluded |

## 3. Interval map — BBC B, &0000–&18FF (load base &1900)

Owners per recorded sources. "Release" = a recorded source that grants the
interval to non-language/non-MOS programs; absence of a recorded release is
itself the finding (no guessing).

| Interval | Owner / contents (recorded) | Release recorded? | Citation |
|---|---|---|---|
| &0000-&006F | language (BASIC) zero-page workspace | YES, conditional: "available to the machine code program if BASIC is not required while the code is running" | NAUG §2.10 (line 859); NAUG §6.6.1 (line 4675) |
| &0070-&008F | user zero page reserved by BASIC (__rc0..__rc31 portable profile) | contract: the program's OWN ZP (manifest `zero_page = 0x70-0x8F`) | NAUG §2.10; both manifests |
| &0090-&009F | Econet private workspace | NO — "not available for any other use" | NAUG §6.6.1; ARM p77 |
| &00A0-&00A7 | NMI workspace | conditional: only after NMI claimed | NAUG §6.6.1; ARM p76 |
| &00A8-&00AF | MOS scratch (not preserved across MOS calls) | NO — "not recommended for general use" | NAUG §6.6.1; ARM p77 |
| &00B0-&00BF | filing-system scratch (not preserved) | NO — "not recommended" | NAUG §6.6.1; ARM p77 |
| &00C0-&00CF | current filing-system workspace | NO — "under no circumstances must this area be used" | ARM p77; NAUG §6.6.1 |
| &00D0-&00FF | MOS/VDU workspace (BBC B: includes I/O pointers/flags; Master differs — see §4) | NO — "not available for use by other programs" | NAUG §6.6.1; ARM p77 |
| &0100-&01FF | hardware stack (LIFO from top) + error-message buffer (bottom of page) | NO — MOS/interrupt-owned (manifest `stack.hw`) | NAUG §6.6; ARM p77; docs/hwsp-adjudication.md (SP=index, top &01F1 [F]) |
| &0200-&0235 | OS vectors (BYTEV &20A / WORDV &20C honoured on BOTH ROMs) | NO | NAUG §6.6.2 (line 4760, "unofficial … use with caution"); docs/hardware/mos-vector-table.md [F] |
| &0236-&02FF | OS variables / MOS workspace | NO | NAUG §6.6.2; ARM p77-78 |
| &0300-&03FF | "VDU and CFS workspace" (BBC B) | NO | NAUG §6.6 diagram (line 4620); ARM p78 splits it: &0300-&037F VDU vars, &0380-&03DF CFS (only if CFS unused), &03E0-&03FF keyboard buffer (only if replaced) |
| &0400-&07FF | **language workspace** ("or Tube code") | YES, conditional: language-allocated; NAUG §17.3.3 reserves it for languages; ARM parallel grant "may be used if the current language allows (e.g. BASIC)" | NAUG §6.6 diagram; NAUG §17.3.3 (line 13112: "&400 to &7FF language workspace … reserved for use by languages"); ARM p78 |
| &0800-&087F | sound workspace (+ sound channel buffers on Master) | NO release recorded for BBC B | NAUG §6.6 diagram left col ("&0800 Sound workspace"); ARM p78 (Master: "use … not recommended") |
| &0900-&09FF | CFS/RS423/Speech o/p buffer | NO release recorded for BBC B | NAUG §6.6 diagram left col |
| &0A00-&0AFF | CFS/RS423 i/p buffer | NO release recorded for BBC B | NAUG §6.6 diagram left col |
| &0B00-&0BFF | soft key storage | NO | NAUG §6.6 diagram left col; ARM p79 (previous BBCs used it for soft keys) |
| &0C00-&0CFF | character definitions 128-159 (exploded font) | NO | NAUG §6.6 diagram left col; NAUG font-explosion §~7394 ("memory at &C00") |
| &0D00-&0D5F | NMI/Econet workspace | conditional (NMI claimed) | NAUG §6.6 diagram; ARM p79 |
| &0D60-&0DFF | Econet workspace; &D80-&0D91 unused/available; &D92-&0D9E trackerball; &D9F-&0DEF extended vectors; &DF0-&0DFF ROM workspace bytes | &D80-&0D91: YES ("available for user programs" — Master ARM p79); rest NO | NAUG §6.6 diagram; ARM p79 |
| &0E00-&0EFF | **paged ROM workspace** (BBC B page) | NO — MOS-owned | NAUG §6.6 diagram left col ("&0E00 Paged ROM workspace"); ARM p79 (&DF0-&0DFF equivalent on Master) |
| &0F00-&18FF | **within OSHWM=&1900** [F measured]; NAUG diagram labels NO MOS allocation here; contents UNAVAILABLE. Mechanism [D]: ARM p80 "earlier BBC microcomputers stored [soft character definitions] in RAM above &0E00, raising OSHWM" → likely exploded-font RAM [H] | NO | docs/launcher-design.md:35 + docs/m2-plan.md:14 (OSHWM=&1900 [F]); ARM line 3354; NAUG §6.6.3 (OSHWM semantics, line ~4853) |

Load-base fact: OSHWM=&1900 measured on target == manifest load.base, one
past excl.low [F] (docs/launcher-design.md:35 — launcher check MUST be `>=`).
The original owner floor "&0E00" on BBC B is CONTRADICTED by the recorded
map: &0E00-&0EFF is the paged-ROM-workspace page and everything below &1900
is inside OSHWM (§7 item 1).

## 4. Interval map — Master 128, &0000–&0DFF (load base &0E00)

Master ARM "Address space map" (ARM §3201, pp.77-80) is the Master-specific
authority. Differences from the BBC B map are flagged.

| Interval | Owner / contents (Master ARM) | Release recorded? |
|---|---|---|
| &0000-&008F | current language workspace — "some languages e.g. BASIC, allow other programs to use areas of free memory" | YES, conditional (language allows) — ARM p76 |
| &0090-&009F | Econet private | NO — ARM p76 |
| &00A0-&00A7 | NMI workspace | conditional (NMI claimed) — ARM p76 |
| &00A8-&00AF | MOS scratch | NO ("not recommended") — ARM p77 |
| &00B0-&00BF | filing-system scratch | NO ("not recommended") — ARM p77 |
| &00C0-&00CF | current filing-system workspace | NO — "under no circumstances" — ARM p77 |
| &00D0-&00FF | MOS workspace — **Master differs**: "In previous BBC microcomputers this area contained various pointers and flags for I/O operations. This is not the case with the Master Series." | NO — ARM p77. MOS 3.20 ZP layout ≠ MOS 1.20; exact delta = [H] hypothesis-grade (master128-sideways-shadow-recon §5; manifest note "MOS 3 workspace uses more of page one than MOS 1.20") |
| &0100-&01FF | processor stack + error-message buffer | NO — ARM p77 |
| &0200-&0235 | vector addresses | NO — ARM p77 |
| &0236-&028F | main MOS variables — "not recommended for any other purpose" | NO — ARM p78 |
| &0290-&02FF | MOS workspace — "not available for other purposes" | NO — ARM p78 |
| &0300-&037F | VDU variables (usable for graphics routines only per specific VDU-driver sections) | partial/conditional — ARM p78 |
| &0380-&03DF | CFS workspace — "available only if the CFS is not used" | YES, conditional — ARM p78 |
| &03E0-&03FF | keyboard input buffer — "available only if the keyboard buffer has been replaced" | YES, conditional — ARM p78 |
| &0400-&07FF | language workspace — "may be used if the current language allows (e.g. BASIC). It is also used for the relocation of the host communications routines with second processors." | YES, conditional — ARM p78. Tube-host owner recorded; Tube out of scope (manifest `tube = disabled`) but flag if a 2nd processor is ever fitted |
| &0800-&083F | sound workspace — "its use is not recommended as this may cause the generation of spurious sounds" | recommendation against, not prohibition — ARM p78 |
| &0840-&087F | sound channel 0-3 buffers (NAUG right col) | not released — NAUG §6.6 diagram |
| &0880-&08BF | printer buffer — "may be used for other purposes if printing is not required" | YES, conditional — ARM p78 |
| &08C0-&08FF | sound envelopes 1-4 — "available for other purposes if the envelopes are not used" | YES, conditional — ARM p78 |
| &0900-&09BF | RS423 o/p / cassette o/p / envelopes 5-16 — "otherwise available for other purposes" | YES, conditional — ARM p78 |
| &09C0-&09FF | speech / cassette o/p (2nd part) — "available to users if not required" | YES, conditional — ARM p79 |
| &0A00-&0AFF | RS423 i/p / cassette i/p — "available for other uses if not required" | YES, conditional — ARM p79 |
| &0B00-&0CFF | **ECONET workspace** — "may not be used for any other purpose if at any time the computer will be connected to an ECONET system" | YES, conditional (no Econet) — ARM p79. NOTE: NAUG diagram's Master column ALSO lists soft-key pointers/definitions at &B00-&BFF — internal NAUG contradiction, see §7 item 3; ARM governs for Master |
| &0D00-&0D5F | NMI routine workspace — "In order to make use of this area for other uses NMIs must be claimed (paged ROM service call &0C)" | YES, conditional — BUT the release route is a MOS service call → tension with the no-MOS-calls contract (§5.2) — ARM p79 |
| &0D60-&0D7F | Econet workspace | NO — ARM p79 |
| &0D80-&0D91 | "available for user programs" | YES, explicit — ARM p79 (NAUG right col: "&D80 - &D91 Unused" — corroborates) |
| &0D92-&0D9E | reserved for Trackerball/Mouse counters | NO — ARM p79 |
| &0D9F-&0DEF | extended vector address set | NO (MOS vectors) — ARM p79 |
| &0DF0-&0DFF | paged ROM workspace bytes (high byte of private WS addr; DNFS uses bit 7 = active flag) | NO — ARM p79 |

Master load-base fact: OSHWM "normally &E00" [D] (ARM-1 line 3171-3180,
OSBYTE &83); owner real-hardware verified programs load/run from &E00
(owner-hardware-facts.md §3; ADR 0005 ACCEPTED + OWNER-HARDWARE-VERIFIED).
excl.low = &0000-&0DFF [S manifest].

## 5. Assumption detail

### A1 — "below &0E00 usable down to &0400 once loaded"

**BBC B: PARTIALLY SUPPORTED.**
- &0400-&07FF: recorded as language workspace, reserved for languages
  (NAUG §17.3.3 line 13112). Free for our payload under two recorded
  conditions that both hold: (a) BASIC not running — the payload
  deliberately takes over from BASIC (ADR 0005: "*RUN does not need the
  BASIC dynamic area"); (b) no Tube code — manifest `tube = disabled`
  (NAUG diagram: "Language workspace **or Tube code**").
- &0000-&03FF: MOS/OS-owned on every recorded source (§3). Consistent with
  "&0400 floor" = the program does NOT claim below &0400.
- &0800-&18FF: **no recorded release for BBC B.** NAUG labels sound
  workspace, CFS/RS423/speech buffers, soft keys, character definitions,
  NMI/Econet, paged-ROM workspace (&0800-&0EFF) and OSHWM claims up to
  &18FF. Under the no-MOS contract these are physically inert (MOS never
  runs to touch them), but NO recorded source grants them to BBC B user
  programs. This is the BBC B gap vs the Master (§7 item 2).
- &1000-&18FF specifically: inside OSHWM=&1900 [F]; NAUG diagram labels no
  MOS allocation there; contents UNAVAILABLE (mechanism [D]/[H]: soft
  character definitions above &0E00 raise OSHWM — ARM line 3354).

**Master 128: SUPPORTED (conditional).**
- The ARM explicitly releases most of &0400-&0D7F under stated conditions
  (§4 table). &0400-&07FF language workspace: free when BASIC not running
  (payload takes the BASIC heap — owner-verified &E00 behaviour,
  owner-hardware-facts.md §3; ADR 0005).
- Holes NOT released: &D92-&0D9E (trackerball), &D9F-&0DEF (extended
  vectors), &DF0-&0DFF (paged ROM workspace bytes), &0D60-&0D7F (Econet),
  &0840-&087F (sound channel buffers — no release recorded). A contiguous
  &0400-&0DFF claim would cross these; under the no-MOS contract they are
  inert, but they are labeled MOS-owned. &D80-&D91 IS explicitly available.
- &0000-&03FF: MOS-owned (§4). Consistent with the floor.

### A2 — "especially if no MOS routines are called and the code writes directly to the hardware"

**SUPPORTED on both machines — the contract IS the governing condition.**
- Every recorded release is conditional on a MOS feature being unused
  ("if printing is not required", "if the envelopes are not used", "if the
  CFS is not used", "if the current language allows", "available for other
  purposes if not required"). The no-MOS-calls + direct-hardware contract
  keeps exactly those features unused, so the recorded conditions hold.
- Precedent scope check (owner asked): the NAUG §2.10 precedent is recorded
  **only for &0000-&006F** (BASIC ZP workspace, "available … if BASIC is
  not required"). It is NOT recorded verbatim for &0400-&0DFF/&18FF. The
  page-level extension is supported by: (a) the ARM's explicit conditional
  grants (§4); (b) NAUG §17.3.3 (language workspace is language-reserved →
  free when no language runs); (c) one physical measurement — wp2 P6a
  (docs/hardware/wp2-verdicts-v2.md §P6a, ~line 311): writes to
  &0400=&A5, &04FF=&5A, &07FF=&A5 LANDED and read back while the system was
  running ([F]). **Post-clobber OS consistency is UNAVAILABLE** — the probe
  terminated via BRK, which does not return (§5.4 of that record), so
  "BASIC/FS unaffected" was never observed.
- What forces the region to stay free WHEN MOS IS called (owner's A2
  sub-question): the MOS workspace extents in §3/§4 — hardware stack
  &0100-&01FF (error buffer at page bottom, stack from top [D ARM p77;
  [F] SP=&F1→top &01F1, hwsp-adjudication), vector table &0200-&0235 +
  &0D9F-&0DEF (Master), MOS variables &0236-&028F, VDU variables &0300-
  &037F (any VDU output uses them), and the per-feature buffers
  &0800-&0DFF. A program that calls MOS lives above OSHWM (A3).
- Recorded exceptions to flag (Master):
  1. &0D00-&0D5F release route = "NMIs must be claimed (paged ROM service
     call &0C)" — claiming IS a MOS call, in tension with the contract. If
     the program takes over NMI handling directly (no MOS), no recorded
     source establishes the release → UNAVAILABLE under strict contract
     (§7 item 4).
  2. &0800-&083F sound workspace: "use … not recommended as this may cause
     the generation of spurious sounds" [D ARM p78] — a recommendation,
     not a prohibition; under direct-hardware writes the program owns the
     sound hardware itself, but the recorded caution stands.
  3. &0400-&07FF is also "used for the relocation of the host communications
     routines with second processors" [D ARM p78] — Tube owner; out of
     scope (tube=disabled), recorded so it is not silently dropped.

### A3 — floor for a program that DOES call MOS (two-tier picture)

**VERIFIED — and it is exactly what the current manifests encode.**

| Machine | MOS workspace extent (recorded) | Floor for MOS-calling program | Recorded basis |
|---|---|---|---|
| BBC B | page 0, page 1 stack, &0200-&02FF, &0300-&03FF (VDU — any output), language WS if BASIC runs, buffers to &0EFF, then OSHWM | **&1900** | OSHWM=&1900 [F measured, launcher-design.md:35 / m2-plan.md:14]; manifest `load.base=0x1900`, `memory.excl.low=0x0000-0x18FF` [S] |
| Master | same families per ARM §4, extent to &0DFF, OSHWM normally &E00 | **&E00** | ARM-1 OSBYTE &83 "normally &E00" [D]; owner hw-verified [F, owner-hardware-facts §3]; manifest `load.base=0xE00`, `memory.excl.low=0x0000-0xDFF` [S]; ADR 0005 |

Two-tier picture: **MOS-calling program → floor = OSHWM (current design,
unchanged). Standalone/no-MOS program → &0400 floor candidate (conditional,
A1/A2/A4).** Note for BBC B: a MOS-calling program cannot be recorded-safe
anywhere below &1900 — &0F00-&18FF contents are UNAVAILABLE (§7 item 5), so
no lower floor is established for MOS-calling use on BBC B.

Stack note: the manifests already allocate a 2 KiB SOFTWARE stack in the
program's own RAM (`stack.ram = 0x800`, .noinit) and keep the hardware
stack MOS/interrupt-owned (`stack.hw = 0x0100-0x01FF`) [S]. A relocated
standalone program's own JSR/RTS depth still consumes page 1 (hwsp: SP is
an index into &0100-&01FF) — the same physical region MOS would use if it
re-activated. Floor (&0400) governs code/data extent; page 1 remains
MOS/interrupt-owned per the recorded contract.

### A4 — the &0400 candidate itself

**BBC B: PARTIALLY SUPPORTED.** Confirmed free/owned per recorded sources:
- FREE (conditional): &0400-&07FF (language workspace; BASIC absent + no
  Tube). &0000-&006F (ZP; BASIC absent) and &0070-&008F (program's own ZP
  contract) — but these are BELOW the floor; the program need not claim
  them.
- OWNED (not claimed — consistent with the floor): &0090-&03FF (all MOS/OS).
- NOT ESTABLISHED as usable: &0800-&18FF — MOS-labeled on every recorded
  source; no recorded release for BBC B; usable only via the no-MOS
  contract (physically inert), and &0F00-&18FF contents UNAVAILABLE.

**Master 128: SUPPORTED (conditional).** Confirmed free/owned:
- FREE (conditional, §4): &0400-&07FF (language allows), &0880-&08BF (no
  printing), &08C0-&08FF (envelopes unused), &0900-&09FF (buffers unused),
  &0A00-&0AFF (buffers unused), &0B00-&0CFF (no Econet), &0D80-&0D91
  (explicit), &0380-&03DF (CFS unused), &03E0-&03FF (keyboard buffer
  replaced).
- OWNED: &0000-&037F (ZP/page1/vectors/VDU), &0800-&087F (sound — caution),
  &0D60-&0D7F (Econet), &0D92-&0D9E (trackerball), &0D9F-&0DEF (vectors),
  &0DF0-&0DFF (paged ROM bytes).
- CONDITION-TENSION: &0D00-&0D5F (NMI claim route = MOS call, §5.2).

## 6. "Once loaded" — the load-time boundary

The relocation happens AFTER the load: the program is loaded at the model
load base (&1900 BBC B / &E00 Master) via *RUN with MOS/DFS active, then
moves itself DOWN at runtime. Recorded load-time state that survives into
the standalone phase: MOS 1.20 leaves D=0 at entry [F, model-b manifest];
the &70-&8F ZP contract is validated on MOS 3.20 (M5-1: flat code uses
&70-&8F, MOS+FS healthy after exit) [F, master128 manifest]. The MOS
workspace contents below the load base are irrelevant to a self-contained
program; they matter ONLY if MOS re-activates (unexpected BRK, BREAK, NMI,
1MHz-bus activity) — i.e. the recorded workspace extents in §3/§4 are the
RISK SURFACE of the &0400 floor, not a load-time obstacle.

## 7. Contradictions and unknowns (explicit, for the owner — not smoothed)

1. **BBC B "&0E00 floor" CONTRADICTED by the recorded map** (superseded by
   the &0400 ask, but recorded): NAUG §6.6 diagram labels &0E00-&0EFF as
   the paged-ROM-workspace page, and OSHWM=&1900 [F] claims everything
   below &1900. A BBC B program cannot occupy &0E00-&18FF without crossing
   recorded MOS-owned/OSHWM territory.
2. **BBC B has NO recorded release for &0800-&18FF** — the asymmetry vs the
   Master (whose ARM explicitly releases most of &0800-&0CFF conditionally).
   On BBC B the &0400 floor rests on the no-MOS CONTRACT argument
   (physically inert), not on a recorded grant. If recorded-source support
   is required for BBC B &0800-&18FF, it must be MEASURED (proposal §9).
3. **NAUG diagram internal contradiction (Master column)**: it lists BOTH
   "Soft key pointers &B00-&B10 / Soft key definitions &B11-&BFF" AND
   "&B00-&CFF Econet workspace" (NAUG §6.6, line ~4620). The Master ARM
   (p79) says &0B00-&0CFF = ECONET workspace on the Master and that the
   soft-key buffer was on PREVIOUS BBC machines — so for the Master the ARM
   governs (&B00-&CFF = Econet) and the NAUG soft-key entries are suspect.
   Where soft keys live on the Master is not established here.
4. **Master &0D00-&0D5F NMI workspace**: recorded release requires claiming
   NMI via paged ROM service call &0C — a MOS call, in tension with the
   no-MOS-calls contract. Direct (non-MOS) NMI takeover is not a recorded
   release route → UNAVAILABLE under strict contract.
5. **BBC B &0F00-&18FF contents UNAVAILABLE**: OSHWM=&1900 [F] but the NAUG
   diagram labels no MOS allocation in &0F00-&18FF. Documented mechanism
   [D] (ARM line 3354): earlier BBCs stored soft character definitions in
   RAM above &0E00, raising OSHWM → likely exploded-font RAM [H]. Per-byte
   layout not established; the exact OSHWM=&1900 rationale (default vs
   font-state-dependent) is UNAVAILABLE. NAUG §6.6.3: OSHWM is writable
   (OSBYTE &B4) and font explosion moves it — so &1900 may be state-dependent.
6. **MOS 3.20 vs 1.20 zero-page / page-one deltas = [H] hypothesis-grade**
   (master128-sideways-shadow-recon §5; Master ARM p77 confirms &00D0-&00FF
   differs between the machines). Irrelevant to the &0400 floor (page 0/1
   are not claimed) but relevant to any standalone use of page 0/1.
7. **wp2 P6a post-clobber consistency UNAVAILABLE**: &0400-&07FF write
   landed [F], but OS health after the clobber was never observed (BRK does
   not return). The "MOS stays healthy after a standalone program clobbers
   &0400-&07FF" claim is NOT established by recorded evidence.
8. **Master &0400-&07FF Tube-host owner** recorded (ARM p78) — out of scope
   (tube=disabled) but must be re-checked if a second processor is ever fitted.

## 8. Question 2 — toolchain fixup enumeration

**DEPRIORITIZED and NOT STARTED.** The owner settled the mechanism
(link-at-exec-base + copy stub, zero fixups), so relocation needs no
absolute-operand fixups and no lld/clang relocation-table investigation was
undertaken. Nothing in `build/toolchain/llvm-mos`, `targets/platform/bbc/
link.ld`, `tools/memory-report.py` or `tools/mkrom.py` was examined for Q2.
If the mechanism ever changes back to load-at-base + fixup, this recon's
§3/§4 maps are the inputs (which sections/addresses may be rewritten).

## 9. Proposed measurement items (to close §7 unknowns — for the emulator agent)

1. **BBC B &0800-&18FF clobber probe** (closes item 2): standalone-mode
   program fills &0800-&18FF with a pattern, then (without BRK) invokes a
   MOS call (e.g. OSWRCH via direct vector, or a *CLI-equivalent) and
   checks MOS health + pattern survival. Establishes whether the contract
   argument holds measurably on MOS 1.20.
2. **Master &0400-&0D7F clobber probe** (closes item 7 on MOS 3.20): same
   shape on master128; additionally probe &0D80-&0D91 (recorded available)
   vs &0D9F-&0DEF (recorded vectors) as a discriminator.
3. **BBC B &0F00-&18FF content probe** (closes item 5): read the region on
   a stock boot (imploded vs exploded font states, OSBYTE &14) to identify
   what OSHWM=&1900 actually covers.
4. **MOS 3.20 page-one extent probe** (closes item 6): dump page 1 on MOS
   3.20 vs MOS 1.20 after a standard boot; promote/demote the §5 hypothesis.

## 10. Bottom line

- The recorded map **supports &0400 as a floor candidate on BOTH machines
  under the owner's no-MOS-calls + direct-hardware contract**, with the
  Master better supported (explicit conditional grants) than the BBC B
  (no recorded release for &0800-&18FF — contract argument only).
- Below &0400 (ZP, page-1 stack, vectors, &0300 VDU/CFS) is MOS/OS-owned on
  both machines per every recorded source — the program must not claim or
  corrupt it; that is what keeps MOS re-activation survivable.
- The two-tier picture is VERIFIED: MOS-calling programs keep the current
  floors (&1900 BBC B [F] / &E00 Master [D+F]); the &0400 floor is a
  STANDALONE-mode candidate only.
- Eight contradictions/unknowns are recorded in §7 — none silently dropped;
  four are closable by the measurement probes in §9.
## Probe-wave verdicts (2026-12-21, emulator agent — evidence: artifacts/self-relocation-probes/REPORT.txt)

| §7 item | probe | verdict |
|---|---|---|
| 7-2 (BBC B &0800-&18FF) | 1 | **CONTRADICTED — destructive**: clobber crashes/resets the machine. Region LIVE: &0800 has 19 pattern-resistant bytes; NMI &0D00-&0DFF, paged-ROM &0E00-&0EFF, RS423 o/p &0900-&09FF inside the fill. Entry SP &00F8 outside the fill → not a stack collision. Caveat: probe reported via OSWRCH (a MOS call — the contract being tested forbids it), so the crash is for "clobber+output"; the pure MOS-free case is NOT isolated. NMI is non-maskable → Break-key danger is structural, independent of the program's own MOS calls. |
| 7-5 (BBC B &0F00-&18FF) | 3 | **CLOSED**: live content (lower pages 12-28 nonzero bytes/page) — OSHWM=&1900 genuinely claims it; NOT exploded-font RAM (P3B identical; font landed >= &2c00). |
| 7-6 (page-1 deltas) | 4 | **CLOSED (confounded)**: PROMOTED — real large deltas (page-1 nonzero: model-b=254 vs master128=54; &00D0-&00FF differs; ARM p77 confirmed). Entry SP both BELOW-PG1 (&00F8/&00F4). Confounder: Master *FX boot residue differs by construction. |
| 7-7 (Master &0400-&0D7F) | 2 | **CLOSED, negative**: clobber crashes/resets — region LIVE (NMI/Econet &0D00-&0D7F incl &0D60). Fill was a SUPERSET of &0400-&07FF — crash not isolated to the sub-range; discriminators uncollected (crash prevented). |

Anomalies: probe4-master ASLR-bail-and-retry (host anomaly, not probe failure); probe3 gate &2400→&2c00 (measured extent __stack=&2be6); probe3 assertion typo + runner hex-in-test bugs (fixed, re-run). Probe1/2 rc=0 but CRASHED before report completion — fails the run, never passes (§9). No timeouts.

## Page-sweep verdicts (2026-12-21, emulator agent — evidence: artifacts/self-relocation-probes/page-sweep/REPORT.txt)

31 independent MOS-free clobber+survival runs (beebjit v0.9.8; fixture
reprobe-page.c: clobber page [A,A+0xFF] 0xA5^i + readback + RTS-exit,
zero MOS service calls; verdict = RET-OK/*RUN-echo, not rc):

| Machine | SAFE | LIVE | LIVE pages |
|---|---|---|---|
| BBC B | 17 | 4 | &0D00, &1000, &1100, &1200 |
| Master | 9 | 1 | &0D00 |

All 5 LIVE pages reproduced LIVE on re-run; &0C00/&1800 edge SAFE
re-confirmed. Contiguous SAFE ranges (survival-based):
- BBC B: &0400-&0CFF (9p/2304B, largest), &0E00-&0FFF (2p/512B),
  &1300-&18FF (6p/1536B). Gaps: &0D00, &1000-&1200.
- Master: &0400-&0CFF (9p/2304B, only range).

**Critical caveat**: SAFE = survived THIS clobber, NOT "released for
use". The cleanly-released subrange on BOTH machines is &0400-&07FF
(language workspace, 1024B). &0800-&0CFF survived but is MOS-owned/
conditionally-released (sound/RS423/soft-key/font/Econet); &0E00 BBC B
= paged-ROM (false-safe risk). &1300-&18FF survived but probe3 showed
live content (12-28 B/page) — condition-dependent use.

Phase-2 (execution from safe page): &0400 benign LDA #$2A; RTS via
function pointer — EXEC-OK both machines (code in a safe page executes
+ returns cleanly).

Anomalies: NMI not exercised (structural caveat; &0D00 LIVE anyway);
&1000-&1200 LIVE refines recon (&0F00-&18FF not uniformly safe);
Master no-banner → *RUN count = universal re-boot detector; B-Em leg
not run (beebjit = evidence platform); no rc=124.
