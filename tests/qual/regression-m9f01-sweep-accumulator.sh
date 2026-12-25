#!/bin/sh
# REG-M9F01-SWEEP-LOSS — M9-F01 regression (CRITICAL, M9 corrective
# Phase 1): the exhaustive sweep checksum must verify EVERY result.
#
# Finding (audit M9-F01): tests/qual/fixtures/sweep-pairs.c folds the
# per-row result stream into 32-bit shift-1 registers
# (b = (b << 1) + r mod 2^32). A result r at position y contributes
# r * 2^(255-y) mod 2^32 — that term is EXACTLY ZERO whenever
# 255-y >= 32 (y <= 223) for 16-bit results, so 224 of 256 results per
# row are invisible to the row hash. Audit repro: adding
# `if (y < 224u) r_add += 1u;` corrupts 57,344 of 65,536 additions and
# the pipeline still reported SWEEP-DIAG: MATCH / SWEEPS VERDICT: PASS.
# sweep-oracle.py mirrors the SAME lossy spec, so the "independent"
# expected side shares the defect — it cannot detect the corruption.
#
# First-principles expectation (plan §5 M9.3: "Retain enough data to
# reveal swapped rows or compensating errors" — every result must
# contribute to verification):
#   L1  a sweep program whose accumulated results are corrupted inside
#       the dead window MUST be DETECTED (runner verdict FAIL).
#   L2  the correct program MUST pass (verdict PASS).
#
# Fails against c6a0dcf by design (L1: the corrupted program PASSES
# there). Do NOT wire into the routine M3 suite yet; intended Phase-3
# wiring: harness-integrity leg once the accumulator/oracle fix lands.
# Runtime ~3 min (two full run-sweeps.sh matrix runs).
# Usage: regression-m9f01-sweep-accumulator.sh [L1|L2]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
VENV="$ROOT/build/qual-venv/bin/python"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
ONLY="${1:-ALL}"

[ -x "$VENV" ] && [ -x "$NM" ] || {
    echo "REG-M9F01: UNAVAILABLE (need build/qual-venv + build/toolchain)" >&2
    exit 3; }
"$VENV" -c 'import py65' 2>/dev/null || {
    echo "REG-M9F01: UNAVAILABLE (py65 not importable)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f01"
mkdir -p "$W/tree/build" || exit 2
# disposable tree = working-tree contents of TRACKED files (never the
# committed tree itself; committed fixtures are never modified)
git -C "$ROOT" ls-files -z | tar --null -T - -cf - | tar -x -C "$W/tree" || exit 2
ln -s "$ROOT/build/qual-venv" "$W/tree/build/qual-venv"
ln -s "$ROOT/build/toolchain" "$W/tree/build/toolchain"
PAIRS="$W/tree/tests/qual/fixtures/sweep-pairs.c"
[ -f "$PAIRS" ] || { echo "REG-M9F01: fixture missing in archive" >&2; exit 2; }
cp "$PAIRS" "$W/sweep-pairs.clean.c" || exit 2

inject() {  # audit corruption on the DISPOSABLE copy
    python3 - "$PAIRS" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
anchor = "            uint32_t r_add = (uint32_t)(int)((uint8_t)x + (uint8_t)y);\n"
assert src.count(anchor) == 1, "anchor not found"
open(p, "w").write(src.replace(
    anchor,
    anchor + "            if (y < 224u) r_add += 1u;"
             " /* REGRESSION M9-F01 corruption */\n"))
PYEOF
}

PASSN=0; FAILN=0
res() { # res <name> <expect-rc> <actual-rc> <verdict-grep> <log>
    if [ "$2" = "$3" ] && grep -q "$4" "$5"; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s (rc=%s)\n' "$1" "$3"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected %s, verdict-grep "%s" missing) — see %s\n' \
            "$1" "$3" "$2" "$4" "$5"
    fi
}

run_sweeps() { # run_sweeps <tag>
    ( cd "$W/tree" && sh tests/qual/run-sweeps.sh \
        --ev "$W/ev-$1" --build "$W/build-$1" ) > "$W/sweeps-$1.log" 2>&1
    echo $?
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L1" ]; then
    inject
    rc=$(run_sweeps l1-corrupt)
    res "L1 corrupted sweep (dead-window r_add) must be DETECTED" 1 "$rc" \
        "SWEEPS VERDICT: FAIL" "$W/sweeps-l1-corrupt.log"
    cp "$W/sweep-pairs.clean.c" "$PAIRS"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L2" ]; then
    cp "$W/sweep-pairs.clean.c" "$PAIRS"
    rc=$(run_sweeps l2-clean)
    res "L2 correct sweep must PASS" 0 "$rc" \
        "SWEEPS VERDICT: PASS" "$W/sweeps-l2-clean.log"
fi

echo "REG-M9F01-SWEEP-LOSS: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0