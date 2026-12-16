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
| 5 | OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE, OSGBPB implemented incrementally; register results, carry, control blocks, Escape, file errors, cleanup documented | OSBYTE: `artifacts/m2/bjj-osbyte-*` measured (&1900/&7C00/&7C00 ×3) + SPEC §5 [M] + QA#5 item 3 byte-identical re-run. OSRDCH/OSCLI: **LANDED** (IMPL#4 runs 3-4: **D1=BLOCKING resolved**, D2=ESC pass-through RS423 (keyboard untestable in harness), D3=default RS423; `bjj-osrdch-*`/`bjj-oscli-*`; VERPROB: OS 1.20 runtime-confirmed; QA#6 auditing). OSFIND (prerequisite): **LANDED** (IMPL#5b — &FFCE; V30 partial; **BRK error-path resolved: trapable + rescuable, longjmp proven**; P1 adjudicated: A=5 missing → plain A=0, measurement beats NAUG blanket; P1 attribution later resolved at vector level: MOS generic answered; QA#7 queued). OSFILE/OSGBPB: **PARTIAL LANDED** (IMPL#5c run-1: OSGBPB core measured — round-trip/D10-EOF C=1/handle XY+0; OSFILE wrapper + error-path contract, block fix pending run-2; 5c2 in flight). OSFIND SYN1 "instability" re-interpreted: 5b probe contamination (name-pointer clobber) — corrected probe measures 4/5 BRK; fix after QA#7 | **PARTIAL** (3/6 + OSFIND + OSFILE/OSGBPB partial; run-2 verification pending; OSWORD queued) |
| 6 | Tested memory/string routines reused; small console I/O, integer formatting, minimal file example; optional features removable + linked cost measured | runtime-core dispatch (queued — sequenced after bindings; §7 order: bindings first per m2-plan) | **QUEUED** |
| 7 | Normal exit, failed-initialisation, MOS BRK paths defined; claimed vectors/workspace restored; missing files, disk-full, Escape, repeated execution tested | exit/BRK dispatch (queued — needs file-bindings' BRK findings first; test list per PLAN + mos-bindings.md D6/D7) | **QUEUED** |

## Feature table (§7: "Publish a feature table distinguishing frontend acceptance, available runtime helpers and tested support")

Placeholder for the optional-facility dispatch: floating point, VLAs,
atomics, wider arithmetic — actual support + link costs. No full
standards-conformance claim (PLAN §7). Current partial evidence:
64-bit mul/div correctness measured (layout probes W64/P-div rows);
fp size 2 observed indirectly (weak, not promoted). **QUEUED**.

## ABI freeze gate (§7: freeze only after target-verified probes)

Ledger: `docs/m2-abi-promotion.md` (worksheet — every [P] row tracked;
group B integrated 2026-12-16). Freeze requires: every [P] → [M] or
recorded deferral + decision record in `docs/decisions/`. Residual [P]
after group B: stack direction/alignment; enum layout; asm-side
aggregates; inline-asm clobber tables; per-binding flag docs; launcher
runtime; exit/BRK paths; optional facilities; page-one stack budget
(M6). **NOT FROZEN** — correct per contract (M2 in progress).

## Emulator discipline note

M2 fixtures run on beebjit (versioned acquisition; ASLR bail-retry
convention per toolchain/pins.md). B-Em side: recipe
docs/hardware/bem-headless.md; **vdfs-vs-dfs09 claim-order question
open (EMU#2 in flight)** — B-Em disc-test expectations pending its
answer. DFS ROM identity: DFS 0.90 (rom-versions.md; record hash
ea8230cf… per run).

## Close condition

All rows DONE (or recorded deferrals) + feature table published + ABI
freeze gate passed with decision record → M2 closes.