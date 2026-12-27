# BeebCC

A C cross-compiler and SDK for the BBC Micro family (MOS 6502), built on a
pinned LLVM-MOS toolchain. BeebCC compiles C for three BBC profiles —
Model B, Master 128, and the Acorn 6502 Second Processor (Tube) client —
and produces bootable DFS `.ssd` / ADFS `.adl` disc images, raw `.bin`
payloads, and 16 KB `.rom` images, with memory placement enforced by the
target manifests at link time. The engineering contract is
[PLAN.md](PLAN.md); the running log is [docs/progress.md](docs/progress.md);
the M9–M17 development roadmap is [BEEBCC-Development-Plan.md](BEEBCC-Development-Plan.md)
(a companion plan — milestone branch/version rules live in
[AGENTS.md](AGENTS.md)).

**Status:** M9 in progress on `milestone/m9` (qualification roadmap;
M9-gov CI governance + M9.0/M9.1 pilot + M9.2–M9.4 landed; corrective package COMPLETE — F01–F08 fixed + independently QA-verified red-at-base/green-at-tip, ADR 0020 discipline, coverage floor 2,400 MET (2,405 AST-distinct), Phase 5 battery + clean-window M3 suite done; final acceptance report landed — M9 promotion AWAITING OWNER ACCEPTANCE of tested candidate 7059a0c —
v1.0.38; external-audit corrective round PR-E…PR-I complete through v1.0.43 (integrated at `6400825`): F09 completeness, F10 replay provenance (manifest v3), F11 exit propagation, residual debt (shared batching, N3P mutant, U2b/U2c pins, 24 distinct arrays cases → 2,429 unique / 2,515 executed) and full qualification — 12-config matrix PASS 30,180/30,180 + replay IDENTICAL, random-1000 PASS 2000/2000 + replay IDENTICAL. PR-J (v1.0.44) evidence integrity: audit findings D-1/D-2/D-5/D-6/D-7 fixed (field-level encoding/counter/frame validation, mandatory schema-3 target-manifest binding, corpus+oracle binding via `--corpus` with an explicit no-corpus limitation; permanent regression `regression-m9prj-evidence-integrity.sh` 24/24) — two-stage QA PASS (engineering-qa + Muse independent, zero surviving mutants), integrated into `milestone/m9`. PR-K (v1.0.45) final qualification + reporting: D-3 one program-counting definition across summarizers (regression 6/6), D-4 dossier recomputation (audit CONFIRMED: conversions 250/250, pointers 200/200 under distinct-checks primary allocation), full §9 battery at the candidate — 12-config promotion matrix 30,180/30,180 + replay IDENTICAL (corpus binding VERIFIED both sides), random-1000 ×2 + replays, M3 --all 24 PASS/17 PARTIAL/0 FAIL (integrity clean), release gate PASS, goldens 4/4 — two-stage QA PASS (zero surviving mutants), integrated into `milestone/m9` @ `beff961`. **Acceptance WITHHELD**: owner acceptance of the tested SHA is still required before any promotion; external independent audit recommended; no tags, no M10. See `docs/m9-final-acceptance-dossier.md` and `docs/progress.md`). M1–M8 complete (v1.0.0 baseline; audit series v1.0.12–
v1.0.18).

## Target support

| Profile | CPU / MOS | Load base | Disc formats | Qualification |
|---|---|---|---|---|
| `model-b` | NMOS 6502 / MOS 1.20 + DFS 0.9 | `&1900` | `.ssd` (DFS native; `.adl` non-native — noted, needs ADFS ROM + 1770) | emulator-qualified (beebjit + B-Em, full suite at baseline parity) |
| `master128` | 65C12 NMOS subset / MOS 3.20 | `&E00` | `.adl` (ADFS L native) + `.ssd` (explicit DFS) | real hardware (sideways RAM, shadow screen, ADFS; div-hw + printf on real Master 128) |
| `tube-6502` | client 6502 (PiTube cores) / host MOS copy | `&0800` (override: `-mload-base`) | host filesystem via `*RUN` over Tube (`.ssd` or `.adl`) | real hardware (Master 128 + PiTube Direct) |

