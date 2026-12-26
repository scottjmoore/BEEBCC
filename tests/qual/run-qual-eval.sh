#!/bin/sh
# BeebCC M9.2 — ONE-COMMAND corpus qualification regression.
#
# Scope (CPU matrix ONLY — evidence level C): 6 configurations
# (Model B MODE 7; -O0/-O2/-Os × explicit -flto/-fno-lto; whole-program
# compilation), each built into a FRESH per-config output directory
# (§3.2), executed on the py65 CPU adapter, compared against the
# INDEPENDENT evaluator stream (tests/qual/evaluator.py --frame over the
# FROZEN corpus tests/qual/corpus30.json), written as schema-2
# observation records (§3.3) + summary.
#
# Startup gates (fail-closed, §3.1):
#   1. target width assertion — fixtures/widths-assert.c compiled with
#      the pinned toolchain (evaluator --assert-target); mismatch = FAIL
#      (the evaluator refuses to run against divergent typedefs)
#   2. evaluator self-test (--self-test): rule checks + acceptance deck
#      + corpus cross-check; failure = FAIL
#   3. ledger sanity (--ledger): implementation-defined/UB cases still
#      classify as recorded; mismatch = FAIL
#
# Negative controls (7, pre-declared diagnostics §3.1) run on every
# invocation; clean replay is a separate recorded invocation
# (--replay-of DIR). The MACHINE route (run-machine.sh) and the HOST
# divergence demonstration (run-host-divergence.sh) are SEPARATE and
# never conflated with CPU results.
#
# Runner contract (§3.4): exit 0 PASS / 1 FAIL / 3 PARTIAL;
# precedence FAIL > PARTIAL > PASS. Unavailable is never a pass.
#
# Usage:
#   run-qual-eval.sh [--ev DIR] [--build DIR] [--steps N] [--replay-of DIR]
#
# Env overrides (suite-leg knobs): QUAL_EVAL_EV, QUAL_EVAL_BUILD.
#
# Evidence layout (§3.2):
#   build products:    $BUILD_BASE/<run-id>/corpus30/<config>/
#   retained evidence: $EV_BASE/<run-id>/ (observations.jsonl, summary.txt,
#                      negative-controls.txt, replay-command.txt)
# Unique run IDs; destructive reuse of an existing run dir is REFUSED.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
FIXTURE="$ROOT/tests/qual/fixtures/corpus30.c"
CORPUS="$ROOT/tests/qual/corpus30.json"
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
EVALUATOR="$QUAL/evaluator.py"
ADAPTER="$ROOT/tests/qual/adapter-py65.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
MOS_CLANG="$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"
VENV="$ROOT/build/qual-venv/bin/python"
DRIVER="$ROOT/driver/beebcc.py"
LINKLD="$ROOT/targets/platform/bbc/link.ld"

EV_BASE="$ROOT/artifacts/qual-eval"
BUILD_BASE="$ROOT/build/qual-eval"
REPLAY_OF=""
STEPS=200000

# F-QA1: capture the original invocation before the parse
# loop consumes $@ (reproducible replay-command.txt).
# F-QA1/L-2: record argv POSIX-single-quoted so paths with spaces
# (or quotes) round-trip through the recorded command.
ORIG_ARGV=""
for _a in "$@"; do
    _q=$(printf '%s' "$_a" | sed "s/'/'\\''/g")
    ORIG_ARGV="$ORIG_ARGV '$_q'"
done
while [ $# -gt 0 ]; do
    case "$1" in
        --ev)        EV_BASE=$2; shift 2 ;;
        --build)     BUILD_BASE=$2; shift 2 ;;
        --steps)     STEPS=$2; shift 2 ;;
        --replay-of) REPLAY_OF=$2; shift 2 ;;
        *) echo "run-qual-eval: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "${QUAL_EVAL_EV:-}" ] && EV_BASE=$QUAL_EVAL_EV
