# SPEC.md — BeebCC supported language and machine contract

Status: **DRAFT / PRE-FREEZE** — not a compatibility promise. Per PLAN.md §7,
`SPEC.md` freezes only after layout probes have been generated and run on
target. Every row below is tagged:

- **[M]** measured — verified on the pinned toolchain (2026-12-15 bootstrap,
  evidence: `artifacts/m0/toolchain.txt`, `artifacts/m0/probes/`).
- **[P]** pending — planned or expected, awaiting target verification
  (M0 step 3 probes / emulator runs / M2 layout probes).

Toolchain of record: llvm-mos-sdk v23.4.0 (`327de902…`), compiler clang
24.0.0git @ llvm-mos `a40207a3…` (see `toolchain/pins.md`,
`docs/decisions/0001-toolchain.md`).

## 1. Language profile

| Property | Value | Tag |
|---|---|---|
| Standard profile | C99 core development profile; tested C11 features added incrementally (PLAN §7) | [M] (feature table `docs/feature-table.md` — frontend acceptance vs runtime helpers vs tested support; no full conformance claim; group F landed 2026-12-17; QA#8 scope 4 verified) |
| Environment | Freestanding (no hosted libc assumption) | [M] (SDK platform model) |
| Frontend | clang 24.0.0git (llvm-mos fork) | [M] |

## 2. Data model

| Property | Value | Tag |
|---|---|---|
| `char` | 8-bit | [M] `_Static_assert` |
| `short` | 16-bit | [M] |
| `int` | 16-bit | [M] |
| `long` | 32-bit | [M] |
| `long long` | 64-bit | [M] |
| Pointers (data + function) | 16-bit, flat model | [M] |
| `size_t`, `ptrdiff_t` | 16-bit; size_t unsigned, ptrdiff signed | [M] (IMPL#3 probes ×3 opt levels: -1 < 0, (size_t)-1 > 0; usable ranges measured) |
| Endianness | Little endian | [M] (LE byte view: (uint8)&(uint16)0x1234 = 0x34; ×3 opt levels) |
| Plain `char` signedness | **Unsigned** (`-fno-signed-char` in platform config) | [M] |
| Struct/union/bitfield layout | **PACKED — align 1, no padding**: {u8,u16,u32,u8} size 8 (a@0 b@1 c@3 d@7); {u16,u8} size 3; union size 4 (LE overlap, partial write preserves bytes); bitfields packed (size 3) | [M] (DataLayout `a:8` + measurement ×3 opt levels; `artifacts/m2/abi-promotion-draft.txt` §B; natural alignment REFUTED) |
| Enums | `-fshort-enums` in effect — **MEASURED layout (freeze-prep P3)**: default = smallest-type-fits the values (signed-or-unsigned per values; ladder S1=1/S2=1/S3=1/S4=2/S5=2/S9=4 identical at O0/O2/Os — reaches 4 B for enum{0,65536}; RTN={-1,0,1} → FFFF signed underlying, RTU={0,255} → 00FF unsigned-capable); `-fshort-enums` is the compiler default on the mos target (NOT in clang.cfg — the canary matrix is the proof; -fno-short-enums makes small enums 2 B). The earlier "16-bit or smaller where possible" is corrected: the ladder reaches 4 bytes | [M] (config + layout — canary matrix 4/4; negative controls ARE the evidence; `artifacts/m2/m2-enum-summary.txt`) |
| Floating point | Document actual support + link cost when probed (M2) | [M] (MEASURED 2026-12-17: PRESENT soft-float; link cost 13,423 B delta, helpers __adddf3/__muldf3/__fe_getround/__lshrdi3/__muldi3/__ashldi3; Os 12,962 B — feature-table row; QA#8 re-derived; the earlier indirect fp-size-2 observation superseded) |
| VLAs / atomics / wider arithmetic | Document actual support + link cost (M2) | [M] (MEASURED 2026-12-17: VLA PRESENT 572 B delta (Os 211 B, no helpers); atomics UNAVAILABLE — backend G_ATOMICRMW_ADD legalize crash all 4 configs (NOT a pass); wider arithmetic PRESENT PASS 2,888 B delta, 24/24 tokens, independent host oracle, oracle_fails=0 — feature table; QA#8 re-derived) |

## 3. Zero page and workspace

| Property | Value | Tag |
|---|---|---|
| Portable profile workspace | `__rc0`..`__rc31` = `&70`–`&8F` (32 bytes) | [M] (SDK mechanism verified; bbc platform is first user of 0x70) |
| Mechanism | SDK `imag-regs.ld` + `ASSERT(__rc31 == 0x8F)` | [M] |
| MOS coexistence | Verified: sentinel experiment verdict **INTACT** in both scenarios (MOS 1.20 + DFS 0.90 + BASIC II, beebjit 0.9.8); programs end-to-end correct; MOS/DFS healthy after exit | [M] (2026-12-16, `artifacts/m0/emulator/M0-RESULTS.txt`) |
| Documented user reservation | NAUG §2.10: BASIC reserves `&70–&8F` for user machine code; `&0–&6F` is BASIC's workspace | [M] (documentation) |
| Software stack | RAM-based `__stack`, loaded via crt0 into `__rc0/__rc1`; location per target manifest (model-b: `stack.ram = 0x800`) | [M] (manifest-fixed; crt0 disassembly-verified in all 6 M1 images; on-target operation at all 3 opt levels, `artifacts/m1/`; indirect — high-water instrumentation = M2/M6) |
| Page-one stack budget | Return addresses + nested MOS calls + interrupt headroom — measured separately (PLAN §6) | [P — KNOWN-UNKNOWN, decision 0009] (the HWSP &0100-floor question CLOSED by adjudication: docs/hwsp-adjudication.md — SP is an index, stack top &01F1 in range, page-1-fixed; stack direction/alignment MEASURED: m2-stack-summary-4.txt. Deferral-target correction 2026-12-19: M6 delivered per-workload stack PEAKS (bench/) but NOT the page-one budget — the item rides the M3+ backlog (progress "M2 in numbers"); the 1.0 binary-compat claim EXCLUDES the page-one stack-budget guarantee per decision 0009) |

## 4. Runtime and helpers

| Property | Value | Tag |
|---|---|---|
| Runtime helpers pulled in per probe | crt0 base ~115–134 B (init-stack + exit-return, pulled on demand); 16-bit divide helpers ~700 B (p-div16, kept at all opt levels); no helpers beyond crt0 for leaf/nested/ptrcopy | [M] (M0 step 3, `artifacts/m0/probes/step3/`) |
| Runtime overhead, BSS, loaded bytes | linked image extents O0/O2/Os: leaf 254/134/134 B; nested 862/260/260 B; ptrcopy 676/218/218 B; div16 990/930/930 B (TRIM extents; BSS + 2 KiB stack excluded) | [M] (same evidence) |
| NMOS instruction legality | 12/12 linked images scan clean vs the documented-NMOS allowlist + nop-encoding check | [M] (`tests/m0/run-probes.sh`) |
| Compilation inspection rule | `-fno-lto` per translation unit (platform configs enable `-flto` by default; bare `-S`/`-c` emit IR) | [M] |
| Probe methodology | volatile inputs so -O2/-Os cannot constant-fold workloads; expected results hand-computed (target-width oracle) and host-gcc cross-checked | [M] (PLAN §9 discipline) |

## 5. MOS bindings (M2 incremental)

OSWRCH (`&FFEE`), OSNEWL (`&FFE7`) first (M1); then the remaining MOS
entries — addresses per `docs/hardware/mos-bindings.md` (RSR#2,
ROM-verified): OSBYTE `&FFF4`, OSRDCH `&FFE0`, OSCLI `&FFF7`, OSFILE
`&FFDD`, OSGBPB `&FFD1`, OSWORD `&FFF1` — each documented with register
results, carry, control blocks, Escape, file errors, cleanup.

- **OSBYTE — LANDED (IMPL#3, 2026-12-16)**: `osbyte(a,x,y)` (tail jump;
  returns A = the call number, NOT a result — OSBYTE preserves A, NAUG
  §6.3.1) + `osbyte16(a,x,y)` (returns the X/Y pair as uint16: lo/hi).
  Measured on target ×3 opt levels (identical): &83 OSHWM=&1900, &84
  HIMEM=&7C00 (non-shadow), &85(X=7)=&7C00. Limitations recorded: direct
  `&FFF4` call — erratum 2026-12-19 (review wave 2): BYTEV (&20A) IS
  honoured at entry on both ROMs (&FFF4 = JMP ($020A), bytes:
  docs/hardware/mos-vector-table.md); the wrappers do not inspect vector
  state (launcher caveat); carry not part of the C contract. Evidence:
  `artifacts/m2/bjj-osbyte-*/` + promotion draft §E. [M]
- **OSRDCH + OSCLI — LANDED (IMPL#4, 2026-12-16)**: `osrdch()` (uint8,
  tail jmp &FFE0) + `osrdch_ex()` (uint16: A=char lo, C→high byte —
  carry is outside the plain C contract; lossless design, no sentinel
  collision); `oscli(str)` (caller supplies the CR terminator; exit
  flags undefined — never checked). **D1 RESOLVED: OSRDCH is BLOCKING
  on an empty queue** (RS423 path, interrupts enabled; C=1 is NOT the
  empty-queue signal — the NAUG ambiguity settled on target, -O0/-Os
  identical). D2: ESC pass-through on RS423 (keyboard path untestable
  in the harness — B-Em/hardware needed for §7 escape tests). D3:
  default input source RS423 (NAUG-consistent, "Default: X=1").
  Evidence: `artifacts/m2/bjj-osrdch-*/bjj-oscli-*` runs 3-4; runner
  `run-m2-bindings.sh` (evidence-safe pattern). [M]
- **OSFIND — LANDED (IMPL#5b, 2026-12-16; QA#7 audited)**:
  `osfind(op, ptr)` + `osfind_close(handle)` (entry &FFCE/FINDV
  &21C; stub bytes `6c 1c 02` verified; wrapper disassembly + all
  four run-4 image hashes BYTE-REPRODUCED from committed sources
  by QA#7). Measured: create/input-open/random variants work;
  missing name = non-fatal A=0 (NAUG:11267-11272 verified
  verbatim). Double open = FATAL "File open" (DFS-composed:
  'File '@DFS 0x2E + 'open'@0xF06 — NOT contiguous in any ROM) +
  "Bad program" + termination (run 1, clean direct calls, default
  BRKV). Empty-name path = **4/5 BRK + rescue, deterministic**
  (IMPL#5c syn1rep — clean raw-entry probe; streams byte-identical
  runs 1-4). **QA#7 D1 correction (HIGH)**: 5b's SYN/DP probe
  names NEVER reached OSFIND — the wrapper clobbered X/Y from
  __rc2/__rc3, which held putstr's scratch residue (worse than
  "stale"); 5b's "SYN1 instability" interpretation and the
  "double-open BRK was RESCUED" attribution DO NOT STAND; the
  rescue MECHANISM stands (proven clean by 5c); 'Not found error'
  (NAUG:11278) never appeared in ANY capture. **Clean armed
  re-measurement LANDED (IMPL#CLOSE, probe fixed raw-entry)**:
  double-open ARMED clean name = **PLAIN RETURN** — no BRK (hit
  counter unchanged), no "File open" message, stream completes
  (DP-RET; deterministic, runs byte-identical) — a THIRD outcome
  (neither trapable-BRK-armed nor FATAL-armed): with the handler
  installed the input is not an error at all; the unarmed FATAL
  (5b run 1) stands as its own verdict; **armed-vs-default flip:
  measured, mechanism UNRESOLVED** (DFS should not branch on BRKV;
  candidates: 5b run-1's never-committed pre-fix binary/workspace
  differences — unarmed clean-name control recommended at the
  exit/BRK dispatch). SYN2 digit-initial ARMED = **2/3 BRK+rescue,
  1/3 plain** (D01 h=13 plain pristine-run — NON-ZERO handle
  anomaly vs documented A=0, recorded not interpreted; D02/D03
  BRK) — identical rate in all three runs. V30: open ✓ / missing ✓
  / bad-syntax DONE (5c+CLOSE); close-specific effect LANDED (5c2
  CLS1 released). Evidence: `artifacts/m2/bjj-brkprob*/bjj-osfind*/
  bjj-syn1rep*/bjj-syn2dp*`. [M]
- **BRK error-path findings (IMPL#5b; QA#7-audited — attribution
  corrected)**: OSFILE A=5 missing → plain A=0 return (NAUG:11680's
  blanket "never returns 0 or 2" does NOT hold for this input —
  measurement on the pinned ROMs outranks it; runner FAIL M by
  design; vector-level attribution: MOS generic answered A=5, DFS
  participates via the filing-system protocol — IMPL#5c). LOAD-class
  missing → DFS-internal "File not found\r\r" (@0x142A; \r\r suffix
  = DFS attribution, dd-verified) + "Bad program" (basic.rom
  @&BEA2) + TERMINATION (holds — clean). Rescue mechanism (BRK
  traps at I=0; SEI/count/TXS/JMP-indirect handler; longjmp resume)
  PROVEN — clean trigger: empty name, 4/5 (5c syn1rep). 5b's DP/SYN2
  trigger attributions were wrapper-clobber contaminated (QA#7 D1).
  **Clean armed re-measurement LANDED (IMPL#CLOSE)**: double-open
  ARMED = PLAIN RETURN (no BRK, no message — third outcome; armed-
  vs-default flip measured, mechanism UNRESOLVED); SYN2 digit-
  initial ARMED = 2/3 BRK+rescue. Which conditions are BRK-trapable
  vs fatal: empty-name 4/5 BRK; digit-initial 2/3 BRK; double-open
  handler-dependent (flip); file-locked write/delete FATAL.
  Bindings must NOT assume return; optional handler/resume contract
  offered (mos.h ERROR-PATH CONTRACT).
- **OSWORD — LANDED (IMPL#OSWORD/OSWORD2, runs 1-6, run-6 clean PASS
  0 FAIL, BOTH builds, deterministic run-5≡run-6 byte-identical)**:
  `osword(op, block)` (tail-jmp &FFF1 via WORDV) + `osword_ex(op,
  block)` (carry-visible: pha/bcs/pla → C = hi byte). **&00 read-line
  measured**: block +0/+1 buffer address, +2 max (**DATA chars** — CR
  terminates, is stored, NOT counted), +3 min, +4 max-char;
  round-trip PASS (HELLO → buffer, y=05, c=00); **DELETE (&7F)
  editing WORKS via RS423** (AB+DEL+CDE → ACDE — the run-3
  "divergence" was the fixture's octal-escape bug, byte-proven
  `\0177`→`\017`+'7'); CTRL-U consumed by the editor; **RS423 ESC
  (&1B) stored as DATA — does NOT terminate (keyboard-only escape
  path; gap per EMU#3b; consistent with OSRDCH D2)**; **&7D escape
  simulation HONOURED: sets &FF.7=80, &00 exits C=1/y=00/buffer
  untouched/no input consumed (NAUG §10.2 confirmed — the
  keyboard-free measurement route works)**. **Preservation (ABI §1
  feed — undocumented → measured, both builds identical)**: MOS
  **clobbers X and Y** across &00 (entry lo/hi block-pointer → exit
  y=04; XCLOB/YCLOB), A preserved (00→00), C=0; **wrappers have NO
  register influence (P2≡P1 raw)**; MRM "preserved registers all"
  (80186) NOT transferred. **Y divergence (ADR 0003, both sides
  recorded)**: measured y = data-char count vs NAUG §6.2.8 "Y incl.
  the CR" reading. Binding rules: use `osword_ex` whenever C matters
  (the plain wrapper discards it); no API promise of X/Y preservation.
  **Root-caused en route (all trace-proven)**: the run-2 P-phase
  crash = stack-imbalanced probe tails (pha×3/pla×2 → runaway →
  BASIC-error residue); run-4's invalid P2/P3 = probes clobbering A
  (op) → MOS received op=&29 (unknown-op path, no input consumed);
  three runner extraction bugs fixed (literal-prefix mismatch,
  greedy-width echo pickup, tag-prefix sub). True-overlong path **EXERCISED (freeze-prep P1, 2026-12-17,
  run 7)**: A4 OVERLONG-TRUNCATED-8+BEL — a 9-data-char line at max=8
  stores the first 8 + CR (Y=08, C=00), overflow characters ignored, BEL
  emitted (window=1, total=3); NAUG §6.2.8 "overlong ignored with BEL"
  refined per ADR 0003 (the IGNORE applies to the OVERFLOW characters,
  not the whole line). Open (recorded, none
  blocking): &7C-after-C=1-exit anomaly (A6POST_CLRX=00
  vs A6FFPOST=80). Evidence: `artifacts/m2/m2-osword-summary{,
  -2..-7}.txt`, `bjj-osword-*` dirs (runs 1-7 preserved — run-7 backs
  the true-overlong EXERCISED claim),
  `m2-diag-osword-p-trace-excerpt.txt`, dry-parse proof. Fixture
  integrity: osword.c UNCHANGED all dispatch (sha256 e6b3929c…
  matches the run-3 record). [M]
- **OSFILE + OSGBPB — LANDED (IMPL#5c/5c2, runs 1-4;
  run-4 clean PASS)**: `osfile(op, block)` + `osgpbp(op, block)` +
  `osgpbp_ex` (carry-visibility: C → high byte). Measured (DFS 0.90,
  MOS 1.2): **D4 confirmed** — op 0 saves [start, end): start
  +10..+13, END +14..+15 (4-byte host-style, &FF &FF tops tolerated);
  DFS output writes length + attr into the block; op 255 load
  round-trips via the load-address field. **D10 fully resolved** —
  EOF = clean C=1 + block update (op-4 at-EOF; op-3 at-EOF NOT
  fatal — disambiguator); file length = written bytes (8, not the
  16K create-default); far-past-EOF op-3 = FATAL ("File read only" +
  "Bad program"); closed-handle read = FATAL ("Channel");
  complete-write update: pointer advance + count zeroed. **CLS1
  released** (close-specific osfind_close(h) = OSFIND op 0/Y=handle;
  reopen + functional proof RW/RR S=00). **D5**: write ENFORCED
  (re-save of bit-3 file dies "File locked" — MOS error path, never
  BRK); **delete MEASURED (IMPL#CLOSE): FATAL** — "File locked" +
  "Bad program" + termination (unarmed, default BRKV; DL1 present,
  DL2 absent; osfile6) — **D5 CLOSED: write AND delete both fatal
  on bit-3-locked files (DFS 0.9)**; attr echo +14 = $0A (bit 3 +
  extra bit 1 — NAUG says bit 3 only; observation recorded).
  **D8**: op 7 create-defined-size RETURNS on model-b — **depth
  MEASURED (IMPL#CLOSE): plain a=0x21** (NAUG: A undefined — this
  is the measured value; post-call block unchanged) and **op-5
  catalogue a=00 — NO catalogue entry created** (reproducible
  runs; host-style size encoding 00 02 FF FF may be the rejection
  cause — encoding experiment out of scope, open question). **P1
  attribution** (vector level): MOS generic answered A=5; DFS via
  filing-system protocol. **Recorded discrepancies (measurement beats
  NAUG on the pinned ROMs)**: C5M plain a=00 (NAUG:11680 stands
  recorded); PB returns A=00 (NAUG:11227 "preserved A = action
  number" does not hold on DFS 0.9); C=1 block update rewrites +1..+4
  to input_addr − not_transferred (semantics unclear — observation).
  ERROR-PATH CONTRACT in mos.h (bindings must not assume return;
  optional handler/resume — proven). D7 disc-full deferred to the
  exit/BRK dispatch. Evidence: `artifacts/m2/bjj-osfile-O0-*`,
  `bjj-osgbp-O0-*` (runs 1-4; run-4 PASS clean; runs 2/3 carry one
  disclosed mislabeled FAIL Q-R line each — decode bug fixed from
  run-4, recorded evidence not rewritten). [M]

M1 observation for the OSNEWL binding doc: MOS 1.20 OSNEWL emits LF CR
(`0a 0d`) on the beebjit RS423 tap (explicit OSWRCH CR+LF shows CR LF); on
B-Em teletext captures the control bytes do not render as characters.
[M observation, `artifacts/m1/`]

## 6. Targets

Target manifests (machine, CPU, MOS, filing system, ROM ids, display, load/exec
addresses, zero-page ownership, stack budgets, exclusions) land with M1.
Model-b profile — **manifest-fixed** (M1, 2026-12-16):
`targets/model-b/manifest.txt` (KEY=VALUE target-contract layer above the SDK
platform machinery; rationale: `docs/decisions/0002-manifest-and-headers.md`):
load base `&1900`, MODE 7 ceiling `&7C00`, `os12.rom` + `dfs09.rom` +
`basic2.rom` (runtime-confirmed: "OS 1.20"/"DFS 0.90" strings, M0), 2 KiB
software stack (manifest `stack.ram = 0x800`), heap disabled, zp `&70–&8F`.
Consistency gate: `tests/m1/check-manifest.sh` (manifest ↔ link.ld/stack.S/
clang.cfg; PASS). First runnable fixtures: PLAN §5 hello + startup ×
{-O0,-O2,-Os} on beebjit (7 runs PASS, `artifacts/m1/`); B-Em matrix in
flight. See `docs/hardware/dfs-geometry.md`, `docs/hardware/m0-inventory.md`,
`docs/hardware/bem-headless.md`. [M]

**Published load/run preconditions (M1, route (a))** — per PLAN §6:151
("If a raw image relies on a preconfigured machine, publish those
preconditions"):

1. Machine: BBC Model B, 32 KiB, NMOS 6502.
2. ROMs: `os12.rom` (MOS "OS 1.20"), `dfs09.rom` ("DFS 0.90"), `basic2.rom`.
3. Filing system: DFS 8271 FDC, classic 40×10×256 = 102,400 B `.ssd`.
4. Boot route (a): the disc's !Boot chain (boot option 3) executes
   `*BASIC` → `MODE 7` → `*RUN <NAME>`; the image does NOT set language or
   mode itself (MRM:7931 — the !Boot chain establishes both explicitly).
5. Loader: the OS `*RUN` command loads at `&1900` and JSRs to `&1900`; the
   caller's return address is pushed on the hardware stack; the payload
   RTSes back to the `*RUN` caller.
6. Display: MODE 7 active; exclusive ceiling `&7C00` — the payload never
   touches `&7C00–&7FFF`.
7. Zero page: the payload owns `&70–&8F` only (portable profile; NAUG
   §2.10 — BASIC reserves `&70–&8F` for user machine code); `&00–&6F`
   (BASIC workspace) untouched; normal MOS writes attributed separately.
8. Excluded intervals: `&0000–&18FF` (MOS/BASIC workspace, vectors, hardware
   stack) and `&7C00–&7FFF` (MODE 7 display RAM) — independent owners.
9. Heap: disabled — no allocator linked into any M1 image (`run-neg.sh`
   section D; SDK `libc.a` contains `malloc.cc` but it is never pulled).
10. Tube: disabled.

**Runtime gap CLOSED (M2/LAUNCH2, 2026-12-16)**: the M2 runtime
load-boundary gap (declared [P runtime] at M1 close) is CLOSED for the
model-b baseline. The runtime half (**tools/launcher/** — OSHWM `>=` /
mode-verify &84==&85(mode 7) + shadow-refusal / HIMEM-bound / excl-
intervals + launcher-extent checks + op-5 presence-length cross-check
+ op-255 load trigger + JSR-via-trampoline transfer) is implemented and
**formally verified on BOTH emulators**: beebjit 4 cases (OK full pass
stream + BIG "exceeds HIMEM" / MID "launcher extent" / MIS "file
missing" refusals — payload never written, no load tokens in any
refusal) + B-Em 2 cases (OK/BIG via MODE 7 display-RAM dumps).
Evidence: `artifacts/launcher/launcher-summary-3.txt` (RUNNER VERDICT:
PASS exit 0) + run dirs; build-time half re-confirmed (run 3: lld
region report refuses the oversized payload). Declared extent
[&6400, &7C00) = 6144 B; measured end-to-end 5606-5608 B incl. the
2 KiB software stack (margin 536-538 B); max legitimate payload
interval [&1900, &6400) = 0x4B00 = 19,200 B. Bootstrap caveat: the
launcher's base (&6400) is fixed by the boot chain — three
preconditions (disc directory records LAUNCH at &6400; boot chain
establishes MODE 7 — the launcher VERIFIES and refuses on mismatch;
outer authority owns the launcher's own placement). Escape/interactive
path = documented gap (EMU#3b: synthetic X events dead in this
harness). [M build-time] / [M runtime]

## 7. Assembly interoperability

See `ABI.md` (to be drafted from M0 step-3 probe data and M2 layout probes).
Cross-language call tests (C→asm, asm→C, mixed opt levels) are M2 deliverables. [M] (interop fixtures I01-I04 QA#5 audited; the asm-side aggregate residual RESOLVED 2026-12-17: I05-I09, `m2-agg-summary-3.txt` — ≤4 B register-pool scalarization / ≥5 B pointer+sret; ABI §1:66 + §3:106-108 converted)

### 7.1 Exit/BRK contract + reentrancy (M2 — EXIT/BRK dispatch, measured; verbatim source: artifacts/m2/m2-exitbrk-summary-5.txt section C — post-HWSP-adjudication text; run-4 §C = original publication)

**Exit contract** (run-4 evidence: bjj-exn/efc/efi/brkctl/brkmos/bcsq/dfl/esc/rent dirs):
- **Normal exit**: main returns → crt0 `__exit_return` (_fini) → RTS to the *RUN caller; exit status in A (caller ignores it — manifest rule). **Convention: 0 = success; 1 = refusal/error class** (launcher refusal shape: diagnostic + side-effect absence + nonzero return — LAUNCH2 measured precedent); **2 = failed init** (reserved for future classes). Failed-init reporting = oswrch diagnostic BEFORE any side effect + nonzero A + clean exit (no BRK storm). [S1/S2 measured: EXN-RET=00 + positional round trip ("Mistake"/"Bad program" only AFTER EXN-DONE); EFC-CHK a=00 plain op-5 → EFC-CLASS=02 + clean exit]
- **Cleanup obligation**: a caller that CLAIMS vectors (BRKV) or I state MUST restore them BEFORE the exit RTS; the restore must be **ABSOLUTE** — the armed rescue protocol's own SEI is a claim on the I state (run-1's FINI-BAD caught the conditional-gate defect: entry-gated restore left I=1 after a fired rescue; absolute restore → FINI-OK). The platform installs NOTHING (BRKV left at the measured default &B402). The obligation is NOT ceremonial: an unrestored handler changes subsequent outcomes (S6: same bare-BRK input — pass-through SURVIVES vs restored "Bad program" death). [S3/S6 measured]
- **MOS BRK**: unarmed bare BRK → "Bad program" termination; the MOS error path NEVER returns (post-BRK token absence = the evidence). &B402 attribution unresolved (optional probe skipped per design decision 3). [S5 measured]
- **File-error exit paths**: the fatal map IS the contract (death is the expected outcome); well-formed missing names are plain failures. **Double-open: HANDLER-DEPENDENT — assume NEITHER outcome** (armed plain vs unarmed fatal; attribution banked = handler-state via the S4 unarmed control; mechanism unresolved; 5b run-1's verdict stands on the current binary). [S4/S6 + CLOSE/OSWORD2 map]
- **Disc-full (D7, measured S7)**: on this stack (DFS 0.9 in beebjit) the full condition is **FATAL and MESSAGE-BASED** for an unarmed caller — DFS emits "Disk full" (NAUG documents no return convention) → MOS error path → stream death; **op-0 does NOT return**. **op-0 A is NOT a success indicator**: sporadic A=0D on catalogue-CONFIRMED saves (F0B/F11 of 24) — ground truth = the catalogue (op 5). Bindings must NOT branch on the save return value. Sector arithmetic: 397/400 used at "Disk full" (3 free < 16 needed) — matches ACTUAL free space, no capacity anomaly. The "Disk full"+"Bad program" chain is consistent with DFS signalling full via BRK — an armed handler MIGHT rescue (NOT measured; open question). OSGBPB-write half of D7 remains open. [S7 measured: 24 catalogue-confirmed saves, 94208 B + 4096 B control]

**Reentrancy contract** (scoped subset — design decision 4; S9 measured):
- No C call may be in flight across an asynchronous event unless the window is proven. MOS is NOT reentrant during its own calls; a BRK/IRQ landing inside an OS call = death or undefined. **The injection probe is UNAVAILABLE in this harness** (beebjit 0.9.8: no IRQ/BRK injection control — §9-honest UNAVAILABLE, not a pass) — the contract is stated from measured non-reentrancy facts, not a landed-window proof.
- Compiler statics: single-instance, non-reentrant by the C language model (documented fact).
- Imaginary registers: wrappers preserve NOTHING across an interrupt; MOS clobbers X/Y across &00 (OSWORD2 preservation table). Interrupt-sensitive code = assembly wrappers first (PLAN §7:191).
- Stacks: **MEASURED (S9) — HWSP ADJUDICATED 2026-12-17 (docs/hwsp-adjudication.md)**: the manifest claims hardware stack &0100-&01FF (MOS/interrupt-owned); TSX at the payload probe reads SP=&F1 — stack top = &0100+SP = &01F1, IN RANGE (the 6502 hardware stack is hardwired to page 1: push address = &0100+SP; page 0 is unreachable by any JSR/PHA nesting). The earlier "page 0, 15 bytes BELOW the floor" reading was a runner-formula artifact (run-m2-exitbrk.sh:759 treated the TSX index as an absolute address; fix queued to freeze-prep). The *RUN entry chain consumes ≈12-14 B before payload (LAUNCH2 precedent); effective payload JSR/RTS budget ≈241 B at probe, not 256 B. Software stack .noinit 2 KiB: ~3 B/frame local consumption (return addresses ride the hardware stack); 2018 B headroom at depth 8 (≈672 frames).
- Bank restoration: none claimed (tube disabled; display bank via CRTC reg12). If claimed, restore.

Limitations recorded (§9): B-Em not run (beebjit primary, budget — disclosed, not a pass); P5-(a) injection UNAVAILABLE; &B402 attribution skipped; discfill single-stack measurement (DFS 0.9 in beebjit) may not generalize (version risk). [M — measured with recorded limitations]

## Freeze rule

No binary-compatibility claim until §2–§3 [P] rows are converted to [M] by
target-verified layout probes, and the freeze is recorded in
`docs/decisions/` with the probe evidence.