Profiles are selectable with `-mtarget=`; the CPU is derived from the
target (incompatible overrides are rejected). Disc format is independent
of the machine target (`-mfs=dfs|adfs`). Details:
[docs/m8-support-matrix.md](docs/m8-support-matrix.md).

## Quick start

```c
/* hello.c */
#include <stdio.h>
int main(void) { printf("Hello, BBC Micro!\n"); return 0; }
```

```sh
# Compile to a bootable DFS disc (Model B, MODE 7):
beebcc -mtarget=model-b -mmode=7 hello.c -o hello.ssd

# Run it in beebjit (ROM paths are cwd-relative — always run from the tree):
cd build/upstream/beebjit
./beebjit -headless -terminal -autoboot -disc0 <path>/hello.ssd -cycles 10000000
```

Program text lands on the emulated screen. To capture output over RS423
headlessly, the disc's `!Boot` must enable `*FX2,1` + `*FX3,5` first —
see [docs/troubleshooting.md](docs/troubleshooting.md) and the `beebdisc`
`!Boot` pattern below.

## Installation

Prerequisites: Linux x86-64, Python 3 (system), git, cmake + a C
toolchain (the first bootstrap needs network; later runs are
offline-friendly). Emulator ROMs are **user-supplied** and never bundled
(see step 3).

```sh
git clone <repo-url> && cd BEEBCC

# 1. Versioned pre-commit hook (blocks copyrighted material from git):
git config core.hooksPath tools/githooks

# 2. Pinned toolchain acquisition (idempotent; verifies checksums and
#    commits against toolchain/pins.md):
make bootstrap
#    -> build/toolchain/llvm-mos + build/upstream/llvm-mos-sdk

# 3. Emulators (versioned reproduction, built in-project):
sh tools/bootstrap-emulators.sh
#    -> build/upstream/beebjit (primary) + build/upstream/b-em (secondary)
#    ROMs for beebjit are user-supplied: build/upstream/beebjit/roms/
#    (mos3.20/mos.rom, DFS-0.9.rom — hashes recorded in
#    docs/hardware/m0-inventory.md). B-Em ships its ROMs in its repo.

# 4. Environment check — explicit OK / FAIL / UNAVAILABLE per item:
make doctor

# 5. Optional SDK install (driver + tools + lib/ + targets/ + examples/):
make install PREFIX=/usr/local
```

**After `make install`:** the installed driver resolves its toolchain as
`<prefix>/build/toolchain/llvm-mos` unless told otherwise — the generated
`<prefix>/QUICKSTART` notes require exporting `BEEBCC_TOOLCHAIN` at the
source checkout's toolchain (from step 2) before building through the
installed tree:

```sh
export BEEBCC_TOOLCHAIN=<checkout>/build/toolchain/llvm-mos
```

`build/` and `artifacts/` are gitignored local products; copyrighted
material (manuals, ROMs, disc images) stays out of version control
(gitignored trees + the pre-commit hook enforce it). `BEEBCC_BEM`
(e.g. `export BEEBCC_BEM=build/upstream/b-em`) points test runners at
the B-Em tree — unset means B-Em sections report explicit UNAVAILABLE.
(`BEEBCC_INFO_PL` similarly enables an optional mmb_utils `info.pl`
second disc-read verification; unset = that check reports UNAVAILABLE,
the mkssd read-back still runs.)

## CLI and tooling

### beebcc (driver)

```
beebcc -mtarget=model-b|master128|tube-6502 [-mmode=0..7|128..135] [-mshadow]
       [-mfs=dfs|adfs] [-mstack-size=N] [-mload-base=0xHEX] [-mrelocate=0xHEX] [-mrom-workspace=<base>:<size>]
       [-mrom-lang] [-O...] inputs... -o FILE.ssd|FILE.adl|FILE.bin|FILE.rom
```

