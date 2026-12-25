#!/bin/sh
# BeebCC M9.1 — MACHINE route (evidence level E; SEPARATE from CPU results).
#
# One route through MOS on a configured BBC emulator (beebjit): the
# widths fixture is packaged as a DFS disc with the established !Boot
# chain (*BASIC / MODE 7 / *RUN WIDTHS), cold-booted headless, and the
# observed serial stream is checked for the exact frame AND normal
# return (BASIC prompt after the frame).
#
# HARD RULE 7: every referenced disc/ROM/image path is validated BEFORE
# launch — a missing disc must never be run as if it were evidence.
# Any missing prerequisite => explicit UNAVAILABLE (exit 3), never a
# pass, and the launch is skipped.
#
# These results are NEVER conflated with the CPU matrix (run-qual.sh,
# level C): separate evidence root (artifacts/qual-machine/<run>/),
# separate verdict line (MACHINE VERDICT:).
#
# M9-F02 (Fix-B, v1.0.28): the raw emulator capture goes through the
# SHARED execution contract (exec-validate.py capture mode via
# exec-validate-lib.sh — single source): capture exists + non-empty +
# the expected frame occurs exactly once. A BRK/illegal/truncated
# execution that loses the frame FAILS (MACHINE VERDICT: FAIL).
#
# Usage: run-machine.sh [--ev DIR]
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
EV_BASE="${1:-$ROOT/artifacts/qual-machine}"
if [ "${1-}" = "--ev" ]; then EV_BASE=$2; fi
[ -n "${QUAL_MACHINE_EV:-}" ] && EV_BASE=$QUAL_MACHINE_EV

BJJ_DIR="$ROOT/build/upstream/beebjit"
BJJ="$BJJ_DIR/beebjit"
ROM_BASIC="$BJJ_DIR/roms/basic.rom"
ROM_DFS="$BJJ_DIR/roms/DFS-0.9.rom"
FIXTURE="$ROOT/tests/qual/fixtures/widths.c"
DRIVER="$ROOT/driver/beebcc.py"
MKSSD="$ROOT/tools/mkssd.py"
M1CHECK="$ROOT/tools/m1check.py"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
OUT="$ROOT/build/qual-machine/$RUN_ID"
EV="$EV_BASE/$RUN_ID"
SUM="$EV/machine-summary.txt"

mkdir -p "$EV" "$OUT/img" || { echo "run-machine: cannot create $EV" >&2; exit 2; }
{
    echo "# BeebCC M9.1 MACHINE route — run $RUN_ID — $(date -u +%FT%TZ)"
    echo "# level E (emulator); SEPARATE from CPU results (run-qual.sh)"
} > "$SUM"

unavail() { echo "UNAVAILABLE: $1" >> "$SUM"; echo "MACHINE VERDICT: PARTIAL — UNAVAILABLE: $1 (outstanding qualification item, NOT a pass)" >> "$SUM"; cat "$SUM"; exit 3; }
fail()    { echo "FAIL: $1" >> "$SUM"; echo "MACHINE VERDICT: FAIL — $1" >> "$SUM"; cat "$SUM"; exit 1; }

# ---- hard-rule-7 pre-launch validation ---------------------------------------
[ -x "$BJJ" ] || unavail "beebjit not executable at $BJJ"
[ -s "$ROM_BASIC" ] || unavail "ROM missing/empty: $ROM_BASIC"
[ -s "$ROM_DFS" ] || unavail "ROM missing/empty: $ROM_DFS"
[ -f "$FIXTURE" ] || unavail "fixture missing: $FIXTURE"
[ -f "$DRIVER" ] || unavail "driver missing: $DRIVER"
[ -f "$MKSSD" ] || unavail "mkssd missing: $MKSSD"

# fingerprints (PLAN §9: engine + ROM fingerprints per run)
{
    echo "# engine: beebjit ($BJJ)"
    echo "# beebjit sha256: $(sha256sum "$BJJ" | cut -d' ' -f1)"
    echo "# rom basic.rom sha256: $(sha256sum "$ROM_BASIC" | cut -d' ' -f1)"
    echo "# rom DFS-0.9.rom sha256: $(sha256sum "$ROM_DFS" | cut -d' ' -f1)"
    echo "# revision: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
} >> "$SUM"

# ---- build + package (fresh dirs; disc read-back verified before launch) -----
NAME=WIDTHS   # DFS names: 7 chars max, uppercase
( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 -O0 \
    "$FIXTURE" -o "$OUT/img/widths.bin" ) > "$OUT/build.log" 2>&1 \
    || fail "driver build (see $OUT/build.log)"
[ -s "$OUT/img/widths.bin" ] || fail "empty image"

BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s' "$NAME")
SSD="$OUT/img/widths.ssd"
python3 "$MKSSD" build -o "$SSD" -t "BEEBCC M9.1" --boot "$BOOT" \
    "$NAME:0x1900:0x1900:$OUT/img/widths.bin" > "$OUT/mkssd.log" 2>&1 \
    || fail "mkssd build (see $OUT/mkssd.log)"
python3 "$MKSSD" read "$SSD" >> "$OUT/mkssd.log" 2>&1 \
    || fail "mkssd read-back (disc_ok discipline)"
[ -s "$SSD" ] || fail "empty disc"
echo "# disc: $SSD (built + read-back verified)" >> "$SUM"

# ---- recorded run (tools/m0run.sh — §9 discipline; cwd = beebjit dir so the
#      ROMs are found cwd-relative; ASLR bail-retry convention, run-neg.sh) ----
FRAME='Q117000000100!'
attempt=1
run=""
while :; do
    run="$EV/machine-bjj-$attempt"
    sh "$ROOT/tools/m0run.sh" "$run" 60 "$BJJ_DIR" -- \
        ./beebjit -headless -terminal -autoboot -disc0 "$SSD" \
        -cycles 20000000 >> "$SUM" 2>&1
    rc=$?
    if [ $rc -eq 0 ] || ! grep -q BAILING "$run/stderr.txt" 2>/dev/null \
            || [ $attempt -ge 2 ]; then
        break
    fi
    attempt=$((attempt + 1))
done
echo "# run rc=$rc (attempt $attempt)" >> "$SUM"
[ $rc -eq 0 ] || fail "beebjit exit $rc (see $run/meta.txt)"

# ---- F02 shared execution contract: capture evidence validation -------
if ! vout=$(exec_validate_capture "$run/stdout.txt" "$FRAME"); then
    fail "exec-validate capture ($vout)"
fi
echo "# exec-validate: $vout" >> "$SUM"

# ---- verification: exact frame once + normal return (prompt after frame) ----
python3 "$M1CHECK" "$run/stdout.txt" "$FRAME:1" >> "$SUM" 2>&1 \
    || fail "frame assertion (m1check)"
python3 - "$run/stdout.txt" "$FRAME" >> "$SUM" 2>&1 <<'PYEOF' || fail "return assertion"
import sys
cap = open(sys.argv[1], "rb").read()
frame = sys.argv[2].encode()
i = cap.find(frame)
if i < 0:
    print("FAIL: frame absent"); sys.exit(1)
tail = cap[i + len(frame):]
if b">" not in tail:
    print("FAIL: no BASIC prompt after frame — normal return NOT validated"); sys.exit(1)
print("PASS: frame at offset %d; BASIC prompt after frame (normal return)" % i)
sys.exit(0)
PYEOF

echo "MACHINE VERDICT: PASS — frame '$FRAME' observed exactly once; normal return validated (BASIC prompt after frame); evidence: $run" >> "$SUM"
cat "$SUM"
exit 0