# MOS bindings reference — M2 dispatch (OSRDCH-first)

Researcher RSR#2 · 2026-12-16 · tree: `docs/hardware/` (read-only elsewhere).
Purpose: verified reference table of BBC MOS entry points that the M2 binding
dispatches will implement (PLAN §7: "Implement OSRDCH, OSBYTE, OSWORD, OSCLI,
OSFILE and OSGBPB incrementally"). Feeds `docs/m2-abi-promotion.md` group C
("ABI §1 flag assumptions / clobbers across MOS calls — per-binding
documentation; RSR#2's docs/hardware/mos-bindings.md = the reference") and the
launcher design (`artifacts/m1/neg-contract-drafts.txt` PART 3) and §7 test
list (missing files, disk-full, Escape, repeated execution).

Scope note: **OSBYTE is out of scope here** — IMPL#3 covers it with on-target
measurement (`artifacts/m2/m2-summary.txt` is the pattern the bindings
dispatch should copy: verdict lines, source_rev, toolchain identity, retained
evidence). OSBYTE appears below only where other bindings depend on it.
Correction to the dispatch brief (verified against the text, not assumed):
OSRDCH is at **&FFE0** (not &FFC1) and OSGBPB at **&FFD1** (not &FFE0);
OSCLI &FFF7 and OSFILE &FFDD were as recalled. All six addresses below are
triple-sourced (NAUG §6.1 table, MRM vector table, ROM byte inspection).

## 0. Sources, licence, evidence tags

| Tag | Meaning |
|---|---|
| `[NAUG]` | Documented in `references/New_Advanced_User_Guide.txt` (local, gitignored, copyrighted). Citation = section + line of the local text file. |
| `[MRM]` | Documented in `references/Master_Reference_Manual.txt` (local). Citation = line. |
| `[ROM]` | **Measured**: byte inspection of `os12.rom` (see §2.1). Fact about the ROM image, not about runtime behaviour. |
| `[M1]` | **Measured on target**: M1 evidence already landed (`artifacts/m1/`, `docs/m1-acceptance-map.md`). |
| `[TBD-T]` | **Needs on-target verification** — an M2 fixture must MEASURE it (IMPL#3 pattern). Not resolved here; never silently assumed. |

NAUG edition: "The New Advanced User Guide for BBC Master, Compact, B, B+ &
Electron", Holmes & Dickens, Adder Publishing, ISBN 0 947 929 05 3, first
published Sept 1987, re-mastered 2017, fifth revision Jan 2021 (NAUG:1–40).
It documents the MOS 3.x-era machine family **and** the Model B; where it
covers MOS 1.2-era differences it says so (e.g. NAUG:6183, OSBYTE &98).
Licence constraint honoured: this document paraphrases; addresses, register
conventions and control-block layouts are facts and are stated directly.
MRM edition: Master Reference Manual (local text; covers MOS 3.20-era Master,
Tube and 80186 parasite interfaces).

Profile relevance: `model-b` (MOS 1.20, DFS) is the first qualification
target (PLAN §2); `master128` (MOS 3.20) follows. NAUG/MRM both describe the
Master family; Model B differences are flagged where stated.

## 1. Common calling rules (apply to every binding)

1. **Parameter passing.** Primary parameter in A; secondary in X and Y; extra
   data in a parameter block whose address is passed in X (LSB) and Y (MSB)
   `[NAUG §6.1, 4100–4105]`.
2. **Decimal flag must be clear before any OS call** `[NAUG:1037]`. M1 already
   forced D=0 at entry and measured it (`docs/m2-abi-promotion.md` group A)
   `[M1]`. The C wrappers must not assume D state across calls.
3. **Entry points are 3-byte `JMP ($02xx)` stubs** that indirect through the
   RAM vector table at &0200–&0234 `[ROM §2.1; NAUG §6.1, 4059–4097;
   MRM:3568–3595]`. The vectors live in RAM (page 2) and are established at
   reset by the ROM; M1 ran with them working on both emulators `[M1]`.
   BeebCC wrappers should call the &FFxx stub directly (M1 precedent: the
   osnewl wrapper is `4C E7 FF` = `JMP $FFE7`, `artifacts/m1/bem-stream-verdicts.txt`)
   `[M1]`. Note: a program that has tampered with &0200 gets different
   behaviour through the stub — the stub is not the whole story.
4. **Interrupt status.** OSWRCH/OSRDCH preserve interrupt status but may
   enable interrupts during the call `[NAUG:4147–4148, 4262–4263]`. OSFILE
   "interrupts may be enabled by this call" `[NAUG:11074]`. Fixtures must not
   assume the I flag on return; ABI must not assume it either.
5. **Zero page used by the calls themselves.** OSBYTE/OSWORD entry values are
   stored at &EF/&F0/&F1 (A/X/Y) when dispatched to paged ROMs
   `[NAUG §6.3.2, 4514–4515; §6.6.1, 4733–4735; MRM:4001–4003 NETV A=7]`.
   The command line pointer lives at &F2/&F3 (with Y) `[NAUG §6.6.1,
   ~4736–4738]`. The escape flag is &FF bit 7 `[NAUG:4754]`. None of these
   touch &70–&8F, the BeebCC portable-profile reservation. NAUG's ZP map
   (§6.6.1, 4675–4800) allocates &70–&8F as "User zero page (BASIC)" — the
   language's area — with OS-owned areas elsewhere (&00–&6F language, &90–&9F
   Econet, &A0–&A7 NMI, &A8–&AF OS temp, &B0–&BF FS temp, &C0–&CF filing
   system, &D0–&E1 VDU, &E4–&EB general OS, &FC–&FF interrupt storage).
   `[NAUG]` — consistent with the PLAN §6 portable-host decision.
6. **Register preservation varies per call** — see each section. There is no
   global "all registers preserved" rule; the ABI row "clobbers across MOS
   calls" must be filled per binding from the tables below + on-target
   measurement `[TBD-T]`.

## 2. Entry point and vector table

### 2.1 ROM inspection (measured, `os12.rom`)

- ROM: B-Em repo `roms/os/os12.rom` (stardot upstream, user workspace), 16384 bytes,
  sha256 `2d9fea69017864f6962704481829f95fee08446c8c3a13826d5d4e44000ac9de`
  (matches the `2d9fea690178` prefix in `docs/hardware/m0-inventory.md`:192).
- Mapping assumption: &C000–&FFFF (16 KiB; standard Model B MOS position;
  b-em.cfg models 2/3 use `os=os12`, m0-inventory:192). File offset = address
  − &C000, so &FFxx → 0x3Fxx. Corroboration: the bytes at 0x3FE7 decode to
  exactly OSNEWL's documented behaviour and M1 observed OSNEWL at &FFE7
  emitting LF+CR with hit-count evidence `[M1]` — a wrong mapping could not
  produce that.
- **Caveat**: the ROM's version identity is unresolved (no version string
  extracted; m0-inventory §9.2, probe = OSBYTE 0 under B-Em, pending). The
  stub pattern below is consistent with the documented MOS 1.x/3.x addresses
  either way, but the version claim stays open until that probe runs.
- Decoded stubs (all `JMP ($02xx)` = indirect through the named vector):

| Entry | Address | File offset | Bytes | Decode | Vector |
|---|---|---|---|---|---|
| OSFIND | &FFCE | 0x3FCE | `6C 1C 02` | JMP ($021C) | FINDV |
| OSGBPB | &FFD1 | 0x3FD1 | `6C 1A 02` | JMP ($021A) | GBPBV |
| OSBPUT | &FFD4 | 0x3FD4 | `6C 18 02` | JMP ($0218) | BPUTV |
| OSBGET | &FFD7 | 0x3FD7 | `6C 16 02` | JMP ($0216) | BGETV |
| OSARGS | &FFDA | 0x3FDA | `6C 14 02` | JMP ($0214) | ARGSV |
| OSFILE | &FFDD | 0x3FDD | `6C 12 02` | JMP ($0212) | FILEV |
| OSRDCH | &FFE0 | 0x3FE0 | `6C 10 02` | JMP ($0210) | RDCHV |
| OSASCI | &FFE3 | 0x3FE3 | `C9 0D D0 07 …` | CMP #$0D; BNE (code) | — |
| OSNEWL | &FFE7 | 0x3FE7 | `A9 0A 20 EE FF A9 0D 6C 0E 02` | LDA #$0A; JSR $FFEE; LDA #$0D; JMP ($020E) | — |
| OSWRCH | &FFEE | 0x3FEE | `6C 0E 02` | JMP ($020E) | WRCHV |
| OSWORD | &FFF1 | 0x3FF1 | `6C 0C 02` | JMP ($020C) | WORDV |
| OSBYTE | &FFF4 | 0x3FF4 | `6C 0A 02` | JMP ($020A) | BYTEV |
| OSCLI | &FFF7 | 0x3FF7 | `6C 08 02` | JMP ($0208) | CLIV |
| (trap) | &FFFA | 0x3FFA | `00` | BRK | — |

Non-vectored entries also decode as jump stubs: &FFC2 GSINIT → JMP $EA1E,
&FFC5 GSREAD → JMP $EA2F, &FFC8 NVRDCH → JMP $DEC5, &FFCB NVWRCH → JMP
$E0A4 `[ROM; NAUG:4091–4094]`.

**OSNEWL/OSASCI share code** (not a discrepancy): OSASCI at &FFE3 tests
A=&0D and branches; its CR path falls through into &FFE7, which is exactly
OSNEWL's documented entry ("write LF then CR using OSWRCH", NAUG §6.2.3,
4162–4176). Both NAUG §6.2.3 (&FFE7) and §6.2.4 (&FFE3) are satisfied by the
same bytes. M1 already exercised OSNEWL at &FFE7 `[M1]`.

