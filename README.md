# BeebCC

A C cross-compiler and SDK for the BBC Micro family (MOS 6502), built on
pinned LLVM-MOS. The contract is [PLAN.md](PLAN.md); the running log is
[docs/progress.md](docs/progress.md).

## Status (2026-12-19)

M0–M7 CLOSED — architecture proof, first runnable Model B disc,
language/ABI/SDK, test consolidation, Model B preview (SDK install, DFS
packaging, memory reports), Master 128 (sideways RAM, shadow screen, ADFS
disc output, demo — owner-verified on real hardware, D10), Performance
(17 bench workloads measured across arithmetic/data-movement/graphics/
platform — incl. mandel7 promoted from the owner MODE 4 30×30 test;
optimisation matrix across six flag columns — no driver change
warranted; QA#12 close audit 6/6 CONFIRMED; srcopy recorded FAIL/REJECT —
D7 isolated to DFS SRAM directory-state limit, library not masking).
Owner-hardware verified: div-hw + printf %d on real Master 128 (2 MHz).
Pre-M7 SDK addition: `time.h` / `clock()` — the 100 Hz system clock via
MOS OSWORD &01 (`CLOCKS_PER_SEC` 100; elapsed runtime, not wall clock).
M7 CLOSED — Native Tube: `tube-6502` client target (client memory map,
0006 design, build path, `&EA` identity probe, MOS bindings via the
host). Owner-hardware-verified on Master 128 + PiTube Direct: hello
identity + Tube-absent negative, and mandel7 MODE 4 render + `TIME
11320 ms` @ 3 MHz Tube with clean return — same C calculation runs
locally and on the named second processor. Follow-up: repeat M6
measurements for the Tube target (wall-clock refs recorded; cycle-
accurate Tube UNAVAILABLE — emulator limitation).

Post-M7 addition: console input — `getchar`/`fgets`/`fscanf`/`sscanf`
via the platform `__getchar` (rt-in fixture, on-target PASS at both
opt levels; NUL delivery over RS423 proven, no-EOF contract; suite
leg `m2-rtin`). Escape-key behaviour under OSRDCH is undocumented
([TBD-T]); 0x1B may arrive as data (measured RS423, D2) and the
escape flag (&FF bit 7) is not managed by `__getchar` — decision
0015(b) caveat.

**1.0.0 tagged (`v1.0.0`) — release cut, fully documented, ready for
public use; publication gated** (repo stays PRIVATE until explicit
owner permission). Support matrix (decision 0010): master128 +
tube-6502 QUALIFIED (owner hardware), model-b UNLABELLED
(owner override 2026-12-20; emulator-only); sideways large transfers out-of-proven-surface
(D7 scoping); compat-claim basis = 0004 freeze + known-unknowns
ledger (decision 0009) — docs/m8-support-matrix.md +
docs/release-notes-1.0.0.md. Release gate: `make release-check` PASS;
RC suite 29 legs (24 PASS / 5 recorded PARTIAL / 0 FAIL, integrity
clean); manifest 381 files (`tools/mkrelease.py --check` PASS).

Post-1.0 work in progress (§13 queue, owner go-ahead per item):
**§13.3 paged ROM images — Phase 1 CLOSED + WP3 language tooling
LANDED** (bank-agnostic 16K image: `tools/mkrom.py` + driver
`-o FILE.rom` + beebjit-verified; decision 0014 FINALISED — WP3:
mkrom language-vector read-back gate + driver `-mrom-lang` (bbc-rom
hook convention) + beebjit/B-Em-verified `tests/rom/` language fixture
+ recipe `docs/wp3-language-rom-recipe.md`; BeebCC ships no language —
owner decision 1); **§13.1 soft-float — Phase 1 CLOSED**
(decision 0013 freeze; P1 float + P2 double/conversions — host-model
+ beebjit differential legs byte-exact vs pins, both opt modes;
declared size deltas documented); **§13.2 Tube IPC
— contract only** (decision 0011). `beebcc`/`beebdisc` bare-command
launchers (`bin/`). External code review (owner, 2026-12-19): waves 1–3
COMPLETE — all fixes landed + pushed.

## Installing and setting up after a git clone

Prerequisites: Linux x86-64, Python 3 (system), git, cmake + a C
toolchain (first bootstrap run needs network; later runs are
offline-friendly).

