# M0 Inventory — Measured Development Environment

PLAN.md §4.1 (M0 step 1). Gathered 2026-12-15 by the `researcher` sub-agent.
Method: read-only probes only. No installs, upgrades, downloads (one bounded web
check, §8), no builds, no emulator runs, no git commits. Raw command output is
retained in `artifacts/m0/` (index in §11).

Evidence labelling used throughout:

- **[F]** measured fact — observed directly on this machine or in a local file.
- **[D]** documented claim — stated by a document, source cited; not yet confirmed.
- **[H]** hypothesis — plausible inference, explicitly unverified.

## 1. Summary table

| Tool | Version | Path | SHA-256 (first 12) | Status |
|---|---|---|---|---|
| gcc | 16.2.1 20260810 [F] | /usr/bin/gcc | `8aac907d6fbf` | FOUND (host x86-64 only) |
| clang | 23.1.7 [F] | /usr/bin/clang → clang-23 | `aa59b335e80b` | FOUND (host x86-64 only; **no MOS/6502 target**) |
| cc65 / ca65 / ld65 | — | — | — | **UNAVAILABLE** (PATH + full home sweep) |
| vbcc frontend `vc` | V0.9h (c) 1995-2022 [F, string] | ~/.local/bin/vc | `c292301b47b7` | FOUND, **not on PATH** |
| vbcc compiler `vbccm68k` | codegen m68k/ColdFire V1.15 [F, string] | ~/.local/bin/vbccm68k | `623dc657db92` | FOUND, **not on PATH**, m68k only |
| vbcc 6502 backend | source only (0.9h P2 tree) | ~/Workspace/github/scottjmoore/vbcc/vbcc/machines/6502 | — | **NOT BUILT** — no vbcc6502 binary, no vc.config |
| llvm-mos (mos-clang) | — | — | — | **UNAVAILABLE** |
| beebasm | 1.10; git v1.10-12-g92fff61 [F] | ~/Workspace/github/stardot/beebasm/beebasm | `8c876264496d` | FOUND (symlink ~/.local/bin/beebasm is BROKEN) |
| B-Em | git `issue219c-51-gfb059ce`; binary self-ID "B-em v-fb059ce" [F] | ~/Workspace/github/stardot/b-em/b-em | `591310886c7c` | FOUND (symlink ~/.local/bin/b-em is BROKEN) |
| beebjit | — | — | — | **UNAVAILABLE** (PATH, /opt, /usr/local, ~/.local/share, home sweep, dpkg) |
| make | GNU Make 4.4.1 [F] | /usr/sbin/make | — | FOUND |
| python3 | 3.14.10 [F] | ~/.pyenv/shims/python3 | — | FOUND |
| cmake | 4.5.1 [F] | ~/.pyenv/shims/cmake | — | FOUND (pyenv shim; unusual) |
| git | 2.56.1 [F] | — | — | FOUND |
| perl | 5.44.0 [F] | — | — | FOUND (mmb_utils dependency) |
| 64tass | Turbo Assembler Macro V1.60.3243 [F] | ~/.local/bin/64tass | `f7359caa8587` | FOUND (6502 assembler), not on PATH |
| vasm 6502 (std/mot/oldstyle) | vasm 1.8l [F] | ~/.local/bin/vasm6502_* | `1fcbcd9c0137` (std) | FOUND, not on PATH |
| dtgen (vbcc data generator) | — (usage probe only) | ~/.local/bin/dtgen | `2fb162f7848c` | FOUND, not on PATH |
| mmb_utils "beeb" (Beeb Utilities) | 2012-2015 Stephen Harris, GPLv2 [D, README] | ~/.local/bin/mmb_utils/ + ~/Workspace/github/hoglet67/MMFS/tools/mmb_utils/ | `974d8af332fd` (beeb), `a0aa007a195d` (BeebUtils.pm) — identical in both copies | FOUND, not on PATH |
| bbcim | 1.2 (C) W.H.Scholten 1996-2016 [F, string] | ~/.local/bin/bbcim | `279c7cd64254` | FOUND, not on PATH |
| iDSK | 0.20 [F, string] | ~/.local/bin/iDSK | `ece89eb6e85d` | FOUND; strings also show "Not yet coded! Please try a newer version" — **verify before use** |
| dc2dsk / bin2dsk.sh | — | ~/.local/bin/ | `1fd6823a4ea4` / `8251a6a342c4` | FOUND; bin2dsk.sh downloads from web.archive.org — conflicts with offline/local rule |
| b2 | — | — | — | **UNAVAILABLE** (only unrelated cache files matched) |
| dfsutil | — | — | — | **UNAVAILABLE** |
| hfdutils | — | — | — | **UNAVAILABLE** |
| SearXNG | service up, engines timing out | http://localhost:8081 | — | DEGRADED (§7) |
| llvm-mos-sdk upstream | main @ 2026-12-15 | github.com/llvm-mos/llvm-mos-sdk | — | **No BBC platform** (§8) |