`beebcc` is the `bin/beebcc` launcher (source checkout: `./bin/beebcc`;
after `make install`: `<prefix>/bin/beebcc`). Explicit fallback:
`python3 driver/beebcc.py`. Full flag surface: the `driver/beebcc.py`
docstring.

| Flag | Meaning |
|---|---|
| `-mtarget=` | Profile (table above). CPU derived from it; no CPU escape hatch. |
| `-mmode=` | Display mode 0–7 (default 7); shadow modes 128–135 = MODE 0–7 with the screen in LYNNE (master128 only). |
| `-mshadow` | Shadow-screen API selection (master128 only; orthogonal to `-mmode`). |
| `-mfs=dfs\|adfs` | Disc format, independent of target; must agree with the `-o` extension. |
| `-mstack-size=N` | Software-stack budget (min 0x40; manifest ram region is the ceiling). Default builds stay byte-identical. |
| `-mload-base=0xHEX` | Override the manifest load base (for example, overriding tube-6502's default `&0800`). Bounds-validated against the manifest geometry (loud rejection outside); flows into the link + disc metadata. Rejected with `-S`/`-c` (no link) and `.rom` (image-format-governed geometry). |
| `-mrelocate=0xHEX` | Self-relocation (post-1.0): link as if executing at destination base E, load at the platform load base L; a stub at the image END copies L→E at load time, then jumps to the code head (no fixups). User-chosen E (≥ `reloc.floor` &0400, < L; sound guidance &0400-&07FF). One concise caveat-zone warning (informs, never blocks). Bounds checked before packaging: source image [L, L+size), stub + entry, and destination footprint (BSS+stack) must fit the active MODE ceiling — invalid images are rejected with the interval + excess and no bootable artefact is promoted; the memory report emits both intervals. Relocated programs exit by soft reset (`&FFFC`) — a run-and-reset artefact. Rejected for tube-6502 and with `-S`/`-c`/`.rom`. Non-reloc builds byte-identical. Design: [docs/design/self-relocation.md](docs/design/self-relocation.md). |
| `-o FILE.ssd/.adl/.bin/.rom` | Output kind. Disc builds place ELF + listing + raw image + disk metadata + memory report alongside. Outputs are preflight-checked before stale-output removal: directories, symlinks, input aliases and conflicting outputs are refused loudly and nothing is deleted on a collision; builds sharing an output directory serialise via a lock. |
| `-mrom-workspace=<base>:<size>` | `.rom` only: move writable sections (.data/.bss/stack) to a main-RAM workspace below `&8000-&BFFF` → EPROM/socket-safe. Without it: own-page layout + loud sideways-RAM-only warning. |
| `-mrom-lang` | Language-ROM header (bbc-rom hook contract: `bbc_rom_lang` required, `bbc_rom_svc` optional). Bypasses crt0 — see Caveats. Recipe: [docs/wp3-language-rom-recipe.md](docs/wp3-language-rom-recipe.md). |
| `-O*`, `-S`, `-c` | Passthrough; no implicit `-O` default. `-fno-lto` added automatically (platform configs default to `-flto`). |

```sh
# Model B MODE 7 file utility -> DFS disc
beebcc -mtarget=model-b -mmode=7 -O0 examples/fileutil.c -o fileutil.ssd
# Master 128 MODE 2 shadow demo -> ADFS disc
beebcc -mtarget=master128 -mmode=2 -mshadow -O2 examples/master128/demo.c -o demo.adl
# Acorn 6502 Second Processor client (host DFS .ssd; no -mmode)
beebcc -mtarget=tube-6502 -Os examples/fileutil.c -o fileutil.ssd
```

**Multi-file builds**: several inputs compile and link in one pass
(`-flto` is the default optimization route):

```sh
beebcc -mtarget=model-b -mmode=7 -O2 main.c util.c driver.c -o prog.ssd
```

Build systems that compile per source and link objects work too —
pre-built `.o` inputs link directly, and the driver adds the platform
crt/stack automatically. Note: `-c` compiles add `-fno-lto`, so the
object route produces different bytes than the single-pass LTO route
(both valid; pick one route for reproducible builds):

```sh
beebcc -mtarget=model-b -c main.c -o main.o
beebcc -mtarget=model-b -c util.c -o util.o
beebcc -mtarget=model-b -O2 main.o util.o -o prog.bin   # link
```

For multi-file discs (program + assets + your own `!BOOT`), assemble
with `beebdisc package` — the `.inf` sidecars below are its input.

**Soft float**: float/double programs link `build/fp/libfp.a` (built
with `sh tools/build-libfp.sh`) at the user link position; the driver
appends it when present and reports an FP-specific error when a symbol
is unresolved without it.

Every build emits mmb_utils-format `.inf` sidecars beside its artifacts
(`FILE.inf` + a consumable twin per described file — `FILE.bin.inf`,
`FILE.img.inf`, `FILE.rom.inf`; CRC-16/CCITT-FALSE over the exact
described bytes; load/exec = the effective load base, `-mload-base`
overrides included; `-mrelocate` builds: load = L, exec = L + stub
offset). Disc sidecars sit ALONGSIDE the disc image — disc
bytes are unchanged. `-o FILE.bin` / `-o FILE.rom` are first-class
disc-less outputs: no disc builder is ever
invoked on those paths. `beebdisc package` consumes the sidecars
directly (round-trip verified: tests/driver/run-inf.sh).

### Filesystem safety (driver)

The driver plans every filesystem contact before building (`plan_filesystem`
in `driver/beebcc.py`): inputs (TUs, `-include`/`-imacros` — resolved via
compiler-native closure discovery, so search-path aliases are protected —
plus driver-injected SDK files), outputs (primary `-o`, derived finals,
memory report, dependency destinations), and the output directory (OS
resolution order, never lexical `..` collapse through symlinks). The
complete plan is validated before any destructive stale-output cleanup;
conflicting destinations (output↔input, output↔output, symlinked/dangling
destinations) are rejected loudly with zero filesystem mutation.

Dependency semantics (measured against the pinned clang): implicit
destinations are OUTPUT-derived (`<dir of -o>/<stem>.d` under `-MD`/`-MMD`);
the driver validates the destination and passes `-MF` explicitly so plan and
reality always agree. Dep output follows the mode: `-M`/`-MM` write deps to
STDOUT — **unless `-o` is given, in which case the pinned clang writes the
dep text INTO the `-o` file** (measured, driver and oracle agree); `-M`/`-MM`
+ `-MF <file>` write the dep file. Discovery is fail-closed (v1.0.14): a
failed discovery run, malformed/empty output, or a dep path that does not
resolve (ambiguous Makefile escaping — measured: `$`→`$$`, backslash-in-name
normalised to `/`, raw TAB a separator) refuses the build and preserves
every file; incomplete discovery never authorises destructive cleanup.
Unsafe passthroughs (`-MJ`, `-save-temps`, `-index-store-path`,
`-fmodules-cache-path`, `-Xclang`/`-Xassembler`/`-Xlinker`, `-Wl,-o*`,
joined `-oFILE`, `@file`, unknown `-M*`) are rejected explicitly.
Regression coverage: `tests/driver/run-fs-safety.sh` (suite leg `fs-safety`) + `tests/driver/run-alias-preflight.sh` + `tests/driver/run-pubif.sh` (suite leg `pubif`). Ambiguity detection enumerates every pre-normalisation variant that could exist — an exact DFS over separator positions with existence pruning, no complexity threshold (the v1.0.15 k>=3 single-position limit is REMOVED); assembler `.include`/`.incbin` assets are protected by a recursive, label-aware literal scan over a conservative candidate set (measured search model: CWD + `-I` dirs; absolute paths verbatim); macro-generated asset directives are protected only when every call site passes a resolvable literal (fail closed otherwise — ADR 0018). v1.0.17: the scan separator grammar covers the no-whitespace and C-comment-separated forms the pin accepts (incl. multi-line comments and escaped quotes in filenames — ADR 0019); CPP-class inputs (`.S` / `-x assembler-with-cpp`) are scanned through the compiler's own `-E` expansion (zero-write, fail-closed); stale-output cleanup is quarantine-based — previous outputs are moved to a private per-invocation directory (recoverable on failure; on success only the current build's own quarantine is discarded after content validation — previous quarantines are never auto-deleted and no name/prefix matching is performed; §3 stale-absence unchanged; v1.0.18 F-26). Known limitations: TOCTOU by an external actor between preflight and publication (destinations are revalidated immediately before publication, but the multi-file publish sequence itself is not atomic); `-W*`/`-Wl,*` trusted passthrough surface; names containing a backslash or a raw TAB are unrecoverable from the Makefile dep format — such builds are rejected loudly (fail closed), never guessed.

