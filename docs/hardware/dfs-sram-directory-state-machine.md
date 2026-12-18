# DFS SRAM 1.04 directory state machine — latch sites, paging model, discrepancy register

Milestone: M6 row 9 (D7, row-5 follow-up). Agent: researcher (Strata). Date: 2026-12-18.
Contract: docs/m6-plan.md D7 ("dfs.rom ~$3108-$3168, latch $FE30/$F4"); PLAN.md §14 register.
Scope per director: record VERIFIED latch-site facts + beebjit paging model + the D-A..D-F
discrepancy register. Further disassembly is OUT OF SCOPE. This record separates
**MEASURED FACT** (re-derived this session), **DOCUMENTED CLAIM** (from M5/M6 records, not
re-derived), and **HYPOTHESIS** (not proven). Companion evidence:
`/tmp/opencode/beebcc-check/m6-d7-report.txt` and scratch `/tmp/opencode/beebcc-check/m6-d7/`.

---

## 1. ROM identity — MEASURED FACT

- File: `build/upstream/beebjit/roms/mos3.20/dfs.rom` (the `-master` leg image).
- sha256 `dea28edbd297244384c694879b5c36f830da122b141028236c03544361e1d5e7`, 16384 bytes.
  [MEASURED: `sha256sum`, `stat`]
- Header reset vector: `jmp $AB9F`. Name/version strings "DFS\0", "2.24\0", "(C)1985 Acorn".
  [MEASURED: xxd]
- Banner **"SRAM 1.04"** at file offset `0x2A65`, followed by the SR* command help strings:
  `SRDATA <id.>`, `SRLOAD <filename>`, `SRREAD`, `SRROM`, `SRSAVE`, `SRWRITE` — all taking
  `<id.>` bank ids. [MEASURED: xxd @0x2A65]
- GAP note: `docs/hardware/rom-versions.md` catalogues DFS-0.9.rom / DFS226 / vdfs.rom but
  does NOT cover this mos3.20 `dfs.rom`. Feeds discrepancy **D-A**.

## 2. beebjit address / paging model — MEASURED FACT (source-verified)

From `build/upstream/beebjit/bbc.c`, `config.c`, `main.c`:

- OS ROM mapped at guest `&C000-&FFFF` (`k_bbc_os_rom_offset = 0xC000`).
- Sideways window `&8000-&BFFF` is a **copy-based** window over 16 KB slot shadows
  (`bbc_sideways_select`, bbc.c ~line 748) — NOT B-Em's lazy paging (feeds **D-F**).
- `-master` ⇒ extended addressing; ROMSEL 0–F map 1:1; **ROMSEL = 9 ⇒ guest address =
  file offset + $8000** (this is why the dfs.rom latch sites are read at file offset + $8000).
- `-master` presets banks 4–7 as sideways RAM (config.c). The library's "banks 5–7 ⇒ EBUSY"
  is **library policy**, not a beebjit constraint.
- `beebjit -test-map` exists (main.c:334) — would print the address map and settle the
  residency questions **D-B/D-C** (PENDING; must capture stdout BEFORE the known &FEE2 exit
  segfault, rc=139, M6-1 record).

Cross-reference: `docs/hardware/master128-sideways-shadow-recon.md` (ROMSEL/latch &FE30,
copy vs pseudo windowing) and `docs/hardware/beebjit-aslr.md`.

## 3. SR* command set — MEASURED FACT

The banner (offset 0x2A65) lists six SR* commands, all bank-id (`<id.>`) addressed:
SRDATA, SRLOAD, SRREAD, SRROM, SRSAVE, SRWRITE. The M5 library reaches these via OSWORD &42
(pseudo-mode) and `*SRDATA` for reserve. [MEASURED: xxd; documented use: M5-2 records]

## 4. Latch sites $3107–$315F — MEASURED FACT (hand-decoded this session)

Four `$FE30` (ROMSEL) latch sites, all file offsets within `$3107–$315F` (matches the task
premise "$3108–$3168"). Under ROMSEL=9 the guest address is file offset + $8000. Bytes
re-decoded BY HAND this session (mitigates **D-E** for the latch opcodes themselves):

| File off | Bytes | Mnemonic | Role |
|---|---|---|---|
| `$3109` | `8C 30 FE` | `STY $FE30` | LATCH 1 — select bank Y |
| `$3112` | `8E 30 FE` | `STX $FE30` | LATCH 2 — restore bank X |
| `$3144` | `8D 30 FE` | `STA $FE30` | LATCH 3 — destination-bank select |
| `$315D` | `8D 30 FE` | `STA $FE30` | LATCH 4 — restore bank |

Primitive structure (byte-level; opcodes hand-verified, control-flow from the homegrown
disassembler — **D-E** caveat applies to the full control flow):

