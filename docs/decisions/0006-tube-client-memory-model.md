# 0006 — tube-6502 client memory model: std BASIC resident, code &C000, stack top &F800

Date: 2026-12-18 · Status: ACCEPTED + OWNER-HARDWARE-VERIFIED (2026-12-18,
owner PiTube Direct: mandel7 MODE 4 render + TIME 11320 ms @ 3 MHz Tube,
clean return; layout validated by execution; PAGE/HIMEM BASIC probe
optional residual) · Source: docs/hardware/tube-client-memory-map.md (WP1
evidence; citations there) + PLAN.md §2 tube-6502 row, §8 M7 notes.

## Decision

The `tube-6502` target uses the **normal client application model**
(PLAN §2; UG model): std BASIC language ROM resident on the client
(&8000-&BFFF, loaded by the host per MRM R4 — rightmost host sideways
ROM across the Tube). BeebCC client payload layout, disjoint by
construction:

| Region | Range | Owner |
|---|---|---|
| BeebCC zero page | &0070-&008F | __rc0..__rc31 (p0 user; no MOS conflict) |
| HW stack page | &0100-&01FF | MOS/interrupt (same discipline as model-b manifest) |
| p2 / p3 | &0200-&03FF | MOS indirections (observed vectors &0210-&021C — avoided) / error msgs |
| Language workspace + BASIC vars | &0400-&7FFF | resident std BASIC (PAGE=&0800, UG ch5) |
| Language ROM | &8000-&BFFF | std BASIC (reserved) |
| **Code + data** | **&C000-&EFFF (0x3000 = 12,288 B)** | BeebCC payload; load/exec base &C000 |
| **Software stack** | **&F000-&F7FF (2 KiB .noinit)** | BeebCC; stack top &F800 |
| Client MOS copy | &F800-&FDFF | 2K Tube MOS boot-ROM copy (reserved) |
| Tube registers | &FEF8-&FEFF | hardware — NEVER touch (read-sensitive) |

Capacity = **0x3000** (code+data) + 0x800 (stack), ceiling &F800.
 mandel7-class payloads (7,881 B owner build) fit.

Startup contract mirrors model-b: entry JSRs to exec base with return
address on the hardware stack; payload RTSes to the caller; `.init.*`
ordering inherited (cld decimal-defensive; hw-SP save/restore).
Client addition: **Tube identity probe at startup** (OSBYTE &EA —
X=&FF present; optional banner-string check) — absent/disabled Tube →
error message + exit via normal services (PLAN §8 M7: prevent an
incompatible program silently running on the host).

## Context

WP1 evidence (citations in the memory-map doc): UG ch5 — PAGE=&0800
always, HIMEM=&8000 always (std BASIC), &C000-&F800 = 14K assembly/data
with std BASIC; SM §3.2/§5.2 — 2K client MOS copied to &F800-&FFFF;
MRM §12 — Tube registers &FEF8-&FEFF read-sensitive; ROM-level —
OSBYTE &82/&83/&84 confirmed. PiTubeDirect is NOT bit-identical
(discrepancy D2: &F818 patch) — the layout avoids all disputed areas.
Original SP = 6502C NMOS → cpu rule = NMOS subset (owner 65C102/JIT
modes recorded as variants; CMOS output qualified separately per
master128 precedent).

## Alternatives rejected

- **Bare-metal (no language)**: departs from the normal client
  application model (PLAN §2) and the UG memory contract; PiTube
  loads a language ROM anyway (MRM R4). Kept as fallback if the
  owner's host rightmost-ROM probe contradicts std BASIC residency.
- **Code at &8000 (under the language ROM)**: impossible — language
  ROM occupies &8000-&BFFF on the client.
- **Stack at PAGE &0800 (model-b convention)**: collides with resident
  BASIC's variable area semantics; &F000-&F7FF below the MOS copy is
  the clean disjoint choice.

## Consequences

- Linker: parameterise the display ceiling (`__bbc_display_ceiling`
  defsym; tube = &F800) + stack top (defsym) — WP3.
- Driver: `-mtarget=tube-6502`; `-mmode`/`-mshadow` rejected (display
  is host-owned; the program sets the host mode via VDU through Tube).
- Hardware-confirm pending: client PAGE/HIMEM/banner probes (map doc
  §4), decimal-flag entry state on client ROM 1.10/1.20, clock()'s
  OSWORD &01 present on client MOS (mandel7 dependency), exec-address
  encoding on the load path.