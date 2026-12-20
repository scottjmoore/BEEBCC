# Language-ROM recipe — building a language ROM from C (WP3)

Status: **WP3 DELIVERABLE** (decision 0014 §WP3.4) · date: 2026-12-20 ·
author: implementer subagent (§13.3 Phase 3 WP3).
Purpose: the end-to-end recipe for an end user who wants to build their
own **language ROM** with BeebCC — C source → 16KB image → emulator proof
→ deployment. BeebCC implements and ships **no language** (owner decision
1, 0014): the tooling surface is the `bbc-rom` convention below; the
language is the user's. Evidence base:
`docs/hardware/language-rom-contract.md` (WP1, incl. §10 errata) and
`docs/hardware/wp2-verdicts-v2.md` (WP2 measured MOS 3.20 behaviour).
Citation discipline per PLAN §14: in-repo evidence only.

## 1. The bbc-rom hook convention (WP3 decision)

The driver's `-mrom-lang` flag turns an `-o FILE.rom` build into a
**language ROM** header. The hook contract is deliberately minimal — two
fixed symbol names, no parameter space (PLAN §2:39 one-canonical-spelling
rule):

| Symbol | Role | Required? | Semantics |
|---|---|---|---|
| `bbc_rom_lang` | language entry (header offset 0, NAUG §17.1) | **yes** | The MOS JMPs here with A=1 (NAUG §17.3.1); it **never returns** — it reinitialises the stack and takes over as the current language. |
| `bbc_rom_svc` | service entry override (header offset 3) | no | A normal function (RTS-returnable; service-call convention per MRM P1 F.7 — A = reason code, A=0 claims). Absent → the service vector keeps the linked **program entry**, exactly as every other `.rom` build (0012 §5 generic-image-first). |

Both are ordinary C functions — no special section, no naked-function
requirement. The driver resolves them from the link (`llvm-nm` over the
staged ELF) and feeds the addresses to `mkrom.py --lang-entry /
--service-entry`; the type byte derives (lang + svc → 0xC2, NAUG
§17.1.3 bit 6/7). A missing `bbc_rom_lang` with `-mrom-lang` is a clear
build failure (§3:65) — the driver never guesses an entry.

**Why this shape (rationale):**

- *JMP semantics, not a vector table.* WP1's KEY NEGATIVE FINDING
  (contract §2): the page-2 "eval/edit/run/escape hook vectors" are
  **not supported** by the local reference set — the documented language
  interface is the header JMP + service calls (MRM P1 F.7; NAUG
  §17.3.1). The convention wires exactly what is documented.
- *Symbols, not linker defsyms/addresses.* The user writes plain C; the
  driver's nm resolution keeps the ABI surface to "define this function".
  Retention against `--gc-sections`/LTO dead-strip is driver-internal:
  `-Wl,-u,bbc_rom_lang` (the clang.cfg `-u,__bbc_crt0_init` precedent)
  plus a stage-internal weak shim for the optional `bbc_rom_svc` (a weak
  reference resolves to 0 when undefined — absence is not a link error).
- *crt0 is bypassed on the language path.* The MOS JMPs straight into
  `bbc_rom_lang` — `_start`/`.init.*` never run: **no `.data` copy, no
  `.bss` zero, no software-stack (`__rc0/__rc1`) init**. The entry must
  be self-contained (immediates, `.rodata`, the hardware stack — which
  the MOS reinitialises, NAUG §17.3.1). Anything needing initialised
  data must set it up inside the entry itself.

## 2. Build

```sh
beebcc -mtarget=master128 -Os -mrom-lang lang.c -o lang.rom
```

- `-mrom-lang` requires `-o FILE.rom` (loud rejection otherwise).
- The build prints the resolved hooks (`bbc_rom_lang @ &XXXX`;
  `bbc_rom_svc absent` when not defined) — evidence, not assumptions.
- Artifacts: `lang.rom` (16KB bank-agnostic image) + `.img/.elf/.map`.
- **Workspace (decision 0016):** without `-mrom-workspace=<base>:<size>`
  the image keeps the own-page layout and the driver warns
  **SIDEWAYS RAM only** (0014 edge case). For an EPROM/socket image, put
  the writable sections in main RAM — the MOS-sanctioned language region
  is **&0400-&07FF** (NAUG §17.3.3; MRM P2:5526 WORK_START):
  `-mrom-workspace=0x400:0x400 -mstack-size=0x200` (the default 2 KiB
  stack does NOT fit the 1 KiB region — 0016 placement guidance). Note
  the language-path caveat above: crt0 does not run, so `-mrom-workspace`
  only matters if the entry itself uses `.data`/`.bss`/stack.
- NMOS/CMOS legality: the §5 allowlist scans apply (a ROM image is code).
  `tests/rom/run-rom2.sh` section (d) is the worked example.

## 3. mkrom read-back gate (WP3 addition)

`mkrom.py read` now gates the **language vector** against the type byte
(bit-6 consistency, NAUG §17.1.3):

- bit 6 set (language) ⇔ a 3-byte JMP (`&4C lo hi`) at offset 0 whose
  target is inside the &8000-&BFFF window;
