# M7 plan — Native Tube (Acorn 6502 Second Processor)

Status: WP1 COMPLETE (memory map: docs/hardware/tube-client-memory-map.md)
· WP2 COMPLETE (design: decision 0006 + WP2 section below) · WP3/WP4
pending. Drafted by director 2026-12-18. Memory-map-dependent sections
filled from WP1 evidence.

Contract: PLAN.md §2 (`tube-6502` row), §8 M7 notes (~236–244), §9
(evidence discipline), §12 (release criteria). Owner sequencing (2026-12-18):
emulation-side runs first; owner confirms on real PiTube Direct hardware
(6502 / 65C102 / 65C02-JIT) at completion.

## Work packages

### WP1 — Client memory map (researcher, RUNNING)
Establish from cited evidence: client OS high-water mark, resident
language, available zero page, hardware stack, upper boundary, Tube
client workspace, PAGE (`&800` owner note — confirm), MOS/ROM
identifiers, filing system + load path, I/O model, client identity,
absent/disabled Tube. Original Acorn vs PiTube Direct recorded
separately. Deliverable: `docs/hardware/tube-client-memory-map.md`.

### WP2 — Design (COMPLETE 2026-12-18, director; decision 0006)
- **Memory model (0006)**: std BASIC resident client model (PLAN §2
  normal client application model; UG ch5). Code+data &C000-&EFFF
  (0x3000 = 12,288 B), stack &F000-&F7FF (top &F800), MOS copy
  &F800-&FDFF reserved, Tube registers &FEF8-&FEFF never touched,
  __rc0..__rc31 &70-&8F (p0 user — no MOS conflict), HW stack page 1.
  Alternatives rejected: bare-metal (departs from normal model),
  &8000 code (language ROM), &0800 stack (BASIC vars).
- **Startup**: model-b contract inherited (entry JSR, return on hw
  stack, RTS to caller, `.init.*` ordering, cld decimal-defensive,
  hw-SP save/restore). Client addition: Tube identity probe at
  startup (OSBYTE &EA; optional banner check) → loud failure on
  absent/disabled Tube (PLAN §8 M7 negative requirement).
- **MOS bindings**: reuse bbc platform bindings (putchar→OSWRCH,
  clock→OSWORD &01 — clock.c already documented Tube-portable);
  client MOS = same design (2K boot ROM). WP3 verification gates:
  clock() OSWORD &01 on client ROM 1.10/1.20 (mandel7 dependency),
  decimal-flag entry state, OSGBPB/OSFILE via host-provided I/O,
  Escape/exit via normal services.
- **Driver**: `-mtarget=tube-6502`; `-mmode`/`-mshadow` REJECTED
  (display host-owned; program sets host mode via VDU through Tube);
  linker parameterisation: `__bbc_display_ceiling` + stack-top
  defsyms (WP3).
- **Manifest fields (PLAN §2 intro)**: machine (original Acorn 6502 SP
  64K + recorded host Master 128 / host software / client ROM
  6502Tube.rom v1.10/1.20 + PiTubeDirect variants), cpu nmos-6502
  (65C102/JIT recorded as owner variants), mos 1.10/1.20 client boot
  ROM, tube enabled (host), filing_system host-provided via Tube,
  load/exec &C000, capacity 0x3000+0x800 stack, zero_page 0x70-0x8F,
  stack.ram 0xF000, stack.hw page 1, heap disabled, memory exclusions
  per 0006 table.
- **Negative tests**: Tube absent (*FX151 / no Pi) → &EA=0 → startup
  probe fails loudly; incompatible-program-on-host prevention via the
  identity probe.

### WP3 — Implement (implementer, after WP2)
- `targets/tube-6502/manifest.txt` (model-b template).
- Client startup + linker profile; MOS bindings; driver target support.
- Known-good binary: filing-system load + execution address encoding
  verified with a small fixture.

### WP4 — Verify (qa + emulator + owner hardware)
- Emulation side: build/link/structure checks; beebjit Tube support =
  expected UNAVAILABLE (recorded explicitly per PLAN §8 M7); B-Em
  verdict per WP1 research.
- Client identity proof (which CPU executed it).
- Console output/input, file access, Escape, exit via normal services.
- Owner hardware (named): PiTube Direct 6502 (3 MHz) + 65C102
  (4 MHz); JIT mode optional reference. Owner runs prepared commands
  at completion; hardware authoritative.
- mandel7 = ready-made known-good calculation (host ~18000 ms /
  Tube 3 MHz 11310 ms / 4 MHz 8490 ms owner-hardware refs already
  recorded — M7 preview).
- M6 repeat: performance measurements for the Tube target once M7
  works (PLAN §8: "Repeat M6 measurements for the Tube target once M7
  works") — REFERENCE surface only (emulator cannot measure Tube
  cycles); owner hardware wall-clock refs.

## Exit evidence (PLAN §8 M7 row)
Same C calculation runs locally and on the named second processor;
client identity, memory use, output and return verified.

## Sequencing / concurrency notes
- WP1 (researcher, Strata) running; WP2 director-owned after WP1 lands.
- WP3 implementer (Basalt) after WP2; WP4 qa (Basalt) + owner hardware.
- Strata single-concurrent; Basalt ≤2; disjoint trees.