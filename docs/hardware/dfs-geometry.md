# DFS disc geometry and image tooling — M0 research (director)

Date: 2026-12-15 · Research inputs for M0 step 1 (assembly control) and M1
(disk builder). Every fact cites its source; empirical checks still pending
are flagged PENDING (emulator dispatch).

## 1. Classic BBC DFS geometry (model-b target)

- Sector size: **256 bytes** — standard across Acorn filesystems (NAUG §16.3.4
  ADFS: "tracks divided into 16 x 256 byte sectors"; CP/M format in both local
  manuals: "256 bytes/sector").
- Sectors per track: **10** for floppy DFS (mmb_utils `split_dsd.pl`/
  `merge_dsd.pl`: `256*10 # 10 sectors per track`; NAUG CP/M section confirms
  10 sectors/track as the Acorn floppy standard).
- Classic single-sided floppy: **40 tracks × 10 sectors × 256 B = 102,400 B
  (100 KiB)** — the standard `.ssd` data area.
- PENDING: confirm B-Em's expected `.ssd` size/geometry from its source
  (`/home/scottmoore/Workspace/github/stardot/b-em/src/`, autotools tree).

## 2. DFS catalogue format (NAUG §16.3.3, lines ~11692–11770)

- Catalogue occupies the **first two sectors of each surface**; up to **31
  files**.
- Sector 0: `&00` first 8 bytes of the 12-byte disc title; `&08+8n` filename
  (7 chars) of file n+1; `&0F+8n` directory (1 char, `$` default) + access
  flag bit 7 (locked). 31st entry at `&F8`/`&FE`/`&FF`.
- Sector 1: `&00` title last 4 bytes; `&04` cycle no. (BCD) + top 2 bits of
  total sector count; `&05` catalogue-entry count × 8 + further sector bits;
  `&06` boot option (`*OPT 4,n`) + sector bits; `&07` total sector count LSB;
  `&08+` per-file 8-byte entries: load address (16), execution address (16),
  length (16), then the "most significant bits" byte — DFS uses 10-bit sector
  addresses whose top 2 bits are stored remotely — plus on-disc sector
  address; the 8-byte format repeats for the remaining 30 entries.
- Spot-check against beebasm output (see §3): HELLO entry load/exec `&1900`,
  length 6 — matches the source program. ✓

## 3. beebasm disc-image model (src/discimage.h; probe 2026-12-15)

- `beebasm -i src.6502 -do out.ssd -boot NAME -v` writes a **sparse image**:
  512-byte catalogue (2 sectors) + appended file sectors. Probe with 2 files
  (HELLO 6 B, !Boot) produced **1,024 bytes** = 512 + 2×256.
- `-boot` creates `!Boot` containing `*RUN <name>` and sets disc option
  `*OPT 4,3`; `-opt <n>` overrides; `-title`, `-cycle` set catalogue fields.
- Binary: `/home/scottmoore/Workspace/github/stardot/beebasm/beebasm`
  (v1.10-12-g92fff61; runs; the `~/.local/bin` symlink is broken).
- Licence: **GPL-3.0-or-later** (source header) — local tool only; never
  bundled or distributed with BeebCC (same policy as B-Em/beebasm/beebjit).
- PENDING: does B-Em boot beebasm's sparse image with `-autoboot`? The
  headless 8 s probe (§6) showed no errors but did not verify boot.
  Fallback: expand sparse → full 40×10 geometry with BeebCC's own disk
  builder (M1 `tools/` deliverable), beebasm as reference/cross-check.

## 4. mmb_utils "200Kb SSD" — different geometry (RESOLVED)

- mmb_utils (`hoglet67/MMFS/tools/mmb_utils`, GPLv2; `BeebUtils.pm`)
  `blank_ssd` creates a **200 KiB image: 80 tracks × 10 sectors × 256 B =
  204,800 B** — README: "An SSD is a simple 200K (80track 10 sector) image…
  it follows the standard Acorn DFS layout."
- Opus DDOS variant: 80 tracks × 18 sectors (`&12`), sub-drive splitting,
  catalogues outside the "drive" (README ~420–460).
