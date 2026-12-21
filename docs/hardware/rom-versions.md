# ROM Version Identification — D13 Resolution
**Researcher RSR#3** · 2026-12-16 · tree: `docs/hardware/` (read-only elsewhere)

## Purpose

Resolve D13 (mos-bindings.md §10, m0-inventory.md §9): identify exact versions of the three test-prerequisite ROMs (MOS, DFS, BASIC) from local byte inspection, unblocking definitive §7 file-error expectations. Method: read-only byte inspection; no emulator runs needed.

**Licence discipline**: version facts + byte offsets recorded; no long verbatim message excerpts (paraphrase/identify only).

---

## 1. Hash Verification — Both Sets Match Recorded Values

### beebjit set (`build/upstream/beebjit/roms/`)

| ROM | Size | SHA-256 (first 16) | QA#5 recorded (rom-hashes.txt) | Match? |
|---|---|---|---|---|
| os12.rom | 16,384 | `2d9fea69017864f6` | `2d9fea69017864f6…` | ✓ |
| basic.rom | 16,384 | `45bd55dc0f6f0f8f` | `45bd55dc0f6f0f8f…` | ✓ |
| DFS-0.9.rom | 8,192 | `ea8230cf0e93bd87` | `ea8230cf0e93bd87…` | ✓ |
| gxr.rom | 16,384 | `d434f9288b737907` | `d434f9288b737907…` | ✓ |
| acorn_dnfs.rom | 16,384 | `e745e34895225a66` | `e745e34895225a66…` | ✓ |

**Result**: All five QA#5-recorded hashes match current beebjit files byte-for-byte.

### B-Em set (B-Em repo `roms/`, stardot upstream, user workspace)

| ROM | Size | SHA-256 (first 16) | m0-inventory.md recorded | Match? |
|---|---|---|---|---|
| os/os12.rom | 16,384 | `2d9fea69017864f6` | `2d9fea690178…` (line 192) | ✓ |
| general/basic2.rom | 16,384 | `45bd55dc0f6f0f8f` | `45bd55dc0f6f0f8f…` (artifacts/m0/roms-bem.txt; §6.2 table row says "see artifact") | ✓ |
| general/dfs09.rom | 8,192 | `ea8230cf0e93bd87` | `ea8230cf0e93…` (line 196) | ✓ |
| general/dfs226.rom | 16,384 | `83d97c7170b35c26` | `83d97c7170b3…` (line 197) | ✓ |
| os/os01.rom | 16,384 | `b864f6e0ee390d7f` | `b864f6e0ee39…` (line 191) | ✓ |
| os/os51.rom | 16,384 | `d47982c7760f84dc` | `d47982c7760f…` (line 193) | ✓ |

**Cross-set byte-identity** (`cmp` verified):
- os12.rom (beebjit) ≡ os12.rom (B-Em) — **IDENTICAL**
- DFS-0.9.rom (beebjit) ≡ dfs09.rom (B-Em) — **IDENTICAL**
- basic.rom (beebjit) ≡ basic2.rom (B-Em) — **IDENTICAL**
- DFS226 (beebjit) ≡ dfs226.rom (B-Em) — **IDENTICAL**

**Conclusion**: Both emulator sets use identical ROM bytes. M1/M2 evidence recorded hashes are current. No mismatch found.

---

## 2. Per-ROM Identification — Byte Evidence

### 2.1 os12.rom — MOS 1.20

**Decisive evidence**: The string **"OS 1.20"** appears twice:
- Offset **0x2825** (&C825 if mapped at &C000): `4f 53 20 31 2e 32 30 00` = "OS 1.20\0" (NUL-terminated)
- Offset **0x30c2** (&F0C2): `4f 53 20 31 2e 32 30 0d 00` = "OS 1.20\r\0" (CR-terminated)

