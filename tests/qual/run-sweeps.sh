#!/bin/sh
# BeebCC M9.3a-ii — exhaustive sweep runner (STANDALONE; not a suite leg).
#
# Plan §5 M9.3: "Implement exhaustive unary byte sweeps and selected
# 65,536-pair sweeps in batches. Use a wider loop counter or explicit
# termination to avoid a wrapping uint8_t loop. ... Retain enough data
# to reveal swapped rows or compensating errors. Cross-check the
# aggregator with an independent implementation."
#
# M9 CORRECTIVE F01 (2026-12-26, v1.0.27) — VERIFICATION REDESIGN:
# the pairs sweep no longer verifies through the lossy shift-1 checksum
# (224-position dead window per row; the oracle mirrored the same
# spec). PRIMARY verification is now EXACT TUPLE-BY-TUPLE: every op
# (+, *, &) runs the full 65,536-pair sweep in tuple mode and the
# observed stream is compared tuple-by-tuple against the independent
# oracle (expected values from C/target semantics). EVERY result
# contributes to verification; any single-pair error, row swap or
# compensating error changes the compared stream. Checksum mode is
# REMOVED (not kept as a secondary indicator — no lossy spec remains
# anywhere in the pairs path).
#
# F02 discipline pulled in with the redesign (§3.1: "a timeout after a
# process starts, crash, failed assertion ... is a failure"): the
# adapter exit code and status are consumed for EVERY adapter run —
# a crashed/BRK/illegal/step-limited execution FAILS even when its
# captured frame would compare equal. (run-optlevels.sh remains for
# the F02 corrective package.)
#
# Scope (CPU matrix ONLY — evidence level C): sweep-unary.c (4 unary
# ops x 256 values, per-op u32 FNV checksums — per-value FNV is not a
# positional accumulator; every value folds into the hash state) +
# sweep-pairs.c tuple mode (3 ops x 65,536 pairs, exact streams) at
# O0/O2 -fno-lto, Model B MODE 7, py65 CPU adapter. Expected frames
# from tests/qual/sweep-oracle.py — STANDALONE (no evaluator import).
#
# Negative controls (3, pre-declared SWEEP-DIAG diagnostics §3.1) on
# DISPOSABLE hex copies — golden frames never modified.
#
# MEASURED step costs (2026-12-25/26, py65 ~1.44M steps/s): unary O0
# 2.68M / O2 1.83M; tuple O0: '+' 59,997,640 / '*' 66,291,144 / '&'
# 59,801,032; tuple O2: '+' 3,409,485 / '*' 4,329,554 / '&' 1,969,237
# (O2 tuple is tiny — no hashing; the O2 limit stays conservative).
# Full matrix wall ~175 s. Limits below carry >= 30% headroom.
#
# Runner contract (§3.4): exit 0 PASS / 1 FAIL / 3 PARTIAL.
# Usage: run-sweeps.sh [--ev DIR] [--build DIR]
# Env overrides: QUAL_SWEEPS_EV, QUAL_SWEEPS_BUILD.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
UNARY_C="$QUAL/fixtures/sweep-unary.c"
PAIRS_C="$QUAL/fixtures/sweep-pairs.c"
ORACLE="$QUAL/sweep-oracle.py"
ADAPTER="$QUAL/adapter-py65.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
DRIVER="$ROOT/driver/beebcc.py"
LINKLD="$ROOT/targets/platform/bbc/link.ld"
VENV="$ROOT/build/qual-venv/bin/python"

EV_BASE="$ROOT/artifacts/qual-sweeps"
BUILD_BASE="$ROOT/build/qual-sweeps"
while [ $# -gt 0 ]; do
    case "$1" in
        --ev)    EV_BASE=$2; shift 2 ;;
        --build) BUILD_BASE=$2; shift 2 ;;
        *) echo "run-sweeps: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "${QUAL_SWEEPS_EV:-}" ] && EV_BASE=$QUAL_SWEEPS_EV
[ -n "${QUAL_SWEEPS_BUILD:-}" ] && BUILD_BASE=$QUAL_SWEEPS_BUILD

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
BUILD_RUN="$BUILD_BASE/$RUN_ID"
EV_RUN="$EV_BASE/$RUN_ID"

REV=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
DIRTY=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')

sha() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"; }

