# tests/host/ — host-oracle harness (M3 design decision 5)

Permanent home of the **runtime-core host-harness pattern**: compile
target fixtures with HOST gcc, run them on the host, compare against
independent expected values — catching fixture bugs BEFORE the target
run. This discipline caught **6 fixture bugs in runtime-core** (M2 log,
2026-12-16/17) before any beebjit run; M3 makes it permanent.

## Layout

- `harness.sh` — library (sourced): `ho_case_text` (stdout KEY=VALUE
  diff) and `ho_case_bytes` (byte-exact cmp; console stubbed via fputc,
  fixture `#include`d into `fixtures/harness-stub.c` — the runtime-core
  pattern).
- `run-host-oracles.sh` — runner; writes `artifacts/host/host-oracle-
  summary[-N].txt` (fresh names, `HOST_ORACLE_EV` override for dev runs).
  Verdict line: `HOST ORACLE VERDICT: PASS/FAIL — ...` (the M3 suite
  extracts it like every other runner's `RUNNER VERDICT:` line).
- `fixtures/` — M3-1 fixtures (proof-of-pattern, 3 cases):
  1. `enum-ladder.c` (language) — mirrors `tests/m2/enumlayout.c`
     E1-E5/E9 exactly; compiled with `-fshort-enums` (the mos target's
     default rule). Host gcc 16.2.1 **calibrated 2026-12-17**: ladder
     1/1/1/2/2/4 identical to the target-measured ladder; signedness
     round-trips (-1, 255) identical.
  2. `packed-layout.c` (abi) — mirrors `tests/m2/layout.c` P07/P09 +
     `enumlayout.c` E06 structs. Two independent computations of the
     align-1 rule: hand arithmetic vs gcc `__attribute__((packed))`;
     `CONSISTENT=1` pins their agreement. Host NATIVE alignment is an
     invalid subset (never asserted).
  3. `oswrch-stub-demo.c` + `harness-stub.c` (infra) — the oswrch-stub
     + `#include` pattern, byte-exact. Extension point for M3-2/3.

## Valid / invalid oracle subsets (from tests/m2/host-oracle.c experience)

VALID on host (asserted): fixed-width arithmetic, C99 div/rem rules,
shift values, conversion round-trips, hand-computed sums/offsets, enum
sizes under `-fshort-enums`, gcc-packed align-1 rule.

INVALID on host (recorded, never asserted): `sizeof(int/long/size_t/
void*)` — host LP64 vs target 16-bit; plain-char signedness — host
signed vs target unsigned (`-fno-signed-char`); NATIVE struct/union/
bitfield alignment — host aligns, target is packed.

## Extension path (M3-2/3)

- rt-* runtime fixtures: stubbed console + **glibc comparison where the
  routine is standard** (mem*/str*/printf widths) — the exact recipe
  that caught the runtime-core bugs; keep the failing case when the
  TARGET deviates (e.g. the strncat NUL deviation is target-only; host
  glibc passes — recorded, not "fixed").
- Every host-checkable fixture runs BEFORE its target run (banked
  pitfall 5).
- Divergences between host gcc and the target toolchain are FINDINGS to
  record (ADR 0003: measurement beats assumption), never silently
  re-baselined.

## Run

Standalone: `sh tests/host/run-host-oracles.sh` (dev: set
`HOST_ORACLE_EV=/tmp/...` to keep the real tree untouched).
In-suite: the M3 suite runs it from a snapshot (`host-oracles` leg).