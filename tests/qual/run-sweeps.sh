#!/bin/sh
# BeebCC M9.3a-ii — exhaustive sweep runner (STANDALONE; not a suite leg).
#
# Plan §5 M9.3: "Implement exhaustive unary byte sweeps and selected
# 65,536-pair sweeps in batches. Use a wider loop counter or explicit
# termination to avoid a wrapping uint8_t loop. Checksum batches for
# speed, then rerun mismatches with full tuples. Retain enough data to
# reveal swapped rows or compensating errors. Cross-check the
# aggregator with an independent implementation."
#
# Scope (CPU matrix ONLY — evidence level C): sweep-unary.c (4 unary
# ops x 256 values, per-op u32 FNV checksums) + sweep-pairs.c (65,536
# uint8 x uint8 pairs, ops + * &, per-row + per-op checksums) at
# O0/O2 -fno-lto, Model B MODE 7, py65 CPU adapter. Expected frames
# from tests/qual/sweep-oracle.py — STANDALONE (no evaluator import).
# On pairs mismatch: rerun the failing op in TUPLE mode
# (-DPAIRS_TUPLE_OP) and record the diverging tuples.
#
# Negative controls (3, pre-declared SWEEP-DIAG diagnostics §3.1) on
# DISPOSABLE hex copies — golden frames never modified.
#
# MEASURED step costs (2026-12-25, py65 ~1.4M steps/s): unary O0 2.68M
# / O2 1.83M; pairs O0 72.3M / O2 20.4M; tuple O0 60.0M. Limits below
# carry >= 30% headroom (O0 tuple 90M).
#
# Runner contract (§3.4): exit 0 PASS / 1 FAIL / 3 PARTIAL.
# Usage: run-sweeps.sh [--ev DIR] [--build DIR]
# Env overrides: QUAL_SWEEPS_EV, QUAL_SWEEPS_BUILD.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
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
PAIRS_LIMIT_O0=110000000
PAIRS_LIMIT_O2=40000000
TUPLE_LIMIT=90000000

CONFIGS="O0-noflto:-O0:110000000 O2-noflto:-O2:40000000"