## 2. Repository state — [F]

- Branch `main`, working tree clean, up to date with `origin/main`, 3 commits:
  - `ab4828f` Version git hooks under tools/githooks/
  - `703a02d` Repo hygiene: harden non-open-source guards
  - `1a07fd2` Initial commit: BeebCC plan, OpenCode delivery framework, MIT licence
- HEAD `ab4828feb9ab7025bc247208b34fe7f15f99057da8`; `core.hooksPath = tools/githooks`
  (versioned pre-commit hook active; per updated AGENTS.md rule 5).
- Structure: framework files (AGENTS.md, PLAN.md, opencode.json, .opencode/agents/,
  LICENCE, .gitignore), `docs/` (progress.md, decisions/0000), `tools/githooks/`,
  `references/` (two copyrighted-manual text transcriptions — see §6.3), empty
  `artifacts/m0/` at start of this task. No source directories (`driver/`, `targets/`,
  `crt/`, `lib/`, `include/`, `tools/` proper, `tests/`, `examples/`, `bench/`) exist yet.
- Raw: `artifacts/m0/repo-state.txt`, `artifacts/m0/file-listing.txt`.

## 3. Compilers and toolchains

### 3.1 Host compilers — [F]

- gcc 16.2.1 (20260810), target `x86_64-pc-linux-gnu`, sha256 `8aac907d6fbf40394b424b5fa4a2ad1aa291dac7d3a0315c5b415c1f5ace1287`.
- clang 23.1.7, target `x86_64-pc-linux-gnu`, sha256 `aa59b335e80b5319efbec82ce7360b46776184872d96cf4c73cca9b97b8fcea5`.
- `clang -print-targets` (full list in `artifacts/m0/clang-targets.txt`) contains **no
  mos, 6502 or cc65 target** — the system clang cannot target the BBC Micro. [F]

### 3.2 Cross toolchains for 6502 — [F]

- **cc65/ca65/ld65: UNAVAILABLE.** `command -v` fails; sweep of `~` (depth 4, excluding
  caches/.git) for `cc65*`, `ca65`, `ld65` found nothing. PLAN.md §4.5 comparison is
  blocked until cc65 is provided.
- **llvm-mos: UNAVAILABLE.** No `mos-clang`, `mos-ld`, `llvm-mos-clang`; no install
  found in PATH, /usr/local, /opt, ~/.local.
- **vbcc: installed but m68k-only and unusable as-is.**
  - Source tree: `~/Workspace/github/scottjmoore/vbcc/vbcc` from `vbcc0_9hP2.tar.gz`
    (extracted 2026-05-15). Binary strings: "vc frontend for vbcc (c) in 1995-2020",
    "vbcc V0.9h (c) in 1995-2022", "vbcc code-generator for m68k/ColdFire V1.15". [F]
  - `bin/` contains only `dtgen`, `vbccm68k`, `vc`, `vprof`. Installed copies in
    `~/.local/bin`: vbccm68k `623dc657db92…`, vc `c292301b47b7…`, vprof `0ffbd15b9a4a…`,
    dtgen `2fb162f7848c…`. [F]
  - The tree **does contain a 6502 backend**: `machines/6502/` (machine.c/h/dt,
    compress.c) and `doc/vbcc6502.texi` (documents `-65c02`, `-std-syntax`, `-cbmascii`,
    `-atascii`, `-ieee` options). `machines/` also lists 832, alpha, bi386, c16x,
    generic, hc12, i386, m68k, m68ks, ppc, qnice, vidcore, z. [F]
  - **No `vbcc6502` binary exists anywhere** (swept Workspace, ~/.local/bin, /usr/local,
    /opt). No `vc.config` in `~` or `/etc`; `vc` embeds a stale path
    `/home/scottmoore/Workspace/github.com/scottjmoore/vbcc/vbcc` (workspace was
    reorganised `github.com/` → `github/`). `vbcc_unix_config.tar.gz` holds only
    Amiga-family configs (aos, mint, tos, jaguar, powerup, etc.). [F]
  - [H] The 0.9h P2 tree could be built for 6502 (`make` target unknown — the top-level
    Makefile does not mention 6502 explicitly; build mechanism needs investigation).
    Unverified; this is an implementer task, not done here.