- **Primitive A (`$3107`–`$3115`)** — byte-poke trampoline:
  `STY $00F4` (save) → `STY $FE30` (LATCH: bank Y) → `LDY #$00` → `STA ($00BA),Y` (poke byte
  A into the address pointed to by `$BA`) → `STX $00F4` (restore) → `STX $FE30` (LATCH: bank
  X) → `RTS`. Selects bank Y, writes ONE byte via the indirect pointer `$BA`, restores bank X.
- **Primitive B (`$3116`–`$3136`)** — table-driven ~15-byte copy:
  `STA $00BF` → push X/Y → `LDX $00F4` → `LDA $0DF0,X` (low-RAM table indexed by `$F4`) →
  set pointer `$B1`/`$B0` → `LDY #$0E` → loop `LDA $B107,Y` / `STA ($B0),Y` / `DEY` / `BPL`
  (15 iterations). NOTE: `LDA $B107,Y` reads the `$B1xx` region as DATA — under the
  &8000-base residency model this region is code; feeds **D-C**.
- **Primitive C (`$3137`–`$3162`)** — page copier:
  `JSR $ACAF` → restore X/Y → `STA $00F4` → `STA $FE30` (LATCH 3, destination bank) →
  page loop `LDA ($B1),Y` / `STA ($B3),Y` / `INY` / `DEX` / `CPY $B5` / `BNE` →
  `STA $00F4` → `STA $FE30` (LATCH 4, restore) → `JMP $B182` (tail).

**Mechanism hypothesis (NOT proven):** `$F4` carries the target bank id; `$FE30` selects the
visible sideways bank. The SR* transfers route through these latches. A transfer whose
prime/scratch buffer sits LOW (< ~&4900) perturbs the directory window/bank state — this is
the M5-2c W3/X2 quirk (documented claim C1 below), and it is why large/chunked transfers via
the library's low scratch misbehave.

## 5. Directory state-machine mechanism — HYPOTHESIS (not proven)

- H: the four latch routines implement bank selection/restore around byte-poke, block-copy,
  and page-copy primitives; the "directory" state is the `$F4`/`$FE30` pairing plus the
  window mapping. A low-buffer transfer flips this state (M5-2c dbg17/dbg11 observations).
- This is consistent with, but NOT proven by, the byte-level decode. The full state machine
  (how `$F4` is set per SR* command, how the directory window is recomputed) is OUT OF SCOPE
  for this record and remains OPEN.

## 6. Code-residency paradox — HYPOTHESIS (D-B)

Under the copy-based &8000-&BFFF window model, a `STA $FE30` executed FROM code resident in
&8000-&BFFF would page DFS's own code OUT mid-execution. Candidate resolutions (all
HYPOTHESIS, unresolved):
1. The latch routines run from a trampoline / permanently-visible caller area, not from the
   paged window.
2. The &8000-base assumption is wrong for these routines (different residency).
3. beebjit's copy-based window masks the paradox (the copy keeps the code visible).
`beebjit -master -test-map` (stdout captured before the &FEE2 segfault) would settle this.
Primitive B's `LDA $B107,Y` (D-C) is the same residency question in data form.

---

## 7. Discrepancy register D-A .. D-F

| ID | Statement | Type | Status |
|---|---|---|---|
| **D-A** | ROM naming/version conflict: file `dfs.rom` / header "DFS 2.24" / banner "SRAM 1.04" / project name "DFS SRAM 1.04". rom-versions.md does not cover this image. | MEASURED (conflict is real); authoritative string OPEN | OPEN |
| **D-B** | Code-residency paradox: `STA $FE30` from &8000-&BFFF pages DFS's own code out. | HYPOTHESIS | OPEN — `-test-map` would settle |
| **D-C** | Primitive B `LDA $B107,Y` reads code-as-data under the &8000-base model (desync or wrong residency). | HYPOTHESIS | OPEN — `-test-map` would settle |
| **D-D** | "Buffers ≥ &5000 pass" was established ONLY on the small-length sd-bound surface; large-transfer fidelity NEVER established (emulators OR real hardware). | MEASURED scope-limit | OPEN — load-bearing caveat for the srcopy verdict |
| **D-E** | Disassembly from a homegrown, UNVERIFIED 6502 disassembler (`m6-d7/dis6502.py`); linear sweep, self-consistent. Latch opcodes hand-re-checked this session; full control flow not independently verified. | METHOD caveat | PARTIALLY mitigated |
| **D-F** | B-Em vs beebjit divergence on sd-bound (guest death/timeout vs completion) on the SAME ROMs; no clean cross-emulator "pass" reference for large transfers. | MEASURED (M5-2) | OPEN |

---

## 8. Relationship to the srcopy failure (M6-4a) — MEASURED FACT + HYPOTHESIS

