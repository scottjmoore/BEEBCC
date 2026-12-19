# Launcher design — runtime load boundary checks (IMPLEMENTED)

Status: **IMPLEMENTED + FORMALIZED (LAUNCH/LAUNCH2, 2026-12-16)** —
`tools/launcher/` + `tests/launcher/`; formal evidence
`artifacts/launcher/launcher-summary-3.txt` (PASS exit 0, both
emulators). Open decisions below all RESOLVED (see resolution notes).
Source design: `artifacts/m1/neg-contract-drafts.txt` PART 3 (M1
draft); this document refined it with the measured values and landed
facts below. Contract: PLAN §6:151 (runtime half) + SPEC.md §6
(published preconditions; the M1 "declared runtime gap" is CLOSED —
SPEC §6 updated).

## Goal

Refuse, **BEFORE any payload byte is written**, a load whose interval
conflicts with OS-owned memory. The OS `*RUN` loader is OS-owned and
cannot be modified — "an entry-point check alone comes too late to
protect the load" — so no check may live inside the payload. M1's
build-time half (linker region/extent refusal, `tests/m1/run-neg.sh`
sections A/B/C with lld reports) stays as-is; the launcher adds the
runtime half.

## Where it lives / execution model

- A BeebCC-controlled **loader image** (its own disc file), run via
  `*RUN` or as a !Boot-chain step BEFORE the payload.
- It receives the payload's intended **load base + length** and performs
  the checks, then triggers the load (trigger choice = open decision,
  below).

## Checks (all measured on target, IMPL#3, artifacts/m2/bjj-osbyte-*)