- **beebasm: FOUND.** `~/Workspace/github/stardot/beebasm/beebasm`, 483,872 bytes,
  mtime 2024-01-18, sha256 `8c876264496d0dd1171bd2b0b4d12a2617a81b34fe8f762736596800fc981bc7`.
  Repo `stardot/beebasm` at `v1.10-12-g92fff61` (master, clean vs origin; only untracked
  CMake artifacts). Binary string: "beebasm 1.10". [F]
  The `~/.local/bin/beebasm` symlink pointing at `~/Workspace/github.com/stardot/…` is
  **BROKEN** (stale path). [F]

### 3.3 6502 assemblers (relevant to M0 assembly control, §4.1 last sentence) — [F]

- 64tass V1.60.3243 (`~/.local/bin/64tass`, sha `f7359caa8587…`).
- vasm 1.8l: `vasm6502_std` `1fcbcd9c0137…`, `vasm6502_mot` `2d730cb6acb7…`,
  `vasm6502_oldstyle` `2b11ba3058ef…`.
- Prior local use: the user's `bbcmicro` project (Sept 2023) assembled `helloworld.asm`
  with `vasm6502_oldstyle` (makefile in `~/Workspace/github/scottjmoore/bbcmicro/`). [F]

### 3.4 PATH note — [F]

`PATH = /usr/local/bin:/usr/bin:/usr/bin`. **`~/.local/bin` is not on PATH**, so
beebasm, b-em, vbcc, 64tass and vasm appear "missing" to `command -v`. Any driver or
test harness must use absolute paths or extend PATH (director decision).

## 4. Emulators

### 4.1 B-Em — FOUND — [F]

- Binary: `~/Workspace/github/stardot/b-em/b-em`, 7,842,304 bytes, mtime 2025-05-22,
  sha256 `591310886c7c4cb20f61fdbf51608947732a3fc812caaab6f90709a6eb022bb3`.
