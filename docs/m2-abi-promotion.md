# M2 ABI promotion worksheet — every [P] row toward the freeze gate

Director-owned integration document (created 2026-12-16, M2 in flight).
Tracks every `[P]` row in `ABI.md` + `SPEC.md` against the freeze rule
(PLAN §7: "Generate layout probes and run them on target before freezing
SPEC.md or publishing binary compatibility"; ABI.md/SPEC.md §freeze: no
binary-compatibility claim until every [P] row converts to [M] by
target-verified probes, recorded in `docs/decisions/`).

Status values: **PROMOTED** (director, evidence in hand) · **IN FLIGHT**
(IMPL#3, report pending) · **QUEUED** (named future dispatch) · **LATER**
(M6+). The [P]→[M] edits land in ABI.md/SPEC.md ONLY via director
integration when the named evidence exists — sub-agents report, the
director promotes.

## A. Promoted by the director (2026-12-16 — evidence already landed)

| Row | From → To | Evidence |
|---|---|---|
| ABI §4 payload D-state at entry | `[M forced] / [P measured]` → `[M forced + measured]` | MOS 1.20 D=0 at entry measured (`.init.040` PHP/PLA probe + ordering proof; `artifacts/m1/decimal-*`; 2026-12-16) |
| ABI §3 hand-written asm workflow + NMOS legality | `[P]` → `[M]` | M0: beebasm fixtures + NMOS allowlist scan (`tests/m0/run-probes.sh`); M1: every runner image NMOS-scanned (`run-m1.sh`/`run-neg.sh`) |
| SPEC §3 software stack | `[P] (M1 manifests)` → `[M]` | Manifest-fixed `stack.ram = 0x800`; crt0 loads `__rc0/__rc1` from `__stack` (disassembly-verified in all 6 M1 images); on-target operation at all 3 opt levels (`artifacts/m1/`). Indirect proof (working programs); high-water instrumentation tracked separately (group G) |

## B. INTEGRATED by the director (2026-12-16 — IMPL#3 landed 99894b9; promotion draft `artifacts/m2/abi-promotion-draft.txt` §A–E; QA#5 auditing the underlying evidence in parallel)

Integration pass landed: ABI §1 (CC_MOS slots + corrections C-1/C-2/C-3
+ save classes), ABI §3 (interop), ABI §5 + SPEC §2 (packed layout,
ptrdiff_t, endianness, struct row), SPEC §5 (OSBYTE + corrected
addresses). **Post-integration correction sequence (2026-12-16)**:
(1) IMPL#4 measured 16-bit POINTER args → `__rc2`/`__rc3` (RS pairs per
.td `CCIfPtr`; NOT A/X — run-1 "Bad string" root cause;
`artifacts/m2/m2-diag-abi-a1-correction.txt`; director re-fetched the
pinned .td and confirmed). (2) QA#6 check-5 completion probe refined the picture: **i16 NON-pointer
args → A(lo)/X(hi)** (caller16 probe: `lda #42; ldx #0` — the .td's
literal rule list suggested stack, but measurement wins; the draft's
uint16 row was right for VALUES, missed pointers entirely). (3) The
i32+/mixed follow-up probes then proved **wide non-pointer argument
placement is FORM-DEPENDENT** (i16 after i8 → X/`__rc2` — pool
advances; i32 constant/tail-jmp → A/`__rc2`/`__rc3`/X; i32 frame/param
forms → different again; i64 alone → A/X/`__rc2`..`__rc7`) — ABI §1
now records the **measured-negative rule** instead of any table:
compiler-internal, context-dependent, check per-TU listings, shape
bindings as i8/pointer/return (the stable classes). The .td is
retained verbatim at `toolchain/refs/MOSCallingConv.td` (QA#6
retention gap closed; reading rule documented there). QA#6 overall:
PASS. Residual [P] from IMPL#3/#4 scope — **ALL RESOLVED (2026-12-17)**:
asm-side aggregate interop (freeze-prep P4, I05-I09 → ABI §1:66/§3 [M]);
enum layout (freeze-prep P3 canary matrix → SPEC §2:38 [M]);
inline-asm per-binding clobber tables (ABI §6, director aggregation [M]);
stack direction/alignment (freeze-prep P2 + HWSP adjudication → ABI §1:71
[M]). Table below kept as the probe→row record:

| Row | Probe/fixture | Notes |
|---|---|---|
| ABI §1 further arguments (stack) | layout probe: multi-arg calls | per-TU `-fno-lto -S` inspection at all 3 levels |
| ABI §1 zp imaginary registers at -O2/-Os | per-opt-level zp-usage probe | M1 wrapper evidence covers -O0; M0 covers compile-time |
| ABI §1 structures / callbacks (partial) | struct/union/bitfield + function-pointer probes | **scope check**: variadic calls + callbacks — if IMPL#3 does not cover, queue to group C/F |
| ABI §3 C↔asm mixed-opt interop | separately-compiled fixtures | deliverable 3 |
| ABI §5 struct/union/bitfield layout probes | same as above | |
| SPEC §2 `ptrdiff_t` | width/signedness/range probe | size_t already [M] |
| SPEC §2 endianness | integer-width probe covers | confirm explicitly in the table |
| SPEC §2 enum layout | `-fshort-enums` layout probe | config already [M]; **layout RESOLVED 2026-12-17 (freeze-prep P3)** — smallest-type-fits; ladder reaches 4 B; canary-proven |
| SPEC §5 (line 123) cross-language call tests | IMPL#3 deliverable 3 | |

## C. QUEUED — bindings dispatch (OSRDCH-first; RSR#2 reference feeds it)

| Row | Notes |
|---|---|
| ABI §1 flag assumptions / clobbers across MOS calls | per-binding documentation; RSR#2's `docs/hardware/mos-bindings.md` = the reference |
| SPEC §5 bindings all [P] | OSBYTE lands with IMPL#3; OSRDCH/OSWORD/OSCLI/OSFILE/OSGBPB here — register results, carry, control blocks, Escape, file errors, cleanup (PLAN §7 checklist item) |
| ABI §3 inline-assembly clobber documentation | rides with bindings or runtime-core dispatch |

## D. INTEGRATED (was: QUEUED — launcher dispatch) — promoted 2026-12-16

| Row | Notes |
|---|---|
| ABI §4 runtime launcher | **PROMOTED [P runtime, M2] → [M runtime]** (LAUNCH/LAUNCH2): contract MEASURED on target — check order OSHWM(>=, equality holds at &1900) → mode verify (&84==&85(mode 7), shadow &8000 refused) → HIMEM bound → excl intervals + own extent → op-5 presence/length cross-check; refusal = diagnostic + load NOTHING (proven, 3 cases, both emulators) + nonzero C return; JSR-via-trampoline transfer with observable round trip; crt0 exit only. Design: `artifacts/m1/neg-contract-drafts.txt` PART 3 → refined `docs/launcher-design.md` → implemented `tools/launcher/`. Evidence: `artifacts/launcher/launcher-summary-3.txt` (PASS exit 0) + run dirs. ≥1 refusal case: REQUIRED + DELIVERED (BIG/MID/MIS). |

## E. INTEGRATED (was: QUEUED — exit/BRK dispatch) — measured 2026-12-16 (run-4 authoritative)

