# Troubleshooting (1.0)

Symptom-first. Deeper records: `docs/feature-table.md` (facility
costs/status), `docs/m8-partial-dispositions.md` (suite PARTIAL
dispositions), `docs/lib-inventory.md` (library availability),
`docs/hardware/owner-hardware-facts.md` (hardware quirks).

## Setup / toolchain

- **`make doctor` reports UNAVAILABLE** — ROMs and emulators are
  USER-SUPPLIED, never bundled (hard rule 5): see README "Installing
  and setting up" (prerequisites, emulator versions, ROM paths
  `build/upstream/beebjit/roms/`). Unavailable is reported, never
  silently passed (§3:78).
- **Pinned clang not found** — run `sh toolchain/bootstrap.sh`
  (offline; pinned revisions in `toolchain/pins.md`).
- **Pre-commit hook blocks a commit** — copyrighted material
  (manuals, ROMs, disc images: `references/`, `*.pdf`, `*.rom`,
  `*.ssd`, `*.dsd`, `*.uef`) must stay out of version control
  (gitignored + hook-enforced). Activate in a fresh clone:
  `git config core.hooksPath tools/githooks`.

## Build failures (by design — not bugs)

- **Zero-page overflow** — the portable profile owns exactly
  `&70–&8F`; any `.zp` object beyond fails with the exact byte count
  (link-enforced, feature-table row "zero-page placement").
- **Region overflow** — the failing interval + excess bytes are
  reported; check `-mmode` capacity (docs/memory-guide.md table).
- **`-mfs=...` vs extension mismatch** — rejected by design (0007:
  one filing system per build; `.ssd`⇒dfs, `.adl`⇒adfs).
- **`-mcpu`/`-march` override rejected** — CPU is target-derived
  (§2:39); incompatible overrides fail by design.
- **`-mmode`/`-mshadow` rejected for `tube-6502`** — display is
  host-owned (0006).
- **model-b + `.adl`** — builds with a NON-NATIVE note (requires an
  ADFS ROM + 1770 controller fitted; 0007: noted, not rejected).

## Runtime behaviour

- **`tube-6502` program exits loudly at startup** — absent/disabled
  Tube: the OSBYTE `&EA` identity probe fails by design (0006).
- **Gotek drive-0 channel glitch** (owner hardware): toggle the
  drive number (0/2 ↔ 1/3) — image always valid; do not re-theorise
  from image layout (owner-hardware-facts).
- **B-Em display-token flake** (m5-build E2): environment-sensitive
  capture; standalone rerun is the discriminator (suite history:
  2026-12-18 flake, not a regression).
- **beebjit does not execute ADFS !Boot on -master** — upstream
  emulator gap, control-proven (a genuine Acorn MasterWelcome disc is
  equally silent); the owner two-stage DFS-bootstrap recipe verifies
  beebjit ADFS stdio (m5-demo leg); real hardware executes !Boot
  (D10, owner Master 128 + LDR).
- **`strncat` omits the NUL** when strlen(src) ≥ n — pinned llvm-mos
  libc defect, target-only, disassembly-confirmed; ACCEPT+RECORD
  (feature-table note 2; ADR 0003 discipline).
- **Atomics fail to build** (`G_ATOMICRMW_ADD` legalize crash) —
  backend UNAVAILABLE, not a pass (feature-table).
- **stdio file I/O (fopen/…) won't link** — syscall deps absent
  (UNLINKABLE); MOS file bindings exist in `<bbc/mos.h>`
  (targets/platform/bbc/bbc.S) (adaptation = future work,
  docs/lib-inventory.md §3).
- **Console input blocks** — `getchar` is blocking by MOS design
  (no end-of-input on a blocking console; no-EOF contract, rt-in).
  beebjit stdin rewrites 0x0A→0x0D (serial_ula.c:282-285) — the
  fgets `'\n'`-stop is untestable on that harness (real hardware
  candidate). Escape-key behaviour under OSRDCH is MEASURED
  (2026-12-20 — docs/hardware/tbd-t-verdict.md; decision 0015(b)
  accepted): on the keyboard path, a pending escape condition (&FF bit
  7, via &7D / the Escape key) makes OSRDCH return 0x1B immediately
  with C=1 — discarded by `__getchar`, so 0x1B reaches your program as
  data — and is STICKY until OSBYTE &7C clears it. Distinct from RS423
  0x1B data (a different mechanism).

## Suite / CI

- **Exit 3 (PARTIAL)** = "no FAIL but recorded PARTIALs present" —
  PARTIAL is recorded, NEVER a pass (§9). Baseline = four legs
  (m2-files, m2-exitbrk, m5-sideways, m5-adfs); dispositions +
  release wording: docs/m8-partial-dispositions.md.
- **Exit 1 with "INTEGRITY VIOLATED"** — files changed DURING the
  run (the D6 clean window: no edits, commits, bootstraps, or
  artifact writes while the suite runs; the check hashes tracked +
  build outputs pre/post). Leg verdicts from a contaminated run are
  still recorded, but the RUN is invalid — rerun clean.
- **Replay mode** — byte-identical verdict re-check of a recorded
  leg; drift = FAILED replay (§9), never masked.
- **Timeout/crash/missing output = FAILED** (§9). Skipped/unavailable
  ≠ pass; PARTIALs are recorded, never masked.

## Where to look

| Question | Document |
|---|---|
| Facility status + linked costs | docs/feature-table.md |
| Library availability + gaps | docs/lib-inventory.md |
| Suite PARTIAL dispositions | docs/m8-partial-dispositions.md |
| Memory maps / capacity / ZP | docs/memory-guide.md |
| Support matrix + labels | docs/m8-support-matrix.md |
| ABI contract | ABI.md (frozen per 0004/0009) |
| Hardware quirks + owner facts | docs/hardware/owner-hardware-facts.md |
| Release state + next steps | docs/progress.md (running log) |