- Self-ID string: `B-em v-fb059ce`. Repo `stardot/b-em`: HEAD `fb059ce` ("Reduce pal
  effect slightly", dated 2021-02-07), `git describe` = `issue219c-51-gfb059ce`,
  branch master **ahead 1 of origin/master** — the build includes a local, unpushed
  commit. Changes.txt latest entry is "Version 2.2 (03/06/2012)" (changelog stale vs
  repo activity). Build system: autotools (`autogen.sh`, `configure`, `config.status`
  present); README requires Allegro 5.2.2.
- **Reproducibility caveat:** a clean upstream checkout will NOT reproduce this binary
  byte-for-byte (local commit + build date). Record the commit for evidence.
- `~/.local/bin/b-em` symlink is **BROKEN** (stale `github.com/` path).
- Not run (brief forbids emulator execution). Runtime behaviour unverified. [F]
- Prior local use: user's bbcmicro makefile runs
  `b-em -disc helloworld.ssd -mx=5 -s -i -autoboot`. [F]

### 4.2 beebjit — UNAVAILABLE — [F]

Searched: PATH, /usr/bin, /usr/local, /opt, ~/.local/bin, ~/.local/share, `~` (depth 4),
dpkg package list. Nothing found. **This blocks PLAN.md §5 step 5 and the §5 acceptance
item covering "B-Em and beebjit" until beebjit is provided.**

## 5. Build and disk tools

- make 4.4.1 (/usr/sbin/make), python3 3.14.10 (pyenv shim), cmake 4.5.1 (pyenv shim —
  note: cmake 4.x rejects some `cmake_minimum_required` < 3.5 projects; beebasm built
  with an older cmake in Jan 2024), git 2.56.1, perl 5.44.0. [F]
- **mmb_utils / "Beeb Utilities"** (Stephen Harris, 2012-2015, GPLv2 — [D] per README):
  two copies with **identical hashes** (`beeb` `974d8af332fd…`, `BeebUtils.pm`
  `a0aa007a195d…`): `~/.local/bin/mmb_utils/` and
  `~/Workspace/github/hoglet67/MMFS/tools/mmb_utils/`. Commands: blank_ssd, title,
  opt4, putfile, info, dcat, dform, dput_ssd, dget_ssd, dblank_mmb, merge/split dsd, etc.
  Includes sample disc `mammfsv152.ssd` (204,800 bytes). [F]
- **SSD size convention (source-verified):** `BeebUtils.pm` sets `DiskSectors = 800`,
  `SecSize = 256` → `DiskSize = 204800` bytes, with a "200K disk" marker
  (`\x01\x00\x03\x20` at &104). So mmb_utils-produced `.ssd` files are 200 KiB, not the
  classic 100 KiB DFS layout. [F] (Consequence for M1 disk building: B-Em accepted such
  images in the user's prior runs — [F] usage evidence — but the mapping to real DFS
  geometry must be established before qualifying a disk format.)
- bbcim 1.2 (`279c7cd64254…`, 210,624 bytes) — BBC disc-image tool. [F]
- iDSK 0.20 (`ece89eb6e85d…`, 323,576 bytes) — strings include "Not yet coded! Please
  try a newer version of iDSK! Sorry!"; **functionality unverified, do not rely on it
  without probing**. [F]
- dc2dsk (`1fd6823a4ea4…`, 22,552 bytes); bin2dsk.sh (`8251a6a342c4…`) — the latter
  **downloads tools from web.archive.org** at run time: conflicts with the local-build
  rule; avoid. [F]
- hxcfe symlink **BROKEN** (stale path); `gw` (Greaseweazle, pipx venv) present for real
  hardware — out of M0 scope. [F]
- **b2, dfsutil, hfdutils: UNAVAILABLE** (name sweep of bin dirs and `~`; pip list has
  no relevant packages). [F]

## 6. ROMs and disk images

### 6.1 Search coverage — [F]

Project dir (no ROM/disc files; see §6.3), `~/roms` (**exists but empty**), `~/Downloads`
(no matches), `/opt` (no matches), `~/.local/share` (only a trashed `TEST.ADL`),
`~/Workspace` (below). Nothing was moved or modified.

### 6.2 B-Em repository ROM set — 50 ROMs, all hashed — [F]

Location `~/Workspace/github/stardot/b-em/roms/{general,os,tube}/`; full sha256+sizes in
`artifacts/m0/roms-bem.txt`. ROMs are distributed by stardot/b-em on a "good faith"
basis, explicitly **not** GPL (roms/README.md) — keep out of version control (already
covered by .gitignore rules; these live outside the BeebCC repo anyway).

Identity evidence (banner strings measured from the ROM bytes; slot mapping from
b-em.cfg / commit 92d2856 rename records):

| ROM | Size | Identity evidence | SHA-256 (first 12) |
|---|---|---|---|
| os/os01.rom | 16384 | Banner "BBC Computer … (c) 1981 ACORN … MOS"; b-em.cfg models 0/1 "BBC A/B w/OS 0.1" | `b864f6e0ee39` |
| os/os12.rom | 16384 | ~~No version string extracted~~ **CORRECTED 2026-12-16 (RSR#3, `rom-versions.md`)**: "OS 1.20" at 0x2825 + 0x30c2 = **MOS 1.20** (original survey's grep-filter miss); b-em.cfg models 2/3 (BBC A, BBC B w/8271) use `os=os12`, `romsetup=std`, BASIC 2 + vDFS — i.e. the standard Model B MOS | `2d9fea690178` |
| os/os51.rom | 16384 | Banner "Acorn MOS / MOS 5.10"; b-em.cfg model_13 "BBC Master Compact" uses `os=os51` — version identity **unresolved vs documentation** (§9.2) | `d47982c7760f` |
| os/mos320.rom, mos323.rom, mos350.rom, mos353.rom | 16384 | Master MOS family; banners confirm "OS 3.20"/"OS 3.23"/"MOS 3.50"/"MOS 3.53" | see artifact |
| os/mos320p.rom, mos350p.rom | 16384 | 'p' variants — commit e8e2ad1: "add Y2K patched versions of the Master MOS ROMs" [D]; mos320p banner "OS 3.20 / B3.0" | see artifact |
| general/dfs09.rom | 8192 | Banner "ZDFS / Acorn DFS / DFS 0.90"; rename record `DFS-0.9.rom → 13_DFS-0.9.rom` | `ea8230cf0e93` |
| general/dfs226.rom | 16384 | Banner "DFS 2.26" (1770 FDC); rename record `dfs1770.rom → 13_dfs2.26.rom` | `83d97c7170b3` |
| general/basic1/2/4/48, vdfs, adfs130/210, stldfs21/stladfs21, wddfs153, usdnfs, usbasic, integra, logo, oddos345, pdp11basic, utils, wordwiseplus14f | 8192–16384 | assorted | see artifact |
| tube/6502Intern, 6502Tube, 6502Turbo, 6809Tube, Z80_120/121/122/200, BIOS, CiscOS, Sprow_ARM, ARMeval_100, Dossy_816, PDP11Tube, ReCo6502ROM_816 | 16384 | Tube client ROMs — relevant to the `tube-6502` profile (§2 table) | see artifact |

Relevance to PLAN.md §2: model-b needs "MOS 1.20, named DFS ROM" — candidates are
os12.rom + dfs09.rom (8271-era) or dfs226.rom (1770-era); see §9.1/§9.3. tube-6502 has
client ROM candidates (6502Tube.rom etc.) but **client documentation/firmware is not in
hand** — §2 requires recording host/client ROMs before fixing addresses.

### 6.3 Project references (documentation, not ROMs) — [F]

`references/` (gitignored, local only):

- `New_Advanced_User_Guide.txt` — 811,268 bytes, sha256
  `abc13b00ca8f75891706e96488d4ed1d33affe813ed08f5a215a9d12de0b5482`.
  Identified by its own front matter: "THE NEW ADVANCED USER GUIDE for BBC Master,
  Compact, B, B+ & Electron", Adder Publishing, ISBN 0 947 929 05 3, ©1987 Mark Holmes
  & Adrian Dickens. [F] (Edition number beyond "first/NAUG" not yet established — §9.)
- `Master_Reference_Manual.txt` — 504,452 bytes, sha256
  `4cdc5e0b8159c7368c3ab0f8eb2fc4df157ba33dad6075ac3110b9b390a7e4ab`.
  **Naming caveat:** the file is named "Master_Reference_Manual" but its front matter is
  the *Advanced Reference Manual for the BBC Master*, Watford Electronics,
  ISBN 0 948663 05 7, ©1988 Watford Electronics — i.e. it matches the PLAN.md §14
  "Advanced Reference Manual for the BBC Master" entry, not the "Master Reference
  Manual, Part 1" (retrosix) entry. Director should reconcile the register. [F]

### 6.4 Disk images found — [F]

Full sha256+sizes in `artifacts/m0/disk-images.txt` and `artifacts/m0/user-projects.txt`.

- `~/Workspace/github/stardot/b-em/discs/` — 30 files: 5× ARMEvaluationSystem .adl
  (655,360 B), Blank-ADFS.adl (untracked in git), B-em Demo Disc.ssd (112,640 B),
  7× cpm .dsd (409,600 B), HDInit.ssd, LogoExtensionsAndExamples.ssd, 4× Master 512
  .img (655,360–819,200 B), MasterWelcome.adl, Music500.ssd, Music5plus3000.ssd,
  7× Pan .dsd, Welcome.ssd.
- beebasm repo: `demo.ssd` (3,072 B, `2c803006dd13…`), `relocdemo.ssd` (3,328 B,
  `7829d5146779…`).
- mmb_utils: `mammfsv152.ssd` (204,800 B, `2815c421bb65…`).
- **User project** `~/Workspace/github/scottjmoore/bbcmicro/` (git, remote
  `scottjmoore/bbcmicro.git`): `helloworld.asm` + `helloworld.ssd` (204,800 B,
  `0a1fe902aa2d…`), `!BOOT`, `HELLOWO`, makefile using mmb_utils + vasmm6502_oldstyle +
  b-em + MiSTer deploy targets. Prior BBC Micro workflow evidence — useful reference
  for M1.
- `BEEB.MMB` in the same directory — **104,660,992 bytes**, sha256
  `b006eb548b2ddd12690353091e5f110271482176d59641de1d89d12635488e84`. Size is wildly
  anomalous for an MMB; **verify contents/format (e.g. with dcat/info) before any use**.
- No `*.uef` files found anywhere searched.

## 7. Research tooling (SearXNG) — [F]

`GET http://localhost:8081/search?q=bbc+micro&format=json` → HTTP 200, but
`results: []` and **all five engines timed out** (brave, duckduckgo, google cse,
wikidata, wikipedia). Service is up; search quality currently unusable. Raw output:
`artifacts/m0/searxng.txt`. Fallback for §14 research: direct URL fetches per reference.

## 8. llvm-mos-sdk upstream check — [F for the listing; see artifact for method]

- The brief's path `platforms/` **does not exist** on main (HTTP 404 from both the HTML
  tree and the GitHub API). Platform definitions live under **`mos-platform/`**.
- 43 platform directories: apple2, atari2600-3e/-4k/-common, atari5200-supercart,
  atari8-cart-megacart/-std/-xegs, atari8-common, atari8-dos, c128, c64, commodore,
  common, cpm65, cx16, dodo, eater, fds, geos-cbm, lynx-bll, lynx, mega65, neo6502,
  nes (+8 NES mapper/cart variants), osi-c1p, pce-cd/-common/pce, pet, rp6502, rpc8e,
  sim, supervision, vic20. Plus root.cfg, derived.cfg, stub.c, CMakeLists.txt.
- **No BBC Micro platform exists upstream.** Consequence: PLAN.md §4.2's fallback path
  applies — BeebCC must create the smallest platform configuration using the SDK
  extension guide (or extend a close analogue; [H] cpm65/sim/common are the closest
  structural references — inspect at clone time).
- Full listing and caveats: `artifacts/m0/llvm-mos-sdk.txt`. The pin (commit SHA +
  checksums) must be recorded when llvm-mos and llvm-mos-sdk are actually cloned.

## 9. Discrepancy log — unresolved (do not silently drop)

1. **"MOS 1.20" (PLAN.md §2, model-b) vs documentation.** NAUG transcription says
   "OS 1.20" (lines 4381, 6184) and "OS 1.00 or 1.20" / "OS 1.20 (West Germany)"
   (lines 19550–19573); the Watford ARM transcription says "MOS version 1.2" /
   "Spec as MOS 1.2" (e.g. line 7679). Local ROM candidate `os12.rom` has no
   extractable version string. **Open:** decide which MOS the model-b profile qualifies
   against and confirm os12.rom's version (probe: OSBYTE 0 / `*FX0` under B-Em once
   emulator runs are permitted; cross-check original manuals). [F for the citations;
   resolution open]
