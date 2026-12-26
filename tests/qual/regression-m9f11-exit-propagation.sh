#!/bin/sh
# REG-M9F11-EXITPROPAGATION — M9-F11 regression (HIGH, external audit):
# captured comparator exit statuses must be enforced.
#
# Finding (audit, reproduced at da3ce79 / v1.0.38): run-corpus600.sh
# (~line 254) and run-random.sh (~line 381) captured the frame
# comparator exit status in frc and never used it. Replacing the main
# compare-eval.py invocation with exit 127 made both configurations
# fail the required comparison, yet the random pilot returned
# PASS 200/200 exit 0 (obs-eval re-derived per-case verdicts from the
# same frame and overwrote the failure).
#
# Fix (v1.0.41): any nonzero frc writes a FRAME-CMP-FAIL build record
# and skips obs-eval for that configuration (FAIL > PASS precedence).
# Systematic audit of all qualification runners found no other
# captured-but-unused comparator/adapter status: run-optlevels.sh
# enforces frc, run-sweeps.sh enforces urc/trc via FAILS, the other
# runners gate on obs-eval + summarize exits (all propagated).
#
# Battery: P1 clean pilot PASS + N1-N5 stubbed compare-eval exits
# 1/2/3/126/127 each FAIL with FRAME-CMP-FAIL. Fails against da3ce79
# by design (stub exits still PASS there).
# Usage: regression-m9f11-exit-propagation.sh
# Exit: 0 = expectations met, 1 = regression violated, 3 = unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
[ -x "$ROOT/build/qual-venv/bin/python" ] && [ -x "$ROOT/build/toolchain/llvm-mos/bin/llvm-nm" ] || {
    echo "REG-M9F11: UNAVAILABLE (toolchain missing)" >&2; exit 3; }
W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f11"
mkdir -p "$W/tree/build" || exit 2
git -C "$ROOT" ls-files -z | tar --null -T - -cf - | tar -x -C "$W/tree" || exit 2
# uncommitted candidate files (git ls-files misses them)
cp "$ROOT"/tests/qual/evidence-validate.py "$ROOT"/tests/qual/summarize-eval.py \
   "$ROOT"/tests/qual/summarize.py "$ROOT"/tests/qual/replay-validate.py \
   "$ROOT"/tests/qual/gen-run-manifest.py "$ROOT"/tests/qual/obs-eval.py \
   "$ROOT"/tests/qual/pilot-plan.json "$ROOT"/tests/qual/replay-check.py \
   "$ROOT"/tests/qual/replay-check-eval.py "$ROOT"/tests/qual/run-random.sh \
   "$ROOT"/tests/qual/run-corpus600.sh "$W/tree/tests/qual/" 2>/dev/null || exit 2
ln -s "$ROOT/build/qual-venv" "$W/tree/build/qual-venv"
ln -s "$ROOT/build/toolchain" "$W/tree/build/toolchain"
PASSN=0; FAILN=0
run_pilot() { # $1 tag -> sets RC and LOG
    ( cd "$W/tree" && sh tests/qual/run-random.sh --ev "$W/ev-$1" --build "$W/build-$1" > "$W/$1.log" 2>&1 ); RC=$?; LOG="$W/$1.log"; }
# P1: clean positive control
run_pilot clean
if [ "$RC" = 0 ] && grep -q "VERDICT: PASS" "$LOG"; then
    PASSN=$((PASSN+1)); echo "PASS: P1 clean pilot PASS (rc=0)"
else FAILN=$((FAILN+1)); echo "FAIL: P1 clean pilot rc=$RC"; tail -3 "$LOG" | sed 's/^/  /'; fi
# N1-N5: stubbed comparator exits
for code in 1 2 3 126 127; do
    printf '#!/usr/bin/env python3\nimport sys\nsys.exit(%s)  # TAMPER F11 stub\n' "$code" > "$W/tree/tests/qual/compare-eval.py"
    run_pilot stub$code
    EVD=$(ls -dt "$W/ev-stub$code"/*/ 2>/dev/null | head -1)
    if [ "$RC" != 0 ] && grep -q "VERDICT: FAIL" "$LOG" && grep -q "FRAME-CMP-FAIL(rc=$code)" "$EVD/observations.jsonl" 2>/dev/null; then
        PASSN=$((PASSN+1)); echo "PASS: N$code comparator exit $code -> FAIL + FRAME-CMP-FAIL"
    else
        FAILN=$((FAILN+1)); echo "FAIL: N$code comparator exit $code not enforced (rc=$RC)"; tail -3 "$LOG" | sed 's/^/  /'
    fi
done
echo "REG-M9F11-EXITPROPAGATION: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0
