# BeebCC

A C cross-compiler and SDK for the BBC Micro family (MOS 6502), built on
pinned LLVM-MOS. The contract is [PLAN.md](PLAN.md); the running log is
[docs/progress.md](docs/progress.md).

## Status (2026-12-17)

M0-M5 CLOSED — architecture proof, first runnable Model B disc, language/ABI/SDK,
test consolidation, Model B preview (SDK install, DFS packaging, memory reports),
Master 128 (sideways RAM, shadow screen, ADFS disc output, demo — owner-verified
on real hardware, D10). M6 (Performance) in progress: bench/ foundation,
arithmetic and data-movement workloads green; graphics in flight.

## Quick start

```sh
# compile + package (disc image by extension; ADFS default for master128)
python3 driver/beebcc.py -mtarget=model-b -mmode=7 -O0 \
    examples/fileutil.c -o fileutil.ssd
python3 driver/beebcc.py -mtarget=master128 -mmode=2 -mshadow -O2 \
    examples/master128/demo.c -o demo.adl
```

Full driver surface: `driver/beebcc.py` docstring. Toolchain: pinned
LLVM-MOS under `build/toolchain/llvm-mos` (see `docs/decisions/` + pins
records). Environment checks: `tools/doctor.sh`; build entry points:
`Makefile`, `tools/install.sh`, `tools/bootstrap-emulators.sh`.

## Repository map

| Path | What |
|---|---|
| `PLAN.md` | The contract: milestones M0-M8, test strategy (§9), performance policy (§10) |
| `ABI.md`, `SPEC.md` | ABI and product spec |
| `docs/progress.md` | Running milestone log (start here for state) |
| `docs/m*-plan.md`, `docs/m*-acceptance-map.md` | Per-milestone plans + evidence maps |
| `docs/decisions/`, `docs/hardware/` | Decision records; hardware references + discrepancies |
| `driver/` | `beebcc.py` build interface |
| `targets/` | Target manifests (model-b, master128) |
| `lib/` | SDK libraries (incl. shadow screen, sideways RAM) |
| `examples/` | fileutil (MODE 7), sprite-demo (MODE 2), master128 demo |
| `tests/` | Milestone test trees; suite: `tests/m3/run-m3-suite.sh` (`--milestone m5-5` / `--legs` / `--all`) |
| `bench/` | M6 performance workloads + measurement protocol (`bench/README.md`) |
| `tools/` | mkssd/mkadfs disc builders, memory-report, streamcheck, doctor, githooks |
| `artifacts/`, `build/` | Local products (gitignored) |

## Rules that matter here

- Evidence-not-claims (PLAN §9): timeout/crash/missing = FAILED; skipped is
  not a pass; unavailable is not a pass; PARTIALs are recorded, never masked.
- Keep copyrighted material (manuals, ROMs, disc images) out of version
  control — `references/` is gitignored and a pre-commit hook blocks it
  (`git config core.hooksPath tools/githooks` to activate a fresh clone).
- Delivery framework: [AGENTS.md](AGENTS.md).

Licence: see [LICENCE](LICENCE).