2. **os51.rom banner "MOS 5.10" vs Master Compact expectations.** No Compact manual in
   references/. Only matters for later profiles. [F for the banner; identity open]
3. **Which DFS ROM pairs with model-b?** PLAN.md §2 says "named DFS ROM". Candidates:
   dfs09.rom (DFS 0.90, 8271 FDC era) with b-em model 2/3, or dfs226.rom (DFS 2.26,
   1770 FDC) with model 5. The pairing is a hardware decision requiring documentation
   + reproducing test. [Open]
4. **beebjit missing** — §5 acceptance requires both emulators. [Open — blocker]
5. **No 6502 C compiler installed at all** (llvm-mos absent, cc65 absent, vbcc 6502
   source-only). M0 steps 3–4 need a pinned llvm-mos build. [Open — blocker]
6. **Broken symlinks / stale paths** in ~/.local/bin (b-em, beebasm, dcat, hxcfe, cen64,
   pcem → `~/Workspace/github.com/…` which no longer exists; workspace moved to
   `~/Workspace/github/`). vbcc's `vc` also embeds a stale path. Risk: tools referenced
   by old paths silently fail. [F]
7. **B-Em build provenance**: binary built from a tree with one local unpushed commit
   (fb059ce, 2021) and no version tag near HEAD; Changes.txt stale (latest 2.2/2012).
   Reproducibility caveat for evidence records. [F]
