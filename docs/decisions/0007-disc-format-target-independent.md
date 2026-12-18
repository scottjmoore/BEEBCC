# 0007 — Disc format is user-selectable, independent of machine target

Date: 2026-12-18 · Status: ACCEPTED (owner directive 2026-12-18) ·
Supersedes the manifest-gated ADFS restriction (M5-4b D2 gate as
implemented; tube-6502 ADFS exception of 2026-12-18 folded in).

## Decision

**The machine target does not limit the disc format the user can
select.** DFS (`.ssd`) and ADFS (`.adl`) are user-selectable for every
target via `-mfs=dfs|adfs` and the matching output extension. The
target manifest's `filing_system` identifies the target's *native /
default* filing system (for the driver's default + note), it is NOT a
restriction gate.

Rationale (owner): "ADFS and DFS are not strictly Master/ADFS and
BBC/DFS — the Master can use both ADFS and DFS, and if the correct
ROMs and 1770 disc controller are fitted so can the BBC Model B. The
machine target shouldn't limit the disc format the user can select."

## Behaviour

- Any target + any of `.ssd` (DFS) / `.adl` (ADFS) / `.bin` (raw) is
  accepted; `-mfs=...` must agree with the extension (unchanged).
- Defaults + notes per target (native FS highlighted, non-native noted
  with its hardware requirement):
  - `model-b`: native DFS. `.adl` allowed — note: "ADFS disc requires
    an ADFS ROM + 1770 disc controller fitted (non-native for Model B)".
  - `master128`: native/default ADFS (D10). `.ssd` allowed — note
    "explicit DFS request" (existing behaviour kept).
  - `tube-6502`: host-provided filing system; both formats (the `*RUN`
    Tube transfer is filing-system-agnostic — 0006). `.adl` boot chain
    carries no MODE (host-owned display; program self-switches).
- Boot chains are format-driven, not target-driven: `.adl` ⇒ `*ADFS`
  prefix; `.ssd` ⇒ no `*ADFS`. Load/exec addresses remain target-driven
  (memory map is orthogonal to disc format).
- The hard `cannot package ADFS` rejection is REMOVED. The manifest
  `filing_system` field is retained as the native/default descriptor.

## Consequences

- Driver: drop the `manifest_fs != "adfs"` gate; add per-target native/
  requirement notes. Manifest comments updated (default, not gate).
- Tests: `run-m5-4b.sh` model-b + `.adl` rejection expectations flip to
  "builds + notes"; `-mfs`/extension mismatch rejection retained; add a
  positive model-b + `.adl` leg.
- README + PLAN §3 amended (disc format user-selectable, target-
  independent).