- bit 6 clear (non-language/service) ⇒ the **&0000 rule** — three zeros
  (MRM: "should contain &0000 ... if the ROM does not contain a
  language").

A lying header (JMP without bit 6, bit 6 without a JMP, out-of-window
target) never passes — at build time (the build re-reads its own output)
and standalone. Validation basis — **WP2-measured MOS 3.20** (contract
§10 erratum-1): types 0x42 and 0xC2 **both** enumerate/enter; bit 7 does
NOT discriminate language entry (the documented &A4 bit-7 BRK, NAUG
§17.6.9, is contradicted by measurement — do not re-litigate; the gate
is bit-6 consistency only).

## 4. Emulator verification recipe (WP2 rules applied)

Fixture: `tests/rom/lang-hello.c` + `tests/rom/run-rom2.sh` (driver →
mkrom → beebjit end-to-end; NMOS scan; gate negatives; driver
negatives). The probe rules are the WP2 v2 measured ones
(`wp2-verdicts-v2.md` §9):

1. **Boot lines: bare CR** (`\r`) only; prefix `*FX2,1` then **`*FX3,5`**
   — the load-bearing output-stream gate (`*FX2,1` alone is
   insufficient).
2. **BRK-terminate, never self-loop** a language entry: a self-loop
   loses pre-BRK OSWRCH output before the cycle-limit stop; BRK +
   an initialised BRKV captures it.
3. **Initialise BRKV (&0202) before any BRK** — the default BRKV
   (&B278, measured) lands in ROM padding and never returns to the CLI.
4. **BRK does not return to the CLI** (CLIV `jmp ($208)` re-enters the
   handler in a loop — measured): post-BRK liveness checks are
   UNAVAILABLE via CLI resume; probe via a non-BRK route (service call)
   if needed. The run ends at the beebjit cycle limit — a controlled
   stop, not a failure.
5. **Keep probe bytes far from the payload** (0x9000 proven) — payload
   growth can overrun a nearby probe site.
6. Emit ASCII-only through OSWRCH; OSNEWL CR/LF produces capture
   artifacts on the beebjit RS423 tap (mos.h capture note).

Invocation (WP2 §1; cwd = beebjit dir, ABSOLUTE paths):

```sh
(cd build/upstream/beebjit && timeout 100 ./beebjit -master -rom 8 <abs>/lang.rom \
    -headless -terminal -autoboot -disc0 <abs>/scratch.ssd -cycles 40000000)
```

Scratch disc boot file: `*FX2,1\r*FX3,5\r*ROMS\r*FX142,8\r` —
`*ROMS` proves enumeration ("ROM 8 <TITLE> 00"); `*FX142,<socket>` is the
measured CLI equivalent of OSBYTE &8E (enter language). Entry evidence:
the MOS prints the ROM title on &8E entry (measured, WP2 §7 — the
"WP2^@" prefix phenomenon) plus whatever the entry emits.

**B-Em cross-leg** (optional; recipe + caveats): the WP2 cross-check
pattern (`docs/hardware/bem-headless.md`;
`artifacts/wp2/bem-crosscheck/` meta.txt): `HOME` isolation,
`DISPLAY=:1`, `-m10 -autoboot -disc ... -cfg <cfg rom08=image> -debug
-sp9`, debugger `exec` cmds with a break at a known address, MODE-7
screen dump (`m 7C00`..`m 7F00`). Capture caveat: screen dumps lose
control chars vs beebjit's byte-exact stream — discriminator facts must
be screen-answerable. WP3 ran this leg successfully (run-rom2 section
f: break at the fixture's quiet-BRK handler, map-resolved address;
"ROM 8 LANG 00" + "BCC LANG OK" both on the dumped MODE-7 screen).

## 5. Deployment

- **Sideways RAM (primary):** load the image with `*SRLOAD <file> 8000
  <rom-id>` with rom-id 4-7 (owner config, owner-hardware-facts §13.3;
  bank-agnostic image, decision 0012 §1). **Post-boot `*SRLOAD` is the
  route** — NOT beebjit `-swram`: `-swram <bank>` zeroes the bank at
  power-on reset (bbc.c:1788-1794 — correct volatile-RAM emulation), so
  `-rom N -swram N` loads-then-wipes and the MOS sees an empty bank
  (WP2 erratum-3 / P7b, root-caused).
- **EEPROM/socket: image-level only** — burning is owner hardware
  tooling (0014). An image that works in BOTH targets must not write its
  own page: see the next bullet.
- **&8000-&BFFF working-storage caveat (owner decision 3):** an image
  that uses its own &8000-&BFFF page as working storage (`.data`
  init-copy targets, `.bss` zeroing, software stack) is **SIDEWAYS RAM
  only** — in a read-only EEPROM/socket those writes fail. This is
  documented, not enforced by tooling; the EPROM-safe route is
  `-mrom-workspace` (§2 above). The driver warns loudly at build time.

## 6. Known caveats (measured — do not re-litigate without evidence)

- **&FD-&FE is context-dependent** (erratum-2): after language entry
  (&8E) it reads &800C — the offset-7 copyright-pointer target (a zero
  byte before "(C"; reads EMPTY); during service &04 it reads &800E
  ("C" of the copyright). A single "pointer to the copyright message"
  model does NOT hold (NAUG §17.6.2 refined; contract §10.2).
- **&A4 (OSBYTE &A4) bit-7 discrimination** (NAUG §17.6.9) is
  **contradicted by measured MOS 3.20** on both beebjit and B-Em with a
  byte-identical MOS (ROM-intrinsic verdict): no "This is not a
  language" BRK for 0x42 vs 0xC2. The bit-6/bit-7 documentation conflict
  (contract §6/D1) remains OPEN as a documentation discrepancy
  (erratum-1 + B-Em cross-check).
- **Language ZP &00-&8F** is MOS-reserved for the current language
  (NAUG §17.3.3; MRM P2:5540-5547) — the §6 ZP-boundary tension
  (contract §3) is unchanged: a language image may claim &00-&8F only
  while it IS the current language.
- **Service code must not use the language workspace** &0400-&07FF
  (NAUG §17.3) — relevant when `bbc_rom_svc` is defined.
- WP2 probe-source anomalies (stub.S comments vs code) are recorded in
  `wp2-verdicts-v2.md` §9 — cosmetic, no verdict impact.