8. **BEEB.MMB anomalous size (~100 MB)** — verify before use. [F for size; open]
9. **iDSK functionality unverified** (stub-like strings). [F for strings; open]
10. **bin2dsk.sh fetches from the network at run time** — conflicts with local-build
    rule; avoid or replace. [F]
11. **Reference-register mapping**: local `Master_Reference_Manual.txt` is actually the
    Watford *Advanced* Reference Manual (1988), not "Master Reference Manual Part 1";
    NAUG edition number beyond ©1987 not yet established. §14 requires edition
    identification during M0. [F for front matter; edition open]
12. **SearXNG engines timing out** — research fallback needed. [F]

## 10. Gaps that block M0 steps 3–6

| Step (PLAN.md §4) | Blocker | Nearest route |
|---|---|---|
| 3 — C probes (leaf, nested calls, pointer copy, divide) | No 6502 C compiler installed | Pin + build llvm-mos (llvm-mos + llvm-mos-sdk commits, checksums); vbcc 6502 build feasibility unverified [H] |
| 4 — &70–&8F zero-page MOS output program | Same as step 3; also needs ROM/disk test harness | ROMs available (§6.2); B-Em present but unrun; beebjit missing |
| 5 — vbcc/cc65 comparison | cc65 UNAVAILABLE; vbcc has no 6502 binary; assembly control needs beebasm/64tass/vasm (all present) | Assembly control CAN proceed with installed assemblers; compiler comparison blocked until toolchains provided |
| 6 — measurements (bytes, cycles, stack) | Needs running emulator + working toolchain | B-Em binary present (unverified runtime); beebjit missing |