### beebdisc (disc package/management)

Standalone DFS/ADFS disc assembly for build systems: multi-file programs
+ binary assets + a user `!BOOT`, driven by per-file `.inf` sidecars
(`FILENAME LLLLLLLL EEEEEEEE [Locked] CRC=####`). A file named `!BOOT`
becomes the disc boot file — e.g. `!BOOT` containing `*FX2,1` +
`*FX3,5` enables RS423 capture. No MMB. Every write is read-back
verified.

```sh
beebdisc blank -o prog.ssd -t PROG                     # DFS SSD 40-track
beebdisc blank -o prog.ssd --tracks 80 -t PROG
beebdisc blank -o prog.dsd -t PROG                     # DFS DSD (side 0)
beebdisc blank -o prog.adl -f L -t PROG                # ADFS L
beebdisc package prog.ssd main data assets/spr.bin
beebdisc info prog.ssd                                 # effective *INFO
beebdisc list prog.ssd $.MAIN                          # list a BASIC program
beebdisc title prog.ssd NEWTITLE
beebdisc opt4 prog.ssd 1                               # *OPT 4 boot option byte — valid values 0-3
```

### Make targets

| Target | Purpose |
|---|---|
| `make doctor` | Environment check (explicit OK/FAIL/UNAVAILABLE). |
| `make bootstrap` | Pinned toolchain acquisition (idempotent, checksum-verified). |
| `make smoke TARGET=model-b MODE=7 OPT=-Os` | Quick build+run smoke. |
| `make test TARGET=model-b` | Suite subset: legs with scope <= m4-3 ONLY (21 legs — the m5-5 legs incl. the audit regression suites are excluded; see `tests/m3/legs.conf`). |
| `make test-all TARGET=model-b` | Complete suite — every wired leg (41; `run-m3-suite.sh --all`); the full release command. |
| `make install PREFIX=/usr/local` | SDK install (driver + tools + lib + targets + examples). |
| `make bench [WORKLOADS=...]` | Benchmark suite (`bench/run-bench.sh`, protocol in `bench/README.md`). |
| `make release-check` | Fast offline gate: version → doctor → bootstrap → smoke → manifest. Three-state verdict: PASS exit 0 / PARTIAL exit 3 (explicit UNAVAILABLE leg) / FAIL exit 1. True rc needs direct invocation (`sh tools/release-gate.sh …`); make masks a failing recipe as rc 2 (prints `Error N`). A PASS here never claims runtime qualification — that is the dedicated suite run. |
| `make release-check-build` | BUILD-ONLY subset (version + bootstrap + manifest; no execution legs) — NOT the release gate. |

