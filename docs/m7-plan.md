# M7 plan — Native Tube (Acorn 6502 Second Processor)

Status: SKELETON — drafted by director 2026-12-18 while work package 1
(memory map research) runs. Memory-map-dependent sections are
placeholders pending `docs/hardware/tube-client-memory-map.md`.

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

### WP2 — Design (this doc, completed after WP1)
- Disjoint linker regions for the client configuration (from WP1 map).
- Client startup profile (distinct from model-b/master128; common source).
- MOS service bindings: console I/O, file access, Escape, exit through
  normal services; NO host hardware addresses in client APIs; no shared
  RAM assumption, no Tube register takeover, no service-protocol
  replacement (PLAN §8 M7).
- Driver `-mtarget=tube-6502` + manifest fields per PLAN §2 intro
  (machine, legal CPU instructions, MOS, filing system, ROM ids, Tube
  state, entry method, display, load/exec addresses, zero-page
  ownership, stack budget, memory exclusions).
- Negative tests: absent/disabled Tube; incompatible program must not
  silently run on host.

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