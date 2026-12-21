# Toolchain pins — LLVM-MOS compiler + SDK (M0, PLAN.md §3–4)

Pinned 2026-12-15 by the `implementer` sub-agent for BeebCC M0 step 2.
Acquisition method: **official prebuilt release** (no source build required;
the cmake-4.5.1/make-4.4.1 fallback was available but not exercised).
Reproduce with `toolchain/bootstrap.sh` (idempotent, repo-relative paths).

## Pins

| Item | Repo | Revision | Details |
|---|---|---|---|
| SDK + prebuilt toolchain | `llvm-mos/llvm-mos-sdk` | tag **v23.4.0** = commit `327de902ffc49f8455ca5447b7682bc77be5de05` (2026-10-18) | Official stable release, published 2026-10-26T20:29:15Z |
| Release asset (Linux x86-64) | — | `llvm-mos-linux.tar.xz` | 115,572,452 bytes; SHA-256 `0b1dbc8a2b15db88a1a400a687ea24cf1a38548c5ba9fdd61a473e4580ba00c1` (GitHub-published digest **and** locally recomputed — match) |
| Asset URL | — | — | `https://github.com/llvm-mos/llvm-mos-sdk/releases/download/v23.4.0/llvm-mos-linux.tar.xz` |
| Compiler inside the asset | `llvm-mos/llvm-mos` | commit `a40207a371b60ff787ece46817d9c0f62eada719` (2026-10-25) | Self-reported by the binary: `clang version 24.0.0git (... a40207a3...)`, target `mos`; `LLD 24.0.0` same commit. Verified to exist in the llvm-mos repo via the GitHub API |
| Compiler fix cited by release notes | `llvm-mos/llvm-mos` | `13eb6a592a68ac0a6c42b1bf41281067e3c66acc` (2026-10-05) | Listed in the v23.4.0 release body; informational, the build SHA above is authoritative |
| SDK source clone (inspection + future platform work) | `llvm-mos/llvm-mos-sdk` | `327de902ffc49f8455ca5447b7682bc77be5de05` | Cloned to `build/upstream/llvm-mos-sdk`, checked out at tag v23.4.0 |

## Install location

- **Prefix (absolute, outside version control):** `<repo>/build/toolchain/llvm-mos`
  (covered by `.gitignore` `/build/`). Layout: `bin/` (clang-24, lld, llvm tools,
  216 files incl. `mos-<platform>-clang` wrappers + `mos-<platform>.cfg`),
  `lib/clang/24/{include,lib}` (SDK + clang headers, compiler builtins),
  `lib/cmake/llvm-mos-sdk/`, `mos-platform/` (all 43 platform configs + prebuilt
  per-platform libraries), `examples/`, `share/clang/`. ~459 MB apparent.
- Downloaded asset retained at `build/toolchain/llvm-mos-linux.tar.xz` for
  offline re-install (bootstrap reuses it after checksum verification).
- Wrappers are self-locating ELF launchers (report `InstalledDir` from their own
  location) — the prefix is relocatable; no hardcoded paths observed.
- Nothing is linked into the user's local bin (broken symlinks there; not on PATH —
  director decision #4). Invoke via absolute paths or extend PATH per
  `toolchain/pins.md` usage notes below.

## Usage

```sh
TC=<repo>/build/toolchain/llvm-mos
$TC/bin/mos-sim-clang -S -fno-lto probe.c -o probe.s   # real 6502 assembly
$TC/bin/mos-sim-clang -Os -c -fno-lto probe.c -o probe.o
$TC/bin/mos-sim-clang probe.c -o out.img               # full link (LTO on)
$TC/bin/clang --version                                # compiler identity
```

Notes discovered during verification (evidence: `artifacts/m0/toolchain.txt`):

- Platform configs enable `-flto` by default (`mos-common.cfg`), so plain
  `-S`/`-c` emit LLVM IR/bitcode; codegen happens at link time. Pass `-fno-lto`
  to inspect real 6502 assembly/ELF objects per TU, or disassemble a linked image.
- The prebuilt also ships generic `bin/mos-clang`, `bin/mos-clang++`,
  `bin/mos-common.cfg` — an SDK source build can be pointed at this prefix with
  `-DLLVM_MOS=<prefix>` (see `cmake/find-mos-compiler.cmake`), which is the
  route for building the future `bbc` platform from `build/upstream/llvm-mos-sdk`.
- Zero-page knobs relevant to PLAN.md §6: `-mlto-zp=<N>` ("allocate N bytes of
  zero page for use by the compiler in LTO") and `-mreserve-zp=<N>`. Linker-side:
  `__rc0` in the platform `link.ld` + `INCLUDE imag-regs.ld` + `ASSERT(__rc31 == …)`.

## Rejected alternative

The `llvm-mos/llvm-mos` repo's rolling releases (`llvm-mos-linux-main`,
`llvm-mos-linux-debug`, asset updated 2026-11-26) are **prereleases** rebuilt
from a moving `main` with no versioned tags; `llvm-mos-linux-main` targets
commit `b05db96bef682be2ead7d306bc430156912d2598`. The SDK repo's versioned
releases (v23.4.0 stable, digest-published assets, release notes mapping to
compiler commits) are the official distribution channel per the SDK README and
give a stable, auditable pin. Not used.

