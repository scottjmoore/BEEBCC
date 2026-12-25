#!/bin/sh
# BeebCC M9.3a-ii — optimisation-level matrix runner (STANDALONE).
#
# Plan §5 M9.3 / §10: "Start with the three baseline optimisation
# levels. Qualify -O1, -O3 and -Oz only after verifying support and
# semantics. BeebCC adds -fno-lto for ordinary -c object builds. Never
# count a silently overridden LTO setting as a separate configuration.
# Use the actual link route in records."
#
# Matrix: corpus150 (frozen 30 + widened 120; 149 executed cases) x
# {-O0, -O1, -O2, -O3, -Os, -Oz} x {explicit -flto, explicit -fno-lto}
# = 12 configurations, Model B MODE 7, py65 CPU adapter (level C).
# Per configuration:
#   * requested AND effective flags parsed from the driver's echoed
#     clang command line (obs-eval.effective_flags — single source);
#     requested != effective on the LTO setting = SILENT-OVERRIDE
#     diagnostic -> FAIL (never counted as a separate configuration).
#   * the ACTUAL link route recorded (the echoed clang link command).
#   * frame compared against the evaluator (compare-eval.py).
# Plus the -c ROUTE CHECK: compile corpus150.c with -c and NO explicit
# -fno-lto — the driver must auto-add -fno-lto (driver/beebcc.py
# ~L1711: compile-only without -fno-lto would emit IR); the echoed
# clang command must carry -fno-lto.
#
# Startup gates (fail-closed): target assertion, evaluator self-test.
# Negative controls (3, EVAL-DIAG, disposable copies): nibble flip,
# truncation, expected-side length.
#
# M9-F02 (Fix-B, v1.0.28): the adapter rc is captured IMMEDIATELY and
# the SHARED execution contract (exec-validate.py via
# exec-validate-lib.sh — single source) validates EVERY config:
# evidence exists+parses+schema, rc==0, status COMPLETE (all declared
# failure classes consumed), frame length. A BRK/illegal/step-limited/
# truncated execution FAILS the config even when its frame would
# compare equal — the Phase-1 audit repro (brk after the final output
# char -> OPTLEVELS VERDICT: PASS) is closed.
#
# Runner contract (§3.4): exit 0 PASS / 1 FAIL / 3 PARTIAL.
# Usage: run-optlevels.sh [--ev DIR] [--build DIR] [--steps N]
# Env overrides: QUAL_OPTLEVELS_EV, QUAL_OPTLEVELS_BUILD.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
FIXTURE="$QUAL/fixtures/corpus150.c"
CORPUS="$QUAL/corpus150.json"
EVALUATOR="$QUAL/evaluator.py"
ADAPTER="$QUAL/adapter-py65.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
MOS_CLANG="$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"
VENV="$ROOT/build/qual-venv/bin/python"
DRIVER="$ROOT/driver/beebcc.py"
LINKLD="$ROOT/targets/platform/bbc/link.ld"

EV_BASE="$ROOT/artifacts/qual-optlevels"
BUILD_BASE="$ROOT/build/qual-optlevels"
STEPS=500000

while [ $# -gt 0 ]; do
    case "$1" in
        --ev)    EV_BASE=$2; shift 2 ;;
        --build) BUILD_BASE=$2; shift 2 ;;
        --steps) STEPS=$2; shift 2 ;;
        *) echo "run-optlevels: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "${QUAL_OPTLEVELS_EV:-}" ] && EV_BASE=$QUAL_OPTLEVELS_EV
[ -n "${QUAL_OPTLEVELS_BUILD:-}" ] && BUILD_BASE=$QUAL_OPTLEVELS_BUILD

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
BUILD_RUN="$BUILD_BASE/$RUN_ID"
EV_RUN="$EV_BASE/$RUN_ID"

REV=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
DIRTY=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')

sha() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"; }

# effective-flag parser — single source: obs-eval.py (via importlib)
effflags() { # $1 build.log -> "opt lto"
    OBS_EVAL_PY="$QUAL/obs-eval.py" python3 - "$1" <<'PYEOF'
import importlib.util, os, sys
spec = importlib.util.spec_from_file_location(
    "obseval", os.environ["OBS_EVAL_PY"])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
opt, lto = m.effective_flags(sys.argv[1])
print(opt or "?", lto or "?")
PYEOF
}