MEASURED (preserved runs; §9 failing runs preserved):
- **Single 4096 B** pseudo transfer (m6-srcopy-2 / `m6-4a-srcopy-probe-16m.txt`): COMPLETES,
  `SRCOPY-RC=00`, `SRCOPY-CK=0000` vs oracle `F800` — the ROM returned success but the
  read-back is ALL ZEROS (silent data loss).
- **Chunked 256 B** variant (m6-srcopy-3): `SRCOPY-BEGIN` ~7M, DONE/CK absent at 16M AND 40M;
  capture ends with MOS CLI prompts (`>`) after BEGIN. The `>` appears at a FIXED cycle
  (~7.5–8M) independent of the total budget (b7M none, b8M/b16M/b40M present) ⇒ **crash /
  control-return to CLI, NOT an infinite loop**; it occurs EARLY inside `bbc_sd_copy`
  (~0.5–1M cycles after BEGIN).
- **P4 length sweep** (this session, scratch `m6-d7/p4/`; committed srcopy.c rebuilt at
  WB_N=256/512/1024/4096, bench/ untouched, canon trio + -master @16M):

  | WB_N | rc | markers | CK (expected) | crash | mechanism |
  |---|---|---|---|---|---|
  | 256 | 0 | …DONE/RC/CK | 0000 (7F80) | no | silent loss |
  | 512 | 0 | …DONE/RC/CK | 0000 (FF00) | no | silent loss |
  | 1024 | 1 | SETUP/BEGIN only | — | **yes** | beebjit `BAILING: NOP abs (8)` (invalid opcode $08) |
  | 4096 | 0 | SETUP/BEGIN + `>` | — | **yes** | control-return to CLI |

  MEASURED: crash threshold between WB_N=512 and 1024; crash mechanism = **PC corruption
  executing invalid opcode $08** (beebjit JIT bail) — direct corroboration of the residency
  fault (D-B). Silent loss (all-zero readback) occurs at **every** N — the transfer does not
  land regardless of length, so silent loss is the PRIMARY length-INDEPENDENT defect and the
  crash (N≥1024) is a SECONDARY length-DEPENDENT consequence. Crash correlates with the number
  of 256-B chunks (N/256 = 2/4/16): more chunks ⇒ more OSWORD &42 / `$FE30` latch operations ⇒
  higher chance the directory state perturbs code residency. beebjit's bail-on-$08 presentation
  is beebjit-specific (real hardware may treat $08 as a NOP), but the PC corruption is real.

DOCUMENTED CLAIMS (M5/M6 records, not re-derived here):
- C1: M5-2c W3/X2 quirk is INHERENT to DFS SRAM 1.04 (library code unchanged; dbg17 threshold
  prime W-src &4800 FAILS / &5000 passes; dbg11 R-dst low also triggers).
- C2: Owner real hardware reported sideways RAM OK in M5 — but M5 used SMALL transfers.
- C3: "≥ &5000 pass" = small-length sd-bound only (D-D).

HYPOTHESIS (isolation): the srcopy failure is a DFS SRAM 1.04 directory-state-machine /
large-transfer interaction, NOT workload misuse (the workload follows the M5-2 contract and
only exceeds the PROVEN surface by using large transfers). It is NOT cleanly a library logic
defect (the library reports the ROM's return verbatim; its low scratch merely exposes the
inherent limitation) NOR confirmed as a pure beebjit artifact (real-hardware large-transfer
behavior is untested; B-Em diverges). Full verdict weighing: report §5.

## 9. OPEN items / next actions

1. **P4 length sweep** — PARTIALLY DONE this session (chunked surface, WB_N=256/512/1024/4096:
   crash threshold 512→1024; crash = invalid opcode $08 / PC corruption; silent loss at all N).
   STILL OPEN: (a) single-transfer surface sweep (needs the single-4096 source form, not the
   committed chunked srcopy.c); (b) buffer-ADDRESS sweep across the &5000 boundary (srcopy
   buffers fixed at &5000/&6000); (c) which leg (seed write vs copy) fails — silent loss at
   all N suggests the SEED WRITE not landing (W3/X2 low-scratch).
2. Crash PC capture (beebjit `-debug` interactive, or a trace harness) to name the faulting
   instruction (BRK/undefined opcode) — confirms the early-crash mechanism.
3. `beebjit -master -test-map` (stdout before the &FEE2 segfault) — settles D-B/D-C.
4. Real-hardware or clean cross-emulator LARGE-transfer reference — closes D-D, settles the
   emulation-artifact hypothesis.
5. Library hardening candidate (re-prime on reserve; raise/avoid low scratch; chunk-length
   cap) — REPORT-ONLY; `lib/` untouched.

D7 is a correctness quirk, not a performance fix; M6 close does NOT depend on it
(docs/m6-plan.md D7). PLAN.md row 9 is NOT checked off on this session's basis alone.