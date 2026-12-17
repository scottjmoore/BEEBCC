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

total=$((HO_PASS + HO_FAIL))
{
    echo ""
    echo "# cases: $total (PASS=$HO_PASS FAIL=$HO_FAIL)"
    if [ "$fail" -eq 0 ]; then
        echo "HOST ORACLE VERDICT: PASS — $HO_PASS/$total host oracles match expected (enum ladder -fshort-enums; packed-layout hand-arithmetic == gcc-packed; oswrch-stub console byte-exact)."
    else
        echo "HOST ORACLE VERDICT: FAIL — see HOST-CASE lines above."
    fi
} >> "$HO_LOG"

# Summary = the console (single small file; the suite reads it directly).
cp "$HO_LOG" "$SUM"
echo "host-oracle summary: $SUM"
echo "console:             $HO_LOG"
exit "$fail"