[ -n "${QUAL_EVAL_BUILD:-}" ] && BUILD_BASE=$QUAL_EVAL_BUILD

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
[ -x "$MOS_CLANG" ] || UNAVAIL="$UNAVAIL mos-bbc-clang($MOS_CLANG)"
[ -f "$DRIVER" ] || UNAVAIL="$UNAVAIL driver($DRIVER)"
[ -f "$FIXTURE" ] || UNAVAIL="$UNAVAIL fixture($FIXTURE)"
[ -f "$CORPUS" ] || UNAVAIL="$UNAVAIL corpus($CORPUS)"
[ -f "$EVALUATOR" ] || UNAVAIL="$UNAVAIL evaluator($EVALUATOR)"
[ -f "$LINKLD" ] || UNAVAIL="$UNAVAIL linker-script($LINKLD)"
if [ -z "$UNAVAIL" ]; then
    "$VENV" -c 'import py65' 2>/dev/null \
        || UNAVAIL="$UNAVAIL py65-import($VENV)"
fi
if [ -n "$UNAVAIL" ]; then
    echo "run-qual-eval: UNAVAILABLE:$UNAVAIL — CPU route cannot run (§3.4:" >&2
    echo "  unavailable is never a pass; see tests/qual/README.md 'py65 route')" >&2
    exit 3
fi

# unique run dirs; refuse destructive reuse
if [ -d "$BUILD_RUN" ] && [ -n "$(ls -A "$BUILD_RUN" 2>/dev/null)" ]; then
    echo "run-qual-eval: REFUSED destructive reuse of $BUILD_RUN" >&2; exit 2
fi
if [ -d "$EV_RUN" ] && [ -n "$(ls -A "$EV_RUN" 2>/dev/null)" ]; then
    echo "run-qual-eval: REFUSED destructive reuse of $EV_RUN" >&2; exit 2
fi
mkdir -p "$BUILD_RUN/corpus30" "$EV_RUN" || exit 2

OBS="$EV_RUN/observations.jsonl"
: > "$OBS"

fail_record() { # $1 config, $2 reason — FAIL record without obs-eval
    printf '{"schema":2,"work":"M9.2","run":"%s","case":"BUILD","config":"%s","verdict":"FAIL","diagnostic":"%s","revision":"%s","dirty":"%s"}\n' \
        "$RUN_ID" "$1" "$2" "$REV" "$DIRTY" >> "$OBS"
}

# ---- startup gates (fail-closed) ---------------------------------------------
GATE_LOG="$EV_RUN/startup-gates.txt"
: > "$GATE_LOG"

if ! python3 "$EVALUATOR" --assert-target >> "$GATE_LOG" 2>&1; then
    grc=$?
    echo "run-qual-eval: TARGET ASSERTION FAILED (rc=$grc) — pinned toolchain" >&2
    echo "  typedefs diverge from the declared data model; evaluator refuses" >&2
    echo "  to run (§5 M9.2 Representation rule). See $GATE_LOG" >&2
    exit 1
fi

if ! python3 "$EVALUATOR" --self-test >> "$GATE_LOG" 2>&1; then
    echo "run-qual-eval: EVALUATOR SELF-TEST FAILED — see $GATE_LOG" >&2
    exit 1
fi

if ! python3 "$EVALUATOR" --ledger >> "$GATE_LOG" 2>&1; then
    echo "run-qual-eval: LEDGER SANITY FAILED — see $GATE_LOG" >&2
    exit 1
fi
LEDGER_COUNT=$(grep -c '^ledger ' "$GATE_LOG" || true)
echo "startup gates: PASS (target-assert, self-test, ledger x$LEDGER_COUNT)" \
    >> "$GATE_LOG"

