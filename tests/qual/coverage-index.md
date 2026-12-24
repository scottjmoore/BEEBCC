# tests/qual/coverage-index.md — M9.0 baseline + reuse inventory (compact)

2026-12-24 · work/m9/01-pilot @ 8b1c366 (v1.0.19) · BEEBCC-Development-Plan
§5 M9.0. Read-only inventory; statuses below VERIFY current behaviour —
no tracked doc outside tests/qual/ was modified (docs/ is director/
researcher-owned).

## 1. Result classes (M9.0 item 2 — one class per feature, per profile)

| Class | Meaning |
|---|---|
| supported-in-profile | Accepted syntax + links + passes target execution in the named profile (test ID required). |
| implementation-defined-documented | Behaviour implementation-defined by the contract; recorded with its documented value/basis (e.g. signed conversion in §7 of SPEC). |
| unavailable | Backend/platform cannot produce it (e.g. atomics — G_ATOMICRMW_ADD crash). NOT a pass. |
| unsupported-by-contract | Excluded by the contract itself (e.g. heap in the portable manifest; CMOS instructions on model-b). |
| unresolved | Known question without evidence yet (e.g. HWSP=&F1 page-one budget question — deferred to M6 record). |

Compile diagnostics are kept separate from runtime failures (M9.0:
"retain expected compile diagnostics separately").

## 2. Existing runners — target assertions ALREADY covered (exact IDs)

| Runner / leg | Level | Covered assertions (IDs as recorded) |
|---|---|---|
| tests/host/run-host-oracles.sh (leg host-oracles) | H | 7 cases: enum-ladder (-fshort-enums), packed-layout (hand-arithmetic == gcc-packed), oswrch-stub, rt-mem, rt-str, rt-fmt, fmtx. VALID host subset per tests/host/harness.sh: fixed-width arithmetic, C99 div/rem, shifts, conversion round-trips, hand sums/offsets. INVALID on host (never asserted): sizeof(int/long/size_t/void*), plain-char signedness. |
| tests/m1/run-m1.sh (legs m1-build, m1-manifest, m1-neg) | B (+E for neg) | startup chain (cld → init-stack → copy/zero → jsr main → exit), section layout (.rodata/.data LMA==VMA, .bss NOLOAD, 2 KiB .noinit stack), zero page (__rc0=0x70, __rc31=0x8F, zp LENGTH=0), NMOS allowlist scan + undocumented-NOP check, manifest consistency, DFS packaging + dual reader (mkssd read; info.pl when supplied), decimal fixture + neg section (incl. disc_ok pattern). |
| tests/m2/* (legs m2-core..m2-rtin) | C/E | layout.c 15/15 probes ×3 opt (interop-adjacent W*/P* ids in artifacts/m2/bjj-layout-*); interop I01–I04 ×target (C↔asm genuine ABI boundary, -fno-lto -c); neg-zp-asm lld refusal; OSBYTE/OSRDCH/OSCLI/OSFILE/OSGBPB/OSWORD measurement (D-numbered findings in docs/m2-acceptance-map.md row 5); exit/BRK P1–P4 + scoped P5 (SPEC §7.1); runtime-core sections I.b/I.c/II–VI (87-routine audit); m2-rtin console input. |
| tests/m0/run-probes.sh (leg m0-probes) | B | M0 probe step3 summary tables. |
| tests/reloc/run-reloc-impl.sh (reloc-audit) | B | self-relocation identity vs GOLDEN_MODEL_B/GOLDEN_MASTER (both 64-hex verified 2026-12-24). |
| docs/feature-table.md | — | optional facilities: FP PRESENT (13,423 B), VLA PRESENT (572 B), wider-arith PRESENT (2,888 B), atomics UNAVAILABLE, heap DISABLED BY DESIGN, zp STRUCTURALLY ABSENT (link-enforced). |
| docs/lib-inventory.md | — | 5-layer symbol inventory (crt0 15 / libc 472 / libcrt 138 / builtins 88 / BeebCC-provided). |
| docs/m2-acceptance-map.md | — | PLAN §7 checklist rows 1–7 (all DONE w/ recorded limitations). |
| tests/m3/legs.conf | — | 36 legs at baseline (37 with qual-pilot, this PR). |

## 3. Stale entries found (verified — docs/ NOT edited here; director/researcher own)

1. docs/lib-inventory.md "console input (getchar/fgets/fscanf/sscanf/…) — GAP — libc defines no __getchar" is STALE: docs/feature-table.md records the gap-fill as PRESENT + on-target PASS (platform getchar.c → __getchar → osrdch, 2026-12-19), and leg m2-rtin exists. Current behaviour verified via feature-table verdict line + leg manifest.
2. docs/lib-inventory.md strncat "DEVIATION … ACCEPT+RECORD" is STALE: feature-table note 2 records RESOLVED conformant-by-default (lib/src/bbc-strings.c overrides, ADR 0017); today's host-oracle run confirms "strncat/strrchr/strstr conformant on both sides since the audit-3 fix".
No status was changed by this inventory (verification only; fix belongs to the docs owner).

## 4. M9.0 exit reproductions (both clean, 2026-12-24)

| Reproduction | Verdict | Evidence |
|---|---|---|
| sh tests/host/run-host-oracles.sh | PASS 7/7 | artifacts/host/host-oracle-summary-28.txt |
| hello.bin recipe rebuild (§14.3: -O0 model-b MODE 7, fresh dir) | EXACT 04e77de0… (ssd/adl/rom also exact via tests/qual/check-goldens.sh) | build/qual-probe/goldens/ + GOLDEN VERDICT: PASS run log |

## 5. Machine/ROM availability at inventory time

beebjit present (build/upstream/beebjit, roms/basic.rom + DFS-0.9.rom
validated non-empty; DFS hash ea8230cf… matches the m2-acceptance-map
record); B-Em present (build/upstream/b-em, BEEBCC_BEM route). Owner
real-machine routes: recorded separately per profile (ADR 0010
labelling) — not re-run here. No ROM gaps blocked this milestone.