```sh
git clone <repo-url> && cd BEEBCC

# 1. Versioned pre-commit hook (blocks copyrighted material from git):
git config core.hooksPath tools/githooks

# 2. Pinned toolchain acquisition (idempotent; verifies checksums and
#    commits against toolchain/pins.md — never improvises):
make bootstrap
#    -> build/toolchain/llvm-mos   (prebuilt LLVM-MOS, Linux x86-64)
#    -> build/upstream/llvm-mos-sdk (SDK source at the pinned tag; the
#       in-repo bbc platform from targets/platform/bbc/ is wired in and
#       the bbc platform libraries built against the pinned compiler)

# 3. Emulator prerequisites (versioned reproduction):
sh tools/bootstrap-emulators.sh
#    -> build/upstream/beebjit  (pinned v0.9.8 = 0921edac44e4..., built
#       from source; the documented gcc-16 -Werror workaround is applied
#       to the BUILD SCRIPT only — upstream sources untouched)

# 4. ROMs — USER-SUPPLIED, never bundled, never in version control:
#    beebjit: build/upstream/beebjit/roms/mos3.20/mos.rom and
#             build/upstream/beebjit/roms/DFS-0.9.rom (paths are
#             cwd-relative — always run beebjit from build/upstream/beebjit)
#    B-Em (secondary emulator) — IN-PROJECT pinned build (owner
#    directive 2026-12-19): tools/bootstrap-emulators.sh clones +
#    builds github.com/stardot/b-em @ a76c365... into
#    build/upstream/b-em (autotools; SDL2 dev; repo ships the ROMs —
#    hashes verified per m0-inventory.md). Then export
#    BEEBCC_BEM=build/upstream/b-em (runners take the tree from this
#    env — no hardcoded home; unset => B-Em sections report explicit
#    UNAVAILABLE, recorded not passed). History: the old local rev
#    fb059ce... was unpushed (0001 caveat) — superseded by the
#    in-project pin; see toolchain/pins.md.
#    beebasm (only for assembly fixtures): stardot/beebasm @ 92fff61...

# 5. Environment check — explicit OK / FAIL / UNAVAILABLE per item
#    (UNAVAILABLE is a recorded result, NOT a pass):
make doctor

# 6. Optional SDK install (offline; driver + tools + lib/ + targets/ +
#    examples/ + quickstart):
make install PREFIX=/usr/local
```

Notes: `build/` and `artifacts/` are gitignored local products; the
`references/` tree (manuals, ROMs, disc images) is gitignored and blocked
by the pre-commit hook. A pristine toolchain state is always recoverable
by deleting the prefix and re-running `make bootstrap`.

## Using the toolchain

### Driver (build interface)

```
beebcc -mtarget=model-b|master128|tube-6502 [-mmode=0..7|128..135] [-mshadow]
       [-mstack-size=N] [-mfs=adfs|dfs] [-O...] inputs... -o FILE.ssd|FILE.adl|FILE.bin|FILE.rom
```

`beebcc` is the `bin/beebcc` launcher (source checkout: `./bin/beebcc`, or
put `bin/` on PATH; after `make install`: `<prefix>/bin/beebcc`). Explicit
fallback, same driver + flags: `python3 driver/beebcc.py`.