# ---- preflight (explicit UNAVAILABLE, never silent) --------------------------
UNAVAIL=""
[ -x "$VENV" ] || UNAVAIL="$UNAVAIL py65-venv($VENV)"
[ -x "$NM" ] || UNAVAIL="$UNAVAIL llvm-nm($NM)"
[ -f "$DRIVER" ] || UNAVAIL="$UNAVAIL driver($DRIVER)"
[ -f "$UNARY_C" ] || UNAVAIL="$UNAVAIL fixture($UNARY_C)"
[ -f "$PAIRS_C" ] || UNAVAIL="$UNAVAIL fixture($PAIRS_C)"
[ -f "$ORACLE" ] || UNAVAIL="$UNAVAIL oracle($ORACLE)"
[ -f "$LINKLD" ] || UNAVAIL="$UNAVAIL linker-script($LINKLD)"
if [ -z "$UNAVAIL" ]; then
    "$VENV" -c 'import py65' 2>/dev/null || UNAVAIL="$UNAVAIL py65-import($VENV)"
fi
if [ -n "$UNAVAIL" ]; then
    echo "run-sweeps: UNAVAILABLE:$UNAVAIL — CPU route cannot run (§3.4:" >&2
    echo "  unavailable is never a pass; see tests/qual/README.md)" >&2
    exit 3
fi

# unique run dirs; refuse destructive reuse
if [ -d "$EV_RUN" ] && [ -n "$(ls -A "$EV_RUN" 2>/dev/null)" ]; then
    echo "run-sweeps: REFUSED destructive reuse of $EV_RUN" >&2; exit 2
fi
mkdir -p "$BUILD_RUN" "$EV_RUN" || exit 2

OBS="$EV_RUN/observations.jsonl"
: > "$OBS"

# ---- startup gate (fail-closed): oracle self-test -----------------------------
if ! python3 "$ORACLE" --self-test > "$EV_RUN/oracle-selftest.txt" 2>&1; then
    echo "run-sweeps: ORACLE SELF-TEST FAILED — see $EV_RUN/oracle-selftest.txt" >&2
    exit 1
fi

# ---- configuration matrix (O0/O2 -fno-lto) ------------------------------------
# limits: MEASURED costs + headroom (see header)
UNARY_LIMIT=10000000
TUPLE_LIMIT_O0=90000000
TUPLE_LIMIT_O2=40000000
# frame lengths (fixture contract: 'U'+32hex+'!' / 'T'+65536*4hex+'!')
UNARY_EXP_LEN=34
TUPLE_EXP_LEN=$((2 + 65536 * 4))

CONFIGS="O0-noflto:-O0:$TUPLE_LIMIT_O0 O2-noflto:-O2:$TUPLE_LIMIT_O2"

FAILS=0
CHECKS=0

fail_rec() { # fail_rec <case> <config> <diagnostic> [op]
    if [ $# -ge 4 ]; then
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"%s","config":"%s","op":"%s","verdict":"FAIL","diagnostic":"%s"}\n' \
            "$RUN_ID" "$1" "$2" "$4" "$3" >> "$OBS"
    else
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"%s","config":"%s","verdict":"FAIL","diagnostic":"%s"}\n' \
            "$RUN_ID" "$1" "$2" "$3" >> "$OBS"
    fi
}