# ---- preflight ----------------------------------------------------------------
UNAVAIL=""
[ -x "$VENV" ] || UNAVAIL="$UNAVAIL py65-venv($VENV)"
[ -x "$NM" ] || UNAVAIL="$UNAVAIL llvm-nm($NM)"
[ -x "$MOS_CLANG" ] || UNAVAIL="$UNAVAIL mos-bbc-clang($MOS_CLANG)"
[ -f "$DRIVER" ] || UNAVAIL="$UNAVAIL driver($DRIVER)"
[ -f "$FIXTURE" ] || UNAVAIL="$UNAVAIL fixture($FIXTURE)"
[ -f "$CORPUS" ] || UNAVAIL="$UNAVAIL corpus($CORPUS)"
[ -f "$EVALUATOR" ] || UNAVAIL="$UNAVAIL evaluator($EVALUATOR)"
[ -f "$LINKLD" ] || UNAVAIL="$UNAVAIL linker-script($LINKLD)"
if [ -z "$UNAVAIL" ]; then
    "$VENV" -c 'import py65' 2>/dev/null || UNAVAIL="$UNAVAIL py65-import($VENV)"
fi
if [ -n "$UNAVAIL" ]; then
    echo "run-optlevels: UNAVAILABLE:$UNAVAIL — CPU route cannot run" >&2
    exit 3
fi
if [ -d "$EV_RUN" ] && [ -n "$(ls -A "$EV_RUN" 2>/dev/null)" ]; then
    echo "run-optlevels: REFUSED destructive reuse of $EV_RUN" >&2; exit 2
fi
mkdir -p "$EV_RUN" || exit 2

# ---- startup gates (fail-closed) ----------------------------------------------
GATE_LOG="$EV_RUN/startup-gates.txt"
: > "$GATE_LOG"
python3 "$EVALUATOR" --corpus "$CORPUS" --assert-target >> "$GATE_LOG" 2>&1 \
    || { echo "run-optlevels: TARGET ASSERTION FAILED" >&2; exit 1; }
python3 "$EVALUATOR" --corpus "$CORPUS" --self-test >> "$GATE_LOG" 2>&1 \
    || { echo "run-optlevels: EVALUATOR SELF-TEST FAILED" >&2; exit 1; }
echo "startup gates: PASS" >> "$GATE_LOG"