### 2.2 Full table (NAUG §6.1, 4059–4097; MRM:3568–3595 agree)

| Call | Address | Vector | Vector addr | M2 scope |
|---|---|---|---|---|
| OSCLI | &FFF7 | CLIV | &208 | **yes — §4** |
| OSBYTE | &FFF4 | BYTEV | &20A | IMPL#3 (out of scope here) |
| OSWORD | &FFF1 | WORDV | &20C | brief — §7 |
| OSWRCH | &FFEE | WRCHV | &20E | done (M1) |
| OSNEWL | &FFE7 | — | — | done (M1) |
| OSASCI | &FFE3 | — | — | optional |
| OSRDCH | &FFE0 | RDCHV | &210 | **yes — §3, first** |
| OSFILE | &FFDD | FILEV | &212 | **yes — §5** |
| OSARGS | &FFDA | ARGSV | &214 | later (file attrs) |
| OSBGET | &FFD7 | BGETV | &216 | later (byte I/O) |
| OSBPUT | &FFD4 | BPUTV | &218 | later (byte I/O) |
| OSGBPB | &FFD1 | GBPBV | &21A | **yes — §6** |
| OSFIND | &FFCE | FINDV | &21C | prerequisite for OSGBPB — §6.3 |
| NVRDCH/NVWRCH/GSINIT/GSREAD | &FFC8/&FFCB/&FFC2/&FFC5 | — | — | not recommended (NAUG:4266–4273) |

MRM:3590 contains a typo: "OSGPBP &FFD1 GPBPV &21A" — should be OSGBPB/GBPBV
(cosmetic; NAUG:4077 and the ROM stub agree) `[MRM/NAUG/ROM]`.

## 3. OSRDCH — read character (highest-priority binding)

### 3.1 Documented conventions

| Item | Convention | Source |
|---|---|---|
| Entry | &FFE0, indirected through &210 (RDCHV); stub `JMP ($0210)` | `[NAUG §6.2.6, 4235–4237; ROM]` |
| Entry registers | none (no parameters) | `[NAUG:4241–4242; MRM:5643–5650 "Entry parameters none"]` |
| Return | A = the character read | `[NAUG:4241–4242]` |
| Return flags | **C=0 = valid character read; C=1 = character not read due to an error** | `[NAUG:4252–4254]` |
| Preserved | X and Y preserved; N, V, Z undefined | `[NAUG:4259–4260]` |
| Interrupts | status preserved (may be enabled during the call) | `[NAUG:4262–4263]` |
| Error acknowledgement | "If an error should occur acknowledgement of the error condition should be made" — mechanism unspecified | `[NAUG:4256–4257]` |
| Tube note | OSRDCH calls generated in the i/o processor are not passed across the tube (irrelevant while Tube disabled) | `[NAUG:4244–4246; MRM:4457–4461]` |
| 80186 variant | "cf clear = valid character read; cf set = error condition, **type in al**" | `[MRM:5643–5650]` |

