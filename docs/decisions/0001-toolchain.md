# 0001 — Toolchain decision (M0)

Status: **DRAFT** — decision pending M0 steps 3–4 completion (probes +
zero-page hardware experiment). Evidence to date recorded below; the decision
rule is PLAN.md §4.

## Decision rule (PLAN.md §4)

Continue with LLVM-MOS if it can produce legal NMOS code, link within the
selected profile, execute correctly, and explain its workspace use. If the
portable budget fails, identify the exact symbols responsible, try an SDK or
runtime placement change, and test a separate standalone profile. If
architecture changes remain necessary, compare the cost of a narrow upstream
patch, a different backend, and a custom implementation before committing.

## Pinned toolchain

Evidence: `toolchain/pins.md`, `artifacts/m0/toolchain.txt`.

- llvm-mos-sdk **v23.4.0** = commit `327de902ffc49f8455ca5447b7682bc77be5de05`
  (tag published 2026-10-26).
- Prebuilt asset `llvm-mos-linux.tar.xz`, 115,572,452 B, SHA-256
  `0b1dbc8a2b15db88a1a400a687ea24cf1a38548c5ba9fdd61a473e4580ba00c1` —
  GitHub-published digest and local recompute **match**.
- Compiler inside asset: llvm-mos commit `a40207a371b60ff787ece46817d9c0f62eada719`
  (clang 24.0.0git, LLD 24.0.0), self-reported and confirmed via GitHub API.
- Acquisition: official pinned prebuilt release. Install prefix
  `build/toolchain/llvm-mos` (outside version control). Reproducible via
  `toolchain/bootstrap.sh`: checksum-verified, idempotent, fails loudly
  (bad-asset test → exit 1).
- Rejected alternatives: llvm-mos rolling prereleases (unversioned, rebuilt
  from moving `main`); source-first build (slow — retained only as fallback).

## Environment

Evidence: `docs/hardware/m0-inventory.md`, `artifacts/m0/`.

- No 6502 C compiler existed before bootstrap: host clang has no MOS target;
  cc65 absent; vbcc m68k-only (6502 backend source-only, unbuilt).
- M0 step 5 comparison: deferred — no usable vbcc/cc65 6502 support. Assembly
  control (size/cycle reference) can proceed with beebasm 1.10 / 64tass /
  vasm 6502.
- Emulators: B-Em built (`v-fb059ce`, built 2025-05-22; binary
  `/home/scottmoore/Workspace/github/stardot/b-em/b-em`; ROMs under
  `roms/{general,os,tube}`; 50 ROMs hashed in `artifacts/m0/roms-bem.txt`).
  beebjit absent — pinned source build pending (progress-log decision 5).
- Caveats: `~/.local/bin` symlinks broken and not on PATH → absolute paths
  everywhere; B-Em build includes one local unpushed commit (`fb059ce`) —
  reproducibility caveat for evidence; SearXNG degraded (direct fetches for
  §14 research).

## Verified toolchain capabilities

Evidence: `artifacts/m0/{toolchain.txt,probes/,sdk-structure.txt}`.

- MOS target present; real 6502 assembly at -O0/-O2/-Os with `-fno-lto`.
- Data model verified by `_Static_assert`: 8/16/32/64-bit ints, **16-bit
  pointers and size_t**; little endian; plain char **unsigned**
  (`-fno-signed-char`); `-fshort-enums` in effect.
- Platform configs enable `-flto` by default → per-TU `-fno-lto` required for
  inspection (`-S`/`-c` alone emit IR).
- SDK zero-page mechanism matches PLAN §6 exactly: `__rc0 = 0x70`,
  `INCLUDE imag-regs.ld`, `ASSERT(__rc31 == 0x8F)`. No upstream platform uses
  0x70 — bbc will be the first.
- Smallest bbc platform file set identified: `CMakeLists.txt`, `clang.cfg`,
  `link.ld`, `stack.S` + crt0/putchar sources; analogues sim (smallest
  COMPLETE) and cpm65 (stack.S pattern, post-link tooling).

## bbc platform (M0 step 2 — built, director-verified)

Evidence: `targets/platform/bbc/`, `toolchain/bootstrap.sh` (steps 4–5),
`docs/progress.md` (platform entry), `build/sdk-bbc/smoke.img`.

- Wiring: bootstrap copies the in-repo platform into the pinned SDK clone,
  narrows the build to `common` + `bbc`, cross-configures with Ninja against
  the prebuilt compiler, installs into the prefix, creates
  `mos-bbc-clang{,++,-cpp}` wrappers, hash-based idempotency marker + smoke
  test. Director re-run: exit 0 via skip path (platform hash `a5bfb451…`).
- Provisional memory map (model-b, MODE 7): ram `&1900–&7BFF` (25,344 B);
  2 KiB provisional software stack (`.noinit`, `__stack`=0x215F top, grows
  down); zero page `&70–&8F` only (`-mlto-zp=0`, portable profile); lld
  accepts the zero-length zp region. M1 manifests fix per-mode values.
- Image: `TRIM(ram)` raw output (no sim header), 95-byte smoke image, ELF
  entry `&1900`; NOLOAD sections excluded from image extent (re-check with
  real data/BSS pending in follow-up).
- ABI measured on platform probes (at -O0): 1st arg A, 2nd arg X, return A;
  `__rc0/__rc1` = software stack pointer; zp imaginary registers are
  caller-saved across calls (compiler spills live values around calls) → bare
  tail-jump MOS wrappers (`jmp $FFEE`) are compile-time-correct at -O0;
  re-verification at -O2/-Os pending.
