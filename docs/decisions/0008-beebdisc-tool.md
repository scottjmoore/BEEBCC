# 0008 — beebdisc: standalone disc package/management tool (mmb_utils-compatible)

Date: 2026-12-18 · Status: ACCEPTED (owner directive 2026-12-18) ·
Builds on: tools/mkssd.py + tools/mkadfs.py (low-level builders, kept);
format precedent: hoglet67 MMFS mmb_utils
(https://github.com/hoglet67/MMFS/tree/master/tools/mmb_utils).

## Decision

A standalone disc tool `tools/beebdisc.py` (Python, subcommand style —
one tool, not ~30 .pl scripts) for build systems to assemble multi-file
DFS/ADFS discs with binary assets, a user-supplied !BOOT, and per-file
`.inf` metadata. Separate from the compiler driver (driver owns
single-program compile→disc; beebdisc owns multi-file disc assembly).

### `.inf` format (mmb_utils-compatible, 32-bit addresses)

Per-file sidecar `<name>.inf` beside `<name>` (mmb_utils model), one line:

    Filename LLLLLLLL EEEEEEEE [Locked] CRC=####

- `Filename` — BBC filename (directory-prefixed, e.g. `$.MAIN`, `X.DATA`).
- `LLLLLLLL` / `EEEEEEEE` — **32-bit hex** (8 digits) load/exec address.
  Owner directive 2026-12-18: 32-bit to support larger co-processors
  (ARM2, PiTube Direct native ARM). For 6502 DFS/ADFS discs the top
  16 bits must be zero (tool validates; the DFS/ADFS catalogue stores
  16-bit + high bits). Full 32-bit addresses are for future co-pro
  disc images (out of current 6502 scope; format is ready).
- `[Locked]` — optional lock flag.
- `CRC=####` — optional CRC (mmb_utils compat).
- If a file has no `.inf`, the tool uses the filename with load/exec 0
  (mmb_utils putfile behaviour).

### Disc kinds

- **DFS**: SSD (single-sided) and DSD (double-sided). Geometry:
  40-track (102,400 B) AND 80-track (204,800 B) selectable — the BBC
  DFS supports both; mmb_utils' SSD is 80-track/200 KB, BeebCC's
  mkssd.py is 40-track. (Q2 default: both.)
- **ADFS**: S / M / L formats (mkadfs.py `-f S|M|L`; L = 655,360 B).
- **MMB**: NOT in scope for now (Q3 default: raw SSD/DSD/S/M/L images;
  MMB image-in-image deferred).

### Commands (mmb_utils-style; phased)

Phase 1 (core packaging — owner's stated need):
- `blank` — create a blank disc (DFS SSD/DSD 40/80, ADFS S/M/L).
- `package`/`putfile` — put files (with `.inf` load/exec/lock) + a
  user `!BOOT` onto a disc.
- `info` — effective `*INFO *.*` (load/exec/length/sector per file).
- `list` — list a BASIC program.
- `title` — set disc title.
- `opt4` — set `*OPT 4` boot option.

Phase 2 (file ops): `type`, `dump`, `delete`, `rename`, `access`,
`compact`, `getfile`. Phase 3 (DSD): `merge`, `split`.

### Relationship to builders

beebdisc drives/extends mkssd.py + mkadfs.py (they stay the low-level
engine; mkssd gains an 80-track mode if Phase 1 needs it). Read-back
verification (`mkssd read` / `mkadfs read`) runs after every build — a
bad disc never passes silently.

## Consequences

- New tool tools/beebdisc.py + tests (tests/beebdisc/) + README.
- mkssd.py: 80-track mode (Phase 1, if 80-track requested).
- Driver unchanged (beebdisc is separate; driver keeps single-program
  packaging).
- 32-bit `.inf` addresses: validate top-16-zero for 6502 discs.