### Tests

- Regression suite (41 legs incl. the audit regression suites
  alias-preflight / release-gate-test / reloc-audit / fs-safety / pubif / qual-pilot / qual-eval / qual-corpus / qual-random / qual-reducer; `tests/m3/legs.conf`):
  `sh tests/m3/run-m3-suite.sh --milestone m3-1..m5-5 | --legs CSV | --all
  [--jobs N] [--evidence-dir DIR]` — per-leg verdicts + integrity checks;
  evidence-not-claims discipline (PLAN §9).
- Standalone runners (not suite legs): `tests/fp/run-p1.sh`,
  `run-p1-diff.sh`, `run-p2.sh`, `run-p2-diff.sh`, `run-phase0.sh`
  (float/double differential + offline evidence);
  `tests/m5/run-m5-4b.sh`, `run-m5-6-shadowmodes.sh`,
  `run-m6-adfs-printf.sh`; `tests/m7-tube/run-m7-tube.sh` (tube-6502
  build path); `tests/m7-time/run-time.sh` (clock/TIME);
  `tests/driver/run-inf.sh` (.inf sidecars + disc-less paths,
  builder-only); `tests/reloc/run-reloc-impl.sh` (self-relocation
  `-mrelocate` implementation wave).
  Exit conventions: 0 PASS / 1 FAIL / 3 PARTIAL (UNAVAILABLE recorded,
  never a pass — §9).