**Corroborating evidence**:
- Command-name table at offsets 0x1f14–0x1f81 (17 entries, 2-byte parameter codes between names): FX, BASIC, CAT, CODE, EXEC, HELP, KEY, LOAD, LINE, MOTOR, OPT, RUN, ROM, SAVE, SPOOL, TAPE, TV — a small command set consistent with a MOS 1.x-era OSCLI [H: table semantics not decoded]
- Error strings: "Bad address" (0x2269), "Bad command" (0x2312), "File not found" (0x3676), "Bad string" (0x2a91), "Locked" (0x31fb), "Bad ROM" (0x3725)
- 939-byte 1981 acknowledgment/credits string at 0x3c00–0x3fab: opens "(C) 1981 Acorn Computers Ltd." then a thanks-to-contributors passage naming ~50 people/companies (paraphrased; os01.rom carries a variant-wording acknowledgment at 0x3c02 — "Thanks are extended to…")
- "BBC Computer " at offset 0x304 (&C304)
- 16,384 bytes, unpaged, &C000–&FFFF mapping (mos-bindings.md §2.1 already established this via stub decoding + M1 OSNEWL evidence)

**Contrast with os01.rom** (MOS 0.1, hash `b864f6e0ee39…`):
- Banner strings: "BBC Computer " (0x1b13), "(c) 1981 ACORN Computers Limited" (0x3149), "BBC Microcomputer Machine Operating System (MOS)" (0x3175)
- Different acknowledgment wording: "Thanks are extended to…" vs os12's "Thanks are due to…"
- **No explicit version string** found in os01.rom (grep for "OS [0-9]" returned no matches)

**Documentation cross-check**:
- NAUG §24.4.1 (header line 19532; "OSBYTE &00 - Read OS version number" at line 19534): entry X=0 → "Execute BRK, print OS version"; X≠0 → RTS with OS version in X. Exit table: X=0 = OS 1.00 (Early BBC B or Electron OS 1.00); **X=1 = "OS 1.20 or American OS"**; X=2 = OS 2.00 (BBC B+); X=3 = OS 3.2/3.5 (Master 128); A/Y preserved, C undefined.
- NAUG §14.2 (line 9704+) documents OSBYTE &81 as multi-function (read key with time limit / keyboard scan / OS type); its OS-type variant (§24.4.1 block, line 19558, entry X=0/Y=&FF) returns X=&FF for "BBC microcomputer OS 1.00 or 1.20" — **runtime machine-type queries cannot distinguish 1.00 from 1.20**; the static ROM string is what pins the variant.
- NAUG lines 4381, 6184: references to "OS 1.20" (printer control characters on the old OS; OSBYTE &98 old-OS variant)
- m0-inventory.md §9.1 cited NAUG "OS 1.20" at lines 4381, 6184, 19550–19573

**Usage hypothesis [H]**: the NUL-terminated occurrence (&C825) and the CR-terminated occurrence (&F0C2) are plausibly consumed by the OSBYTE &00 X=0 "print OS version" path (or a related identification routine); the exact consumer is not statically verified. Either way the string is ROM self-identification — os01.rom carries no "OS x.yy" string at all (contrast below).

**Director's prior finding** (progress.md line 513): "`dd` on os12.rom confirms 'OS 1.20' @ 0x2825 (16,384 B file); beebjit -terminal routes OSWRCH→stdout via an in-memory os12.rom patch; os12.rom = 'OS 1.20' @ 0x2825 — static resolution of the PLAN §2 MOS-version question."

**Correction to m0-inventory.md §9.1**: The statement "no extractable version string" is **incorrect**. The string "OS 1.20" is present at two offsets (0x2825, 0x30c2). The earlier extraction likely missed it due to grep filtering or incomplete string enumeration.

