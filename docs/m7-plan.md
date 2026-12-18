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

#### WP4 verification checklist (concrete, for the completion stage)

**A. Emulation-side (before owner hardware):**
1. Build/fit: tube-6502 fixtures build; oversized build fails clearly;
   mandel7 tube-6502 footprint vs 12,288 B capacity (implementer
   evidence, director re-check).
2. Identity-probe negative test: OSBYTE &EA=0 path → loud failure,
   no silent run (implementer test + qa independent replay).
3. B-Em tube boot: `-tx "6502 External"` boot-no-crash evidence
   (WP1 §6/§7); stdout-capturing run = OPEN placeholder (emulator
   agent, if it lands — not gating).
4. beebjit Tube = UNAVAILABLE recorded (never a pass).
5. Suite: full correctness suite green on product changes + close
   (D6 cadence, clean window).

**B. Owner hardware sequence (Master 128 + PiTube Direct; from
memory-map doc §4 — exact commands there):**
1. CoPro mode banners: `*FX151,230,1` / `,3` / `,24` → BREAK → record
   SP banner per mode (open item (b): which tuberom variant per mode).
2. `*INFO` address prefixes (open item (e): *INF0 vs *INFO).
3. `*GO 8000` / `*GO F800` / `*FRED` / `*BASIC` language cycling.
4. SP OSBYTE probes: &82 (X=0,Y=0), &83 (X=0,Y=&08 → OSHWM=&0800),
   &84 (exec addr &8000/&B800), &B4 (host OSHWM +&600 class), &EA
   (X=&FF present).
5. `PRINT ~PAGE` = &0800, `PRINT ~HIMEM` = &8000 (std BASIC) —
   closes 0006 hw-confirm + open item (c).
6. **M7 exit evidence on hardware** (PLAN §8 M7 row): same C
   calculation (mandel7 tube-6502 build) runs locally (host) and on
   the named second processor; client identity (banner/OSBYTE
   evidence), memory use (probe values vs 0006 map), output (render
   + TIME), return (clean exit to `*`/BASIC, Escape handling).
7. Negative hardware test: Tube disabled/absent → the tube-6502
   binary fails loudly (identity probe), host does not silently run it.

**Exit**: A1-A5 + B1-B7 recorded with evidence; 0006 PROPOSED →
ACCEPTED + OWNER-HARDWARE-VERIFIED (0005 precedent); M7 row checked
off in PLAN §8 only with the recorded evidence.

## Exit evidence (PLAN §8 M7 row)
Same C calculation runs locally and on the named second processor;
client identity, memory use, output and return verified.

## Sequencing / concurrency notes
- WP1 (researcher, Strata) running; WP2 director-owned after WP1 lands.
- WP3 implementer (Basalt) after WP2; WP4 qa (Basalt) + owner hardware.
- Strata single-concurrent; Basalt ≤2; disjoint trees.