## Licensing

- SDK: Apache-2.0 with LLVM exceptions (`build/upstream/llvm-mos-sdk/LICENSE`).
- Compiler: `llvm-mos/llvm-mos` `LICENSE.TXT` + `NOTICE` (Apache-2.0 LLVM
  exception family).
- **Gap:** the prebuilt tarball ships no license files (only an unrelated
  `examples/mega65/drums.license`). License texts must come from the source
  clones; required for §12 release packaging. Recorded as a risk, not resolved here.

## Verification summary

All probes passed 2026-12-15 (full raw output: `artifacts/m0/toolchain.txt`,
`artifacts/m0/probes/`): checksum match, `mos` target present, `-S`/`-c` at
`-O0/-O2/-Os` with `-fno-lto`, `_Static_assert` width checks (8/16/32/64-bit
ints, 16-bit pointers/size_t), `<stdint.h>`/`<stddef.h>` reachable, full link
of a trivial `main` to a sim-platform image. No emulator runs (out of scope).

## Emulator prerequisites (versioned acquisition — QA#2 D2 fix)

The emulator half of the test report must be reproducible from versioned
dependencies (PLAN §3/§12):

- **beebjit (primary)** — pinned-source build via
  `tools/bootstrap-emulators.sh`: repo `github.com/scarybeasts/beebjit`
  (NOT hoglet67 — M0 inventory correction), tag `v0.9.8` = commit
  `0921edac44e45a35b04324c7c00d83bf26864da3`. Reference binary sha256
  `12ddf575b880779fbd6082446ba6acfb0218165b6f7a0c3f232c14e19037d29a`
  (705,536 B, "beebjit 0.9.8") — informational; the SOURCE pin is
  authoritative (binary bytes can vary with the host toolchain). The
  gcc-16 build deviation (upstream script minus `-Werror` and
  `-Wno-unknown-warning-option`; sources untouched) is documented in the
  script header + `artifacts/m0/beebjit-build.txt` (gitignored).
  `--check` verifies an existing build. Licence NOASSERTION: local test
  prerequisite only — never bundled/distributed.
  **Host-reliability note (QA#4, 2026-12-16)**: intermittent
  ASLR-dependent startup bail — `BAILING: mmap in wrong location
  (expected 0x6000000, …)` + exit 1 + EMPTY stdout (guest never ran;
  the JIT reservation at asm/asm_platform.h:32 uses a non-MAP_FIXED
  mmap hint). Rate: 1/3 attempts observed on this host; 0/9 recorded
  M1 runs (recorded evidence unaffected — all historical stderrs
  empty). Convention: record a bailed run honestly per §9 (keep the
  dir — e.g. /tmp/opencode/qa-bjj-rerun-startup), retry into a FRESH
  RUNDIR; never patch the pinned source.
  **Upstream status (RSR#1, 2026-12-16; director re-verified the pivotal
  claims via the GitHub API)**: NO Linux fix exists — v0.9.8 is the
  newest tag ever (2022-06-17; zero releases) and master (tip 80ed51d4,
  2026-12-12) still carries K_JIT_ADDR 0x06000000; PR #58 (Linux band
  fix, ~1% of startups on master) is open/dirty/unmerged — a pin bump
  would be pointless AND break byte-reproduced baselines.
  `setarch $(uname -m) -R` per invocation is VERIFIED viable with zero
  timing impact (6/6 clean on this host; identical guest output) —
  **adopt as the standard beebjit invocation for the M6 benchmark
  harness** (M2: the retry convention suffices). Full evidence:
  `docs/hardware/beebjit-aslr.md`.
- **B-Em (secondary)** — IN-PROJECT pinned-source build (owner directive
  2026-12-19 — supersedes the home-workspace local convention; "pull the
  repo into this project like the other emulators and build it there"):
  repo `github.com/stardot/b-em`, pin
  `a76c3655140a9fc3c70ecef25660932e0890b1e5` (public HEAD at acquisition
  2026-12-19), via `tools/bootstrap-emulators.sh` (autotools; SDL2 dev
  prerequisite). The old M0-inventoried rev `fb059ce…` was a LOCAL
  unpushed commit (caveat in 0001) — confirmed NOT publicly fetchable
  (git cat-file miss on the public clone); the in-project pin replaces
  it, delta recorded honestly. ROMs SHIPPED IN THE REPO (roms/general +
  roms/os); required hashes verified against `m0-inventory.md` at
  acquisition (dfs09 `ea8230cf0e93bd87…`, basic2 `45bd55dc0f6f0f8f…`,
  os12 `2d9fea690178…`); never bundled/distributed with BeebCC (0001).
  Runner convention: `export BEEBCC_BEM=build/upstream/b-em` (tree root).
  Headless recipe: `docs/hardware/bem-headless.md`. `--check` verifies
  both emulator trees.
- **beebasm** — LOCAL prerequisite: `github.com/stardot/beebasm` rev
  `92fff61ef1a2db3b804e2e53fbbc7f49c9ef0b3f` (M0 asm fixtures only;
  M1+ runners do not use it).