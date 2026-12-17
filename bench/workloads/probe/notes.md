# bench/workloads/probe — M6-1 chain-validation probe

## Declared protocol fields (D3 / bench/README.md §2)

- **Inputs**: `WB_ITER=100` — fixed-count 16-bit accumulate loop
  `acc += i for i in 0..99`. Deterministic fixture; no host input, no
  paced input, no randomness.
- **Output checksum**: `PROBE-CK=1356` (sum(0..99) = 4950 = 0x1356).
  Mismatch ⇒ REJECT (§10: incorrect results).
- **Address alignment**: variables are compiler-placed (no explicit buffer);
  load address from the model-b manifest via the driver; DFS load/exec
  address 0x1900 (mkssd arg). Alignment sensitivity is NOT a probe axis —
  it is a M6-2 data-movement measurement (README §2.3). Recorded here so
  the field is never silently empty.
- **Timing boundaries**: `PROBE-BEGIN` emitted immediately before the loop,
  `PROBE-DONE` immediately after. Measured window = C(DONE) − C(BEGIN) via
  independent -cycles-budget bisection of each marker; MOS boot, disc I/O
  and startup excluded by construction (D3).
- **Interrupt policy**: as MOS leaves them — no CLI commands that alter
  interrupt state, no bench-generated interrupts (README §2.5).
- **Emulator settings**: beebjit v0.9.8 @ 0921edac, `setarch -R` (ASLR
  bypass; fallback recorded honestly if setarch missing), trio
  `-fast -accurate -opt bbc:cycles-per-run=4000`, `-headless -terminal
  -autoboot`, `!BOOT = *FX2,1 *FX3,5 *RUN PROBE` (RS423 bootstrap; MOS 3.20
  is not auto-patched), `-cycles` budgets. Fixed + recorded per run.

## Estimated instruction cost (WB_CYCLES_EST = 24756, ESTIMATED)

Source: `llvm-objdump -d` of the -O0 build (probe2.elf; .bin byte-identical to
the runner's fresh build, sha256 a8885daf…). Standard published 6502 base
cycle weights, NO page-cross penalty (targets are zero-page-resident), branch
directions exactly as disassembled. Count script + per-instruction listing:
`artifacts`-external evidence `m6-bench-ev/disasm/count_cycles_v2.py` and
`count-v2-result.txt` (M6-1b).

Loop region (the measured bracket in probe.c), real boundaries **0x1995–0x1a3f**
(the task brief's "0x1956–0x196c" is WRONG for the committed build — that range
is PROBE-BEGIN argument setup, jsr emit at 0x196c; discrepancy recorded, D1):

| segment | range | ins | cyc/iter | branch facts |
|---|---|---|---|---|
| head | 0x1995–0x19b2 | 16 | 46 | `bcs@19ab` ALWAYS taken (`cmp #$0` sets C=1, A≥0) → `ldx #$0`@19ad is DEAD code, excluded; `beq@19b2` taken (i_hi==0) |
| cont | 0x19b7–0x19c7 | 4 | 11 | `cpx #$64` (100=WB_ITER); `bcc@19bb` taken while i_lo<100 |
| body | 0x19ca–0x1a3f | 62 | 190 | `beq@1a27` NEVER taken (i_lo+1 ∈ 1..100) → carry path 0x1a2c–0x1a2f DEAD, excluded; `jmp 0x1995` back |
| exit pass (i=100) | head + 0x19b7–0x19bd | 20 | 56 | `bcc` NOT taken (C=1) → `jmp 0x1a42` |

**WB_CYCLES_EST = 100 × (46+11+190) + 56 = 100 × 247 + 56 = 24756.**

What the measured window (C(DONE) − C(BEGIN)) additionally contains, NOT in
the estimate (D3: kept separate):
- init block 0x196f–0x1994: 21 ins, **65 cyc** (linked, in-window);
- BEGIN-emit tail + DONE-emit boundary machinery (emit() @0x1a87, register-save
  prologue via __rc): tens of cycles (linked, in-window);
- **11 OSWRCH calls** in-window (BEGIN "\r" + "PROBE-DONE" 10 chars): each is a
  linked `jsr` (6) + `jmp $FFEE` tail-jump stub @0x192a (3) = 9 cyc linked,
  PLUS MOS ROM OSWRCH internals at $FFEE — ROM is OUTSIDE the linked disassembly
  and cannot be estimated from it (honest exclusion, recorded).

Measured-vs-estimated (M6-1b, run3/run4): window = 44001, EST = 24756 →
Δ = 19245. Attribution (INFERENCE, labelled): boundary machinery + 11 OSWRCH
ROM calls ≈ 19245 − 65 − (emit machinery) → order ~1.7K cyc per OSWRCH call on
beebjit's accurate UART model. This is a chain-validation observation, not part
of WB_CYCLES_EST.

Count defects found and fixed during derivation (preserved, §9): v1 linear-walk
script (`count_cycles.py`, output `count-v1-result.txt`) mis-weighted
`bcs@19ab` (untaken), counted the dead `ldx #$0`, used sta (zp),y=6 (correct:
5), and omitted HEAD from the exit pass (v1 said 25257). Superseded by v2
explicit-path enumeration (`count_cycles_v2.py` → `count-v2-result.txt`):
24756. v1 kept for audit; failing runs are never deleted (§9).

## Variance sources noted (§10)

Branch direction (loop branch taken/not-taken), page crossing (none in the
probe loop — 16-bit zero/direct addressing decided by the compiler), I/O
wait states (checksum output happens AFTER the measured region — outside
the bracket), interrupts (none; MOS-default policy above).

## Known surface limitations (for M6-2/3)

- `-test-map` &FEE1 read exposes only the LOW BYTE of the cycle counter —
  windows > 255 cycles cannot be read out directly; bisection on -cycles
  budgets is the measured-cycle surface.
- &FEE2 exit gate is emulator instrumentation, never a real-hardware
  contract; correctness must not depend on it.