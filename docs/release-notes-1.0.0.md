# BeebCC 1.0.0 release notes

> **Status 2026-12-22**: the `v1.0.0` tag was withdrawn 2026-12-21
> (owner: "not yet comfortable labelling it as 1.0") and **re-tagged at
> sign-off the same day** (activation). The release content, evidence,
> and gate results below stand. Version strings are merge-tracked since
> activation; the post-1.0.0 arc: `docs/release-notes-1.0.4.md`.

Release: **v1.0.0** (annotated tag on the release commit `4e89d79` —
re-tagged at sign-off 2026-12-21, see status above). Release gate:
`make release-check` VERDICT **PASS** (version/doctor/bootstrap/smoke/
manifest fast offline gate). Manifest: **381 tracked files**, sha256
(`tools/mkrelease.py`; `--check` re-verified on the release tree).
Suite verdict: `m3-suite-20261219-015406` — 29 legs, 24 PASS, 5 recorded
PARTIAL (m2-files, m2-exitbrk, m5-sideways, m5-adfs, m8-release), 0 FAIL,
integrity clean. See Known limitations + the m8-release disposition below.

BeebCC 1.0.0 — a C cross-compiler and SDK for the BBC Micro family:
Model B, Master 128, and the Acorn 6502 second processor (Tube).
Built on a pinned LLVM-MOS toolchain (clang 24.0.0git, llvm-mos
`a40207a3…` + SDK v23.4.0; `toolchain/pins.md`), freestanding C,
MOS bindings, DFS/ADFS disc output, and a reproducible offline Linux
install. MIT licensed (`LICENCE`).

## Support matrix (decision 0010)

| Profile | Label | Basis |
|---|---|---|
| `master128` (65C12 NMOS subset, MOS 3.20, DFS+ADFS, shadow/sideways) | **qualified** | owner hardware (M5, D10) |
| `tube-6502` (client 6502 on PiTube Direct; variants 6502/65C102/65C02-JIT) | **qualified** | owner hardware (M7) |
| `model-b` (NMOS 6502, MOS 1.20, DFS) | **experimental** | emulator-only (§12) — community hardware run is a post-release upgrade candidate |

Full matrix + surface scoping: `docs/m8-support-matrix.md`.

## Compatibility claim basis (decision 0009)

The ABI freeze (decision 0004) + the known-unknowns ledger. The
binary-compatibility claim **excludes**: the page-one stack-budget
guarantee (SPEC §2:51); injection-verified interrupt behaviour
(pinned emulator has no IRQ/BRK injection surface); NAUG blanket
claims contradicted by measurement (ADR 0003 semantics govern);
large sideways transfers (`bbc_sd_copy` beyond the proven
small-transfer envelope — D7 finding, see below).

## Highlights

- **Language/ABI**: freestanding C99-core profile (C11 tested
  features), packed data layout, measured CC_MOS ABI (ABI.md, frozen).
- **Targets**: model-b + master128 flat profiles (sideways RAM,
  shadow screen, ADFS L output) + tube-6502 client (0006 memory
  model, OSBYTE &EA identity probe, host-forwarded MOS services).
- **Disc output**: DFS `.ssd` + ADFS `.adl`, format user-selectable
  independent of target (0007); `tools/beebdisc.py` standalone
  multi-file disc packaging with mmb_utils-compatible `.inf`
  sidecars + 32-bit addresses (0008).
- **Tooling**: driver with memory reports + link-time footprint
  enforcement; `tools/mkssd.py`/`mkadfs.py` builders with independent
  read-back; `make doctor|bootstrap|smoke|test|install|bench|
  release-check` (all wired; `release-check` = fast offline gate).
- **Verification**: 29-leg suite (`m3-suite-20261219-015406` — 24 PASS,
  5 recorded PARTIAL, 0 FAIL, integrity clean); `release-check` VERDICT
  PASS; 17 benchmark workloads (M6); byte-identity gates; owner-hardware
  runs (M5/M7/D10).
- **Install**: offline Linux x86-64, pinned toolchain prerequisite,
  clean-install leg green.

## Known limitations (ledger — decisions 0004/0009/0010)

- `strncat` omits the NUL when strlen(src) ≥ n (pinned llvm-mos libc
  defect; target-only; ACCEPT+RECORD).
- Atomics: backend UNAVAILABLE (legalize crash) — not a pass.
- stdio file I/O (fopen/…): UNLINKABLE (syscall deps absent); MOS
  file bindings available separately (`lib/src/bbc-lib.c`).
- Console input: blocking, no-EOF contract (no end-of-input on a
  blocking console); 0x00 delivers 0, not EOF (rt-in, on-target).
- Sideways RAM: W3/X2 boundary sub-checks fail on DFS SRAM 1.04
  (proven ROM-inherent; ≥&5000 + small-transfer workaround); large
  transfers out-of-proven-surface (D7 — do not use for data-critical
  transfers pending owner hardware test).
- Suite PARTIAL legs (5): four reference-divergence / emulator-capability
  gaps (m2-files, m2-exitbrk, m5-sideways, m5-adfs — dispositions +
  wording in `docs/m8-partial-dispositions.md`) + **m8-release** (0 checks
  failed; its manifest checks C/D/E are `git ls-files`-based and the suite
  runs runners in a git-less snapshot, so they are UNAVAILABLE there by
  design — the manifest tool is verified standalone 11/11 and via
  `tools/mkrelease.py --check` on the release tree at the RC pass).
- Cycle-accurate Tube measurement: UNAVAILABLE (emulator limitation;
  wall-clock refs recorded, M7).

## Migration

N/A — first release.

## Reproduction + bug reports

README quick start; `make release-check` (fast offline gate) +
`sh tests/m3/run-m3-suite.sh --all` (full suite, D6 clean window);
§9 record fields (source revision, toolchain versions, manifest, ROM
hashes, flags, emulator version, seed, expected/observed, limit) +
`docs/troubleshooting.md` for the minimum bug-report information.