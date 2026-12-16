# 0002 — Target manifest format and `<bbc/mos.h>` placement

Status: **Accepted** (2026-12-16, director; input from the M1 implementer
report — deliverables 1/3 + open question Q1).

## Context

PLAN §2 requires per-target metadata (machine, CPU, MOS, ROMs, filing
system, display, loader, execution entry, addresses, zp, stack, exclusions)
that a linker script cannot express. PLAN §5.1 requires the model-b manifest
fixed **before** startup is written. The pinned llvm-mos-sdk v23.4.0
(`327de902…`) has **no manifest mechanism** — platform configuration is
CMakeLists.txt + clang.cfg + link.ld only (verified against the pinned clone
during the M1 dispatch). Q1: should `<bbc/mos.h>` live in a repo `include/`
tree (requires a `toolchain/bootstrap.sh` change) or stay platform-owned?

## Decision

1. **BeebCC-specific manifest**: `targets/model-b/manifest.txt` — KEY=VALUE +
   comments, one file per profile. It is the target-contract layer **above**
   the SDK's native machinery, which remains the wiring/build path (bootstrap
   copies the platform into the clone; link.ld enforces the memory map at
   link time). Manifest↔platform drift is a test failure:
   `tests/m1/check-manifest.sh` cross-checks the manifest against link.ld
   (ORIGIN/LENGTH/`__rc0`/ASSERT/zp-empty/TRIM(ram)), stack.S (size/section)
   and clang.cfg (`-mlto-zp=0`, `-Wl,-u`). Format chosen for
   machine-parseability (future driver), diff-ability, and grep-checkability.
2. **`<bbc/mos.h>` is platform-owned until the driver milestone**:
   `targets/platform/bbc/include/bbc/mos.h`, installed via the SDK-native
   `install()` rules (→ `mos-platform/bbc/include/bbc/`, already on `-isystem`
   via mos-bbc.cfg; mirrors the cpm65 `cpm.h` pattern). Wiring a repo
   `include/` tree requires bootstrap.sh edits + duplicated install paths —
   no benefit until non-MOS SDK headers accumulate. **Revisit trigger:** the
   driver milestone (or the first header that is not a MOS binding).

## Rejected alternatives

- **SDK-native manifest**: does not exist in the pinned SDK (verified);
  forking the SDK to add one violates the pinning policy (0001).
- **Repo `include/` tree now**: bootstrap change + path duplication for a
  single header; deferred by Decision 2.
- **Manifest embedded in link.ld comments**: not machine-parseable; drift
  would be untestable.

## Consequences

- The future BeebCC driver consumes manifests (option validation, profile
  selection); per-mode profiles (e.g. MODE 2) get their own manifest files.
- `check-manifest.sh` is the acceptance gate for manifest↔platform
  consistency (wired into `tests/m1/run-m1.sh`).
- Header location may move to a repo `include/` tree at the driver milestone
  if justified; until then `<bbc/mos.h>` resolves via the platform install
  path (PLAN §5's `#include <bbc/mos.h>` compiles verbatim — proven).