| Row | Notes |
|---|---|
| ABI §4 failed-initialisation + MOS BRK paths, vector/workspace restoration | **MEASURED (EXIT/BRK run-4; SPEC §7.1 = published contract; verbatim: artifacts/m2/m2-exitbrk-summary-4.txt §C)**: exit convention 0/1/2; absolute-I restore obligation (the armed handler's SEI is a claim — run-1 FINI-BAD caught the conditional-gate defect); unrestored-handler consequence demonstrated (SURVIVES vs death); MOS BRK never returns; double-open handler-dependent (attribution = handler-state via the S4 unarmed control; mechanism unresolved); D7 disc-full FATAL+message-based, op-0 A not a success indicator. Reentrancy: injection probe UNAVAILABLE (beebjit 0.9.8) — contract from measured non-reentrancy facts; stack budgets measured (SWSP 3 B/frame, 2018 B headroom at depth 8). [M with recorded limitations] |
| ~~ABI-freeze open question (HIGHEST PRIORITY from this dispatch)~~ **CLOSED — ADJUDICATED 2026-12-17** | **HWSP=&F1 vs manifest stack.hw &0100-&01FF — verdict: measurement valid, manifest claim STANDS**: SP=&F1 is an 8-bit INDEX — stack top = &0100+&F1 = &01F1, IN RANGE; the 6502 hardware stack is hardwired to page 1 (push address = &0100+SP; page-0 descent geometrically impossible); the "15 bytes below floor" line was runner arithmetic (run-m2-exitbrk.sh:759 treated the index as an absolute address). Residual refinement: *RUN entry chain consumes ≈12-14 B before payload (LAUNCH2 precedent); effective JSR/RTS budget ≈241 B at probe. Full analysis: docs/hwsp-adjudication.md; formula fix + fresh S9 re-derivation queued to freeze-prep. |
| Disc-full BRK-chain armed rescue | OPEN (unmeasured): "Disk full"+"Bad program" consistent with BRK signalling — an armed handler MIGHT rescue; not tested (single-stack measurement — version risk per mos-bindings §D7 context) |

## F. INTEGRATED — runtime core / optional-facility dispatch (2026-12-17)

| Row | Notes |
|---|---|
| SPEC §2 standard profile (C99 core + tested C11) | **DATA LANDED**: `docs/feature-table.md` (frontend acceptance vs runtime helpers vs tested support; no full conformance claim); conversion at freeze-integration |
| SPEC §2 floating point | **MEASURED**: PRESENT soft-float, 13,423 B delta (helpers __adddf3/__muldf3/__fe_getround/...); Os 12,962 B; conversion at freeze-integration |
| SPEC §2 VLAs / atomics / wider arithmetic | **MEASURED**: VLA PRESENT 572 B (Os 211 B, no helpers); atomics UNAVAILABLE (backend G_ATOMICRMW_ADD legalize crash, all 4 configs — NOT a pass); wider-arith PRESENT PASS 2,888 B (24/24 tokens, independent host oracle, oracle_fails=0 — §7 test-vector discipline); conversion at freeze-integration |

## G. LATER — M6+ (instrumented measurement)

| Row | Notes |
|---|---|
| SPEC §3 page-one stack budget | JSR/RTS depth + nested MOS calls + interrupt headroom, instrumented (carry-over backlog: hw-stack high-water instrumentation, M2/M6 boundary) |

## H. OSWORD &00 preservation feed (OSWORD2 landed — run-6 measured; for freeze)

| Row | Notes |
|---|---|
| ABI §1: &00 register preservation | **MEASURED (both builds identical, run-6)**: MOS CLOBBERS X and Y across &00 (entry lo/hi block-ptr → exit y=04; XCLOB/YCLOB); A preserved (00→00); C=0 at RETURN-termination. Wrappers have NO register influence (P2≡P1 raw; P3 ex-wrapper carry conversion == raw carry — the _ex hi-byte contract holds). MRM "preserved registers all" (80186) NOT transferred. Binding rules: osword_ex whenever C matters; no X/Y preservation promise. |
| ABI/SPEC §5: &00 Y + max semantics | **MEASURED (ADR 0003 both sides)**: y = DATA-char count (CR stored, NOT counted) — diverges from NAUG §6.2.8 "Y incl. the CR" reading; max (+2) counts DATA chars (A4: 8 data chars at max=8, Y=08). |
| SPEC §5 / exit/BRK: &00 Escape | **MEASURED**: RS423 ESC (&1B) = data (no termination — keyboard-only path, gap per EMU#3b); OSBYTE &7D simulation HONOURED (flag 80 set; &00 exits C=1/y=00/untouched — NAUG §10.2 confirmed; keyboard-free route). Unresolved: &7C-after-C=1-exit anomaly (CLRX=00 vs FFPOST=80). |

## Freeze gate checklist (before any binary-compatibility claim)

1. Every [P] row in ABI.md + SPEC.md is [M] or explicitly deferred with a
   recorded reason (this worksheet is the ledger).
2. Probe evidence paths cited per row (target runs, not host-only).
3. Decision record in `docs/decisions/` (numbered) recording the freeze +
   the compiler/SDK pair of record (pins.md).
4. PLAN §7 deliverables checklist complete (interop, bindings, runtime,
   exit paths, optional-facility table).