Additional: §4.1 "independent assembly control from disk" needs a DFS disk-build route —
mmb_utils (present) or a new builder; B-Em accepted mmb_utils-style 200 KiB .ssd images
in prior user runs [F usage evidence], geometry mapping still to be established.

## 11. Evidence file index (artifacts/m0/)

| File | Contents |
|---|---|
| repo-state.txt | git status/log/branch/HEAD/hooksPath (updated to ab4828f) |
| file-listing.txt | recursive repo listing |
| compilers-probe-path.txt | `command -v` results for all candidate compilers |
| compilers-versions.txt | gcc/clang versions, targets, hashes |
| clang-targets.txt | full `clang -print-targets` output |
| tool-search.txt | common-location sweep for missing tools |
| build-tools-versions.txt | make/python3/cmake/git/64tass/vasm/dtgen/beebasm/b-em version probes |
| misc-probes.txt | vasmm6502, vbcc version strings, bbcim/iDSK/dc2dsk/bin2dsk, perl, DFS-tool name sweep |
| misc2.txt | UEF/MMB sweep, clang targets pointer, 6502-compiler sweep, b-em build artifacts, vbcc Makefile/machines, vbcc config tarball listing |
| misc3.txt | BEEB.MMB hash, bbcmicro dir, vbcc machines dir |
| user-projects.txt | bbcmicro README/!BOOT/makefile/git log, helloworld.ssd hash, SSD header bytes |
| disk-tools-probes.txt | hoglet67 MMFS copy + hashes, blank_ssd.pl source, pip sweep, b-em README/Changes |
| references-probe.txt | reference front matter/ISBN identification, clang binaries |
| roms-bem.txt | all 50 b-em ROM sha256 + sizes |
| disk-images.txt | all disc-image hashes/sizes (b-em discs, beebasm, mmb_utils, references) |
| tool-hashes.txt | sha256 + sizes of every tool binary found |
| llvm-mos-sdk.txt | upstream platform listing + fetch history |
| searxng.txt | raw SearXNG response |

---
*Report by the `researcher` sub-agent, 2026-12-15. Facts above are measured on this
machine unless labelled [D]/[H]. Nothing outside `docs/` and `artifacts/` was modified;
no ROMs or disc images were moved, renamed or altered.*