# HWSP adjudication — stack.hw &0100 floor vs the S9 TSX measurement

**Status**: ADJUDICATED (2026-12-17, director) — input to ADR 0004
(the freeze decision record). The M2 ABI-freeze TOP open question is
CLOSED.
**Method**: ADR 0003 discipline — record both sides; the verdict
tracks the raw data.

## 1. The question as framed

The manifest (targets/model-b/manifest.txt, `stack.hw`) claims the
hardware stack = &0100-&01FF ("MOS/interrupt-owned; payload budgets
JSR/RTS depth against it", PLAN §6). The EXIT/BRK S9 probe
(tests/m2/reentr.c, TSX at the brk_sp probe call inside main — the
jsr push is the only frame added) measured **HWSP=&F1**. The runner
derived "hw-headroom-below-SP=-15 bytes (SP-&0100)"
(run-m2-exitbrk.sh:759), and the docs read that as "page 0, 15 bytes
BELOW the &0100 floor — consistent with the *RUN entry chain's JSR
nesting descending into page 0" (SPEC.md:307, ABI.md:197,
docs/m2-abi-promotion.md:81). The freeze gate had to resolve: is
stack.hw a MOS-interrupt assumption the RUN path does not honour, or
a measurement-context artifact?

## 2. Raw measurement (run-4 authoritative)

- artifacts/m2/m2-exitbrk-summary-4.txt §S9: `HWSP=F1` (the fixture's
  raw token); disc sha256 977d58aa…; bjj-rent-O0-4 (beebjit 0921eda
  v0.9.8; DFS ROM ea8230cf…).
- The derived line (`hw-headroom-below-SP=-15 bytes`) is runner
  arithmetic, NOT a measurement: run-m2-exitbrk.sh:759 computes
  `hw - 0x100`.
- The formula was designed into the fixture (reentr.c:8: "the runner
  computes headroom = HWSP - &0100") — the defect is in the analysis,
  not the probe.

## 3. Geometric analysis (6502 hardware)

- The 6502 hardware stack is hardwired to **page 1**: push address =
  `&0100 + SP`, where SP is an 8-bit INDEX. The hardware stack can
  NEVER write page 0 — when SP wraps past &00, the next push lands
  on &01FF/&0100, never &00XX.
- SP=&F1 → **stack top = &0100+&F1 = &01F1 — INSIDE the claimed
  &0100-&01FF**.
- Consumption: from the reset SP default (emulator-dependent;
  typically &FD or &FF — beebjit's default unverified here) down to
  &F1 ≈ **12-14 B ≈ 6-7 JSR frames** — consistent with the *RUN entry
  chain nesting (reset → BASIC → OSCLI → *RUN → exec → crt0 → main;
  manifest:36 "OS *RUN command JSRs to exec.base; return address on
  the hardware stack") and with the LAUNCH2 precedent's magnitude
  (6 B caller frames at the transfer point).
- Headroom: SP can descend &F1→&00 = **≈241 B remaining before
  wrap** (±1 B on push-order convention — stack top &01F0 vs &01F1;
  both in range). The last in-page push lands on &0100.

## 4. Verdict

1. **The manifest stack.hw claim STANDS** — the measurement does not
   contradict it: stack top &01F1 ∈ &0100-&01FF.
2. **"Page 0, 15 bytes below the floor" is a runner-formula ARTIFACT**
   — the derived line treats the TSX index as an absolute address
   (`hw - 0x100`). The derived line is not a measurement; the raw TSX
   reading is.
3. The "RUN-path-assumption correction" hypothesis is
   **6502-geometrically impossible** for the hardware stack: no
   JSR/PHA nesting sequence can ever push to page 0.
4. The "MOS-interrupt assumption" hypothesis is moot — there was
   never a tension to resolve.
5. **Residual kernel of truth (refinement, not correction)**: the
   payload's effective hardware-stack budget is NOT the full 256 B —
   the *RUN entry chain consumes ≈12-14 B before payload entry; the
   budget methodology (LAUNCH2 precedent) must account for
   entry-chain consumption. Measured effective headroom at probe
   time ≈ 241 B.

## 5. Actions

1. ✅ Manifest comment refinement (stack.hw line) — SP-index
   semantics + page-1-only + entry-chain consumption + effective
   headroom.
2. ✅ Doc pointers: SPEC.md §7.1 stacks line (the published
   contract's "page 0" claim corrected), ABI.md §4,
   docs/m2-abi-promotion.md group-E row, docs/m2-freeze-plan.md HWSP
   row.
3. QUEUED → freeze-prep dispatch: fix the run-m2-exitbrk.sh:759
   formula (headroom = SP index; stack top = &0100+SP) + reentr.c:8
   comment; re-derive the S9 line in the next exit/BRK run — FRESH
   summary-N, NEVER overwrite run-4 (evidence preserved; the
   correction rides the new run).
4. ADR 0004 (freeze decision record) incorporates this adjudication.

## 6. Evidence index

- artifacts/m2/m2-exitbrk-summary-4.txt §S9 (raw tokens + derived
  line + the UNAVAILABLE P5-(a) note); bjj-rent-O0-4/.
- tests/m2/reentr.c (probe; formula comment at :8);
  tests/m2/run-m2-exitbrk.sh:755-759 (derived line).
- targets/model-b/manifest.txt:36 (entry contract), :41 (stack.hw
  claim).
- docs/exit-brk-design.md:79 (LAUNCH2 caller-frames precedent).
- Original framing: docs/m2-abi-promotion.md:81 (worksheet group E,
  "ABI-freeze TOP open question").