### 3.2 The no-character question — NAUG is AMBIGUOUS (highest-stakes fact)

**Explicit statement, as the dispatch requires:** NAUG does **not** state the
no-character-queued semantics unambiguously. The evidence conflicts:

- §6.2.6 defines C=1 only as "a character has not been read **due to an
  error**" (NAUG:4254) — it never says an empty input queue produces C=1, and
  never defines what the "error" is. `[NAUG]`
- The book's own examples treat OSRDCH as **blocking**: a single `JSR OSRDCH`
  commented "wait for key press" (NAUG:5612), a single `JSR OSRDCH` then
  compare against TAB (NAUG:140), a single `JSR OSRDCH` compared against
  RETURN (NAUG:1017). All assume the call returns with a character once the
  user has been prompted to press a key. `[NAUG]`
- MRM's 80186 wrapper says C=1 = "error condition, type in al" (MRM:5647–5648)
  — an error *type* implies a classified failure, not "queue empty". `[MRM]`
- MRM's Tube protocol shows the host side blocking until the parasite's
  character arrives (MRM:4457–4461) — Tube-specific, not decisive for the
  host keyboard path. `[MRM]`

So the two candidate behaviours — (a) OSRDCH busy-waits until a character is
available, C=1 reserved for genuine errors; (b) OSRDCH returns immediately
with C=1 when no character is queued — are both consistent with the local
documentation, and **neither can be excluded from it**. This is the top
on-target item (V1–V4 below); the M2 fixture must measure it before any
B-Em/beebjit input test generalises (QA#3's scope note, `docs/m1-acceptance-map.md`
items 1–2: the M1 paste-ordering argument held only because the contract
fixture never calls OSRDCH).

### 3.3 Escape handling

NAUG is **silent** on what OSRDCH does when Escape is pressed. Documented
context that constrains the test design:

- Escape character default &1B, settable via OSBYTE &DC/220; the escape
  condition is flagged at &FF bit 7 `[NAUG §10.5, 6325–6336; §14.18,
  10205–10214; §6.6.1, 4754]`.
- OSWORD &00 (read line) **does** document Escape: input terminates on
  RETURN (C=0) or ESCAPE (C=1), Y = line length `[NAUG §6.2.8, 4285–4290,
  4308–4311]`.
- OSBYTE &81/129 (read key with time limit) documents Escape explicitly:
  "If Escape is pressed then Y=&1B (27) and C=1" `[NAUG §14.2, 9727]`.
- Escape can be disabled (&C8/200 bit 0) or made to generate no event;
  OSBYTE &7D/125 simulates the escape condition without an event; &7C/124
  clears it `[NAUG §10.1–10.4, 6263–6322]`.

Whether OSRDCH returns &1B, sets the escape condition, blocks, or reports C=1
was **undocumented** → `[TBD-T]` (V5) — **RESOLVED by measurement
2026-12-20** (docs/hardware/tbd-t-verdict.md; MOS 3.20, beebjit
byte-exact + B-Em byte-agreeing): escape pending → OSRDCH returns
**&1B immediately (no block)**, **C=1** (error carry, NAUG §6.2.6),
buffer **not consumed**, escape **pre-empts** a buffered char, returns
**fixed &1B regardless of &DC**; the condition is **STICKY** (repeated
reads keep returning &1B until &7C clears it — &FF bit7 stays set:
distinct latches). &7D and &99 injection agree; &C8 protection does
not change the result. Fidelity caveat: &7D sets the condition without
a keyboard event (measures OSRDCH-visible state, not a scancode).

### 3.4 Input-stream prerequisite

OSRDCH reads from the "currently selected input stream". OSBYTE &02 selects:
X=0 keyboard only / RS423 disabled; X=1 RS423 selected+enabled / keyboard
disabled; X=2 both `[NAUG §6.2.5, 4215–4222]`. **NAUG states "Default: X=1"
(NAUG:4223)** — i.e. RS423-only with keyboard disabled — which contradicts
expected out-of-the-box Model B keyboard behaviour; treat the stated default
as unreliable and **verify the actual default on target** (read the flag with
OSBYTE &B1/177, NAUG:4226–4232) and set the source explicitly in every input
fixture `[TBD-T; discrepancy D3]`. Fixtures should call OSBYTE &02 with
X=0 (keyboard only) at startup so the test does not depend on the default.

### 3.5 Test hooks (documented, for deterministic fixtures)

- Buffer ids `[NAUG §9, 5698–5708]`: keyboard=0, RS423 input=1, RS423 output=2,
  printer=3, sound 0–3=4–7, speech=8.
- **CNPV vector (&22E)**: X=buffer id, V=0 (count), C=0 (count contents) →
  exit XY = length of buffer contents `[NAUG §9.3, 5763–5790]`. Pre-check
  "keyboard queue empty/non-empty" without consuming a character — the clean
  way to set up the no-character case.
- OSBYTE &8A/138: insert a value into a buffer (X=buffer number, Y=value;
  C=0 inserted, C=1 buffer full) `[NAUG §9.8, 6145–6160]` — lets a fixture
  queue characters deterministically without emulator paste ordering.
- OSBYTE &91/145: get character from buffer (Y=char; C=1 if empty)
  `[NAUG §9.9, 6162–6175]`.
- OSBYTE &98/152: examine buffer status — **model-B variant documented for
  "old versions of the BBC OS up to and including OS 1.20"** (NAUG:6183):
  non-empty → Y=pointer to next char, C=0; empty → Y preserved, C=1
  `[NAUG §9.10, 6177–6200]`. Encoding caveat: OSBYTE &80 tabulates X=&FF
  (keyboard), &FE (RS423 input) … (NAUG:6113–6140) while the vector calls use
  ids 0–8; &98 says "See OSBYTE &80 for numbers" (NAUG:6188) — the two
  encodings are not reconciled in the text `[discrepancy D12]`. Prefer CNPV
  (unambiguous) in fixtures; verify &98's encoding on target if used.