- `-mmode` default 7 (the manifest's first configuration); `-mshadow`
  requires `-mtarget=master128` (shadow-screen API selection).
  Shadow modes `-mmode=128..135` (master128 only) = MODE 0..7 with the
  screen in LYNNE, HIMEM `&8000` (ceiling 29,184 B from `&E00`; MRM
  "Shadow Screen"). `-mshadow` is orthogonal — the combination is valid.
- `tube-6502` (Acorn 6502 Second Processor client, decision 0006):
  display is HOST-owned — the program sets the host mode via VDU through
  the Tube, so `-mmode`/`-mshadow` are rejected for this target; payload
  loads/executes at `&C000` (12,288 B code budget + 2 KiB stack, ceiling
  `&F800`); a Tube identity probe (OSBYTE `&EA`) fails loudly on
  absent/disabled Tube; host DFS `.ssd` or ADFS `.adl` (the `*RUN` Tube
  transfer is filing-system-agnostic; boot chain carries no MODE — the
  program self-switches), `*RUN` transfers the payload.
- Disc format is **user-selectable, independent of the machine target**
  (decision 0007): DFS `.ssd` and ADFS `.adl` are available for every
  target via `-mfs=dfs|adfs` + the matching extension (which must
  agree). The manifest names each target's native/default FS: master128
  → ADFS `.adl` (L format, 655,360 B; `.ssd` = explicit DFS), model-b →
  DFS `.ssd` (`.adl` = non-native, requires an ADFS ROM + 1770
  controller — noted, not rejected). ADFS/DFS aren't strictly
  Master/ADFS and BBC/DFS — the Master uses both, and a fitted Model B
  can too.
- CPU is derived from the target (model-b → NMOS 6502; master128 → 65C12
  NMOS subset per the manifest) — incompatible overrides are rejected,
  no CPU escape hatch.
- `-O*` is passthrough with NO implicit default (the default choice is
  the M6 measurement decision, PLAN §10). `-S`/`-c` passthrough (the
  driver adds `-fno-lto` automatically; platform configs default to
  `-flto`).
- `-mstack-size=N` (software-stack budget; review wave 3): overrides the
  default 2 KiB `.noinit` reserve — min 0x40, manifest ram region is the
  ceiling (loud rejection outside). Default builds stay byte-identical
  (the override links stack.S only when the flag is given); the memory
  report reflects the actual size.
- `-mrom-workspace=<base>:<size>` (EPROM-safe ROM images; decision
  0016, review wave 3): for `-o FILE.rom` builds, moves the writable
  sections (.data VMA / .bss / stack) to a main-RAM workspace entirely
  below the &8000-&BFFF window — the image then carries only
  ROM-resident bytes (crt0 copies .data at startup) and works in an
  EPROM/socket. ROM output only (loud rejection otherwise); bounds
  validated (below the window, above &100, size floor). Without it the
  own-page layout is kept WITH a loud sideways-RAM-only warning (0014
  edge case). Language-ROM placement: the MOS-sanctioned language RAM
  region is &0400-&07FF (NAUG §17.3.3) — 1 KiB, so combine with
  `-mstack-size` (e.g. `-mrom-workspace=0x400:0x400 -mstack-size=0x200`;
  decision 0016 placement guidance).
- `-mrom-lang` (LANGUAGE ROM images; §13.3 WP3, decision 0014): builds
  the language-ROM header — the bbc-rom hook contract: the image must
  define `bbc_rom_lang` (language entry; the MOS JMPs here with A=1,
  never returns; crt0 bypassed) and may define `bbc_rom_svc` (service
  entry override; absent = program entry). The driver resolves both
  from the link (llvm-nm) and feeds mkrom; the type byte derives
  (0xC2 lang+svc). Missing hook = clear build failure. BeebCC ships no
  language (owner decision 1). mkrom's read-back gate enforces
  language-vector/type-bit-6 consistency (WP2-measured: bit 7 does not
  discriminate). Recipe: `docs/wp3-language-rom-recipe.md`; fixture:
  `tests/rom/run-rom2.sh`.
- Soft-float runtime (§13.1 Phase 1 — complete: float + double/conversions): float programs link
  `build/fp/libfp.a` (built via `sh tools/build-libfp.sh`) at the user
  link position; the driver appends it when present and dies with an
  FP-specific message pointing at the build script when an FP symbol is
  unresolved without it.
- Disc builds place ELF + listing + raw image + disk metadata + memory
  report alongside the `.ssd`/`.adl`; `.bin` builds omit disk metadata.
- Failure clarity: staging directory, promoted only on success; previous
  outputs removed before building — a failed build never leaves a stale
  success looking current. Every external command is echoed.
- Full flag surface: the `driver/beebcc.py` docstring.

```sh
# Model B MODE 7 file utility -> DFS disc
beebcc -mtarget=model-b -mmode=7 -O0 examples/fileutil.c -o fileutil.ssd
# Master 128 MODE 2 shadow demo -> ADFS disc
beebcc -mtarget=master128 -mmode=2 -mshadow -O2 examples/master128/demo.c -o demo.adl
# Acorn 6502 Second Processor client (host DFS .ssd; no -mmode)
beebcc -mtarget=tube-6502 -Os examples/fileutil.c -o fileutil.ssd
```

### Disc builders and support tools

- `tools/mkssd.py` — classic DFS SSD builder (+ independent read
  validator; `--tracks N` for 80-track, default 40). `tools/mkadfs.py`
  — ADFS `.adl` (S/M/L) + gw companion.
- `tools/memory-report.py` — footprint/stack/capacity report.
- `tools/streamcheck.py` — asserted-stream checking
  (`<<<BC-START>>>/<<<BC-END>>>` markers).
- `tools/m0run.sh` — emulator run wrapper (output capture, retries).
- `beebdisc` (`bin/beebdisc` launcher → `tools/beebdisc.py`) — standalone
  disc package/management tool (decision 0008; see below).

### beebdisc — disc package/management tool (decision 0008)

Standalone DFS/ADFS disc assembly for build systems: multi-file
programs + binary assets + a user `!BOOT`, driven by per-file `.inf`
sidecars. Separate from the compiler driver — the driver owns
single-program compile→disc; beebdisc owns multi-file disc assembly.
Disc kinds: DFS SSD/DSD (40- and 80-track) and ADFS S/M/L; no MMB.
Drives mkssd/mkadfs and read-back-verifies every write.

```sh
beebdisc blank -o prog.ssd -t PROG                             # DFS SSD 40-track
beebdisc blank -o prog.ssd --tracks 80 -t PROG
beebdisc blank -o prog.dsd -t PROG                             # DFS DSD (side 0)
beebdisc blank -o prog.adl -f L -t PROG                        # ADFS L
beebdisc package prog.ssd main data assets/spr.bin
beebdisc info prog.ssd                                         # effective *INFO
beebdisc list prog.ssd $.MAIN                                  # list a BASIC program
beebdisc title prog.ssd NEWTITLE
beebdisc opt4 prog.ssd 4
```

Per-file metadata is a `<name>.inf` sidecar beside each file (mmb_utils
format), one line: `FILENAME LLLLLLLL EEEEEEEE [Locked] CRC=####` —
32-bit hex load/exec (top 16 bits must be zero on 6502 discs; legacy
4-digit lines zero-extend). A file with no `.inf` defaults to
load/exec 0. A file named `!BOOT` in the package list becomes the disc
boot file (boot option set accordingly). DSD images are track-major
side-interleaved (beebjit layout); operations act on side 0, side 1 is
preserved. Tests: `sh tests/beebdisc/run-beebdisc.sh` (suite leg
`beebdisc`).

### Tests and benchmarks

- Suite: `sh tests/m3/run-m3-suite.sh --milestone m3-1..m5-5 | --legs CSV
  | --all [--jobs N] [--evidence-dir DIR]` (per-leg verdicts, integrity
  checks, parallel slots; evidence-not-claims per PLAN §9).
- Standalone runners (not suite legs): `tests/fp/run-p1.sh`,
  `run-p1-diff.sh`, `run-p2.sh`, `run-p2-diff.sh`, `run-phase0.sh`
  (float/double differential + offline evidence); `tests/m5/run-m5-4b.sh`,
  `run-m5-6-shadowmodes.sh`, `run-m6-adfs-printf.sh`;
  `tests/m7-tube/run-m7-tube.sh` (tube-6502 build path);
  `tests/m7-time/run-time.sh` (clock/TIME). Exit conventions: 0 PASS /
  1 FAIL / 3 PARTIAL (UNAVAILABLE recorded, never a pass — §9).
- Benchmarks (M6): `bench/run-bench.sh` + protocol in `bench/README.md`.
- Make targets: `make doctor | bootstrap | smoke TARGET=model-b MODE=7
  OPT=-Os | test TARGET=model-b | install PREFIX=/usr/local | bench
  [WORKLOADS=...] | release-check`. `VERSION = 1.0.0` (build-side mirror
  of the driver's `BEEBCC_VERSION`); `release-check` = version → doctor
  → bootstrap → smoke → manifest chain (a fast offline gate — the test
  suite is deliberately NOT a leg, since the wrapper's own log writes
  trip the embedded suite's integrity check; suite correctness is a
  dedicated D6 clean-window run). `beebcc --version` prints version +
  toolchain pins (pins read from `toolchain/pins.md` — the single
  source).

### Running discs in the emulators

beebjit (primary — always `cd build/upstream/beebjit`, ROM paths are
cwd-relative):

```sh
./beebjit -headless -terminal -autoboot -disc0 FILE.ssd [-writeable -mutable] -cycles N
# RS423 stdio: the guest must enable it first (*FX2,1 *FX3,5) — then
# piped commands reach MOS and -terminal captures output.
# Master 128: add -master. ADFS write access: -writeable -mutable.
# Benchmark surface: setarch $(uname -m) -R + -fast -accurate
#   -opt bbc:cycles-per-run=4000 + -no-log-stdout (log lines otherwise
#   interleave into and split stdout tokens).
```

B-Em (secondary): Master 128 = model #10 (`-m10`); use an isolated HOME
(`BEEBCC_BEM_HOME`; default /tmp/opencode/bem-home); headless cycle surface is not established (see
docs/hardware/bem-headless.md).

## Rules that matter here

- Evidence-not-claims (PLAN §9): timeout/crash/missing = FAILED; skipped
  is not a pass; unavailable is not a pass; PARTIALs are recorded, never
  masked.
- Keep copyrighted material (manuals, ROMs, disc images) out of version
  control — gitignored trees + the pre-commit hook enforce it.
- Delivery framework: [AGENTS.md](AGENTS.md).

Licence: see [LICENCE](LICENCE).