# Launcher design — runtime load boundary checks (refined, director 2026-12-16)

Status: **DESIGN — implementation QUEUED** (launcher dispatch, sequenced
after IMPL#5c file-bindings + EMU#3 escape-feasibility). Source design:
`artifacts/m1/neg-contract-drafts.txt` PART 3 (M1 draft); this document
refines it with the measured values and landed facts below. Contract:
PLAN §6:151 (runtime half) + SPEC.md §6 (published preconditions; the M1
"declared runtime gap" closes when the launcher exists).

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

**BYTEV limitation (IMPL#3 E-3, recorded)**: the landed `osbyte`/
`osbyte16` wrappers call `&FFF4` DIRECTLY — BYTEV (&20A) interception
(OSBYTE &CE) is NOT honoured. On a system with BYTEV interception
installed, the launcher's queries could differ from the real MOS's
view. Documented limitation; no workaround in scope.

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

## Open design decisions (for the launcher dispatch)

1. **Load trigger**: (a) `*LOAD` via OSCLI — available now (IMPL#4) but
   with caveats: caller-supplied CR, flags undefined after return, only
   known-returning commands proven (`*LOAD` return behaviour on DFS 0.9
   UNTESTED); (b) OSFILE load path — lands with IMPL#5c (prefer, with
   the BRK findings from IMPL#5b's probe); (c) DFS loader mechanics
   directly. Decision after 5c.
2. **Payload length source**: (a) manifest-baked constant (launcher
   generated from the same manifest as the payload — per-target build
   step; mismatch vs the disc-directory length is itself a refusal
   condition, checkable via DFS `*INFO`/catalog); (b) payload image
   header (new image-format element — heavier); (c) disc-directory
   read at runtime. Preference: (a) + directory cross-check.
3. **Mode establishment**: verify-only (boot chain already established
   MODE 7 — the M1 route) vs establish-via-OSCLI (`*MODE 7` — return
   behaviour untested, IMPL#4 note). Preference: verify + refuse on
   mismatch; OSCLI-establish as documented fallback.
4. **Escape handling**: §7 requires Escape coverage for interactive
   paths; EMU#3 source verdict: B-Em keyboard injection is FEASIBLE
   via xdotool synthetic X11 events (no headless interface exists;
   experiment execution = EMU#3b, in flight). Launcher escape-test
   design waits for EMU#3b's proven recipe.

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