- CI governance fixture: `tests/ci/test-version-bump.sh` (46 cases) —
  validates the branch-pair version policy (plan §2.2: work branches
  target their MATCHING `milestone/mN` only, intermediate +0.0.1; only
  the EXPECTED milestone promotes `milestone/mN`→main +0.1.0
  patch-zero; approved maintenance (`work/hotfix-*` + label) +0.0.1;
  direct feature PRs to main prohibited; both mirrors at both ends;
  stale targets fail; immutability step — a PR editing the trusted
  governance files fails). Run locally whenever the checker, workflow,
  or version contract changes. Governance self-changes ride the
  owner-approved director landing route (not an ordinary PR).
- M9 qualification suite (`tests/qual/`): one-command CPU regression
  `sh tests/qual/run-qual.sh` (6 configs × 3 expressions, independent
  oracle, negative controls, replay), separate beebjit machine route
  `sh tests/qual/run-machine.sh`, §14.3 golden rebuild + 64-hex guard
  `sh tests/qual/check-goldens.sh`; suite leg `qual-pilot`. M9.2 adds the
  target-width evaluator + frozen 30-case corpus: `sh
  tests/qual/run-qual-eval.sh` (6 configs x 29 cases = 174 comparisons),
  host-divergence demo `sh tests/qual/run-host-divergence.sh`; suite
  leg `qual-eval`. M9.3a-i widens the corpus to 150 records (schema
  v2): `sh tests/qual/run-corpus.sh` (3 configs × 149 = 447
  comparisons, leg `qual-corpus`). M9.3a-ii standalone runners:
  `sh tests/qual/run-corpus600.sh` (6 configs × 2,515 executed =
  15,090 comparisons; PR-K re-run 2026-12-27; the 12-config promotion
  matrix `--configs` = 30,180 + replay IDENTICAL), `run-sweeps.sh` (unary 1,024 + 65,536-pair
  sweeps, independent oracle), `run-optlevels.sh` (12-config
  optimisation matrix, effective-flag check). M9.4a adds the seeded
  deterministic generator strand: `sh tests/qual/run-random.sh`
  (pilot/scale/nightly-quota modes, published completed/rejected/
  unrun); leg `qual-random`. M9.4b adds the reducer + classification
  demo: `sh tests/qual/run-reducer.sh` (inject/detect/reduce/
  classify; QA reproduction in the run's qa-reproduction.txt) +
  `tests/qual/external-fixtures-review.md` (licence review); leg
  `qual-reducer` (41 legs). M9 coverage S1 stage 1 widened the
  deterministic corpus 669 → 1,200 → 1,800 → 2,515 executed (`sh
  tests/qual/run-corpus600.sh` = 6 configs × 21 batches, 15,090
  comparisons, PASS; `--configs` selects the 12-config promotion
  matrix {-O0,-O1,-O2,-O3,-Os,-Oz} × {-flto,-fno-lto} =
  30,180 comparisons, PASS + replay IDENTICAL). Coverage accounting:
  executed records vs unique AST signatures reported separately (QA-
  corrected); the evaluator unary `!` C99 inversion was found + fixed
  (v2.1, load-bearing corpus cases).
- M9 corrective (audit rework): Phase 1 (v1.0.26) added permanent
  regression tests for findings F01–F05 (`tests/qual/regression-m9f0*.sh`
  — on-demand, fail by design until the fixes land). PR-J (v1.0.44)
  added `regression-m9prj-evidence-integrity.sh` (24 cases: D-1/D-2/
  D-5/D-6/D-7 evidence-integrity mutations + legitimate neighbours +
  harness challenges); PR-K (v1.0.45) added
  `regression-m9prk-program-counting.sh` (6 cases: the one
  program-counting definition across summarizers, incl. the legacy
  batch_count guard P5/P6). Fix-A (v1.0.27)
  closed F01 (exact tuple-by-tuple sweep verification; the lossy
  accumulator + mirrored oracle removed) and F05 (replay evidence
  validated before comparison). Fix-B (v1.0.28) closed F02 with a
  shared fail-closed execution validator (`tests/qual/exec-validate.py`
  + lib) across all nine runners + reducer.py (adapter rc captured
  immediately; BRK/ILLEGAL/STEP-LIMIT/UNRECOGNISED/VECTOR-FETCH all
  consumed; dynamic family audit `audit-family-f02.sh` 9/9). Fix-C
  (F03 generator + F04 governance) landed (v1.0.29). PR-A (v1.0.33) landed the M9-F06 evaluator conditional-operator fix (type/value separation, evaluator v2.2) + engineering discipline (ADR 0020); M9-F08 (shift-RHS double-evaluation, found in the PR-A adjacent review) is fixed (evaluator v2.3); M9-F07 replay-manifest completeness landed (PR-B, v1.0.35: versioned plan-derived manifests + case×config scope validation + corpus_sha256 binding + 27-negative battery), coverage-accounting enforcement landed (PR-C, v1.0.36: global cross-category distinct guard + dual-count policy + coverage-gap table); Stage 3 corpus expansion landed (PR-D, v1.0.37): 2,491 executed / 2,405 DISTINCT checks (S1 floor 2,400 met); S1 coverage path COMPLETE. QA caught corpus padding in the first pass (commuted/rename routes the signature guard cannot see); a strict rework + an automated cross-category authoring detector landed; the padding is removed and the floor is met on honest evidence. M9 promotion to 1.1.0 is
  suspended until the corrective package + owner re-acceptance.
  py65 1.2.0 venv route documented in `tests/qual/README.md`.

### Running discs in the emulators

beebjit (primary — always `cd build/upstream/beebjit`; ROM paths are
cwd-relative):

```sh
./beebjit -headless -terminal -autoboot -disc0 FILE.ssd [-writeable -mutable] -cycles N
# RS423 stdio: the guest must enable it first (*FX2,1 *FX3,5) — then
# piped commands reach MOS and -terminal captures output.
# Master 128: add -master. ADFS write access: -writeable -mutable.
# Benchmark surface: setarch $(uname -m) -R + -fast -accurate
#   -opt bbc:cycles-per-run=4000 + -no-log-stdout.
```

B-Em (secondary): Master 128 = model #10 (`-m10`); use an isolated HOME
(`BEEBCC_BEM_HOME`; default /tmp/opencode/bem-home); headless cycle
surface is not established (see
[docs/hardware/bem-headless.md](docs/hardware/bem-headless.md)).

## Known caveats

- **String-library conformance**: the driver auto-wires conformant
  `strncat`/`strrchr`/`strstr` overrides (`lib/src/bbc-strings.c` +
  `-Wl,--wrap=strstr`) into every build — conformant by default;
  programs not using them dead-strip at zero cost (audit finding 3;
  ADR 0017).
- **`getchar()` and Escape**: on the keyboard path, a pending escape
  condition (`&FF` bit 7, set via OSBYTE `&7D` / the Escape key) makes
  OSRDCH return `0x1B` immediately with `C=1` — the flag is discarded by
  `__getchar`, so `0x1B` reaches your program as data, and the condition
  is **sticky**: repeated reads keep returning `0x1B` until OSBYTE `&7C`
  clears it. This is distinct from RS423 `0x1B` data (a different
  mechanism). Measured on MOS 3.20; decision 0015(b) — see
  [docs/hardware/tbd-t-verdict.md](docs/hardware/tbd-t-verdict.md).
- **No heap, no stdio file I/O**: `malloc`/`free` are disabled by design
  (manifest decision), and `fopen`/`fread`/`fwrite`/`fclose` are
  unlinkable (syscall dependencies absent). Use `<bbc/mos.h>` instead
  (`osfile`/`osfind`/`osgbpb`). `getchar`/`fgets`/`fscanf`/`sscanf` work
  (console input via `__getchar`; no-EOF contract — see
  [docs/feature-table.md](docs/feature-table.md)).
- **Sideways RAM large transfers**: `bbc-sideways` is proven on the M5
  boundary surface with the small-transfer envelope; large transfers and
  `bbc_sd_copy` are out of the proven surface on DFS SRAM 1.04 (the W3/X2
  directory-state limitation; a ≥`&5000` workaround is recorded). Do not
  use for data-critical large transfers yet.
- **Language ROMs (`-mrom-lang`)**: the MOS JMPs straight into
  `bbc_rom_lang` — crt0 is bypassed (no `.data` copy, no `.bss` zero, no
  software-stack init); the entry must be self-contained. BeebCC builds
  the tooling and ships **no language**. An `-o FILE.rom` image without
  `-mrom-workspace` keeps the own-page layout → sideways RAM only (its
  writable sections fail in a read-only EEPROM/socket); the driver warns
  at build time.

## Documentation and repository map

| Document | Contents |
|---|---|
| [SPEC.md](SPEC.md) | Language/SDK specification. |
| [ABI.md](ABI.md) | ABI contract (register conventions, MOS bindings). |
| [docs/memory-guide.md](docs/memory-guide.md) | Memory maps + placement per profile. |
| [docs/design/self-relocation.md](docs/design/self-relocation.md) | Self-relocation (`-mrelocate`) design: load/exec split, copy stub, constraints. |
| [docs/feature-table.md](docs/feature-table.md) | What works, what's disabled by design, what's unlinkable. |
| [docs/lib-inventory.md](docs/lib-inventory.md) | Library/SDK inventory. |
| [docs/troubleshooting.md](docs/troubleshooting.md) | Common issues (incl. console input + RS423 capture). |
| [docs/wp3-language-rom-recipe.md](docs/wp3-language-rom-recipe.md) | Build a language ROM from C (bbc-rom convention). |
| [docs/m8-support-matrix.md](docs/m8-support-matrix.md) | Support matrix + qualification evidence. |
| [docs/progress.md](docs/progress.md) | Running engineering log (milestones, evidence, decisions index). |
| [PLAN.md](PLAN.md) | The engineering contract. |
| [AGENTS.md](AGENTS.md) | Delivery framework (roles, hard rules, workflow). |

## Licence

MIT — see [LICENCE](LICENCE). Third-party open-source reference files
(retained for offline ABI verification) live in
[toolchain/refs/](toolchain/refs/) with their own attribution + pinned
revisions (see `toolchain/refs/README.md`); toolchain pins:
[toolchain/pins.md](toolchain/pins.md).

## Repo conventions that matter

- Evidence-not-claims (PLAN §9): timeout/crash/missing = FAILED; skipped
  is not a pass; unavailable is not a pass; PARTIALs are recorded, never
  masked.
- Copyrighted material (manuals, ROMs, disc images) never enters version
  control — gitignored trees + the pre-commit hook enforce it.