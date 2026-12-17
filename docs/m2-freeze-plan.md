# M2 freeze plan — ABI freeze gate pipeline (director skeleton, 2026-12-16)

Status: **EXECUTED — M2 CLOSED 2026-12-17**; the freeze
is M2's last gate (PLAN §7 freeze rule: "No binary-compatibility claim
until §2–§3 [P] rows are converted to [M]"). Checklist authority:
docs/m2-abi-promotion.md "Freeze gate checklist". This plan sequences
what remains between runtime-core landing and the M2 close.

## Remaining [P] rows → resolution paths

| [P] row (source) | Resolution path | Size |
|---|---|---|
| Optional facilities: standard profile, floating point, VLAs/atomics/wider arithmetic (worksheet group F; SPEC §2 rows) | **runtime-core dispatch P6 LANDED** (2026-12-17): `docs/feature-table.md` integrated from the final-run FTPROP; costs banked (FP 13,423 B / VLA 572 B / wider-arith 2,888 B PASS / atomics UNAVAILABLE) | ✅ |
| ~~Asm-side aggregate interop (ABI.md:66/108 — "NOT exercised [P follow-up]")~~ | **LANDED (freeze-prep P4, 2026-12-17)**: I01-I09 PASS; measured convention ≤4 B register-pool scalarization / ≥5 B pointer+sret; ABI §1:66 + §3:106-108 converted [M]; honest FAIL record preserved (summaries 1-2, bisected A-clobber lessons in interop-asm.S) (`m2-agg-summary-3.txt`) | ✅ |
| ~~Enum layout (ABI.md:38 / SPEC §2 row 38)~~ | **LANDED (freeze-prep P3)**: canary matrix 4/4 (negative controls ARE the evidence); ladder S1-S9 reaches 4 B identical O0/O2/Os; smallest-type-fits signed-or-unsigned; SPEC §2:38 corrected + converted [M] (`m2-enum-summary.txt`) | ✅ |
| ~~Stack direction / alignment (ABI.md:71 — "Not yet probed")~~ | **LANDED (freeze-prep P2 + P2b)**: DESCENDING-LIFO + &0100+SP CONFIRMED (staged-pointer independent path; page-1-fixed); 3.0 B/frame hw+sw; no alignment requirement; ABI §1:71 converted [M] (`m2-stack-summary-4.txt`); S9 formula FIXED + re-derived (`m2-exitbrk-summary-5.txt`: headroom 241 B, cites docs/hwsp-adjudication.md §5.3; PARTIAL verdict honest — P5-(a) injection UNAVAILABLE, consistent run-4) | ✅ |
| Per-binding flag/clobber tables (ABI.md:70/105 — "[P per-binding]") | **DONE (director, 2026-12-17): ABI.md §6 table — aggregated from the landed bindings' measured verdicts; §1 row converted [P]→[M — §6]** | director task ✅ |
| Page-one stack budget (worksheet group G) | **RECORDED DEFERRAL → M6** (instrumented measurement milestone; reason recorded per checklist item 1) | deferral row |
| SPEC.md [P] tags (9 — inventoried 2026-12-17) | **TRIAGE**: rows 20/39/40 (standard profile, floating point, VLAs/atomics/wider arith) rode **runtime-core P6** — **LANDED** (data in `docs/feature-table.md`; conversion at integration); row 38 (enum layout) → freeze-prep probe (added); row 51 (page-one stack budget) → **RECORDED DEFERRAL → M6** (the EXIT/BRK HWSP tension ADJUDICATED 2026-12-17 — docs/hwsp-adjudication.md); row 292 (§7 interop [P]) → **SPLIT at integration**: C↔asm/mixed-opt DONE [M] (interop fixtures + QA#5); the asm-side AGGREGATE residual stays [P] → freeze-prep | freeze pass |
| OSWORD A4 true-overlong fixture gap (OSWORD2 open question 4 — boundary-only measured) | **freeze-prep probe dispatch** (small: FEED a truly-overlong line or max<8 + spec update + runner re-run; the queued "next fixture-touching dispatch") | small fixture fix |
| ~~HWSP=&F1 vs stack.hw &0100 floor (freeze TOP open question)~~ | **ADJUDICATED (director, 2026-12-17): docs/hwsp-adjudication.md — manifest claim STANDS; "page 0 below floor" = runner-formula artifact (TSX index vs absolute address; SP=&F1 → stack top &01F1, in range; page-0 descent 6502-impossible); refinement: entry-chain consumption ≈12-14 B, effective budget ≈241 B. Actions: manifest comment ✅ + doc pointers ✅ (SPEC §7.1/ABI §4/ledger) + formula fix QUEUED to freeze-prep + ADR 0004 incorporates** | freeze decision ✅ |
| Double-open flip mechanism / disc-full BRK-chain armed rescue / &B402 attribution / D9 OSCLI inventory / D7 OSGBPB-write half | **RECORDED DEFERRALS** (open questions with honest status — none blocks the freeze per checklist item 1's "explicitly deferred with a recorded reason"; each is a candidate for M3+ or the M6 harness) | deferral rows |

## Pipeline sequence

1. **runtime-core LANDED + processed** (2026-12-17): feature table integrated (`docs/feature-table.md`); group F rows resolved with measured data; link costs banked; final evidence = the `artifacts/m2` runtime triple (m2-runtime-summary/audit/feature-table-proposal + 10 run dirs; 24 PASS / 0 FAIL). **OPERATIONAL NOTE: the final runtime runner MUST NOT be re-run against artifacts/m2** (AUD is append-mode; a second run appends + creates summary-1) — QA#8/freeze-prep reproduction of runtime legs goes through /tmp overrides (dev-run pattern) only.
2. **Freeze-prep probe dispatch** (ONE small dispatch: asm-side aggregates + stack direction/alignment + OSWORD overlong fix — all tests/m2/-small-probe scope; trees disjoint from nothing else running at that point). → **LANDED + processed 2026-12-17** (all 4 priorities; 5 conversions integrated; S9 formula fix executed).
3. **Director integration**: per-binding flag/clobber tables (aggregation from SPEC §5 landed measurements) + SPEC [P] triage + deferral rows recorded in the worksheet. → **DONE 2026-12-17** (ABI §6 table; triage + conversions; HWSP adjudication).
4. **QA#8 — M2 close audit** (independent verification per PLAN §11.6: the freeze evidence base — re-derive sample verdicts from committed state, the usual §9 meta/image-fact checks; symmetric to QA#5/#6/#7). → **DONE 2026-12-17** (evidence base SOUND; 10/10 legs byte-identical; F1-F4 cleared).
5. **Freeze decision record** (docs/decisions/0004-m2-abi-freeze.md: the freeze + the compiler/SDK pair of record per pins.md + checklist verification + deferral ledger) → **M2 CLOSES**. → **DONE 2026-12-17 — M2 CLOSED** (ADR 0004 ACCEPTED).
6. HWSP adjudication rides step 3/5 (director decision, ADR 0003 discipline). → **DONE 2026-12-17** (docs/hwsp-adjudication.md; S9 formula fix + stack probe corroborate).

## Notes

- The freeze-prep dispatch is deliberately ONE small dispatch (three
  small items) — GPU policy makes serial small dispatches cheap; the
  alternative (director-completing the probes) risks the
  evidence-quality bar (probes need runner discipline + metas).
- QA#8 precedes the freeze record (audit the evidence BEFORE claiming
  the gate passed) — precedent: M1's QA audits preceded closure.
- M3 consolidation (PLAN §8) starts after M2 closes: the M0-M2 test
  suites assemble into standing regression fixtures ("assembly, not
  rewrite" — the runner-pattern consistency held all milestone).
- Carry-over backlog items (VERPROB hex variant, lld overflow
  translation, startup-fixture non-foldable variant, hw-stack
  high-water instrumentation) — triage at M3 planning (M3+ scope or
  fold into freeze-prep if trivial).