FAILS=0
CHECKS=0
for cfgspec in $CONFIGS; do
    cfg=$(echo "$cfgspec" | cut -d: -f1)
    opt=$(echo "$cfgspec" | cut -d: -f2)
    plim=$(echo "$cfgspec" | cut -d: -f3)
    cfgdir="$BUILD_RUN/$cfg"
    mkdir -p "$cfgdir" || { echo "CONFIG $cfg: mkdir FAIL"; FAILS=$((FAILS+1)); continue; }

    # ---- unary sweep ----
    ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" -fno-lto \
        "$UNARY_C" -o "$cfgdir/unary.bin" ) > "$cfgdir/unary-build.log" 2>&1
    if [ $? -ne 0 ] || [ ! -s "$cfgdir/unary.bin" ]; then
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-UNARY","config":"%s","verdict":"FAIL","diagnostic":"BUILD-FAIL"}\n' \
            "$RUN_ID" "$cfg" >> "$OBS"
        echo "CONFIG $cfg: SWEEP-UNARY FAIL (build)"; FAILS=$((FAILS+1)); continue
    fi
    am=$("$NM" "$cfgdir/unary.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    n=$(echo "$am" | grep -c . || true)
    if [ "$n" != "1" ]; then
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-UNARY","config":"%s","verdict":"FAIL","diagnostic":"SYMBOL-AMBIGUITY"}\n' \
            "$RUN_ID" "$cfg" >> "$OBS"
        echo "CONFIG $cfg: SWEEP-UNARY FAIL (__after_main x$n)"; FAILS=$((FAILS+1)); continue
    fi
    "$VENV" "$ADAPTER" --bin "$cfgdir/unary.bin" --load 0x1900 \
        --after-main "$am" --limit "$UNARY_LIMIT" \
        > "$cfgdir/unary.json" 2> "$cfgdir/unary.err"
    # oracle decides the verdict (independent expected frame)
    python3 "$ORACLE" unary --observed-hex "$(python3 -c "import json;print(json.load(open('$cfgdir/unary.json'))['captured_hex'])")" \
        > "$cfgdir/unary-cmp.txt" 2>&1
    urc=$?
    cat "$cfgdir/unary-cmp.txt" >> "$EV_RUN/frames.txt"
    CHECKS=$((CHECKS+1))
    if [ $urc -ne 0 ]; then FAILS=$((FAILS+1)); fi
    printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-UNARY","config":"%s","verdict":"%s","oracle":"%s","bin_sha256":"%s","oracle_sha256":"%s"}\n' \
        "$RUN_ID" "$cfg" "$([ $urc -eq 0 ] && echo PASS || echo FAIL)" \
        "$(grep -o 'SWEEP-DIAG: [A-Z-]*' "$cfgdir/unary-cmp.txt" | head -1)" \
        "$(sha "$cfgdir/unary.bin")" "$(sha "$ORACLE")" >> "$OBS"

    # ---- pairs sweep (checksum mode) ----
    ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" -fno-lto \
        "$PAIRS_C" -o "$cfgdir/pairs.bin" ) > "$cfgdir/pairs-build.log" 2>&1
    if [ $? -ne 0 ] || [ ! -s "$cfgdir/pairs.bin" ]; then
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-PAIRS","config":"%s","verdict":"FAIL","diagnostic":"BUILD-FAIL"}\n' \
            "$RUN_ID" "$cfg" >> "$OBS"
        echo "CONFIG $cfg: SWEEP-PAIRS FAIL (build)"; FAILS=$((FAILS+1)); continue
    fi
    am=$("$NM" "$cfgdir/pairs.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    n=$(echo "$am" | grep -c . || true)
    if [ "$n" != "1" ]; then
        printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-PAIRS","config":"%s","verdict":"FAIL","diagnostic":"SYMBOL-AMBIGUITY"}\n' \
            "$RUN_ID" "$cfg" >> "$OBS"
        echo "CONFIG $cfg: SWEEP-PAIRS FAIL (__after_main x$n)"; FAILS=$((FAILS+1)); continue
    fi
    "$VENV" "$ADAPTER" --bin "$cfgdir/pairs.bin" --load 0x1900 \
        --after-main "$am" --limit "$plim" \
        > "$cfgdir/pairs.json" 2> "$cfgdir/pairs.err"
    python3 -c "import json;open('$cfgdir/pairs-hex.txt','w').write(json.load(open('$cfgdir/pairs.json'))['captured_hex'])"
    python3 "$ORACLE" pairs --observed-file "$cfgdir/pairs-hex.txt" \
        > "$cfgdir/pairs-cmp.txt" 2>&1
    prc=$?
    cat "$cfgdir/pairs-cmp.txt" >> "$EV_RUN/frames.txt"
    CHECKS=$((CHECKS+1))
    if [ $prc -ne 0 ]; then
        FAILS=$((FAILS+1))
        # ---- mismatch rerun: tuple mode with the failing op baked in ----
        # failing op from the oracle locator (op-+ / op-* / op-&)
        fop=$(grep -o 'op-[+*&]' "$cfgdir/pairs-cmp.txt" | head -1 | cut -d- -f2)
        if [ -n "$fop" ]; then
            case "$fop" in
                "+") ton=1 ;; "*") ton=2 ;; "&") ton=3 ;;
                *) ton="" ;;
            esac
            if [ -n "$ton" ]; then
                ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" \
                    -fno-lto "-DPAIRS_TUPLE_OP=$ton" "$PAIRS_C" \
                    -o "$cfgdir/tuples.bin" ) > "$cfgdir/tuples-build.log" 2>&1
                if [ -s "$cfgdir/tuples.bin" ]; then
                    am=$("$NM" "$cfgdir/tuples.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
                    "$VENV" "$ADAPTER" --bin "$cfgdir/tuples.bin" --load 0x1900 \
                        --after-main "$am" --limit "$TUPLE_LIMIT" \
                        > "$cfgdir/tuples.json" 2> "$cfgdir/tuples.err"
                    python3 -c "import json;open('$cfgdir/tuples-hex.txt','w').write(json.load(open('$cfgdir/tuples.json'))['captured_hex'])"
                    python3 "$ORACLE" tuples --op "$fop" \
                        --observed-file "$cfgdir/tuples-hex.txt" \
                        > "$EV_RUN/tuple-rerun.txt" 2>&1
                    head -5 "$EV_RUN/tuple-rerun.txt"
                fi
            fi
        fi
    fi
    printf '{"schema":"sweep-1","work":"M9.3a-ii","run":"%s","case":"SWEEP-PAIRS","config":"%s","verdict":"%s","oracle":"%s","bin_sha256":"%s","oracle_sha256":"%s"}\n' \
        "$RUN_ID" "$cfg" "$([ $prc -eq 0 ] && echo PASS || echo FAIL)" \
        "$(grep -o 'SWEEP-DIAG: [A-Z-]*' "$cfgdir/pairs-cmp.txt" | head -1)" \
        "$(sha "$cfgdir/pairs.bin")" "$(sha "$ORACLE")" >> "$OBS"
done

# ---- negative controls (3; DISPOSABLE hex copies; golden frames never touched) --
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
last="$BUILD_RUN/O2-noflto"
if [ -s "$last/unary.json" ] && [ -s "$last/pairs-hex.txt" ]; then
    uh=$(python3 -c "import json;print(json.load(open('$last/unary.json'))['captured_hex'])")
    ph=$(cat "$last/pairs-hex.txt")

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

    # NC-S2: swap rows 3 and 7 of op '+' in the observed pairs frame
    python3 -c "
ph='$ph'
r3=ph[2+48:2+64]; r7=ph[2+112:2+128]
open('$EV_RUN/nc-s2-hex.txt','w').write(ph[:2+48] + r7 + ph[2+64:2+112] + r3 + ph[2+128:])"
    out=$(python3 "$ORACLE" pairs --observed-file "$EV_RUN/nc-s2-hex.txt"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'row-'; then
        echo "NC-S2 row-swap: DETECTED ($out)" >> "$NEG"
    else
        echo "NC-S2 row-swap: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC-S3: truncate the observed pairs frame
    python3 -c "open('$EV_RUN/nc-s3-hex.txt','w').write('$ph'[:-2])"
    out=$(python3 "$ORACLE" pairs --observed-file "$EV_RUN/nc-s3-hex.txt"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'OBSERVED-LENGTH'; then
        echo "NC-S3 truncation: DETECTED ($out)" >> "$NEG"
    else
        echo "NC-S3 truncation: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi
else
    printf 'NC-S1 flip-nibble: NOT-RUN (no successful builds)\nNC-S2 row-swap: NOT-RUN\nNC-S3 truncation: NOT-RUN\n' > "$NEG"
fi

# ---- summary + verdict --------------------------------------------------------
NC_BAD=$(grep -c 'NOT-DETECTED\|NOT-RUN' "$NEG" || true)
SUM="$EV_RUN/summary.txt"
{
    echo "run-sweeps M9.3a-ii — $RUN_ID (rev $REV, dirty $DIRTY)"
    echo "configs: O0-noflto O2-noflto (Model B MODE 7, py65 CPU adapter, level C)"
    echo "unary: 4 ops x 256 values = 1024; pairs: 3 ops x 65536 = 196608"
    echo "checksums: unary 4 + pairs 3x(256 rows + 1 total) = 775"
    echo "comparisons: $CHECKS (oracle: tests/qual/sweep-oracle.py, STANDALONE)"
    echo "negative controls: $(grep -c ': DETECTED' "$NEG" || true) detected / $NC_BAD bad"
    cat "$NEG"
    echo "observations: $OBS"
} > "$SUM"
cat "$SUM"
if [ "$FAILS" -ne 0 ] || [ "$NC_BAD" -ne 0 ] || [ "$CHECKS" -ne 4 ]; then
    echo "SWEEPS VERDICT: FAIL (failures=$FAILS nc-bad=$NC_BAD checks=$CHECKS)"
    exit 1
fi
echo "SWEEPS VERDICT: PASS (checks=$CHECKS nc=3/3)"
exit 0