- OSBYTE &0F/15: flush buffers (X=0 all, X≠0 input only) `[NAUG §9.5,
  6072–6085]` — cleanup between fixtures.

### 3.6 Verification list (OSRDCH)

- V1: character queued (via OSBYTE &8A or paste) → A=char, C=0, X/Y preserved.
- V2: **no character queued, interrupts enabled** → immediate return (C=1?)
  vs hang (timeout the run; record which). The decisive measurement.
- V3: no character queued, interrupts disabled → expect hang (keyboard scan
  is interrupt-driven, NAUG:9570–9576); record, do not rely on it.
- V4: clobber matrix — preload A/X/Y/N/V/Z with known patterns, call, record
  exactly which survive (NAUG says X/Y preserved, N/V/Z undefined, C
  meaningful); record interrupt flag state across the call.
- V5: Escape pressed during the call → A, C, &FF bit 7, event behaviour;
  repeat with &C8 protection bit set and cleared. **RESOLVED 2026-12-20**:
  A=&1B, C=1, &FF bit7 sticky (distinct latch vs the &7C condition), &C8
  protection no effect; sticky ⇒ a getchar loop on 0x1B persists until &7C.
  Evidence: docs/hardware/tbd-t-verdict.md.
- V6: input-source default (OSBYTE &B1 read at boot) and &02 selection
  working as documented.
- V7: D flag — call with D=0 (ABI rule); confirm no side effects. (NAUG:1037.)

## 4. OSCLI — command line interpreter

| Item | Convention | Source |
|---|---|---|
| Entry | &FFF7, indirected through &208 (CLIV); stub `JMP ($0208)` | `[NAUG §6.5.1, 4555–4557; ROM]` |
| Entry registers | **X and Y contain the address of the command string (X = LSB)**; the string **must be terminated by a carriage return** (&0D) | `[NAUG §6.5, 4546–4548]` |
| Return | **All registers and status flags are undefined; "return to the calling routine may not occur in all cases"** | `[NAUG:4550–4552]` |
| 80186 variant | ds:bx → command line; exit: none; flags undefined; all registers preserved (wrapper-level only) | `[MRM:5694–5700]` |
| Z80/80186 map | "FFF7 OSCLI — H,L point to command line" | `[MRM:5098]` |
| Purpose | Executes *commands from machine code; effects identical to typing the command at the keyboard | `[NAUG:4559–4566]` |

**Program-context reliability** — documented caveats, all needing measurement:

1. The CR terminator is mandatory (NAUG:4548) — the C wrapper must append
   &0D; a fixture should also test what happens without it `[TBD-T]`.
2. "May not occur in all cases" (NAUG:4552): commands that take over control
   do not return — e.g. on the Master series the CLI can be entered via
   *GO (NAUG:4562–4564). Which commands on model-b/MOS 1.2 do not return is
   undocumented → `[TBD-T]`; the wrapper contract must state the caveat and
   tests must use a timeout.
3. Error commands: NAUG does not state whether a bad *command produces a
   message + normal return, a BRK, or a status in registers → `[TBD-T]`.
   Measure with a known-good command and a known-bad one; record A/X/Y/C/Z/N/V
   after each (flags are documented undefined, so this is pure measurement).
4. Interrupts: not documented for OSCLI; assume they may be enabled; measure.
5. Launcher relevance: PART 3 proposes setting MODE 7 via OSCLI (or VDU 22)
   before boundary validation — the CR-terminator and undefined-flag caveats
   apply; the wrapper must not read flags after OSCLI.

Verification list: XY convention with the string at a known address (including
a string crossing a page boundary); CR-terminated good command → returns,
system in expected state; bad command → outcome recorded; non-returning
command → timeout + diagnostic; register/flag matrix after return.

## 5. OSFILE — load/save a whole file

| Item | Convention | Source |
|---|---|---|
| Entry | &FFDD, indirected through &212 (FILEV); stub `JMP ($0212)` | `[NAUG §16.1.1, 11002–11006; ROM]` |
| Entry registers | A = operation; X,Y = address of the 18-byte control block (X=LSB) | `[NAUG:11013–11015]` |
| Return | Block updated by some calls; **A undefined except after A=5**: A=0 file not found, A=1 file found, A=2 directory found, A=&FF E attribute set (ADFS only); **X and Y preserved**; other registers undefined; interrupts may be enabled | `[NAUG:11064–11074]` |

### 5.1 Control block (18 bytes, XY+0…XY+17)

Size corroboration: MOS keeps its own *LOAD/SAVE control blocks at
**&2EE–&2FF** on model B/Master (18 bytes) and &2E2–&2F3 on Electron
(18 bytes) `[NAUG §6.6.2 — label lines 4851 (base/Master column) and 4811
(Electron column)]`. Field layout is derived (NAUG's offset list is irregular
in the text — see discrepancy D4):

| Offset | Field | Notes |
|---|---|---|
| +0, +1 | filename pointer (LSB first) | filename terminated by CR `[NAUG:11016–11017]` |
| +2…+5 | file load address (LSB first, 4 bytes) | |
| +6…+9 | file execution address (LSB first, 4 bytes) | |
| +10…+13 | start address **or** length (LSB first, 4 bytes) | meaning per operation |
| +14…+17 | end address **or** file attributes (LSB first, 4 bytes) | attribute byte at **+14** `[NAUG:11032–11033]`; NFS adds a 2-byte date attribute (day; month in low nibble; year−81 in high nibble) `[NAUG:11033–11036]` |