- crt0: library members pulled on demand (`__do_copy_data`, `__do_zero_bss`,
  `__do_init_stack`, exit-return); `_fini` is a section-chain marker defined
  by `text-sections.ld`, not a library symbol.
- Consequence note: installing the bbc SDK into the prebuilt prefix refreshes
  `common` libraries from pinned sources — the upstream model, documented in
  bootstrap.

## Zero-page contract — documented evidence

Director research 2026-12-15, `references/` transcriptions (read-only):

- NAUG §2.10 "User Zero Page" (*New_Advanced_User_Guide.txt* lines 859–869,
  verbatim): BASIC reserves &70–&8F (inclusive) for user machine-code
  programs — *"These are the only zero page locations that a user program
  (resident in RAM) should use if the program is to be made commercially
  available or run on a variety of other BBC Microcomputers."* Locations
  &0–&6F are BASIC's zero-page workspace, available "if BASIC is not
  required while the code is running"; other zp locations "may be available"
  (see NAUG ch. 12, memory usage).
- NAUG §6.6 OS memory map: zero page is "var. allocations"; MOS's fixed
  workspaces live in high RAM (OS workspace &200+, sound &800+, NMI/Econet
  &D00+, ROM workspace &DF0–&DFF, etc.). **No fixed MOS 1.2 zero-page range
  is documented in either local transcription.**
- Consequence: documentation alone cannot exclude MOS clobbering &70–&8F
  during OS calls, especially on a MOS-only path without BASIC. The M0 step
  4 probe must therefore test both scenarios empirically:
  (A) MOS-only path (DFS load/`*RUN`/`!BOOT` chain without BASIC executing);
  (B) BASIC-present path (the documented §2.10 contract).
  The portable profile claims only &70–&8F (PLAN §6).

## Open items before the final decision

1. ~~bbc platform build~~ — DONE, director-verified (section above). Hello
   compile+link proof, RAM-overflow negative fixture, TRIM re-check and the
   four step-3 probes are in the follow-up implementer dispatch
   (`ses_d8409f09fffeU5VFbVd8X7oTjw`).
2. ~~Step 3 probes~~ — **DONE 2026-12-15** (director-executed during the
   Strata outage; the follow-up session ended in the engine crash having
   produced no output). Evidence: `artifacts/m0/platform-build.txt` +
   `artifacts/m0/probes/step3/summary-tables.txt`; sources `tests/m0/`.
   All four probes × -O0/-O2/-Os built; NMOS allowlist scans clean; RAM
   overflow rejected by lld; zp region provably empty; TRIM extent verified.
   Expected runtime results recorded for step-4 verification (44 / 2 / 16 /
   q=234 r=96 sinks=-4290). Forced-zp placement remains honestly UNPROVEN.
3. Step 4: &70–&8F MOS program executed in B-Em (`os12.rom` + `dfs09.rom`
   hypothesis for model-b, corroborated by B-Em `[model_03]`), MOS version
   via OSBYTE 0, DFS pairing confirmed. BLOCKED on Strata engine recovery
   (emulator dispatch) — incident logged in docs/progress.md.
4. Step 5 comparison: deferred (no usable vbcc/cc65 6502); assembly control
   proceeds as reference.
5. Licence packaging gap: prebuilt ships no LICENSE files; llvm-mos is
   Apache-2.0 WITH LLVM-exception — compatible with the project's MIT; §12
   packaging must add third-party notices.
6. M1 requirement surfaced by the overflow fixture: lld cascades excess per
   section; the driver must translate this into PLAN §6's clean report
   (failing interval, excess bytes, largest contributors).

## Decision

**CONTINUE WITH LLVM-MOS** — unconditional, per the PLAN §4 decision rule.
All four criteria are met with evidence (2026-12-16):

1. **Legal NMOS code**: 12/12 probe images scan clean against the documented
   NMOS allowlist + nop-encoding check (`tests/m0/run-probes.sh`;
   `artifacts/m0/probes/step3/`).
2. **Links within the selected profile**: all probes and fixtures link for the
   provisional model-b profile; the RAM-overflow fixture is rejected by lld
   with region reports (`artifacts/m0/platform-build.txt` §2).
3. **Executes correctly**: the beebjit run matrix — disc boot chain, program
   streams (program-side-proven exact emission), second command + repeat,
   post-exit MOS/DFS health (`artifacts/m0/emulator/M0-RESULTS.txt`).
4. **Explains its workspace use**: `__rc0..__rc31` = `&70–&8F` verified at
   link time (ASSERT, empty zp region, size-0 `.zp.*` sections) and at
   runtime — the sentinel experiment verdict is **INTACT** in both NAUG §2.10
   scenarios; the assembly-level control PASSES.

The portable budget (&70–&8F only, `-mlto-zp=0`) holds for the tested
workloads: no runtime placement failures, no standalone profile needed, no
upstream patches required. BASIC compatibility: not affected on the tested
paths (BASIC II resident; programs ran via *RUN and typed commands).

Recorded caveats (not decision-blocking): RS423 tap artifacts (capture-tool
issue, program-side proof recorded); B-Em headless input-injection gap (M1
backlog; beebjit covered M0); OSBYTE 0 raw bytes deferred (version question
resolved independently); licence packaging gap (§12); vbcc/cc65 comparison
deferred (tools unavailable — assembly control serves as the size reference).