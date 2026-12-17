# M2 acceptance map — PLAN §7 checklist → evidence → status

Director-owned tracking document (created 2026-12-16; M1 precedent:
docs/m1-acceptance-map.md). Status discipline: **evidence, not claims** —
rows mark DONE only when recorded evidence exists (PLAN §9); IN FLIGHT /
QUEUED names the owning dispatch. Items are PLAN §7's "ABI and runtime
deliverables" checklist (lines ~184–189) + the feature-table and freeze
requirements.

## §7 checklist rows

| # | Requirement (PLAN §7) | Evidence source | Status |
|---|---|---|---|
| 1 | Argument/return locations, saved state, software stack pointer, decimal mode documented | ABI.md §1 (CC_MOS slots A/X/__rc2..__rc15, LE decomposition; save classes C-2; SP __rc0/__rc1; D=0 forced + measured) — IMPL#3 + director integration `622b756` | **DONE** — residual: stack direction/alignment [P], per-binding flag/clobber tables [P] (bindings dispatch) |
| 2 | Structures, variadic calls, callbacks documented | ABI.md §1 (aggregates by hidden pointer §A3; variadics stack-passed §A4 + P15 measured; function pointers 16-bit via __call_indir) + SPEC §2 packed layout row | **DONE** — residual: asm-side aggregate interop [P] (follow-up dispatch) |
| 3 | C-calls-asm / asm-calls-C across separately compiled files + mixed opt levels; incompatible ABI/target metadata caught at link time | tests/m2/interop-{main,cfuncs,tu2}.c + interop-asm.S (I01–I04 PASS ×target; -fno-lto -c, genuine ABI-boundary calls) + neg-zp-asm (lld refusal verbatim; gc-sections caveat reproduced) — `artifacts/m2/bjj-interop/`, `artifacts/m2/neg-zp-asm/`; **QA#5 audited: PASS** (items 5/7, incl. byte-identical lld reproduction) | **DONE** |
| 4 | Signed/unsigned conversions, shifts, division, array indexing, pointer differences, unions, structure layout, bit fields, function pointers, static locals, multiple TUs tested | tests/m2/layout.c 15/15 probes PASS ×3 opt levels (oracles host-cross-checked; pass-1 FAILs preserved + justified) — `artifacts/m2/bjj-layout-*`; **QA#5 audited: PASS** (items 1/2/6; packed layout ×3 independent methods) | **DONE** |
| 5 | OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE, OSGBPB implemented incrementally; register results, carry, control blocks, Escape, file errors, cleanup documented | OSBYTE: `artifacts/m2/bjj-osbyte-*` measured (&1900/&7C00/&7C00 ×3) + SPEC §5 [M] + QA#5 item 3 byte-identical re-run. OSRDCH/OSCLI: **LANDED** (IMPL#4 runs 3-4: **D1=BLOCKING resolved**, D2=ESC pass-through RS423 (keyboard untestable in harness), D3=default RS423; `bjj-osrdch-*`/`bjj-oscli-*`; VERPROB: OS 1.20 runtime-confirmed; QA#6 auditing). OSFIND (prerequisite): **LANDED** (IMPL#5b — &FFCE; **QA#7 audited: evidence-honest + byte-reproducible; D1 HIGH correction — SYN/DP probe names never reached OSFIND (wrapper clobber), 5b's SYN1-instability + double-open-rescued attributions DO NOT STAND; rescue mechanism + A=5 plain + A=255/double-open fatal outcomes STAND; 'Not found error' absent from all captures; clean armed re-measurement queued at closeout**; P1 adjudicated: A=5 missing → plain A=0, measurement beats NAUG blanket; P1 attribution resolved at vector level: MOS generic answered). OSFILE/OSGBPB: **LANDED** (IMPL#5c/5c2 runs 1-4, run-4 clean PASS: D4/D10/CLS1/D5-write/D8 resolved; recorded discrepancies PB A=00 + attr $0A + next-addr quirk — measurement beats NAUG on pinned ROMs). **CLOSE (IMPL#CLOSE) LANDED — FILE-BINDINGS FULLY CLOSED at the measurement level**: D1 probe fixed (raw-entry, executable-verified) + clean armed re-measurement (double-open ARMED = PLAIN RETURN — third outcome; armed-vs-default flip measured, mechanism unresolved; SYN2 2/3 BRK); **D5 CLOSED (write AND delete fatal on bit-3-locked files)**; **D8 depth measured (op 7 plain a=0x21, NO catalogue entry — creates nothing on model-b DFS 0.9)**; runner conventions landed (beebjit version/ROM hash/seed per run+meta); runs 1-3 preserved honest (2 proof-check bugs + 1 set -u crash — all kept) | **DONE — 6/6 bindings LANDED + documented** (OSRDCH/OSBYTE/OSCLI/OSFILE/OSGBPB/OSWORD + OSFIND prerequisite; file-bindings FULLY CLOSED; OSWORD run-6 PASS 0 FAIL both builds deterministic — preservation table + escape findings + Y-divergence documented per §7:187; cross-ride items with row 7: D7 disc-full test + armed-vs-default attribution at the exit/BRK dispatch) |
| 6 | Tested memory/string routines reused; small console I/O, integer formatting, minimal file example; optional features removable + linked cost measured | runtime-core (RUNTIME + RUNTIME2) + final evidence run: 87-routine availability audit (`artifacts/m2/m2-runtime-audit.txt`); rt-mem/rt-str/rt-printf/rt-fmt/rt-wide on-target PASS ×2 configs (beebjit) + FILEDEM dual-emulator (`bjj-FILEDEM-O0fno-lto` + `bem-FILEDEM`, same-disc sha256); lib/ gap-fill utoa/itoa PASS (IV; breakdown: `m2-libcost-probes.txt`); examples/filedemo.c OSFILE round trip; feature table `docs/feature-table.md` (integrated from FTPROP); costs measured (printf 4927 B ~19% budget; utoa 2397/itoa 2775/combined 3903; wider-arith 2888; FP 13423; VLA 572; atomics UNAVAILABLE); strncat NUL deviation RECORDED (not a pass; disposition ACCEPT+RECORD); 24 PASS / 0 FAIL final run (`m2-runtime-summary.txt`); QA#8 audit PASS-with-gap→gap closed (F1) | **DONE** (RUNTIME2 processed 2026-12-17) |
| 7 | Normal exit, failed-initialisation, MOS BRK paths defined; claimed vectors/workspace restored; missing files, disk-full, Escape, repeated execution tested | **EXIT/BRK dispatch LANDED (run-4 authoritative: PARTIAL verdict — 0 FAILs, P5-(a) injection UNAVAILABLE (§9-honest, not a pass))**: SPEC §7.1 contract published (exit convention 0/1/2; absolute-I restore; unrestored-handler consequence; MOS BRK never returns; double-open handler-DEPENDENT — S4 unarmed control settles the CLOSE flip attribution = handler-state; D7 disc-full FATAL+message-based — op-0 A not a success indicator, catalogue = ground truth, 397/400 sectors no anomaly; &7D keyboard-free escape reproduced; repeated execution byte-identical; reentrancy scoped subset — HWSP=&F1 tension = freeze-gate top open question). Evidence: bjj-{exn,efc,efi,bctl,bmos,bcsq,dfl,esc,rent}-O0* + m2-exitbrk-summary{,-2,-3,-4}.txt; 4 suite runs preserved. Limitations recorded: injection UNAVAILABLE; B-Em not run (disclosed); &B402 skipped; discfill single-stack. | **DONE — with recorded limitations** (P1-P4 complete + P5 scoped subset; injection gap + B-Em + &B402 + OSGBPB-disc-full half recorded, none blocking; HWSP tension → freeze gate) |