| Check | Call | Measured (model-b, MODE 7, non-shadow) | Rule |
|---|---|---|---|
| 1. OSHWM | OSBYTE &83 via `osbyte16` (X=lo/Y=hi) | **&1900** — exactly the manifest load.base, one past memory.excl.low (&0000–&18FF); the PART 3 prediction "&0E00–&0F00" is SUPERSEDED | `load_base >= OSHWM` — **equality holds; the check MUST be `>=`, not `>`** (IMPL#3's finding); the manifest's exclusion interval is confirmed by the measurement |
| 2. Mode establishment | BEFORE final validation (§6:151): MODE 7 set first (VDU 22 / `*MODE` via OSCLI — the M1 route uses BASIC's MODE) | — | verify-or-establish (open decision, below) |
| 3. HIMEM(intended) | OSBYTE &85, entry X=mode | **&7C00** for X=7 (X=&00/Y=&7C) — matches the design expectation | `load_base + payload_length <= HIMEM(mode 7)` |
| 4. Current HIMEM + shadow | OSBYTE &84 | **&7C00** (non-shadow; ≠ &8000) | current boundary == intended-mode boundary; &8000 (shadow) REFUSED on model-b (shadow is not a model-b feature) |

**BYTEV limitation (IMPL#3 E-3, recorded; ERRATUM 2026-12-19, review
wave 2)**: the landed `osbyte`/`osbyte16` wrappers call `&FFF4`
DIRECTLY. Correction (bytes: docs/hardware/mos-vector-table.md):
&FFF4 = JMP ($020A) on BOTH os12 and MOS 3.20 — BYTEV (&20A)
interception (OSBYTE &CE) IS honoured at entry dispatch on both ROMs;
the earlier "NOT honoured" was wrong as a MOS-dispatch claim. The
launcher caveat survives reframed: the wrappers do not INSPECT vector
state — on a system with BYTEV interception installed, the launcher's
queries reach the interception handler and could differ from the real
MOS's view. Documented limitation; no workaround in scope.

**Carry**: not part of the C contract (IMPL#3 E-4) — the checks use the
X/Y pair results only (osbyte16), never carry.

## Refusal rule (load NOTHING if ANY holds)

1. `load_base < OSHWM` (overlaps OS RAM / paged-ROM workspace)
2. `load_base + payload_length > HIMEM(intended mode)` (reaches display
   RAM)
3. payload interval overlaps a manifest `memory.excl.*` interval
   (hardware stack &0100–&01FF, vectors &0200–&02FF, MOS/BASIC workspace
   &0000–&18FF, display &7C00–&7FFF)
4. current mode ≠ intended mode after mode-establishment, or shadow
   active

**Refusal behaviour**: emit a diagnostic via oswrch (ASCII-only through
the RS423 tap — e.g. `BEEBCC LOAD REFUSED: <reason>`), load nothing,
return nonzero. EVERY check runs before any payload write.

## Budget + bootstrap caveats (§6:165)

- The launcher consumes page-one return addresses, hardware-stack depth
  and workspace — **its own footprint must be declared and checked with
  the same rules** (NMOS-clean, zp-clean, declared extent).
- **Bootstrap caveat**: the very first loader cannot check itself — its
  base is fixed by the boot chain and must be documented as a
  precondition of the launcher itself (same pattern as PART 1, one
  level up).

## Open design decisions — ALL RESOLVED (LAUNCH/LAUNCH2, 2026-12-16)

1. **Load trigger = OSFILE op-255** (CONFIRMED by 5c2: load round-trip
   R=01 via the load-address field; LD0 pattern from committed
   evidence). NOT OSCLI *LOAD (return behaviour untested). op-255-
   MISSING remains UNMEASURED (D6) — the design never relies on it
   (presence is checked via op-5 FIRST).
2. **Payload length = manifest-baked constant + cross-check SHIPPED**
   — better route than the *INFO probe: **op-5 catalogue probe BEFORE
   the load** (measured C5E existing → A=01 + length at blk+10..+11
   LE; C5M missing → plain A=00 — in-block data, not stream; *INFO
   observability probe skipped as unnecessary; director-endorsed
   deviation). Mismatch vs the directory = refusal.
3. **Mode establishment = verify + refuse on mismatch** (measurable
   form: &84 current HIMEM == &85(mode 7) boundary AND &84 != &8000
   shadow). OSCLI-establish = documented fallback only.
4. **Escape = DOCUMENTED GAP** (EMU#3b verdict FINAL: synthetic X
   events dead in this harness — keys+mouse+F10, both routes,
   rootless Xwayland; real X session/hardware needed; the B-Em harness
   is parameterised for a future positive control).
5. **Placement = base &6400, extent [&6400, &7C00) = 6144 B**
   (measurement-driven: the -O0 footprint 5606 B overflows a &7000/
   3072-B extent; 538 B margin; max legitimate payload interval
   [&1900, &6400) = 0x4B00 = 19,200 B). Transfer = JSR-via-trampoline
   (portable C — no inline-asm exit machinery; observable round trip
   PAYLOAD-DONE → BEEBCC DONE; launcher-RAM-survival precondition
   enforced by the extent check). Runtime oversized case = synthetic
   padded file (the real payload_big.c correctly FAILS at link — M1
   build-time refusal re-confirmed; the runtime half is tested
   independently of the build-time half).

## Test scope (M2, both emulators)

- **≥1 refusal case** (PLAN/m2-plan requirement): deliberately oversized
  payload refused at load time with the diagnostic; **payload never
  written** (evidence: disc-side or memory-side absence check).
- A PASSING case: legitimate load proceeds + payload runs.
- Mode/shadow mismatch refusal if cheaply constructible; else documented
  gap.
- B-Em runs: **responder-check first** (boot banner "Acorn DFS" — vdfs
   is inert at `vdfsenable=false` per EMU#2; §7 guard in
   docs/hardware/bem-headless.md); record `vdfsenable=false` + DFS ROM
   hash (ea8230cf…) per run.
- beebjit: ASLR bail-retry convention (toolchain/pins.md); M6 harness
  later adopts `setarch -R` (RSR#1).
- NMOS scans, ASCII-only emission, DFS names ≤7 uppercase, !Boot route
  (a), §9 run discipline, fresh-RUNDIR evidence naming (the
  run-m2-bindings.sh pattern).

## Dependencies

- IMPL#5b (BRK probe + OSFIND — in flight): error-path facts inform the
  load-trigger decision; OSFIND handle mechanics if the trigger uses
  file calls.
- IMPL#5c (OSFILE/OSGBPB — queued): the preferred load trigger.
- EMU#3 (keyboard feasibility — in flight): escape-test design.
- Landed: osbyte/osbyte16 (IMPL#3), osrdch/osrdch_ex/oscli (IMPL#4),
  measured boundaries (above).

## Spec touchpoints when implemented

- SPEC.md §6: close the "declared runtime gap" note (M1 build-time +
  M2 runtime = full §6:151 coverage).
- ABI.md §4 launcher row: promote [P runtime] → [M] with evidence.
- docs/m2-acceptance-map.md: launcher is part of the M2 close (row 5
  ecosystem / §6:151 requirement).