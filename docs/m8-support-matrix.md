# 1.0 support matrix (M8 WP1)

Decision basis: 0010 (labelling + publication gate) + 0009
(compatibility-claim basis). Evidence: owner hardware
(docs/hardware/owner-hardware-facts.md), M5/M7 records, suite
m3-suite-20261219-004649 (baseline parity), qa dispositions
(docs/m8-partial-dispositions.md).

| Profile | CPU | MOS | Filing | Display | Qualification basis | 1.0 label |
|---|---|---|---|---|---|---|
| `model-b` | NMOS 6502 | 1.20 (os12) | DFS 0.9 (dfs09) | MODE 0–7 | emulator-only (beebjit 0.9.8 + B-Em; suite at baseline parity; owner hardware impossible — recorded since M7 close) | **unlabelled** (owner override 2026-12-20, 0010) |
| `master128` | 65C12 NMOS subset | 3.20 (mos320) | DFS + ADFS (L) | MODE 0–7, 128–135 + shadow | owner hardware: M5 (sideways/shadow/ADFS; D10 photo 3 20/20; ASSET00-19 write-back), printf %d @ 2 MHz real hw | **qualified** |
| `tube-6502` | client 6502 (PiTube 65tube core) | client MOS copy (&F800+, 0006) | host FS via Tube | host-owned | owner hardware (M7): hello identity, Tube-absent negative, mandel7 MODE 4, TIME 11320 ms @ 3 MHz, clean return | **qualified** |
| tube variants | 6502 / 65C102 / 65C02-JIT | — | — | — | M7 owner-hw perf table: 6502 3 MHz 11,320 ms; 65C102 4 MHz 8,490 ms; 65C02-JIT wall-clock 360 ms (cycle-accurate Tube UNAVAILABLE — recorded, not passed) | qualified (evidence levels noted) |

## Surface scoping (qa dispositions, decision 0010 §4)

- **Sideways RAM (`bbc-sideways`)**: proven on the M5 boundary surface
  with the small-transfer envelope — 38/40 boundary sub-checks green;
  W3/X2 fail on DFS SRAM 1.04 (proven inherent; user-side workaround:
  transfer buffers ≥ &5000, small transfers). **Large sideways
  transfers / `bbc_sd_copy` are OUT of the proven surface**: D7 silent
  all-zero read-back at all lengths + crash N≥1024 recorded under
  -master emulation; real-hardware behaviour untested (D-D
  load-bearing). Do not use for data-critical transfers pending the
  owner hardware test.
- **Console input**: PRESENT since 2026-12-19 (rt-in, on-target PASS;
  no-EOF contract; NUL delivery proven; fgets `'\n'`-stop untestable
  on beebjit stdin — harness fact).
- **FP**: existing IEEE soft-float runtime (feature-table: 13,423 B
  double-only baseline); the modular fast-path runtime is post-1.0
  (§13.1) — the 1.0 claim covers the existing runtime's measured
  semantics.

## Compatibility-claim basis (decision 0009)

0004 freeze + known-unknowns ledger (8 limitations — stdio input GAP
closed 2026-12-19; 6 deferrals). Exclusions: page-one stack budget
(SPEC §2:51 known-unknown, M3+ backlog); injection-verified interrupt
behaviour (beebjit 0.9.8 ceiling); NAUG blanket claims contradicted by
measurement (ADR 0003 semantics govern); large sideways transfers
(D7, above).

## Publication gate (owner directive 2026-12-19, decision 0010 §6)

Repo stays PRIVATE until explicit owner permission; publication
(visibility change / GitHub release / announcements) is a separate
gated step. The release must be fully documented and ready for public
use (WP5 standard).

## Post-release upgrade candidates (owner override)

- model-b community hardware run → label-upgrade candidate (profile
  currently UNLABELLED per owner override 2026-12-20, 0010).
- Owner real-hardware large-transfer test → close D-D; advertise
  large sideways transfers (fix-first route per dispositions).
- §2:51 page-one stack-budget probe → upgrade the compat claim.