FRAME=$(python3 -c "import sys; sys.path.insert(0,'$QUAL'); import evaluator; print(evaluator.expected_frame(evaluator.load_corpus('$CORPUS')))")
FRAME_LEN=${#FRAME}

OBS="$EV_RUN/observations.txt"
: > "$OBS"
ROUTE="$EV_RUN/link-routes.txt"
: > "$ROUTE"

# ---- matrix: 6 opts x {flto, noflto} ------------------------------------------
FAILS=0
CHECKS=0
for opt in -O0 -O1 -O2 -O3 -Os -Oz; do
    for lto in -flto -fno-lto; do
        cfg="$opt$lto"
        cfgdir="$BUILD_RUN/corpus150/$cfg"
        mkdir -p "$cfgdir" || { echo "$cfg: MKDIR FAIL"; FAILS=$((FAILS+1)); continue; }
        ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" "$lto" \
            "$FIXTURE" -o "$cfgdir/corpus150.bin" ) > "$cfgdir/build.log" 2>&1
        brc=$?
        if [ $brc -ne 0 ] || [ ! -s "$cfgdir/corpus150.bin" ]; then
            echo "$cfg: FAIL build (rc=$brc)" >> "$OBS"; FAILS=$((FAILS+1)); continue
        fi
        after_lines=$("$NM" "$cfgdir/corpus150.elf" 2>/dev/null | awk '$3=="__after_main"')
        after_count=$(echo "$after_lines" | grep -c . || true)
        after_addr=$(echo "$after_lines" | awk '{print $1}' | head -1)
        if [ "$after_count" != "1" ]; then
            echo "$cfg: FAIL __after_main x$after_count" >> "$OBS"; FAILS=$((FAILS+1)); continue
        fi
        "$VENV" "$ADAPTER" --bin "$cfgdir/corpus150.bin" --load 0x1900 \
            --after-main "$after_addr" --limit "$STEPS" \
            > "$cfgdir/adapter.json" 2> "$cfgdir/adapter.err"
        arc=$?   # F02: capture the adapter rc IMMEDIATELY (before anything)
        # F02 shared execution contract (single source: exec-validate.py)
        vout=$(exec_validate_run "$arc" "$cfgdir/adapter.json" \
            --expected-len "$FRAME_LEN"); vrc=$?
        if [ $vrc -ne 0 ]; then
            echo "$cfg: FAIL exec-validate rc=$arc $(echo "$vout" | tr '\n' ';')" >> "$OBS"
            echo "$cfg: FAIL exec-validate ($vout)"
            FAILS=$((FAILS+1)); continue
        fi
        hex=$(python3 -c "import json;print(json.load(open('$cfgdir/adapter.json'))['captured_hex'])")
        python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" \
            --observed-hex "$hex" --expected-len "$FRAME_LEN" \
            > "$cfgdir/frame-cmp.txt" 2>&1
        frc=$?
        # requested vs effective (no silent override) + link route
        read eff_opt eff_lto <<EOF
$(effflags "$cfgdir/build.log")
EOF
        route=$(grep '+ ' "$cfgdir/build.log" | grep mos-bbc-clang | tail -1)
        echo "$cfg route:$route" >> "$ROUTE"
        override=""
        [ "$eff_opt" = "$opt" ] || override="OPT($opt->$eff_opt)"
        [ "$eff_lto" = "$lto" ] || override="$override LTO($lto->$eff_lto)"
        CHECKS=$((CHECKS+1))
        if [ $frc -ne 0 ] || [ -n "$override" ]; then
            echo "$cfg: FAIL frame-rc=$frc override=[$override]" >> "$OBS"
            FAILS=$((FAILS+1))
        else
            echo "$cfg: PASS requested=($opt $lto) effective=($eff_opt $eff_lto) bin=$(stat -c%s "$cfgdir/corpus150.bin")B" >> "$OBS"
        fi
    done
done

# ---- -c route check (driver auto-adds -fno-lto for compile-only) ---------------
cdir="$BUILD_RUN/route-c"
mkdir -p "$cdir"
( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 -O2 \
    -c "$FIXTURE" -o "$cdir/corpus150.o" ) > "$cdir/build.log" 2>&1
crc=$?
route_c=$(grep '+ ' "$cdir/build.log" | grep mos-bbc-clang | tail -1)
echo "-c route:$route_c" >> "$ROUTE"
ROUTE_OK=""
if [ $crc -ne 0 ]; then
    ROUTE_OK="FAIL rc=$crc"
elif echo "$route_c" | grep -q -- "-fno-lto"; then
    ROUTE_OK="PASS (driver auto-added -fno-lto; echoed command carries it)"
else
    ROUTE_OK="FAIL (no -fno-lto in the echoed -c command — silent override risk)"
fi
echo "-c route check: $ROUTE_OK" >> "$OBS"

# ---- negative controls (3; disposable copies) ----------------------------------
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
first="$BUILD_RUN/corpus150/-O0-flto"
if [ -s "$first/adapter.json" ]; then
    hex=$(python3 -c "import json;print(json.load(open('$first/adapter.json'))['captured_hex'])")
    EXP_LEN=$FRAME_LEN
    corrupted=$(printf '%s' "$FRAME" | sed 's/^E1/E2/')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$corrupted" --observed-hex "$hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'EXPECTED-MISMATCH@1'; then
        echo "NC1 corrupt-expected: DETECTED ($out)" >> "$NEG"
    else
        echo "NC1 corrupt-expected: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi
    trunc=$(printf '%s' "$hex" | sed 's/..$//')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" --observed-hex "$trunc" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((EXP_LEN - 1)) expected $EXP_LEN"; then
        echo "NC2 truncate-observed: DETECTED ($out)" >> "$NEG"
    else
        echo "NC2 truncate-observed: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi
    trailing="$FRAME
"
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$trailing" --observed-hex "$hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "EXPECTED-SIDE-LENGTH:$((EXP_LEN + 1)) expected $EXP_LEN"; then
        echo "NC3 expected-side-length: DETECTED ($out)" >> "$NEG"
    else
        echo "NC3 expected-side-length: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi
else
    printf 'NC1 corrupt-expected: NOT-RUN\nNC2 truncate-observed: NOT-RUN\nNC3 expected-side-length: NOT-RUN\n' > "$NEG"
fi

# ---- summary + verdict ---------------------------------------------------------
NC_BAD=$(grep -c 'NOT-DETECTED\|NOT-RUN' "$NEG" || true)
SUM="$EV_RUN/summary.txt"
{
    echo "run-optlevels M9.3a-ii — $RUN_ID (rev $REV, dirty $DIRTY)"
    echo "matrix: corpus150 x {-O0,-O1,-O2,-O3,-Os,-Oz} x {-flto,-fno-lto} = 12 configs"
    echo "plan §5 M9.3: qualify -O1/-O3/-Oz after verifying support; never count a"
    echo "silently overridden LTO setting; record the actual link route."
    cat "$OBS"
    cat "$NEG"
    echo "-c route: $ROUTE_OK"
    echo "routes: $ROUTE"
} > "$SUM"
cat "$SUM"
if [ "$FAILS" -ne 0 ] || [ "$NC_BAD" -ne 0 ] || [ "$CHECKS" -ne 12 ] \
        || [ "${ROUTE_OK#PASS}" = "$ROUTE_OK" ]; then
    echo "OPTLEVELS VERDICT: FAIL (failures=$FAILS nc-bad=$NC_BAD checks=$CHECKS route=[$ROUTE_OK])"
    exit 1
fi
echo "OPTLEVELS VERDICT: PASS (12 configs, no silent override, -c route verified, nc=3/3)"
exit 0