for cfgspec in $CONFIGS; do
    cfg=$(echo "$cfgspec" | cut -d: -f1)
    opt=$(echo "$cfgspec" | cut -d: -f2)
    tlim=$(echo "$cfgspec" | cut -d: -f3)
    cfgdir="$BUILD_RUN/$cfg"
    mkdir -p "$cfgdir" || { echo "CONFIG $cfg: mkdir FAIL"; FAILS=$((FAILS+1)); continue; }

    # ---- unary sweep (per-value FNV checksums — unchanged) ----
    ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" -fno-lto \
        "$UNARY_C" -o "$cfgdir/unary.bin" ) > "$cfgdir/unary-build.log" 2>&1
    if [ $? -ne 0 ] || [ ! -s "$cfgdir/unary.bin" ]; then
        fail_rec SWEEP-UNARY "$cfg" BUILD-FAIL
        echo "CONFIG $cfg: SWEEP-UNARY FAIL (build)"; FAILS=$((FAILS+1)); continue
    fi
    am=$("$NM" "$cfgdir/unary.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    n=$(echo "$am" | grep -c . || true)
    if [ "$n" != "1" ]; then
        fail_rec SWEEP-UNARY "$cfg" SYMBOL-AMBIGUITY
        echo "CONFIG $cfg: SWEEP-UNARY FAIL (__after_main x$n)"; FAILS=$((FAILS+1)); continue
    fi
    "$VENV" "$ADAPTER" --bin "$cfgdir/unary.bin" --load 0x1900 \
        --after-main "$am" --limit "$UNARY_LIMIT" \
        > "$cfgdir/unary.json" 2> "$cfgdir/unary.err"
    arc=$?   # F02: capture the adapter rc IMMEDIATELY (before anything)
    # F02 shared execution contract (single source: exec-validate.py):
    # rc + evidence + status COMPLETE (every declared failure class) +
    # frame length — a crashed/BRK/illegal/step-limited execution FAILS
    # even when its captured frame would compare equal.
    vout=$(exec_validate_run "$arc" "$cfgdir/unary.json" \
        --expected-len "$UNARY_EXP_LEN"); vrc=$?
    if [ $vrc -ne 0 ]; then
        fail_rec SWEEP-UNARY "$cfg" "EXEC-VALIDATE:$(echo "$vout" | tr '\n' ';')"
        echo "CONFIG $cfg: SWEEP-UNARY FAIL (exec-validate rc=$arc — $vout)"
        FAILS=$((FAILS+1)); continue
    fi
    python3 "$ORACLE" unary --observed-hex "$(python3 -c "import json;print(json.load(open('$cfgdir/unary.json'))['captured_hex'])")" \
        > "$cfgdir/unary-cmp.txt" 2>&1
    urc=$?
    cat "$cfgdir/unary-cmp.txt" >> "$EV_RUN/frames.txt"
    CHECKS=$((CHECKS+1))
    if [ $urc -ne 0 ]; then FAILS=$((FAILS+1)); fi
    printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-UNARY","config":"%s","verdict":"%s","oracle":"%s","bin_sha256":"%s","oracle_sha256":"%s"}\n' \
        "$RUN_ID" "$cfg" "$([ $urc -eq 0 ] && echo PASS || echo FAIL)" \
        "$(grep -o 'SWEEP-DIAG: [A-Za-z-]*' "$cfgdir/unary-cmp.txt" | head -1)" \
        "$(sha "$cfgdir/unary.bin")" "$(sha "$ORACLE")" >> "$OBS"

    # ---- pairs sweep — EXACT TUPLE-BY-TUPLE (F01 primary verification) ----
    # op order fixed: +, *, &  (ton 1/2/3); adapter file for op '+' keeps
    # the historical name pairs.json (regression anchors), op2/op3 carry
    # their own names.
    for ton in 1 2 3; do
        case $ton in
            1) opsym="+" ;; 2) opsym="*" ;; 3) opsym="&" ;;
        esac
        case $ton in
            1) afile="pairs.json" ;; *) afile="pairs-op$ton.json" ;;
        esac
        ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" \
            -fno-lto "-DPAIRS_TUPLE_OP=$ton" "$PAIRS_C" \
            -o "$cfgdir/tuples-$ton.bin" ) > "$cfgdir/tuples-$ton-build.log" 2>&1
        if [ $? -ne 0 ] || [ ! -s "$cfgdir/tuples-$ton.bin" ]; then
            fail_rec SWEEP-PAIRS "$cfg" BUILD-FAIL "$opsym"
            echo "CONFIG $cfg: SWEEP-PAIRS op=$opsym FAIL (build)"; FAILS=$((FAILS+1)); continue
        fi
        am=$("$NM" "$cfgdir/tuples-$ton.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
        n=$(echo "$am" | grep -c . || true)
        if [ "$n" != "1" ]; then
            fail_rec SWEEP-PAIRS "$cfg" SYMBOL-AMBIGUITY "$opsym"
            echo "CONFIG $cfg: SWEEP-PAIRS op=$opsym FAIL (__after_main x$n)"; FAILS=$((FAILS+1)); continue
        fi
        "$VENV" "$ADAPTER" --bin "$cfgdir/tuples-$ton.bin" --load 0x1900 \
            --after-main "$am" --limit "$tlim" \
            > "$cfgdir/$afile" 2> "$cfgdir/tuples-$ton.err"
        arc=$?   # F02: capture the adapter rc IMMEDIATELY (before anything)
        vout=$(exec_validate_run "$arc" "$cfgdir/$afile" \
            --expected-len "$TUPLE_EXP_LEN"); vrc=$?
        if [ $vrc -ne 0 ]; then
            fail_rec SWEEP-PAIRS "$cfg" "EXEC-VALIDATE:$(echo "$vout" | tr '\n' ';')" "$opsym"
            echo "CONFIG $cfg: SWEEP-PAIRS op=$opsym FAIL (exec-validate rc=$arc — $vout)"
            FAILS=$((FAILS+1)); continue
        fi
        python3 -c "import json;open('$cfgdir/pairs-$ton-hex.txt','w').write(json.load(open('$cfgdir/$afile'))['captured_hex'])"
        python3 "$ORACLE" tuples --op "$opsym" \
            --observed-file "$cfgdir/pairs-$ton-hex.txt" \
            > "$cfgdir/tuples-$ton-cmp.txt" 2>&1
        trc=$?
        cat "$cfgdir/tuples-$ton-cmp.txt" >> "$EV_RUN/frames.txt"
        CHECKS=$((CHECKS+1))
        if [ $trc -ne 0 ]; then FAILS=$((FAILS+1)); fi
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-PAIRS","config":"%s","op":"%s","verdict":"%s","oracle":"%s","bin_sha256":"%s","oracle_sha256":"%s"}\n' \
            "$RUN_ID" "$cfg" "$opsym" "$([ $trc -eq 0 ] && echo PASS || echo FAIL)" \
            "$(grep -o 'SWEEP-DIAG: [A-Za-z-]*' "$cfgdir/tuples-$ton-cmp.txt" | head -1)" \
            "$(sha "$cfgdir/tuples-$ton.bin")" "$(sha "$ORACLE")" >> "$OBS"
    done
done

# ---- negative controls (3; DISPOSABLE hex copies; golden frames never touched) --
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
last="$BUILD_RUN/O2-noflto"
if [ -s "$last/unary.json" ] && [ -s "$last/pairs-1-hex.txt" ]; then
    uh=$(python3 -c "import json;print(json.load(open('$last/unary.json'))['captured_hex'])")

    # NC-S1: flip one nibble of the observed unary frame
    corrupt=$(python3 -c "
h='$uh'
i=10
print(h[:i] + ('0' if h[i] != '0' else '1') + h[i+1:])")
    out=$(python3 "$ORACLE" unary --observed-hex "$corrupt"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'MISMATCH@'; then
        echo "NC-S1 flip-nibble: DETECTED ($out)" >> "$NEG"
    else
        echo "NC-S1 flip-nibble: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC-S2: COMPENSATING SWAP — exchange two whole result tuples of the
    # observed op-'+' tuple frame (pair k occupies th[2+8k:10+8k];
    # hex-encoding doubles the offsets). Exact tuple comparison must
    # catch ANY position change (plan: swapped rows / compensating
    # errors). The 524 KB hex goes through FILES, never argv (ARG_MAX).
    python3 - "$last/pairs-1-hex.txt" "$EV_RUN/nc-s2-hex.txt" <<'PYEOF'
import sys
ph = open(sys.argv[1]).read().strip()
open(sys.argv[2], "w").write(ph[:2] + ph[10:18] + ph[2:10] + ph[18:])
PYEOF
    out=$(python3 "$ORACLE" tuples --op + --observed-file "$EV_RUN/nc-s2-hex.txt"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'pair-'; then
        echo "NC-S2 compensating-swap: DETECTED ($out)" >> "$NEG"
    else
        echo "NC-S2 compensating-swap: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC-S3: truncate the observed tuple frame (drop the last 2 hex
    # chars — '!' and one digit)
    python3 - "$last/pairs-1-hex.txt" "$EV_RUN/nc-s3-hex.txt" <<'PYEOF'
import sys
ph = open(sys.argv[1]).read().strip()
open(sys.argv[2], "w").write(ph[:-2])
PYEOF
    out=$(python3 "$ORACLE" tuples --op + --observed-file "$EV_RUN/nc-s3-hex.txt"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'OBSERVED-LENGTH'; then
        echo "NC-S3 truncation: DETECTED ($out)" >> "$NEG"
    else
        echo "NC-S3 truncation: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi
else
    printf 'NC-S1 flip-nibble: NOT-RUN (no successful builds)\nNC-S2 compensating-swap: NOT-RUN\nNC-S3 truncation: NOT-RUN\n' > "$NEG"
fi

# ---- summary + verdict --------------------------------------------------------
NC_BAD=$(grep -c 'NOT-DETECTED\|NOT-RUN' "$NEG" || true)
SUM="$EV_RUN/summary.txt"
{
    echo "run-sweeps M9.3a-ii — $RUN_ID (rev $REV, dirty $DIRTY)"
    echo "configs: O0-noflto O2-noflto (Model B MODE 7, py65 CPU adapter, level C)"
    echo "unary: 4 ops x 256 values = 1024; pairs: 3 ops x 65536 EXACT tuples = 196608"
    echo "verification: pairs = tuple-by-tuple (F01 — lossy checksum removed);"
    echo "  unary = per-value FNV checksums (4 + 3 totals; not a positional accumulator)"
    echo "comparisons: $CHECKS (oracle: tests/qual/sweep-oracle.py, STANDALONE)"
    echo "negative controls: $(grep -c ': DETECTED' "$NEG" || true) detected / $NC_BAD bad"
    cat "$NEG"
    echo "observations: $OBS"
} > "$SUM"
cat "$SUM"
if [ "$FAILS" -ne 0 ] || [ "$NC_BAD" -ne 0 ] || [ "$CHECKS" -ne 8 ]; then
    echo "SWEEPS VERDICT: FAIL (failures=$FAILS nc-bad=$NC_BAD checks=$CHECKS)"
    exit 1
fi
echo "SWEEPS VERDICT: PASS (checks=8 nc=3/3)"
exit 0