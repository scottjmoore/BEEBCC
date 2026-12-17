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

## Estimated instruction cost (WB_CYCLES_EST)

Filled from the linked disassembly of the -O0 build (instruction count ×
6502 cycle weights for the measured region only). ESTIMATED — reported
separately from measured machine cycles (D3/§10). See meta.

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