Derivation basis `[derived — confirm on target, D4]`: NAUG's printed offsets
{0,1, 2,5, 6,9, 10,13, 14,17} read as field endpoints of a 2-byte pointer +
four 4-byte fields; the MRM Tube protocol sends a **16-byte** OSFILE block
with fields at 0 (load), 4 (execution), 8 (data start or length), 12 (end
address or attributes) and the filename separately `[MRM:4589–4610]`; MRM's
Tube/filing-system section states LOAD/SAVE addresses are **4-byte** values
whose top two bytes select host (&FFFFxxxx), parasite (&JKLMxxxx), shadow
screen (&FFExxxx) or EXEC (&FFFFFFFF) `[MRM:4935–4960]`. For M2 (host-only,
Tube disabled) treat the four fields as 16-bit addresses with top bytes
&FFFF (host) — **measure which bytes the DFS actually reads/writes**.

File attribute bits (NAUG table, 11037–11045, paraphrased): bit0 R (readable),
bit1 W (writable), bit2 E (executable), bit3 L (not deletable), bits4–6 r/w/e
(others), bit7 unused. DFS caveat below.

### 5.2 Operations (A register) `[NAUG:11047–11056]`

| A | Action |
|---|---|
| 0 | save block of memory, returning file length and attributes |
| 1 | write catalogue information for named file |
| 2 | write load address for named file |
| 3 | write execution address for named file |
| 4 | write attributes for named file |
| 5 | read catalogue information |
| 6 | delete named file, returning catalogue information |
| 7 | create empty file of defined size — **"new to the Master series computers"** (NAUG:11062); support on model-b/MOS 1.2 + DFS is `[TBD-T, D8]` |
| 255 | load named file; "if XY+6 contains 0, use specified address" (NAUG:11056) — exact rule ambiguous, `[TBD-T, D4]` |

Per-operation field usage (which of +10…+17 is length vs end address vs
attributes for each A) is not spelled out per operation → `[TBD-T]`; the
M2 fixture should save a known buffer with A=0 and inspect which block fields
the DFS updates, then load it back with A=255.

### 5.3 DFS-specific caveats (critical for §7 tests)

- **Lock flag**: DFS represents file attributes as a single lock bit. NAUG is
  internally inconsistent about which bit drives it: the attribute table note
  says "DFS only uses bit 3: file locked" (11038–11039, garbled across rows)
  while §16.3.3 prose says a file is locked if either the 'you cannot write'
  or 'you cannot delete' bit is set when attributes are written
  `[NAUG:11675–11678; discrepancy D5]` → `[TBD-T]`: save files with each bit
  pattern and check the catalogue lock state (*CAT or OSFILE A=5).
- **File not found**: "The OSFILE call never returns values of 0 or 2;
  instead a 'File not found' error is returned" on DFS `[NAUG:11680–11681]`.
  The mechanism (BRK? message? which vector?) is undocumented →
  `[TBD-T, D6]`. Consequence for §7's missing-file test: the C binding
  cannot rely on A=0 from OSFILE A=5/A=255 on DFS; the fixture must install
  a BRK handler (or capture the error path) and record what actually happens.
- Naming limits: directory names 1 character, file names up to 7 characters,
  disc title up to 12 characters; up to 31 files per disc
  `[NAUG:11684–11695]`.
- DFS also implements OSWORD &7D/&7E/&7F (disc cycle number, disc/directory
  size, FDC command) `[NAUG:11688–11689; Appendix B, 20024–20026]` — useful
  for disc-state probes in disk-full tests.
- **Disc full**: NAUG does not document the return convention for a full disc
  (OSFILE A=0 save, OSGBPB writes) → `[TBD-T, D7]`. **RESOLVED (OSFILE-save
  half — EXIT/BRK S7, run-4): FATAL + MESSAGE-BASED ("Disk full" → MOS error
  path → death; op-0 does NOT return; op-0 A NOT a success indicator —
  catalogue = ground truth). OSGBPB-write half: open. See the §10 D-table.**
  §7's disk-full test must
  measure: error message? BRK? A value? partial transfer? Design the fixture
  to survive whichever occurs (BRK handler + timeout).
- DFS version risk: model-b's DFS ROM is unresolved between dfs09.rom (DFS
  0.90) and dfs226.rom (DFS 2.26) (m0-inventory §9.1/§9.3). DFS 0.90 has a
  documented OSWORD quirk: it intercepts unknown OSWORDs > &80 and assumes
  OSBYTE &7F `[NAUG:4517–4521]`. File-error expectations may differ by DFS
  version → record the DFS ROM hash with every §7 run.

Verification list: A=5 on existing file (A=1 expected) and missing file
(DFS error path, D6); A=0 save of a known buffer (length + attributes in
block; which fields updated); A=255 load round-trip (load/exec address
handling, the XY+6 rule, D4); A=4 attribute write + catalogue lock check
(D5); A=6 delete; A=7 create on model-b (D8); X/Y preservation + register
clobber matrix; disc-full probe (D7); repeated execution (no state leakage).

## 6. OSGBPB — handle-based block I/O