## Feature table (§7: "Publish a feature table distinguishing frontend acceptance, available runtime helpers and tested support")

**INTEGRATED** — `docs/feature-table.md` (2026-12-17, from the RUNTIME2
final-run proposal `artifacts/m2/m2-feature-table-proposal.txt`):
floating point (PRESENT soft-float, 13,423 B delta), VLAs (PRESENT,
572 B), atomics (UNAVAILABLE — backend G_ATOMICRMW_ADD crash, NOT a
pass), wider arithmetic (PRESENT PASS, 2,888 B, 24/24 tokens
oracle_fails=0), heap (DISABLED BY DESIGN — manifest governs),
zero-page (STRUCTURALLY ABSENT — link-enforced), memory/string/stdio
GAPs + strncat deviation (RECORDED). No full standards-conformance
claim (PLAN §7). Earlier partial evidence (64-bit mul/div layout
probes W64/P-div; fp size 2 indirect) superseded by direct
measurement. SPEC §2 rows 20/39/40 conversions ride the
freeze-integration pass.

## ABI freeze gate (§7: freeze only after target-verified probes)

Ledger: `docs/m2-abi-promotion.md` (worksheet — every [P] row tracked;
group B integrated 2026-12-16; **launcher runtime row PROMOTED
[P→M] 2026-12-16 — LAUNCH/LAUNCH2**). Freeze requires: every [P] → [M] or
recorded deferral + decision record in `docs/decisions/`. Residual [P]
after group B + launcher: stack direction/alignment; enum layout; asm-side
aggregates; inline-asm clobber tables; per-binding flag docs; exit/BRK
paths; optional facilities; page-one stack budget (M6).
**FROZEN 2026-12-17** — decision record:
`docs/decisions/0004-m2-abi-freeze.md` (status ACCEPTED). All residual
[P] resolved: stack direction/alignment (freeze-prep P2 [M]); enum
layout (P3 [M]); asm-side aggregates (P4 [M]); inline-asm clobber
tables + per-binding flag docs (ABI §6 [M]); exit/BRK paths (SPEC
§7.1 [M with recorded limitations]); optional facilities (feature
table, group F [M]); page-one stack budget (RECORDED DEFERRAL → M6;
HWSP adjudication CLOSED). QA#8 close audit: evidence base SOUND
(10/10 legs byte-identical). **M2 CLOSED.**

## Emulator discipline note

M2 fixtures run on beebjit (versioned acquisition; ASLR bail-retry
convention per toolchain/pins.md). B-Em side: recipe
docs/hardware/bem-headless.md; **vdfs-vs-dfs09 RESOLVED (EMU#2 LANDED:
vdfs INERT at vdfsenable=false; DFS 0.90 mediates; gate proven both
directions; M1 B-Em evidence VALID)** — record vdfsenable + responder-
check ("Acorn DFS"/"format Acorn DFS") per run (LAUNCH2 B-Em section:
responder-check ×2, cfg verified before/after). DFS ROM identity:
DFS 0.90 (rom-versions.md; record hash ea8230cf… per run).

## Close condition

All rows DONE (or recorded deferrals) + feature table published + ABI
freeze gate passed with decision record → M2 closes.