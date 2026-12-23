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
- `fixtures/` — M3-1 fixtures (proof-of-pattern, 3 cases) + M3-2 rt-*
  runtime extensions (3 cases, wired READ-ONLY):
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
  4. `rt-mem` (runtime, M3-2) — `host-rtmem-stub.c` #includes the
     ACTUAL `tests/m2/rt-mem.c` (wired READ-ONLY — no mirror drift
     possible). glibc supplies mem*; the fixture's hand-written oracle
     loops stay independent. Valid subset: fixed-width arithmetic +
     unsigned-char ordering (the fixture asserts neither sizeof,
     alignment, nor plain-char signedness). Expected: all-pass stream
     `MEMSET/MEMCPY/MEMMOV/MEMCMP/MEMCHR-OK ... MEMDONE f=0000`,
     byte-exact, no trailing newline. This is the runtime-core
     discipline that caught 6 fixture bugs pre-target in M2, made
     permanent.
  5. `rt-str` (runtime, M3-2) — `host-rtstr-stub.c` #includes the
     ACTUAL `tests/m2/rt-str.c`. **Audit-3 fix (BEEBCC-Audit-1.0.4
     finding 3; decision record: header of `lib/src/bbc-strings.c`)**:
     the three pinned-libc deviations (strncat missing NUL when
     strlen(src) >= n, strrchr skipping the terminator, strstr empty
     needle) are FIXED on target via the lib/src/bbc-strings.c
     overrides + -Wl,--wrap=strstr; the old STRNCAT-DEV recorded
     finding (ADR 0003 split) is retired — the conformant result is
     REQUIRED on both sides. Host glibc is conformant natively, so
     this oracle pins the conformant stream; the target legs assert
     the same stream against the linked overrides. Expected:
     all-groups-OK stream incl. `STRNCAT-OK`, `AUD3-OK`,
     `STRDONE f=0000 d=0000`, byte-exact.
  6. `rt-fmt` (runtime, M3-2) — `host-rtfmt-stub.c` #includes the
     ACTUAL `tests/m2/rt-fmt.c` + `lib/src/bbc-lib.c` (utoa/itoa — the
     very sources the target image links). Fixed-width 32-bit
     arithmetic: VALID on host (the fixture tests the 32-bit lib/
     domain, not the target's 16-bit int; it never asserts int width).
     The fixture's embedded expected strings are the hand-verified
     constants (fixture header + runner IV note). Expected:
     `FMT-OK` stream, byte-exact.
  7. `fmtx` (lib/, review wave 3) — `host-fmtx-stub.c` (single
     self-contained file, passed as both stub and fixture) #includes the
     ACTUAL `lib/src/bbc-lib.c` (division-free utoa/itoa) and
     cross-checks it against an INDEPENDENT reference (host-native 64-bit
     division): bases 2..36 x boundaries + deterministic LCG fuzz,
     itoa boundaries incl. INT32_MIN + fuzz, invalid-base contract
     (return 0, write nothing), length/NUL contract. Expected:
     `FMTX-OK`, byte-exact.
  Deferred candidates (recorded, NOT wired this cycle):
  - `rt-printf` D matrix — the D1 literals ARE host-computable, but the
    fixture's printf route differs host-vs-target (host: glibc printf
    → stdout directly; target: printf.cc.obj + stdio-minimal →
    __putchar → oswrch), so the oracle would pin glibc literals rather
    than the target's printf route. Revisit in M3-3 with a route note.
  - `rt-wide` — 64-bit vectors use explicit uint64_t (host-valid), but
    the 64-bit division helpers are a measured cost driver; target leg
    VI already carries the host-oracle recomputation (24 tokens).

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
  TARGET deviates (the strncat NUL deviation was such a case — fixed
  on target since the audit-3 work package via lib/src/bbc-strings.c,
  decision record in its header; the conformant stream is now REQUIRED
  on both sides). WIRED in M3-2: rt-mem, rt-str,
  rt-fmt (per-fixture status above; rt-printf/rt-wide deferred with
  reasons recorded).
- Every host-checkable fixture runs BEFORE its target run (banked
  pitfall 5).
- Divergences between host gcc and the target toolchain are FINDINGS to
  record (ADR 0003: measurement beats assumption), never silently
  re-baselined.

## Run

Standalone: `sh tests/host/run-host-oracles.sh` (dev: set
`HOST_ORACLE_EV=/tmp/...` to keep the real tree untouched).
In-suite: the M3 suite runs it from a snapshot (`host-oracles` leg).