| Item | Convention | Source |
|---|---|---|
| Entry | &FFD1, indirected through &21A (GBPBV); stub `JMP ($021A)` | `[NAUG §16.1.5, 11175–11179; ROM]` |
| Entry registers | A = action; X,Y = address of the 13-byte control block (X=LSB) | `[NAUG:11181–11183]` |
| **Handle location** | **file handle is at XY+0 of the control block — NOT in a register** (the dispatch brief's "handle register convention" is incorrect; OSBGET/OSBPUT are the calls that take the handle in Y) | `[NAUG:11184; §16.1.3/16.1.4, 11128–11129, 11146–11148]` |
| Return | **A, X and Y preserved**; C=0 = successful transfer; C=1 = transfer could not be completed | `[NAUG:11227–11230]` |
| Failure info | On C=1 the block is updated: +5…+8 = number of bytes/names NOT transferred; +1…+4 = next memory address due; +9…+12 = sequential file pointer of next byte due | `[NAUG:11232–11242]` |
| 80186 variant | al = operation, ds:bx → block; cf clear = ok, **cf set = end of file reached before transfer completed** | `[MRM:5594–5604]` |

### 6.1 Control block (13 bytes) `[NAUG:11184–11191; MRM:4612–4620]`

| Offset | Field |
|---|---|
| +0 | file handle (or disc cycle number for A=8) |
| +1…+4 | start address of data / address for returned data (LSB first) |
| +5…+8 | number of bytes to transfer (LSB first) |
| +9…+12 | sequential pointer value to be used (LSB first) |

### 6.2 Actions (A) `[NAUG table, 11200–11223]`

1 = write bytes at the specified sequential pointer; 2 = append at current
pointer; 3 = read from specified position; 4 = read from current position;
5 = read title/option/drive to memory; 6 = read current directory + drive
names; 7 = read current library + drive names; 8 = read file names from the
current directory (+0 = disc cycle number; results are a length-prefixed
filename list per the NAUG layout). M2 needs 1–4 (and 8 optionally for
catalogue tests); 5–7 are Master/NFS-oriented.

EOF nuance: MRM's 80186 wrapper treats "end of file reached before transfer
completed" as C=1 (MRM:5600–5604) — so C=1 is not necessarily an error, it
can mean a short/EOF transfer. Host DFS behaviour for reads past EOF →
`[TBD-T, D10]` (measure: partial transfer + block update expected per
NAUG:11232–11242).

### 6.3 Prerequisite: OSFIND (handle source) `[NAUG §16.1.6, 11245–11281]`

| A | Action | X,Y |
|---|---|---|
| 0 | close: Y=0 all files, Y=handle specific file | — |
| 64 | open for input | XY = filename + CR |
| 128 | open for output (creates if absent; default length 16K DFS / 64K ADFS; existing file → pointer at start) | XY = filename + CR |
| 192 | open for random access | XY = filename + CR |

Return: A = file handle on success; **A = 0 if the file could not be
opened**; X,Y preserved; other registers undefined; flags not documented
`[NAUG:11267–11272]`. BRK caveat: "If a file could not be opened because the
filename was syntactically incorrect, or involves a non-existent directory,
a BRK may be executed with an error message 'Not found error'"
`[NAUG:11278–11281]` — documented BRK path, relevant to §7 missing-file tests
(the fixture needs a BRK handler). 80186 variant: al=op, ds:bx→filename+CR
(al≠0) or ah=handle (al=0); exit al=handle (0=fail), flags undefined,
ds/bx preserved `[MRM:5580–5592]`.

OSGBPB verification list: open via OSFIND (input/output/random); A=3/4 read
round-trip against known data; A=1/2 write + read-back; C=0/C=1 + block
update on short transfer (D10); EOF read; missing file (OSFIND A=0 vs BRK
path); A=8 enumeration (disc cycle number); A/X/Y preservation matrix;
handle hygiene for repeated execution (close with A=0 before exit).

## 7. OSWORD — brief entry (not in the M2 critical path)

| Item | Convention | Source |
|---|---|---|
| Entry | &FFF1, indirected through &20C (WORDV); stub `JMP ($020C)` | `[NAUG §6.3.2, 4493–4495; ROM]` |
| Entry registers | A = OSWORD call number; X,Y = parameter block address (X=LSB) | `[NAUG:4497–4506]` |
| Return | parameters returned **in memory at the same block address**; register/flag preservation not documented → measure | `[NAUG:4508–4509; MRM:5674–5681 "Flags undefined, preserved registers all" (80186)]` |
| Unknown calls | &E0–&FF → USERV (&200); other unknown → paged-ROM service call with A=&08, entry A/X/Y stored at &EF/&F0/&F1 | `[NAUG:4511–4515]` |
| DFS 0.90 quirk | DFS 0.90 (model B only) intercepts unknown OSWORDs > &80 as OSBYTE &7F | `[NAUG:4517–4521]` |
| Clock family | &01 read / &02 write **system clock**; &03/&04 interval timer; &0E/&0F CMOS RTC (Master series) — all XY-block, 5-byte values LSB-first at XY+0 | `[NAUG §19.1–19.4, 16046–16160; Appendix B, 20003–20040]` |

**System clock (&01/&02)** — the 100 Hz (centisecond) tick counter behind
BASIC's TIME; starts 0 at power-up, writable via *TIME / &02 (so a
clock() wrapper reflects those writes). The ROM keeps TWO copies,
incremented alternately (§19.3: dual-clock at &28D, state flag toggles
5/10) — OSWORD &01 reads the current copy safely; never poke &28D
directly. 5 bytes little-endian, +0 = least significant. All Acorn-BBC
models have it (`[NAUG:16046–16063, 16065–16085, 5345–5360]`). This is
the call BeebCC's `clock()` (targets/platform/bbc/clock.c, CLOCKS_PER_SEC
= 100) wraps via the osword() binding — MOS-routine-only, Tube-portable
(owner principle 2026-12-18).

OSWORD &00 (read line) is the one worth documenting now — it is the only
input call with explicit Escape semantics: block = +0,+1 buffer address,
+2 max line length, +3 min acceptable char, +4 max acceptable char; DELETE
(&7F) edits, CTRL-U (&15) clears the line, overlong input ignored with BEL;
exit **C=0 = terminated by RETURN, C=1 = terminated by ESCAPE, Y = line
length including CR if used** `[NAUG §6.2.8, 4276–4311]`. The &00 input
pointer is kept in ZP (location ambiguous in the extracted map — not
load-bearing). DFS OSWORDs &7D/&7E/&7F (disc cycle, disc size, FDC) noted in
§5.3 for disc-state probes. Full call list: NAUG Appendix B, 20003–20040.

## 8. Escape machinery (cross-cutting reference)

| Call | Number | Effect | Source |
|---|---|---|---|
| OSBYTE &7C/124 | clear escape condition | X=0 nothing to clear, X=&FF cleared; A,Y preserved; C undefined | `[NAUG §10.1, 6263–6276]` |
| OSBYTE &7D/125 | set escape condition (simulate press; no event) | A,X,Y preserved; C undefined | `[NAUG §10.2, 6279–6290]` |
| OSBYTE &7E/126 | clear escape + effects (flush buffers, close EXEC files, reset VDU paging/queue, cancel soft-key expansion, stop sound) | X=&FF/0; A preserved; Y,C undefined | `[NAUG §10.3, 6292–6306]` |
| OSBYTE &C8/200 | escape disable (bit 0); BREAK memory-clear (bits 1–7) | read/write, old value in X | `[NAUG §10.4, 6311–6322]` |
| OSBYTE &DC/220 | escape character (default &1B) | read/write, old value in X | `[NAUG §10.5, 6325–6336; §14.18, 10205–10214]` |
| OSBYTE &E5/229 | escape key status (0 = normal action) | read/write | `[NAUG §10.6, 6344–6355]` |
| OSBYTE &E6/230 | escape effects (0 = acknowledged escape performs the §10.3 cleanup) | read/write | `[NAUG §10.7, 6357–6378]` |
| &FF bit 7 | escape flag | read via… (ZP location) | `[NAUG:4754]` |