# expected frame (evaluator-derived — outside the program under test)
FRAME=$(python3 -c "import sys; sys.path.insert(0,'$ROOT/tests/qual'); import evaluator; print(evaluator.expected_frame(evaluator.load_corpus()))")
FRAME_LEN=${#FRAME}

# ---- configuration matrix ----------------------------------------------------
CONFIGS="O0-flto:-O0:-flto O0-noflto:-O0:-fno-lto O2-flto:-O2:-flto \
O2-noflto:-O2:-fno-lto Os-flto:-Os:-flto Os-noflto:-Os:-fno-lto"

# ---- run manifest (M9-F07) — plan-derived BEFORE execution; complete
# replay requires it (no silent fallback to unverified completeness) ----
MANIFEST="$EV_RUN/manifest.json"
cfg_args=""
for cfgspec in $CONFIGS; do cfg_args="$cfg_args --config $cfgspec"; done
python3 "$QUAL/gen-run-manifest.py" --corpus "$CORPUS" --work M9.2 \
    --plan run-qual-eval $cfg_args --batches 1 \
    --target model-b --mode 7 --engine py65 --engine-version 1.2.0 \
    --evidence-level C --linker "$LINKLD" \
    --target-manifest "$ROOT/targets/model-b/manifest.txt" --fixture "$FIXTURE" \
    --out "$MANIFEST" \
    || { echo "run-qual-eval: MANIFEST GENERATION FAILED — refusing to run without a plan manifest" >&2; exit 1; }

for cfgspec in $CONFIGS; do
    cfg=$(echo "$cfgspec" | cut -d: -f1)
    opt=$(echo "$cfgspec" | cut -d: -f2)
    lto=$(echo "$cfgspec" | cut -d: -f3)
    cfgdir="$BUILD_RUN/corpus30/$cfg"
    mkdir -p "$cfgdir" || { fail_record "$cfg" MKDIR-FAIL; echo "CONFIG $cfg: FAIL mkdir"; continue; }

    BUILD_ARGV="python3 driver/beebcc.py -mtarget=model-b -mmode=7 $opt $lto tests/qual/fixtures/corpus30.c -o corpus30.bin"
    ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" "$lto" \
        "$FIXTURE" -o "$cfgdir/corpus30.bin" ) > "$cfgdir/build.log" 2>&1
    brc=$?
    if [ $brc -ne 0 ] || [ ! -s "$cfgdir/corpus30.bin" ]; then
        fail_record "$cfg" "BUILD-FAIL(rc=$brc)"
        echo "CONFIG $cfg: FAIL build (rc=$brc — $cfgdir/build.log)"
        continue
    fi

    # __after_main: exactly one occurrence (termination symbol contract)
    after_lines=$("$NM" "$cfgdir/corpus30.elf" 2>/dev/null | awk '$3=="__after_main"')
    after_count=$(echo "$after_lines" | grep -c . || true)
    after_addr=$(echo "$after_lines" | awk '{print $1}' | head -1)
    if [ "$after_count" != "1" ]; then
        fail_record "$cfg" "SYMBOL-AMBIGUITY(__after_main count=$after_count)"
        echo "CONFIG $cfg: FAIL __after_main occurrences=$after_count"
        continue
    fi

    # CPU adapter run (bounded memory; pre-declared failure diagnostics)
    "$VENV" "$ADAPTER" --bin "$cfgdir/corpus30.bin" --load 0x1900 \
        --after-main "$after_addr" --limit "$STEPS" \
        > "$cfgdir/adapter.json" 2> "$cfgdir/adapter.err"
    arc=$?   # F02: capture the adapter rc IMMEDIATELY (before anything)
    # F02 shared execution contract (single source: exec-validate.py):
    # evidence + schema + rc + status COMPLETE (every declared failure
    # class) + frame length. Invalid => FAIL record, never a silent skip.
    vout=$(exec_validate_run "$arc" "$cfgdir/adapter.json" \
        --expected-len "$FRAME_LEN"); vrc=$?
    if [ $vrc -ne 0 ]; then
        fail_record "$cfg" "EXEC-VALIDATE:$(echo "$vout" | tr '\n' ';')"
        echo "CONFIG $cfg: FAIL exec-validate ($vout)"
        continue
    fi

    printf '{"opt_requested":"%s","lto_requested":"%s","whole_program":true,"build_argv":"%s","cwd":"%s","adapter_rc":%d,"after_main":"%s","after_main_count":%d,"bin_sha256":"%s","corpus_sha256":"%s","linker_sha256":"%s","fixture_sha256":"%s"}\n' \
        "$opt" "$lto" "$BUILD_ARGV" "$ROOT" "$arc" "$after_addr" "$after_count" \
        "$(sha "$cfgdir/corpus30.bin")" "$(sha "$CORPUS")" "$(sha "$LINKLD")" \
        "$(sha "$FIXTURE")" \
        > "$cfgdir/meta.json"

    python3 "$ROOT/tests/qual/obs-eval.py" --cfg-dir "$cfgdir" --config "$cfg" \
        --run-id "$RUN_ID" \
        --rev "$REV" --dirty "$DIRTY" --limit "$STEPS" --root "$ROOT" >> "$OBS" \
        || { fail_record "$cfg" OBS-FAIL; echo "CONFIG $cfg: FAIL obs"; continue; }

    echo "CONFIG $cfg: build OK, __after_main@$after_addr (1 occurrence), adapter rc=$arc"
done

# ---- negative controls (§3.1: pre-declared diagnostics) -----------------------
# Each control corrupts a DISPOSABLE copy only — evaluator.py, corpus30.json
# and corpus30.c are read-only inputs; golden data is never modified.
# Detection = the pre-declared diagnostic appears verbatim.
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
first="$BUILD_RUN/corpus30/O0-flto"
if [ -s "$first/adapter.json" ] && [ -s "$first/corpus30.bin" ]; then
    observed_hex=$(python3 -c "import json; print(json.load(open('$first/adapter.json'))['captured_hex'])")
    after_addr=$( "$NM" "$first/corpus30.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}' )
    EXP_LEN=$FRAME_LEN

    # NC1 corrupt-expected: flip one nibble of a disposable expected copy
    corrupted=$(printf '%s' "$FRAME" | sed 's/^E1/E2/')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$corrupted" --observed-hex "$observed_hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'EXPECTED-MISMATCH@1'; then
        echo "NC1 corrupt-expected: DETECTED ($out)" >> "$NEG"
    else
        echo "NC1 corrupt-expected: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC2 truncate-observed: drop the final byte of a disposable copy
    trunc=$(printf '%s' "$observed_hex" | sed 's/..$//')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" --observed-hex "$trunc" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((EXP_LEN - 1)) expected $EXP_LEN"; then
        echo "NC2 truncate-observed: DETECTED ($out)" >> "$NEG"
    else
        echo "NC2 truncate-observed: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC3 duplicate-frame: append the frame to a disposable copy
    dup="$observed_hex$observed_hex"
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" --observed-hex "$dup" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((EXP_LEN * 2)) expected $EXP_LEN"; then
        echo "NC3 duplicate-frame: DETECTED ($out)" >> "$NEG"
    else
        echo "NC3 duplicate-frame: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC4 deliberate timeout: step limit far below completion
    "$VENV" "$ADAPTER" --bin "$first/corpus30.bin" --load 0x1900 \
        --after-main "$after_addr" --limit 50 > "$EV_RUN/nc4-adapter.json" 2>&1
    rc=$?
    st=$(python3 -c "import json; print(json.load(open('$EV_RUN/nc4-adapter.json'))['status'])" 2>/dev/null)
    if [ $rc -eq 2 ] && echo "$st" | grep -q 'STEP-LIMIT exhausted (50)'; then
        echo "NC4 deliberate-timeout: DETECTED (status=$st)" >> "$NEG"
    else
        echo "NC4 deliberate-timeout: NOT-DETECTED (rc=$rc status=$st)" >> "$NEG"
    fi

    # NC5-NC7 expected-side length strictness (M9.1 QA D-MED discipline)
    trailing="$FRAME
"
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$trailing" --observed-hex "$observed_hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "EXPECTED-SIDE-LENGTH:$((EXP_LEN + 1)) expected $EXP_LEN"; then
        echo "NC5 expected-trailing-newline: DETECTED ($out)" >> "$NEG"
    else
        echo "NC5 expected-trailing-newline: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    short=$(printf '%s' "$FRAME" | sed 's/!$//')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$short" --observed-hex "$observed_hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "EXPECTED-SIDE-LENGTH:$((EXP_LEN - 1)) expected $EXP_LEN"; then
        echo "NC6 expected-short: DETECTED ($out)" >> "$NEG"
    else
        echo "NC6 expected-short: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    extra="$FRAME""X"
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$extra" --observed-hex "$observed_hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "EXPECTED-SIDE-LENGTH:$((EXP_LEN + 1)) expected $EXP_LEN"; then
        echo "NC7 expected-extra-byte: DETECTED ($out)" >> "$NEG"
    else
        echo "NC7 expected-extra-byte: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi
else
    printf 'NC1 corrupt-expected: NOT-RUN (no successful O0-flto build)\nNC2 truncate-observed: NOT-RUN\nNC3 duplicate-frame: NOT-RUN\nNC4 deliberate-timeout: NOT-RUN\nNC5 expected-trailing-newline: NOT-RUN\nNC6 expected-short: NOT-RUN\nNC7 expected-extra-byte: NOT-RUN\n' > "$NEG"
fi

# ---- replay command record (clean replay = fresh dir + this command) ---------
# F-QA1: record the FULL original invocation (configs/ev/build/...)
# so the recorded command reproduces this run; replay mode writes
# no record of its own.
if [ -z "$REPLAY_OF" ]; then
    _evq=$(printf '%s' "$EV_RUN" | sed "s/'/'\\''/g")
    printf '%s\n' "sh tests/qual/run-qual-eval.sh$ORIG_ARGV --replay-of '$_evq'" \
        > "$EV_RUN/replay-command.txt"
fi

# ---- replay-of mode: fresh run + stable-field diff ----------------------------
REPLAY_FILE=""
if [ -n "$REPLAY_OF" ]; then
    [ -s "$REPLAY_OF/observations.jsonl" ] || { echo "run-qual-eval: replay source missing: $REPLAY_OF/observations.jsonl" >&2; exit 2; }
    # M9-F07: complete replay requires the plan manifest — no silent fallback
    [ -s "$MANIFEST" ] || { echo "run-qual-eval: replay REFUSED — no run manifest ($MANIFEST)" >&2; exit 1; }
    REPLAY_FILE="$EV_RUN/replay-result.txt"
    python3 "$ROOT/tests/qual/replay-check-eval.py" --of "$REPLAY_OF/observations.jsonl" --new "$OBS" --manifest "$MANIFEST" --corpus "$CORPUS" \
        > "$REPLAY_FILE" 2>&1
    rr=$?
    echo "REPLAY: $(cat "$REPLAY_FILE")"
    [ $rr -eq 0 ] || exit 1
fi

# ---- summary + aggregate verdict (FAIL > PARTIAL > PASS) ----------------------
python3 "$ROOT/tests/qual/summarize-eval.py" --obs "$OBS" --negctl "$NEG" \
    --run-id "$RUN_ID" --rev "$REV" --dirty "$DIRTY" --limit "$STEPS" \
    --ev-dir "$EV_RUN" --build-dir "$BUILD_RUN" --replay-file "$REPLAY_FILE" \
    --manifest "$MANIFEST" --corpus "$CORPUS" \
    --ledger-count "$LEDGER_COUNT" \
    > "$EV_RUN/summary.txt" 2>&1
src=$?
cat "$EV_RUN/summary.txt"
# stable leg-glob copy (per-run evidence stays in $EV_RUN; the M3 leg
# summary-glob build/qual-eval-leg/qual-eval-summary.txt is this copy)
cp "$EV_RUN/summary.txt" "$EV_BASE/qual-eval-summary.txt" 2>/dev/null || true
exit $src