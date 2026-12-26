#!/bin/sh
# REG-M9FQA1FQA2 — pins the F-QA1/F-QA2 fixes (QA findings on the
# M9 acceptance candidate, 29c1d18):
#   F-QA1: run-random.sh's replay-command.txt recorded a bare
#          `--replay-of` line; in scale mode (--count/--seed) the
#          recorded command defaulted to pilot and REJECTed against
#          the scale evidence (seed/corpus/fixture mismatch).
#          Fix: record the full original argv; replay mode writes
#          no record of its own.
#   F-QA2: summarize-eval.py hardcoded `programs=1` in the evidence
#          header regardless of batch programs compiled.
#          Fix: programs = manifest batch_count x configs.
# Battery: P1 scale recorded-command as-is -> IDENTICAL; P2 programs
# line exact; N1 bare-form replay against scale evidence -> REJECT.
# Fails against 01c3315 (pre-fix) by design.
# Exit: 0 = expectations met, 1 = regression violated, 3 = unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
[ -x "$ROOT/build/qual-venv/bin/python" ] && [ -x "$ROOT/build/toolchain/llvm-mos/bin/llvm-nm" ] || {
    echo "REG-FQA: UNAVAILABLE (toolchain missing)" >&2; exit 3; }
W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-fqa"
mkdir -p "$W" || exit 2
PASSN=0; FAILN=0

# P1: scale run; recorded command must carry count+seed and, executed
# as-is (ev/build redirected), must yield IDENTICAL.
sh tests/qual/run-random.sh --count 100 --seed 20261226 \
    --ev "$W/ev" --build "$W/build" > "$W/scale.log" 2>&1; rc=$?
EV=$(ls -dt "$W/ev"/*/ 2>/dev/null | head -1)
if [ "$rc" = 0 ] && [ -n "$EV" ] && \
   grep -q -- "'--count' '100'" "$EV/replay-command.txt" && \
   grep -q -- "'--seed' '20261226'" "$EV/replay-command.txt"; then
    PASSN=$((PASSN+1)); echo "PASS: P1 recorded command carries full argv"
else
    FAILN=$((FAILN+1)); echo "FAIL: P1 recorded command rc=$rc or argv missing: $(cat $EV/replay-command.txt 2>/dev/null)"
fi
python3 - "$EV/replay-command.txt" "$W/ev" "$W/ev-replay" "$W/build" "$W/build-replay" "$W/replay-as-is.sh" <<'PYEOF'
import shlex, sys
src, ev, evr, b, br, dst = sys.argv[1:7]
argv = shlex.split(open(src).read())
argv = [evr if a == ev else br if a == b else a for a in argv]
with open(dst, "w") as fh:
    fh.write(" ".join(shlex.quote(a) for a in argv) + "\n")
PYEOF
sh "$W/replay-as-is.sh" > "$W/replay-as-is.log" 2>&1; rc=$?
if [ "$rc" = 0 ] && grep -q "REPLAY: IDENTICAL" "$W/replay-as-is.log"; then
    PASSN=$((PASSN+1)); echo "PASS: P1 recorded command as-is -> IDENTICAL (rc=0)"
else
    FAILN=$((FAILN+1)); echo "FAIL: P1 as-is replay rc=$rc"; tail -2 "$W/replay-as-is.log" | sed 's/^/  /'
fi
# replay run must not write its own replay-command.txt (guard)
if [ ! -e "$(ls -dt "$W/ev-replay"/*/ 2>/dev/null | head -1)replay-command.txt" ]; then
    PASSN=$((PASSN+1)); echo "PASS: P1 replay run writes no replay-command.txt"
else
    FAILN=$((FAILN+1)); echo "FAIL: P1 replay run wrote a self-referential record"
fi

# P2: programs line derived from manifest batch_count x configs
# (pilot-scale: 1 batch x 2 configs = 2; hardcoded 1 is the defect).
if grep -q "# unique: programs=2 " "$W/scale.log"; then
    PASSN=$((PASSN+1)); echo "PASS: P2 programs=2 (batch_count 1 x configs 2)"
else
    FAILN=$((FAILN+1)); echo "FAIL: P2 programs line wrong: $(grep '# unique:' $W/scale.log)"
fi

# N1: the old bare form against scale evidence must REJECT (detector
# for F-QA1): a bare --replay-of defaults to pilot and the manifest
# scope check rejects seed/corpus/fixture mismatch.
sh tests/qual/run-random.sh --ev "$W/ev-bare" --build "$W/build-bare" \
    --replay-of "$EV" > "$W/bare.log" 2>&1; rc=$?
if [ "$rc" != 0 ] && grep -qiE "MANIFEST-(SEED|CORPUS|FIXTURE)|REJECT" "$W/bare.log"; then
    PASSN=$((PASSN+1)); echo "PASS: N1 bare-form replay REJECTed (rc=$rc)"
else
    FAILN=$((FAILN+1)); echo "FAIL: N1 bare-form replay rc=$rc (expected nonzero + manifest rejection)"; tail -2 "$W/bare.log" | sed 's/^/  /'
fi
# P3 (L-2): space-containing paths must round-trip through the
# recorded command (POSIX single-quoting of argv).
sh tests/qual/run-qual.sh --ev "$W/ev space" --build "$W/build" > "$W/space.log" 2>&1; rc=$?
EVS=$(ls -dt "$W/ev space"/*/ 2>/dev/null | head -1)
if [ "$rc" = 0 ] && [ -n "$EVS" ]; then
    python3 - "$EVS/replay-command.txt" "$W/ev space" "$W/ev-space-replay" "$W/build" "$W/build-space-replay" "$W/space-replay.sh" <<'PYEOF'
import shlex, sys
src, ev, evr, b, br, dst = sys.argv[1:7]
argv = shlex.split(open(src).read())
argv = [evr if a == ev else br if a == b else a for a in argv]
with open(dst, "w") as fh:
    fh.write(" ".join(shlex.quote(a) for a in argv) + "\n")
PYEOF
    sh "$W/space-replay.sh" > "$W/space-replay.log" 2>&1; rc=$?
    if [ "$rc" = 0 ] && grep -q "REPLAY: IDENTICAL" "$W/space-replay.log"; then
        PASSN=$((PASSN+1)); echo "PASS: P3 space-containing path round-trips (as-is IDENTICAL)"
    else
        FAILN=$((FAILN+1)); echo "FAIL: P3 space-path replay rc=$rc"; tail -2 "$W/space-replay.log" | sed 's/^/  /'
    fi
else
    FAILN=$((FAILN+1)); echo "FAIL: P3 space-path run rc=$rc"
fi
echo "REG-M9FQA1FQA2-RECORDED-EVIDENCE: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0
