# crc16 — bench notes (M6-2, PLAN §10 arithmetic group)

## What is measured
Bitwise CRC-16/CCITT-FALSE (poly 0x1021 MSB-first, init 0xFFFF, no reflect,
no final XOR) over a 1024-byte bss buffer. Buffer filled at STARTUP by an
explicit deterministic pattern OUTSIDE the window (fixture = startup, D3):
buf[i] = (0x5C + 13*i + 7*(i>>8)) & 0xFF. Window = CRC16-BEGIN → CRC16-DONE:
the CRC pass only. Boot/disc I/O/startup-fill/output excluded.

## Input / parameter
WB_N=1024 (meta WB_DEFS -DWB_N=1024).

## Results
results = bytes processed = 1024.

## Checksum
Final CRC uint16, expected 0x6C00 (oracle expected-gen.py; algorithm
self-checked against the known answer CRC-16/CCITT-FALSE("123456789")=0x29B1).
Token CRC16-CK=, emitted OUTSIDE the bracket (D3).

## Widths (§9)
uint16 CRC state, uint8 buffer; every operation explicitly cast/masked
(crc ^ (byte << 8): byte <= 0xFF → shifted <= 0xFF00, fits uint16). No
host-width promotion assumptions in guest or oracle.

## Variance sources (labelled, D3)
- Measured machine cycles (beebjit bisection, cycle-accurate, deterministic
  → expect spread 0).
- Branch direction: the `crc & 0x8000` test inside the 8-bit loop is highly
  data-dependent — this workload's absolute cost depends on buffer content;
  deterministic for the fixed fixture, so it is a workload property, not noise.
- Page crossings: buffer is contiguous (1 page boundary at 0x1C00-ish for a
  1024B bss array); deterministic.
- I/O wait states: NONE inside the window.
- Interrupts: MOS default (none bench-generated).
- WB_CYCLES_EST=0 — not derived (honest; M6-4 work).

## Baseline comparison
New workload — no prior baseline. §10 policy baseline = first repeat-3 run of
this workload (deterministic). -O2 like-for-like -O matrix is M6-4.

## Adapters
- beebjit: cycle surface AVAILABLE; gate run rc=139 expected (D1) → PARTIAL.
- B-Em: execution verification only (headless serial UNAVAILABLE, see
  bench/README.md §3.3); no cycle numbers.
