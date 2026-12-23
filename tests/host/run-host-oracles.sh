#!/bin/sh
# tests/host/run-host-oracles.sh — BeebCC M3 host-oracle runner (M3-1).
#
# Runs the tests/host/ fixtures through harness.sh and writes a summary
# with the same verdict-line convention the per-milestone runners use
# (the M3 suite extracts it uniformly). Evidence: artifacts/host/ with
# fresh names (never overwrites an existing summary).
#
# Env: HOST_ORACLE_EV overrides the evidence dir (dev runs: /tmp; the M3
#      suite runs this from a snapshot where the default is disposable).
#
# Verdict classes: PASS / FAIL. Host-oracle results validate the ORACLE
# side of the target legs (expected-value tables); they do NOT replace
# the target measurement (run-m2.sh section B, run-m2-enum.sh).
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 1
EV="${HOST_ORACLE_EV:-$ROOT/artifacts/host}"
mkdir -p "$EV" || exit 1

SUM="$EV/host-oracle-summary.txt"
sn=1
while [ -e "$SUM" ]; do
    sn=$((sn + 1))
    SUM="$EV/host-oracle-summary-$sn.txt"
done

HO_LOG="$EV/host-oracle-console.log"
HO_WORK="$EV/work"
mkdir -p "$HO_WORK" || exit 1

. "$ROOT/tests/host/harness.sh"

: > "$HO_LOG"
{
    echo "# M3 host-oracle summary — $(date -u +%FT%TZ)"
    echo "# host compiler: $("$HO_CC" --version 2>/dev/null | head -1)"
    echo "# pattern: runtime-core host harness (gcc + stubbed console + #included"
    echo "#   fixtures; caught 6 fixture bugs pre-target in M2). Valid/invalid"
    echo "#   oracle subsets documented in harness.sh + README.md."
    echo "# valid subset: fixed-width arithmetic, C99 div/rem, -fshort-enums size"
    echo "#   rule (gcc calibrated to target ladder), gcc-packed align-1 rule."
    echo "# invalid on host (NOT asserted): LP64 sizeof, char signedness, native"
    echo "#   alignment — target legs measure those on-target."
} >> "$HO_LOG"

fail=0

# 1. enum ladder (language) — mirrors tests/m2/enumlayout.c E1-E5/E9.
ho_case_text enum-ladder \
    "$ROOT/tests/host/fixtures/enum-ladder.c" \
    "$ROOT/tests/host/fixtures/enum-ladder.expected" \
    -fshort-enums || fail=1

# 2. packed-layout expected-value table (abi) — mirrors layout.c P07/P09 +
#    enumlayout.c E06; hand arithmetic vs gcc __attribute__((packed)).
ho_case_text packed-layout \
    "$ROOT/tests/host/fixtures/packed-layout.c" \
    "$ROOT/tests/host/fixtures/packed-layout.expected" \
    -fshort-enums || fail=1

# 3. oswrch-stub console (infra) — the runtime-core #include pattern,
#    byte-exact cmp. M3-2/3 extend to rt-* runtime fixtures.
ho_case_bytes oswrch-stub \
    "$ROOT/tests/host/fixtures/harness-stub.c" \
    "$ROOT/tests/host/fixtures/oswrch-stub-demo.c" \
    "$ROOT/tests/host/fixtures/oswrch-stub.expected" || fail=1

# 4. rt-mem oracle (runtime) — the ACTUAL tests/m2/rt-mem.c wired
#    READ-ONLY via host-rtmem-stub.c (oswrch stub + glibc mem*; the
#    runtime-core pattern that caught 6 fixture bugs pre-target, made
#    permanent). All-pass stream pinned byte-exactly (no trailing NL).
ho_case_bytes rt-mem \
    "$ROOT/tests/host/fixtures/host-rtmem-stub.c" \
    "$ROOT/tests/m2/rt-mem.c" \
    "$ROOT/tests/host/fixtures/rt-mem.expected" \
    -I "$ROOT/targets/platform/bbc/include" || fail=1

# 5. rt-str oracle (runtime) — the ACTUAL tests/m2/rt-str.c wired
#    READ-ONLY. AUDIT-3 FIX (BEEBCC-Audit-1.0.4 finding 3; decision
#    record: header of lib/src/bbc-strings.c):
#    the three pinned-libc deviations (strncat NUL, strrchr terminator,
#    strstr empty needle) are fixed on target via lib/src/bbc-strings.c
#    + -Wl,--wrap=strstr; STRNCAT-DEV is retired. Host glibc is
#    conformant natively — the oracle pins the conformant stream
#    (STRNCAT-OK + the AUD3 three-bit fixture) that BOTH sides now
#    assert (target: linked overrides; host: glibc).
ho_case_bytes rt-str \
    "$ROOT/tests/host/fixtures/host-rtstr-stub.c" \
    "$ROOT/tests/m2/rt-str.c" \
    "$ROOT/tests/host/fixtures/rt-str.expected" \
    -I "$ROOT/targets/platform/bbc/include" || fail=1

# 6. rt-fmt oracle (runtime) — the ACTUAL tests/m2/rt-fmt.c + lib/src/
#    bbc-lib.c (utoa/itoa — the sources the target image links) wired
#    READ-ONLY. Fixed-width 32-bit arithmetic: valid on host. The
#    fixture's embedded expected strings are the hand-verified constants.
ho_case_bytes rt-fmt \
    "$ROOT/tests/host/fixtures/host-rtfmt-stub.c" \
    "$ROOT/tests/m2/rt-fmt.c" \
    "$ROOT/tests/host/fixtures/rt-fmt.expected" \
    -I "$ROOT/targets/platform/bbc/include" -I "$ROOT/lib/include" || fail=1

# 7. fmtx oracle (lib/, review wave 3) — exhaustive cross-check of the
#    ACTUAL lib/src/bbc-lib.c (division-free utoa/itoa) vs an independent
#    reference (host-native 64-bit division): bases 2..36 x boundaries +
#    deterministic LCG fuzz + invalid-base contract. Single self-contained
#    file: the stub is passed as both STUB and FIXTURE (the fixture arg
#    only locates the include dir).
ho_case_bytes fmtx \
    "$ROOT/tests/host/fixtures/host-fmtx-stub.c" \
    "$ROOT/tests/host/fixtures/host-fmtx-stub.c" \
    "$ROOT/tests/host/fixtures/fmtx.expected" \
    -I "$ROOT/lib/include" || fail=1

total=$((HO_PASS + HO_FAIL))
{
    echo ""
    echo "# cases: $total (PASS=$HO_PASS FAIL=$HO_FAIL)"
    if [ "$fail" -eq 0 ]; then
        echo "HOST ORACLE VERDICT: PASS — $HO_PASS/$total host oracles match expected (enum ladder -fshort-enums; packed-layout hand-arithmetic == gcc-packed; oswrch-stub console byte-exact; rt-mem/rt-str/rt-fmt fixtures wired read-only, byte-exact; fmtx utoa/itoa exhaustive cross-check vs independent reference; strncat/strrchr/strstr conformant on both sides since the audit-3 fix — target links lib/src/bbc-strings.c overrides, decision record in its header)."
    else
        echo "HOST ORACLE VERDICT: FAIL — see HOST-CASE lines above."
    fi
} >> "$HO_LOG"

# Summary = the console (single small file; the suite reads it directly).
cp "$HO_LOG" "$SUM"
echo "host-oracle summary: $SUM"
echo "console:             $HO_LOG"
exit "$fail"