Escape event: generated when the escape key is pressed (event 6, NAUG:4954,
5013–5016); events are enabled/disabled via OSBYTE &0D/&0E (chapter 7).
Comparison points for the OSRDCH Escape test: OSWORD &00 → C=1 on Escape
(documented); OSBYTE &81 → Y=&1B, C=1 (documented). OSRDCH itself: silent
(D2).

## 9. What the launcher design and §7 tests need from these bindings

**Launcher (PART 3, `artifacts/m1/neg-contract-drafts.txt`)** — the runtime
boundary-check launcher needs, in order:

1. OSBYTE &83/&84/&85 wrappers — IMPL#3 (in flight); measured values feed the
   refusal rule (load_base ≥ OSHWM; load_base + length ≤ HIMEM(mode);
   refuse-and-load-nothing).
2. MODE 7 establishment before final validation — via OSCLI (*MODE) or VDU
   22. OSCLI caveats bind here: CR-terminated string (wrapper appends &0D),
   **flags undefined after the call** (no post-call carry checks), possible
   non-return (use a timeout/known-good command only).
3. Payload load trigger — "OSFILE/OSGBPB *LOAD path or the DFS loader"
   (PART 3). OSFILE A=255 load semantics (§5.2, D4) and the DFS loader route
   must be measured before the launcher depends on either; the launcher must
   not assume A=0-style error returns (D6).
4. Diagnostics via OSWRCH (done, M1) and a nonzero return path (exit/BRK
   dispatch, group E).