- **Not** the classic Model B 40-track geometry. The inventory's
  `helloworld.ssd` (204,800 B, Sept 2023) used this geometry.
- Decision: M1 baseline = classic 40-track geometry (§1) with the `dfs09.rom`
  hypothesis; the 80-track geometry is recorded for possible later experiments
  only.

## 5. Other local disc tooling

- **bbcim 1.2** (W.H. Scholten; `~/.local/bin/bbcim`, sha256 `279c7cd6…`):
  purpose unverified — probe before use.
- **iDSK 0.20**: stub — strings include "Not yet coded! Please try a newer
  version" — unusable.
- **dc2dsk** (22,552 B): version/behaviour unknown — probe if needed.
- **bin2dsk.sh**: downloads from web.archive.org at run time — **avoid**
  (offline rule, PLAN §11.4).
- b2, dfsutil, hfdutils: UNAVAILABLE (inventory).

## 6. B-Em headless automation (prerequisite VERIFIED)

- Binary: `/home/scottmoore/Workspace/github/stardot/b-em/b-em` (v-fb059ce,
  built 2025-05-22; source = repo root, autotools, `src/*.c`).
- Probe 2026-12-15: runs **headless** with `SDL_VIDEODRIVER=dummy` (and
  `offscreen`), cwd = repo root (ROMs auto-discovered from
  `roms/{general,os,tube}`); 8 s run with `-disc … -autoboot` → exit 124
  (timeout kill = still running), zero error output.
- Automation-relevant options: `-disc`/`-disc1`, `-autoboot`, `-paste`
  (simulated typing), `-debug`/`-debugtube`/`-exec`, `-sp<n>` speed, `-Fx`
  frame-skip cap, `-vroot`/`-vdir` (VDFS), `-tape`.
- PENDING: screen/output capture strategy (no stdout capture observed —
  options: debugger interface, screenshots, or beebjit) and confirmation that
  DFS actually boots the image.
- **beebjit**: `scarybeasts/beebjit`, pin candidate **v0.9.8**
  (`0921edac44e4…`), source build required (no releases); licence
  NOASSERTION — local test prerequisite only, never bundled.

## 7. Implications for M0/M1

1. M0 assembly control: `beebasm -do -boot` is the fastest route to a
   disk-bootable fixture — verify the boot in B-Em first (§3 PENDING).
2. M1 disk builder (`tools/`): implement the classic-geometry writer per
   §1–§2 (catalogue + file sectors + `!Boot` + `*OPT 4,3`), cross-check
   against beebasm output; catalogue-full and overflow cases become negative
   fixtures.
3. model-b DFS pairing remains the `dfs09.rom` (8271 FDC) hypothesis —
   confirm via OSBYTE 0 probe and boot test (emulator dispatch).

## 8. ADFS .adl container layout (M6-era, 2026-12-18 — director, from the mkadfs fix)

- ADFS logical sector numbering is **side-major**; the .adl container is
  **track-major / sides-alternating**. 16 logical sectors per track
  (256 B each): logical 15 -> adl offset 3840, logical 16 -> adl offset
  8192 (gap 4096-8191 = track-0 upper-head region). Note this differs
  from classic DFS (§1: 10 sectors/track) — ADFS geometry is its own.
- Defect class (FIXED dcceca3, tools/mkadfs.py): writing a file as one
  contiguous container slice placed track-straddling file tails into the
  gap; guest ADFS read zeros **silently** (no error) -> corrupted image
  execution. Fix: per-sector write via `logical_to_adl_offset(start+i)`.
- Regression: tests/m5/adfs/straddle-roundtrip.py (host oracle,
  independently re-implemented guest mapping; FAILS pre-fix at logical
  sector 16) + tests/m5/run-m6-adfs-printf.sh (19-sector straddler,
  token PCT-START 42-OK-END).
- Threshold: two-stage ADFS payloads <= 15 logical sectors (track 0)
  were unaffected; >= 16 straddled. div-hw (3 sectors) / M5 demo (8)
  safe; the owner's printf program (20 sectors) was the exposed case
  (M6-era owner testing, 2026-12-18).
- beebjit disc_adl.c mapping is consistent with logical_to_adl_offset
  (implementer source check, D7 round) — no beebjit change needed.