**Confidence**: **HIGH** (static byte inspection, two independent occurrences, documentation corroboration). Runtime confirmation via OSBYTE-0 probe (IMPL#4, in flight) would upgrade to measured fact.

---

### 2.2 dfs09.rom / DFS-0.9.rom — DFS 0.90

**Decisive evidence**: The string **"DFS 0.90"** appears at offset **0x19d0**: `44 46 53 20 30 2e 39 30 0d` = "DFS 0.90\r"

**Header strings** (offsets 0x00–0x11):
- 0x08: `5a 44 46 53 00` = "ZDFS\0" (internal identifier)
- 0x0d: `30 2e 39 30 00` = "0.90\0" (version)
- 0x12: `28 43 29 6c` = "(C)l" (copyright marker, partial)

**Additional version strings**:
- 0x132b: `41 63 6f 72 6e 20 44 46 53 0d 0d` = "Acorn DFS\r\r"
- 0x142a: "File not found" (complete message, relevant to §7 D6)
- 0x1a0a: "Syntax: " (DFS CLI command help)
- Error messages: "Disk " (0x1b), "Bad " (0x25), "File " (0x2e), "Disk changed" (0x1b3), "not found" (0x27a)
- DFS CLI commands (0x573–0x661): LOADRUN, EXEC, ACCESS, BACKUP, COMPACT, COPY, DELETE, DESTROY, DRIVE, ENABLE, INFO, RENAME, TITLE, WIPE, BUILD, DISC, DUMP, LIST, TYPE, DISK, UTILS
- "Too many files open" (0xeee), "Catalogue full" (0xa08)

**Size**: 8,192 bytes (8271 FDC era; DFS 2.26 is 16,384 bytes).

**Contrast with DFS226 / dfs226.rom** (hash `83d97c7170b3…`):
- Header: "{DFS" (0x8), "2.26" (0xd), "(C)1985 Acorn" (0x12)
- "Acorn 1770 DFS" (0x155b)
- "DFS 2.26" (0x2110)
- "Acorn OS " (0x3f4f)
- 16,384 bytes (1770 FDC era)

**Variant: E00DFS090** (hash `b2a463bb73a4ec15…`, 8,192 bytes):
- Header: "ZDFS" (0x8), "0.90" (0xd) — same as DFS-0.9.rom
- 0x132b: "E00 DFS  " (vs DFS-0.9.rom's "Acorn DFS")
- Byte diff from DFS-0.9.rom: **499 differing bytes** (likely mapping/variant for different hardware context)

**Contrast with acorn_dnfs.rom** (hash `e745e3489522…`, 16,384 bytes):
- **NOT DFS 0.90** — self-identifies as "DFS,NET" (0x9), "NFS 3.60" (0x20c), "DFS 1.20" (0x3a2c)
- This is a network/file-server ROM, not the test-prerequisite DFS

**M1/M2 harness config** (bem-headless.md, progress.md lines 257–259):
- B-Em [model_03] "BBC B w/8271 FDC": `fdc=i8271`, `os=os12`, `rom13=dfs09`, `rom15=basic2`, `rom14=vdfs`
- beebjit: uses DFS-0.9.rom (same bytes as B-Em dfs09.rom)
- **DFS 0.90 is the test-prerequisite DFS** for M1/M2

**Confidence**: **HIGH** (explicit version string, size consistent with 8271 era, harness config confirms pairing).

---

### 2.3 basic2.rom / basic.rom — BBC BASIC II (1982)

**Decisive evidence**: Header strings at offsets 0x09–0x1f:
- 0x09: `42 41 53 49 43 00` = "BASIC\0"
- 0x0f: `28 43 29 31 39 38 32 20 41 63 6f 72 6e 0a 0d 00` = "(C)1982 Acorn\n\r\0"

**Keyword table** (strings extraction, partial list from offsets 0x80+):
ADVAL, AUTO, BGET, BPUT, COLOUR, CALL, CHAIN, CHR$, CLEAR, CLOSE, COUNT, DATA, DEG, DELETE, DRAW, ENDPROC, ENVELOPE, ELSE, EVAL, ERROR, FALSE, GOTO, GET$, GOSUB, GCOL, HIMEM, CINPUT, INKEY$, INKEY, INSTR(, LIST, LINE, LOAD, LOMEM, CLOCAL, LEFT$(, MID$(, MODE, …

**Contrast with other BASIC ROMs** (b-em set):
- **basic1.rom** (hash `6dccf62d34a90fc1…`, 16,384 bytes): header "(C)1981 Acorn\n\r\0" (offset 0xf)
- **basic48.rom** (hash `360a1c77e195ecec…`, 16,384 bytes): header "(C)1986 Acorn\n\r\0" (offset 0xf)
- **basic4.rom** (hash `a988eb52b8bfc697…`, 16,384 bytes): header "BASIC\0" + "4r32\0" + "(C)1988 Acorn" (offsets 0x9–0x1f)

**Keyword diff** (basic1 vs basic2, sorted string comparison + counts):
- Only in basic2: "(C)1982 Acorn" (basic1 carries "(C)1981 Acorn" instead) — the copyright year is the clearest byte-level discriminator.
- Keyword-like uppercase string counts are similar (basic1: 75, basic2: 77 under `^[A-Z$()]{3,8}$`) — the keyword set is **not** a clean discriminator; do not rely on it.
- The ROM does not literally contain "II": the "BASIC II" label is an inference from the 1982 date + B-Em's filename (`basic2`) + BASIC II-era features in the keyword list (BGET/BPUT, ENVELOPE, GCOL, INSTR( — historical correspondence [H], not verified here).

**Size**: 16,384 bytes (consistent with BASIC II).

**Confidence**: **HIGH** for "BASIC, (C)1982 Acorn" (measured bytes); the "II" label is high-confidence inference (1982 date + B-Em filename + harness config), not a literal string in the ROM.

---

## 3. D13 Resolution Status

**m0-inventory.md §9 discrepancy log**:
- §9.1: "os12.rom has no extractable version string. **Open:** decide which MOS the model-b profile qualifies against and confirm os12.rom's version (probe: OSBYTE 0 / `*FX0` under B-Em once emulator runs are permitted; cross-check original manuals)."
- §9.3: "Which DFS ROM pairs with model-b? Candidates: dfs09.rom (DFS 0.90, 8271 FDC era) with b-em model 2/3, or dfs226.rom (DFS 2.26, 1770 FDC) with model 5. The pairing is a hardware decision requiring documentation + reproducing test. [Open]"

**mos-bindings.md §10 D13**: "ROM identity: os12.rom version unresolved (m0-inventory §9.2); DFS ROM version unresolved (§9.1/9.3); DFS 0.90 OSWORD quirk applies if 0.90 is in use | OPEN — OSBYTE 0 probe + record DFS hash per run"

### Resolution

**D13 is RESOLVED (statically)**:

1. **MOS**: os12.rom = **MOS 1.20** (byte evidence: "OS 1.20" at 0x2825, 0x30c2; documentation: NAUG §24.4.1 OSBYTE &00 exit X=1 = "OS 1.20 or American OS"; director's prior finding confirmed "OS 1.20" @ 0x2825).
   - **Correction**: m0-inventory.md §9.1's "no extractable version string" is incorrect; the string exists.
   - **Runtime confirmation**: IMPL#4's in-flight OSBYTE-0 probe is expected to return X=1 per NAUG §24.4.1. Whether MOS 1.20 itself implements OSBYTE &00 is part of what the probe verifies — any deviation from X=1 is a finding to record, not a contradiction of the static identification. The byte string "OS 1.20" (not "OS 1.00") pins the variant statically, because no runtime query distinguishes 1.00 from 1.20 (&81 OS-type returns X=&FF for both).

2. **DFS**: dfs09.rom / DFS-0.9.rom = **DFS 0.90** (byte evidence: "DFS 0.90" at 0x19d0, "0.90" at 0xd, "Acorn DFS" at 0x132b; size 8,192 bytes = 8271 era; M1/M2 harness config uses rom13=dfs09 with fdc=i8271).
   - **DFS 2.26** (dfs226.rom, 16,384 bytes, "DFS 2.26" at 0x2110) is **not** the test-prerequisite DFS.
   - **acorn_dnfs.rom** is not DFS 0.90 (it's "NFS 3.60"/"DFS 1.20" — network ROM).

3. **BASIC**: basic2.rom / basic.rom = **BBC BASIC II (1982)** (byte evidence: "(C)1982 Acorn" at 0xf; keyword set; B-Em config names it basic2).

**Remaining open items**:
- **Runtime MOS version confirmation**: IMPL#4's OSBYTE-0 probe (in flight); expected X=1 per NAUG §24.4.1; deviation = finding to record.
- **DFS error paths (§7 D6/D7)**: "File not found" message exists in both MOS (0x3676) and DFS 0.90 (0x142a); the exact mechanism (BRK vs return vs message) still requires on-target measurement with a BRK handler fixture.
- **DFS OSWORD quirk**: NAUG:4517–4521 documents that DFS 0.90 intercepts unknown OSWORDs > &80 as OSBYTE &7F. This quirk **applies** (DFS 0.90 is in use). Fixtures must account for this.

---

## 4. §7 File-Error Expectations — Implications

**DFS version semantics**: **DFS 0.90** (dfs09.rom, hash `ea8230cf0e93bd87…`) applies to all M1/M2 runs. Record this hash with every §7 run (per mos-bindings.md §5.3 recommendation).

### 4.1 Missing files (D6)

- **OSFILE A=5/A=255 on missing file**: NAUG:11680–11681 states "The OSFILE call never returns values of 0 or 2; instead a 'File not found' error is returned" on DFS.
  - The string "File not found" exists in both MOS (0x3676) and DFS 0.90 (0x142a).
  - **Mechanism still undocumented**: BRK? Message? Which vector? → `[TBD-T, D6]`.
  - **Fixture requirement**: Install a BRK handler; record what actually happens; do not code the binding to assume A=0 on DFS.

- **OSFIND input-open of missing file**: NAUG:11270 documents A=0 on failure. NAUG:11278–11281 documents a possible BRK path with "Not found error" for syntactically-bad names / non-existent directories.
  - **Fixture requirement**: Test both paths; record register/flag state.

### 4.2 Disk-full (D7)

- **Return convention undocumented** (NAUG does not document OSFILE A=0 save or OSGBPB A=1/2 write on full disc).
  - **Fixture requirement**: Measure error message? BRK? A value? Partial transfer? Design fixture to survive whichever occurs (BRK handler + timeout).
  - **State probes**: DFS 0.90 implements OSWORD &7D/&7E/&7F (disc cycle, disc size, FDC command) — useful for disc-state probes before/after full-disc tests.

### 4.3 Escape (D2)

- **OSRDCH Escape behaviour undocumented** (NAUG silent; contrast OSWORD &00 C=1, OSBYTE &81 Y=&1B/C=1).
  - ROM identity does not affect this — D2 remains `[TBD-T]`.
  - **Fixture requirement**: Measure with &DC/&C8/&7C states; OSWORD &00 C=1-on-Escape is documented and testable now.

### 4.4 Repeated execution

- **File handles must be closed** (OSFIND A=0, Y=0 = close all) before exit.
- **Buffer state flushed** (OSBYTE &0F) between fixtures.
- M1's return-path evidence (`break 1914` probe, bem-stream-verdicts.txt) is the pattern for "returns cleanly to MOS, second invocation works".

### 4.5 DFS 0.90 OSWORD quirk

- **Applies**: DFS 0.90 intercepts unknown OSWORDs > &80 as OSBYTE &7F (NAUG:4517–4521).
- **Fixture requirement**: OSWORD tests must account for this quirk; do not assume standard MOS 3.x behaviour for unknown OSWORD numbers.

---

## 5. Discrepancy Log — Corrections and Notes

### 5.1 m0-inventory.md §9.1 correction

**Original claim**: "os12.rom has no extractable version string."

**Correction**: The string "OS 1.20" is present at offsets 0x2825 and 0x30c2. The earlier extraction likely missed it due to grep filtering (e.g., requiring 3+ consecutive letters, which "OS 1.20" does not satisfy) or incomplete string enumeration.

**Status**: Resolved by byte inspection; director's prior finding (progress.md line 513) already recorded the discovery.

### 5.2 m0-inventory.md §9.3 resolution

**Original claim**: "Which DFS ROM pairs with model-b? Candidates: dfs09.rom (DFS 0.90, 8271 FDC era) or dfs226.rom (DFS 2.26, 1770 FDC). [Open]"

**Resolution**: **dfs09.rom (DFS 0.90)** is the M1/M2 baseline (B-Em [model_03] config: `fdc=i8271`, `rom13=dfs09`; beebjit uses DFS-0.9.rom — same bytes). DFS 2.26 is not the test-prerequisite DFS.

**Status**: Resolved; harness config + byte evidence confirm DFS 0.90.

### 5.3 os51.rom banner (out of scope, context only)

**Observation**: os51.rom (hash `d47982c7760f…`) self-identifies as "Acorn MOS" (0x2011) + "MOS 5.10" (0x301b).

**Context**: NAUG §24.4.1's OS-type variant of OSBYTE &81 (block at line 19558; §14.2 at line 9704+ documents &81's multi-function nature — read key / keyboard scan / OS type) returns X=&F5 for "Master Compact OS 5.10". This corroborates os51.rom = MOS 5.10 (Master Compact). The same table returns X=&FF for "BBC microcomputer OS 1.00 or 1.20" — it cannot distinguish 1.00 from 1.20. Out of D13 scope (model-b only); relevant for later profiles.

**Status**: Banner confirmed; identity open vs Master Compact expectations (m0-inventory §9.2). Not blocking D13.

### 5.4 acorn_dnfs.rom identity

**Observation**: acorn_dnfs.rom (hash `e745e3489522…`) self-identifies as "DFS,NET" (0x9), "NFS 3.60" (0x20c), "DFS 1.20" (0x3a2c).

**Note**: This is **not** DFS 0.90 — it's a network/file-server ROM. QA#5 recorded its hash, but it is not a test-prerequisite DFS. If any test run used it as the "DFS", expectations would be completely different.

**Status**: Identified; not used in M1/M2 harness (which uses DFS-0.9.rom).

### 5.5 E00DFS090 variant

**Observation**: E00DFS090 (hash `b2a463bb73a4ec15…`, 8,192 bytes) is a DFS 0.90 variant that self-identifies as "E00 DFS  " at offset 0x132b (vs DFS-0.9.rom's "Acorn DFS"). Byte diff from DFS-0.9.rom: 499 differing bytes.

**Note**: This variant exists in the beebjit ROM set but is not used in M1/M2 harness (which uses DFS-0.9.rom). The "E00" identifier likely indicates a different hardware mapping context.

**Status**: Identified; not used in M1/M2; no action required.

### 5.6 vdfs.rom (B-Em virtual DFS)

**Observation**: B-Em [model_03] loads `rom14=vdfs` (hash not recorded in m0-inventory; file size 5,635 bytes, modified 2024-07-14). Strings: "B-Em VDFS" (0x9), "(C) 2018-2023 Steve Fosdick, GPL3" (0x1c), "Virtual DFS" (0x42).

**Note**: vdfs is a **B-Em-specific virtual DFS implementation** (GPL3, not an Acorn ROM). It is loaded alongside the real Acorn DFS 0.90 (rom13=dfs09). The interaction between vdfs and dfs09 (which claims the disc?) is not documented in the M1/M2 records.

**Status**: Identified as B-Em virtual DFS; interaction with dfs09 remains open (not blocking D13, but relevant for §7 disc I/O tests if vdfs intercepts disc operations).

---

## 6. Provenance

- **Written by**: Researcher RSR#3, 2026-12-16, tree `docs/hardware/` only.
- **Sources read**:
  - ROM byte inspection: `build/upstream/beebjit/roms/` (os12.rom, DFS-0.9.rom, basic.rom, DFS226, E00DFS090, acorn_dnfs.rom, gxr.rom), B-Em (stardot upstream) `roms/` in user workspace (os/os12.rom, os/os01.rom, os/os51.rom, general/dfs09.rom, general/dfs226.rom, general/basic1.rom, general/basic2.rom, general/basic4.rom, general/basic48.rom, general/vdfs.rom)
  - Hash records: `/tmp/opencode/qa-m2-audit/rerun/rom-hashes.txt` (QA#5), `artifacts/m0/roms-bem.txt` (M0 inventory)
  - Documentation: `references/New_Advanced_User_Guide.txt` (NAUG §24.4.1 OSBYTE &00 at lines 19532–19556; §14.2 OSBYTE &81 at lines 9704–9730; "OS 1.20" references at lines 4381/6184/19550–19573), `references/Master_Reference_Manual.txt` (Watford ARM, "Spec as MOS 1.2" from line 7679+)
  - Harness config: B-Em `b-em.cfg` (stardot upstream tree, user workspace; [model_03]), `docs/hardware/bem-headless.md`, `docs/progress.md` (lines 257–259, 507–513, 615–632, 1100–1120), `docs/m2-plan.md`
  - Prior findings: `docs/hardware/mos-bindings.md` (§2.1 ROM inspection, §10 D13), `docs/hardware/m0-inventory.md` (§6.2 ROM identities, §9 discrepancy log), `artifacts/m0/emulator/M0-RESULTS.txt`, `artifacts/m1/neg-contract-drafts.txt`, `artifacts/m2/run-m2-console.txt`
- **Methods**: `strings -t x`, `xxd` (hexdump), `sha256sum`, `cmp` (byte comparison), `grep` (byte patterns), `comm` (set differences). No emulator runs; no builds; no source modifications.
- **Licence compliance**: Version facts + byte offsets recorded; long message strings paraphrased/identified (not pasted verbatim). ROMs themselves are not committed (hashes only).

---

## 7. Summary

**D13 is RESOLVED (statically)**:
- **MOS**: os12.rom = MOS 1.20 ("OS 1.20" at 0x2825, 0x30c2)
- **DFS**: dfs09.rom / DFS-0.9.rom = DFS 0.90 ("DFS 0.90" at 0x19d0; 8,192 bytes; 8271 era)
- **BASIC**: basic2.rom / basic.rom = BBC BASIC II (1982) ("(C)1982 Acorn" at 0xf)

**§7 implications**:
- DFS 0.90 semantics apply (record hash `ea8230cf0e93bd87…` with every run)
- Missing-file tests: "File not found" message exists in both MOS and DFS; mechanism (BRK vs return) still requires on-target measurement
- Disk-full tests: return convention undocumented; fixture must survive BRK/message/return
- Escape tests: unaffected by ROM identity; D2 remains open
- DFS 0.90 OSWORD quirk applies: unknown OSWORDs > &80 intercepted as OSBYTE &7F

**Remaining open items**:
- Runtime MOS version confirmation (IMPL#4 OSBYTE-0 probe, in flight)
- DFS error paths (D6/D7) require on-target measurement with BRK handler
- vdfs vs dfs09 interaction (if vdfs intercepts disc operations) remains open (not blocking D13)

**Confidence**: HIGH for all three ROM identifications (byte evidence + documentation corroboration + harness config confirmation).

## Post-report resolution: VDFS claim order (EMU#2 + director runtime confirmation, 2026-12-16)

The §5.6 open item (vdfs.rom loaded alongside dfs09 — which claims disc
operations?) is **RESOLVED**: **DFS 0.90 (rom13) mediates under the
harness config; VDFS (rom14) is INERT at `vdfsenable=false`** (config
gate config.c:215 + serv_boot decline vdfs.c:5054-5056 + command gating
:5014-5027; slot priority 14>13 would favour VDFS only IF enabled).
Runtime confirmation (BOTH directions, director, 2026-12-16): baseline
run (false) shows "Acorn DFS" banner + disc catalog ("BEEBCC M1 (01"
@ 7D40) + SSD-sourced HELLO; contrast run (true, cfg flipped +
restored) shows the HOST-filesystem catalog (WR/r NFS attributes) +
VDFS BRK error path at &0100. **M1 B-Em evidence: pure DFS 0.90 —
valid, stands.** §7 hazard + responder-check guard + run-metadata
discipline recorded in docs/hardware/bem-headless.md; full record:
artifacts/vdfs/VERDICT.md.

---

*Report by researcher RSR#3, 2026-12-16. Facts above are measured on this machine or in local ROM files unless labelled [D]/[H]. Nothing outside `docs/hardware/` was modified; no ROMs or disc images were moved, renamed or altered.*