5. OSRDCH is NOT needed by the launcher — but every input-reading test
   fixture needs it first (QA#3 scope note), hence the OSRDCH-first ordering.

**§7 test list (PLAN §7: "Test missing files, disk-full conditions, Escape
and repeated execution")**:

- **Missing files**: OSFIND input-open of a missing file → A=0 documented
  (NAUG:11270); syntactically-bad name / non-existent directory → possible
  BRK "Not found error" (documented, NAUG:11278–11281). OSFILE A=5/A=255 on
  a missing file → DFS "never returns 0 or 2", 'File not found' error,
  mechanism undocumented (D6). Fixtures must install a BRK handler and
  record the actual path; do not code the binding to assume A=0 on DFS.
- **Disk-full**: undocumented convention (D7) — measure OSFILE A=0 save and
  OSGBPB A=1/2 write against a full disc; expect possible error message +
  BRK; OSWORD &7E (disc size) / &7D (cycle) as state probes; DFS ROM hash
  must be recorded (0.90 vs 2.26 unresolved, m0-inventory §9.1/9.3).
- **Escape**: OSRDCH Escape behaviour undocumented (D2) — measure with
  &DC/&C8/&7C states; OSWORD &00 C=1-on-Escape is documented and testable
  now; escape flag &FF bit 7 readable; OSBYTE &7D can synthesise the
  condition for deterministic tests.
- **Repeated execution**: file handles must be closed (OSFIND A=0, Y=0 =
  close all) before exit; buffer state flushed (OSBYTE &0F) between fixtures;
  M1's return-path evidence (`break 1914` probe, bem-stream-verdicts.txt) is
  the pattern for "returns cleanly to MOS, second invocation works".

## 10. Discrepancy and ambiguity log (never silently resolved)

| # | Item | Status |
|---|---|---|
| D1 | **OSRDCH no-character semantics**: NAUG defines C=1 only as "error", examples imply blocking, MRM says "error type in al"; empty-queue behaviour undetermined | **RESOLVED — IMPL#4 (V2 decisive): OSRDCH is BLOCKING on an empty queue (RS423, interrupts enabled; C=1 ≠ empty-queue signal); -O0/-Os identical** |
| D2 | OSRDCH Escape behaviour: NAUG silent (contrast OSWORD &00 C=1, OSBYTE &81 Y=&1B/C=1) | **RESOLVED — IMPL#4: ESC pass-through on RS423 (silent). OSWORD2/EXIT-BRK: &00 stores RS423-received ESC as DATA (no termination — keyboard-only escape path, EMU#3b gap); &7D simulation honoured (&00 exits C=1 — NAUG §10.2 confirmed)** |
| D3 | Input-stream default: NAUG:4223 "Default: X=1" (RS423-only, keyboard disabled) contradicts expected Model B behaviour | **RESOLVED — IMPL#4: default input = RS423 (NAUG-consistent); OSWORD S-phase: INFLAG0=01 at boot, &02 X=1 selects+enables (V6 precedent)** |
| D4 | OSFILE control-block field boundaries: NAUG's offset list irregular; 4-byte-field layout derived from workspace size + MRM Tube convention; "if XY+6 contains 0" load rule (NAUG:11056) ambiguous | **RESOLVED — IMPL#5c: op 0 saves [start, end): start +10..+13, END +14..+15 (4-byte host-style, &FF &FF tops tolerated); DFS writes length+attr into the block; op 255 load round-trips via the load-address field (exec-lo=0 rule)** |
| D5 | DFS lock bit: NAUG table note ("bit 3") vs §16.3.3 prose ("'you cannot write' or 'you cannot delete' bit") | **RESOLVED — IMPL#5c/5c2 + CLOSE: BOTH prose readings hold — write enforced (re-save of bit-3 file: "File locked" + death) AND delete fatal (CLOSE osfile6); attr echo +14=$0A (bit 3 written + bit 1 also set — recorded, NAUG says bit 3 only)** |
| D6 | DFS 'File not found' mechanism for OSFILE (never returns 0/2, NAUG:11680): BRK vs message vs other | **RESOLVED — IMPL#5b/5c: A=5 missing → PLAIN A=00 return (NAUG:11680's blanket does NOT hold on the pinned ROMs — ADR 0003, both sides recorded; runner FAIL M by design); vector attribution: MOS generic answered A=5, DFS participates via the filing-system protocol (A=255/LOAD-class: "File not found\r\r" @DFS 0x142A + "Bad program" + termination)** |
| D7 | Disk-full return convention (OSFILE save / OSGBPB write): undocumented | **PARTIAL — EXIT/BRK S7 (OSFILE-save half RESOLVED): full condition FATAL + MESSAGE-BASED ("Disk full" → MOS error path → death; op-0 does NOT return); op-0 A NOT a success indicator (sporadic a=0D on catalogue-CONFIRMED saves F0B/F11 of 24) — catalogue (op 5) = ground truth; 397/400 sectors used at full — matches ACTUAL free space, no capacity anomaly; BRK-chain armed-rescue viability UNMEASURED. OSGBPB-write half: OPEN** |
| D8 | OSFILE A=7 create: "new to the Master series" (NAUG:11062) — model-b/MOS 1.2 + DFS support unknown | **RESOLVED — IMPL#5c + CLOSE: op 7 RETURNS plainly on model-b (a=0x21 measured — NAUG: A undefined) and creates NO catalogue entry (op 5 a=00) — model-b DFS 0.9 accepts the call but does not implement size-defined create (host-style size encoding 00 02 FF FF may be the rejection cause — open)** |
| D9 | OSCLI non-return cases ("may not occur in all cases", NAUG:4552): which commands, on model-b | OPEN — timeout-tested inventory (IMPL#4 measured *FX2,1 + known-returning commands only; the inventory remains open) |
| D10 | OSGBPB C=1: EOF-vs-error distinction (MRM 80186 says EOF → C=1); host DFS behaviour | **RESOLVED — IMPL#5c/5c2: EOF = clean C=1 + block update (op-4 at-EOF; op-3 at-EOF NOT fatal — disambiguator); file length = written bytes (8, not the 16K create-default); far-past-EOF op-3 = FATAL ("File read only"); closed-handle read = FATAL ("Channel"); complete-transfer update: pointer advance + count zeroed; C=1 update rewrites +1..+4 to input_addr − not_transferred (quirk recorded)** |
| D11 | MRM:3590 typo "OSGPBP/GPBPV" (should be OSGBPB/GBPBV) | Resolved — cosmetic; NAUG + ROM agree |
| D12 | Buffer-number encoding: vector calls use ids 0–8 (NAUG:5700) while OSBYTE &80 tabs X=&FF/&FE/… (NAUG:6126–6140) and &98 defers to &80 | OPEN — prefer CNPV in fixtures; verify &98 if used |
| D13 | ROM identity: os12.rom version unresolved (m0-inventory §9.2); DFS ROM version unresolved (§9.1/9.3); DFS 0.90 OSWORD quirk applies if 0.90 is in use | OPEN — OSBYTE 0 probe + record DFS hash per run |
| D14 | OSNEWL(&FFE7)/OSASCI(&FFE3) code sharing | Resolved by ROM inspection + M1 evidence (§2.1) — not a discrepancy |
| D15 | NAUG §6.2.6 "acknowledgement of the error condition should be made" — mechanism unspecified | OPEN — folded into D1/V2 measurement |

## 11. Consolidated on-target verification list

Method pattern: IMPL#3's OSBYTE measurement (`artifacts/m2/`: verdict lines
PASS/FAIL/UNAVAILABLE, source_rev, compiler identity, platform-file hashes).
Each binding gets fixtures under `tests/m2/` (implementer tree), evidence
under `artifacts/m2/`, runs on beebjit + B-Em per the M1 harness conventions
(`docs/hardware/bem-headless.md`, `docs/hardware/beebjit-aslr.md` — note the
beebjit ASLR retry-into-fresh-RUNDIR convention).

| # | Binding | Measurement | Expected evidence |
|---|---|---|---|
| V1–V7 | OSRDCH | §3.6 (queue/no-queue/Interrupts/Escape/clobbers/input-source/D-flag) | carry semantics verdict; clobber matrix; escape verdict |
| V8–V12 | OSCLI | §4 list (XY convention, CR terminator, good/bad command, non-return timeout, flag matrix) | register/flag matrix; non-return inventory |
| V13–V21 | OSFILE | §5 list (A=0/4/5/6/255, missing file, attribute lock, XY+6 rule, A=7, clobbers, repeated) | block-field map; DFS error-path verdict; lock-bit verdict |
| V22–V29 | OSGBPB | §6 list (handle via OSFIND, read/write round-trips, short/EOF transfer, missing file, A=8, clobbers, handle hygiene) | block-update verdict; EOF-vs-error verdict |
| V30 | OSFIND | open input/output/random, missing (A=0), bad syntax (BRK), close | BRK-path verdict |
| V31 | OSWORD | &00 readline incl. Escape C=1; general block form | documented-vs-measured diff |
| V32 | all | ROM stub calls vs vector calls give identical results on target (stub indirection sanity) | one fixture per binding |

Blocking risk for milestone decisions: D1/D6/D7 block the §7 file-error and
input-test design until measured; D13 (ROM identities) blocks definitive
error expectations; none of these block starting the OSRDCH binding itself —
the fixtures ARE the resolution mechanism.

## 12. File provenance

- Written by researcher RSR#2, 2026-12-16, tree `docs/hardware/` only.
- Sources read: NAUG local text (targeted section reads; line refs above),
  MRM local text (vector table, 80186 call summaries, Tube protocols,
  LOAD/SAVE addressing), `os12.rom` byte inspection (read-only; no emulator
  run, no build), M1/M2 context files (`docs/m1-acceptance-map.md`,
  `artifacts/m1/bem-stream-verdicts.txt`, `artifacts/m1/neg-contract-drafts.txt`
  PART 3, `docs/m2-plan.md`, `docs/m2-abi-promotion.md`,
  `artifacts/m2/m2-summary.txt`, `docs/hardware/m0-inventory.md`).
- No source files, PLAN.md, AGENTS.md, framework files, or implementer-tree
  paths were modified. NAUG material is paraphrased throughout per licence.