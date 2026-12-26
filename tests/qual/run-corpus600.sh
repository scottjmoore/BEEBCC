#!/bin/sh
# BeebCC M9.3a-ii — corpus600 FULL runner (STANDALONE; not a suite leg).
#
# Plan §5 M9.3 / M9.3a deferred remainder + M9 corrective PR-D: the full
# widened corpus (tests/qual/corpus600.json — frozen 30 + 150-stage +
# 600-stage + 1200-stage (S1 coverage stage 1) + 1800-stage (S1 coverage
# stage 2) + 2400-stage (PR-D stage 3) + PR-H arrays margin
# (AR157-AR180); 2515 executed cases) x 6
# configurations (Model B MODE 7; -O0/-O2/-Os
# x explicit -flto/-fno-lto; whole-program) = 15090 comparisons
# (--configs overrides the matrix; the 12-config promotion matrix
# {-O0,-O1,-O2,-O3,-Os,-Oz} x {-flto,-fno-lto} = 30180 comparisons)
# against the INDEPENDENT evaluator stream (evaluator.py v2.3
# --corpus corpus600.json --frame).
#
# BATCH SPLIT (measured 2026-12-26): the single-image corpus600.c
# overflows the region; gen_corpus.py splits the 2515 executed cases
# into 21 batches (<= 120 cases — stage 1 measured 200 overflowed
# O2-flto by 890 B -> 150; stage 2 measured 150 overflowed O0-flto on
# the control-dense batch-11 by 1,028 B, and 130 FAILED the matrix on
# the cross-batch sn window (ST049/ST050); 120 keeps the whole window
# in one program and measures max 18,038 B vs the 23,552 B budget,
# margin 5,514 B). This runner builds each batch, strips each batch
# frame's E/!, concatenates the case hex into the full frame, and
# compares it against the canonical evaluator frame (compare-eval.py,
# expected-side length checked against the CANONICAL length — M9.1 QA
# D-MED discipline).
#
# Startup gates (fail-closed, §3.1): target width assertion, evaluator
# self-test (incl. corpus600 cross-check), ledger sanity.
# Negative controls (7, pre-declared EVAL-DIAG diagnostics §3.1) on
# DISPOSABLE copies. Clean replay via --replay-of (separate invocation).
#
# Runner contract (§3.4): exit 0 PASS / 1 FAIL / 3 PARTIAL.
# Usage: run-corpus600.sh [--ev DIR] [--build DIR] [--steps N]
#                         [--replay-of DIR]
# Env overrides: QUAL_CORPUS600_EV, QUAL_CORPUS600_BUILD.
# Evidence: build/qual-corpus600/<run>/corpus600/<cfg>/batch-k/ +
#           artifacts/qual-corpus600/<run>/.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
FIXDIR="$QUAL/fixtures"
CORPUS="$QUAL/corpus600.json"
EVALUATOR="$QUAL/evaluator.py"
ADAPTER="$QUAL/adapter-py65.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
MOS_CLANG="$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"
VENV="$ROOT/build/qual-venv/bin/python"
DRIVER="$ROOT/driver/beebcc.py"
LINKLD="$ROOT/targets/platform/bbc/link.ld"

EV_BASE="$ROOT/artifacts/qual-corpus600"
BUILD_BASE="$ROOT/build/qual-corpus600"
REPLAY_OF=""
STEPS=2000000
CONFIGS="O0-flto:-O0:-flto O0-noflto:-O0:-fno-lto O2-flto:-O2:-flto O2-noflto:-O2:-fno-lto Os-flto:-Os:-flto Os-noflto:-Os:-fno-lto"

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
        --configs)   CONFIGS=$2; shift 2 ;;
        --replay-of) REPLAY_OF=$2; shift 2 ;;
        *) echo "run-corpus600: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "${QUAL_CORPUS600_EV:-}" ] && EV_BASE=$QUAL_CORPUS600_EV
[ -n "${QUAL_CORPUS600_BUILD:-}" ] && BUILD_BASE=$QUAL_CORPUS600_BUILD

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
BUILD_RUN="$BUILD_BASE/$RUN_ID"
EV_RUN="$EV_BASE/$RUN_ID"

REV=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
DIRTY=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')

sha() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"; }

# batch plan from the corpus JSON (deterministic, generator-declared)
NB=$(python3 -c "import json;print(len(json.load(open('$CORPUS'))['batches']))")

# ---- preflight (explicit UNAVAILABLE, never silent) --------------------------
UNAVAIL=""
[ -x "$VENV" ] || UNAVAIL="$UNAVAIL py65-venv($VENV)"
[ -x "$NM" ] || UNAVAIL="$UNAVAIL llvm-nm($NM)"
[ -x "$MOS_CLANG" ] || UNAVAIL="$UNAVAIL mos-bbc-clang($MOS_CLANG)"
[ -f "$DRIVER" ] || UNAVAIL="$UNAVAIL driver($DRIVER)"
[ -f "$CORPUS" ] || UNAVAIL="$UNAVAIL corpus($CORPUS)"
[ -f "$EVALUATOR" ] || UNAVAIL="$UNAVAIL evaluator($EVALUATOR)"
[ -f "$LINKLD" ] || UNAVAIL="$UNAVAIL linker-script($LINKLD)"
k=1
while [ $k -le "$NB" ]; do
    [ -f "$FIXDIR/corpus600-b$k.c" ] || UNAVAIL="$UNAVAIL batch-fixture(corpus600-b$k.c)"
    k=$((k+1))
done
if [ -z "$UNAVAIL" ]; then
    "$VENV" -c 'import py65' 2>/dev/null || UNAVAIL="$UNAVAIL py65-import($VENV)"
fi
if [ -n "$UNAVAIL" ]; then
    echo "run-corpus600: UNAVAILABLE:$UNAVAIL — CPU route cannot run" >&2
    exit 3
fi

# unique run dirs; refuse destructive reuse
if [ -d "$EV_RUN" ] && [ -n "$(ls -A "$EV_RUN" 2>/dev/null)" ]; then
    echo "run-corpus600: REFUSED destructive reuse of $EV_RUN" >&2; exit 2
fi
mkdir -p "$EV_RUN" || exit 2

OBS="$EV_RUN/observations.jsonl"
: > "$OBS"

fail_record() { # $1 config, $2 reason
    printf '{"schema":2,"work":"M9.3","run":"%s","case":"BUILD","config":"%s","verdict":"FAIL","diagnostic":"%s","revision":"%s","dirty":"%s"}\n' \
        "$RUN_ID" "$1" "$2" "$REV" "$DIRTY" >> "$OBS"
}

# ---- startup gates (fail-closed) ---------------------------------------------
GATE_LOG="$EV_RUN/startup-gates.txt"
: > "$GATE_LOG"
if ! python3 "$EVALUATOR" --corpus "$CORPUS" --assert-target >> "$GATE_LOG" 2>&1; then
    echo "run-corpus600: TARGET ASSERTION FAILED — see $GATE_LOG" >&2
    exit 1
fi
if ! python3 "$EVALUATOR" --corpus "$CORPUS" --self-test >> "$GATE_LOG" 2>&1; then
    echo "run-corpus600: EVALUATOR SELF-TEST FAILED — see $GATE_LOG" >&2
    exit 1
fi
if ! python3 "$EVALUATOR" --corpus "$CORPUS" --ledger >> "$GATE_LOG" 2>&1; then
    echo "run-corpus600: LEDGER SANITY FAILED — see $GATE_LOG" >&2
    exit 1
fi
LEDGER_COUNT=$(grep -c '^ledger ' "$GATE_LOG" || true)
echo "startup gates: PASS (target-assert, self-test, ledger x$LEDGER_COUNT)" \
    >> "$GATE_LOG"

# expected frame (evaluator-derived — outside the program under test)
FRAME=$(python3 -c "import sys; sys.path.insert(0,'$QUAL'); import evaluator; print(evaluator.expected_frame(evaluator.load_corpus('$CORPUS')))")
FRAME_LEN=${#FRAME}
echo "expected frame length: $FRAME_LEN" >> "$GATE_LOG"

# ---- configuration matrix (default 6 configs x NB batches; --configs
# overrides — the 12-config promotion matrix is
# {-O0,-O1,-O2,-O3,-Os,-Oz} x {-flto,-fno-lto}) -------------------------------

# ---- run manifest (M9-F07) — derived from the PLAN BEFORE execution -----
# (corpus batch plan + config matrix + input identities; gen-run-manifest.py
# never reads observations.jsonl). Complete replay REQUIRES this manifest:
# no silent fallback to unverified completeness. Generation failure is
# fail-closed (exit 1) — a run without a plan manifest is not a
# complete-replay run.
MANIFEST="$EV_RUN/manifest.json"
cfg_args=""
for cfgspec in $CONFIGS; do cfg_args="$cfg_args --config $cfgspec"; done
fix_args=""
k=1
while [ $k -le "$NB" ]; do
    fix_args="$fix_args --fixture $FIXDIR/corpus600-b$k.c"
    k=$((k+1))
done
python3 "$QUAL/gen-run-manifest.py" --corpus "$CORPUS" --work M9.3 \
    --plan run-corpus600 $cfg_args --target model-b --mode 7 \
    --engine py65 --engine-version 1.2.0 --evidence-level C \
    --linker "$LINKLD" \
    --target-manifest "$ROOT/targets/model-b/manifest.txt" $fix_args --out "$MANIFEST" \
    || { echo "run-corpus600: MANIFEST GENERATION FAILED — refusing to run without a plan manifest" >&2; exit 1; }

for cfgspec in $CONFIGS; do
    cfg=$(echo "$cfgspec" | cut -d: -f1)
    opt=$(echo "$cfgspec" | cut -d: -f2)
    lto=$(echo "$cfgspec" | cut -d: -f3)
    cfgdir="$BUILD_RUN/corpus600/$cfg"
    mkdir -p "$cfgdir" || { fail_record "$cfg" MKDIR-FAIL; echo "CONFIG $cfg: FAIL mkdir"; continue; }
    blist=""
    i=1
    while [ $i -le "$NB" ]; do
        [ $i -gt 1 ] && blist="$blist,"
        blist="$blist$cfgdir/batch-$i"
        i=$((i+1))
    done

    concat=""
    cfg_fail=""
    rclist=""
    k=1
    while [ $k -le "$NB" ] && [ -z "$cfg_fail" ]; do
        bdir="$cfgdir/batch-$k"
        bf="$FIXDIR/corpus600-b$k.c"
        mkdir -p "$bdir"
        BUILD_ARGV="python3 driver/beebcc.py -mtarget=model-b -mmode=7 $opt $lto tests/qual/fixtures/corpus600-b$k.c -o corpus600-b$k.bin"
        ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" "$lto" \
            "$bf" -o "$bdir/corpus600-b$k.bin" ) > "$bdir/build.log" 2>&1
        brc=$?
        if [ $brc -ne 0 ] || [ ! -s "$bdir/corpus600-b$k.bin" ]; then
            cfg_fail="BUILD-FAIL-b$k(rc=$brc)"
            echo "CONFIG $cfg: batch-$k FAIL build (rc=$brc — $bdir/build.log)"
            break
        fi
        after_lines=$("$NM" "$bdir/corpus600-b$k.elf" 2>/dev/null | awk '$3=="__after_main"')
        after_count=$(echo "$after_lines" | grep -c . || true)
        after_addr=$(echo "$after_lines" | awk '{print $1}' | head -1)
        if [ "$after_count" != "1" ]; then
            cfg_fail="SYMBOL-AMBIGUITY-b$k(count=$after_count)"
            echo "CONFIG $cfg: batch-$k FAIL __after_main x$after_count"
            break
        fi
        "$VENV" "$ADAPTER" --bin "$bdir/corpus600-b$k.bin" --load 0x1900 \
            --after-main "$after_addr" --limit "$STEPS" \
            > "$bdir/adapter.json" 2> "$bdir/adapter.err"
        arc=$?   # F02: capture the adapter rc IMMEDIATELY — NEVER derived
                 # from JSON status (the Phase-1 audit found the derived
                 # rc here; owner contract: the ACTUAL return code).
        printf '{"opt_requested":"%s","lto_requested":"%s","whole_program":true,"build_argv":"%s","cwd":"%s","adapter_rc":%d,"after_main":"%s","after_main_count":%d,"bin_sha256":"%s","corpus_sha256":"%s","linker_sha256":"%s","fixture_sha256":"%s","batch":%d}\n' \
            "$opt" "$lto" "$BUILD_ARGV" "$ROOT" "$arc" \
            "$after_addr" "$after_count" \
            "$(sha "$bdir/corpus600-b$k.bin")" "$(sha "$CORPUS")" "$(sha "$LINKLD")" \
            "$(sha "$bf")" "$k" \
            > "$bdir/meta.json"
        bhex=$(python3 -c "
import json
h = json.load(open('$bdir/adapter.json'))['captured_hex']
print(h[2:-2] if len(h) >= 4 and h[:2] == '45' and h[-2:] == '21' else '')")
        # frame validity (wrapped E/! + rc + status COMPLETE + total
        # length) is the F02 shared contract's job (below) — not judged
        # per batch here; a failed/missing batch FAILS the run.
        concat="$concat$bhex"
        rclist="$rclist $arc"
        echo "CONFIG $cfg: batch-$k ran (rc=$arc, __after_main@$after_addr)"
        k=$((k+1))
    done

    if [ -n "$cfg_fail" ]; then
        fail_record "$cfg" "$cfg_fail"
        continue
    fi

    # F02 shared batch contract (single source: exec-validate.py): every
    # batch must produce valid evidence (exists+parses+schema+rc+status
    # COMPLETE+wrapped frame) and the concatenated total must equal the
    # canonical frame length — a failed/missing/invalid batch FAILS the
    # run (never silently omitted; §3.1/§3.4).
    rcs_csv=$(echo $rclist | tr ' ' ',')
    vout=$(exec_validate_batches "$blist" "$rcs_csv" \
        --expected-len "$FRAME_LEN" --wrapped); vrc=$?
    if [ $vrc -ne 0 ]; then
        fail_record "$cfg" "EXEC-VALIDATE:$(echo "$vout" | tr '\n' ';')"
        echo "CONFIG $cfg: FAIL exec-validate ($vout)"
        continue
    fi

    observed_hex="45${concat}21"
    echo "$observed_hex" > "$cfgdir/observed-frame-hex.txt"
    python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" \
        --observed-hex "$observed_hex" --expected-len "$FRAME_LEN" \
        > "$cfgdir/frame-cmp.txt" 2>&1
    frc=$?
    cat "$cfgdir/frame-cmp.txt"
    # M9-F11: the frame comparison is a REQUIRED operation — a nonzero
    # exit (mismatch 1, usage/parse 2, crash 126/127, timeout) FAILS
    # this configuration; obs-eval must not be allowed to overwrite
    # the failure with per-case verdicts derived from the same frame.
    if [ $frc -ne 0 ]; then
        fail_record "$cfg" "FRAME-CMP-FAIL(rc=$frc)"
        echo "CONFIG $cfg: FAIL frame comparison (rc=$frc — $cfgdir/frame-cmp.txt)"
        continue
    fi

    python3 "$ROOT/tests/qual/obs-eval.py" \
        --batches "$blist" \
        --config "$cfg" --run-id "$RUN_ID" --rev "$REV" --dirty "$DIRTY" \
        --limit "$STEPS" --root "$ROOT" --work M9.3 --corpus "$CORPUS" \
        >> "$OBS" || { fail_record "$cfg" OBS-FAIL; continue; }
done

# ---- negative controls (§3.1: pre-declared EVAL-DIAG diagnostics) -------------
# Each control corrupts a DISPOSABLE copy only — golden data is never modified.
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
# NC source: first entry of $CONFIGS (was hardcoded O0-flto;
# D4 — a --configs set omitting O0-flto must still run the NCs).
first_id=$(printf '%s' "$CONFIGS" | awk '{print $1}'); first_id=${first_id%%:*}
first="$BUILD_RUN/corpus600/$first_id"
if [ -s "$first/observed-frame-hex.txt" ]; then
    observed_hex=$(cat "$first/observed-frame-hex.txt")
    first_bin="$first/batch-1/corpus600-b1.bin"
    after_addr=$("$NM" "$first/batch-1/corpus600-b1.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    EXP_LEN=$FRAME_LEN

    # NC1 corrupt-expected: flip one nibble of a disposable expected copy
    corrupted=$(printf '%s' "$FRAME" | sed 's/^E1/E2/')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$corrupted" --observed-hex "$observed_hex" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q 'EXPECTED-MISMATCH@1'; then
        echo "NC1 corrupt-expected: DETECTED ($out)" >> "$NEG"
    else
        echo "NC1 corrupt-expected: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC2 truncate-observed
    trunc=$(printf '%s' "$observed_hex" | sed 's/..$//')
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" --observed-hex "$trunc" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((EXP_LEN - 1)) expected $EXP_LEN"; then
        echo "NC2 truncate-observed: DETECTED ($out)" >> "$NEG"
    else
        echo "NC2 truncate-observed: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC3 duplicate-frame
    dup="$observed_hex$observed_hex"
    out=$(python3 "$ROOT/tests/qual/compare-eval.py" --expected "$FRAME" --observed-hex "$dup" --expected-len "$EXP_LEN"); rc=$?
    if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((EXP_LEN * 2)) expected $EXP_LEN"; then
        echo "NC3 duplicate-frame: DETECTED ($out)" >> "$NEG"
    else
        echo "NC3 duplicate-frame: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
    fi

    # NC4 deliberate timeout (batch-1 bin, limit 50)
    "$VENV" "$ADAPTER" --bin "$first_bin" --load 0x1900 \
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
    printf 'NC1 corrupt-expected: NOT-RUN (no successful O0-flto run)\nNC2 truncate-observed: NOT-RUN\nNC3 duplicate-frame: NOT-RUN\nNC4 deliberate-timeout: NOT-RUN\nNC5 expected-trailing-newline: NOT-RUN\nNC6 expected-short: NOT-RUN\nNC7 expected-extra-byte: NOT-RUN\n' > "$NEG"
fi

# ---- replay command record ----------------------------------------------------
# F-QA1: record the FULL original invocation (configs/ev/build/...)
# so the recorded command reproduces this run; replay mode writes
# no record of its own.
if [ -z "$REPLAY_OF" ]; then
    _evq=$(printf '%s' "$EV_RUN" | sed "s/'/'\\''/g")
    printf '%s\n' "sh tests/qual/run-corpus600.sh$ORIG_ARGV --replay-of '$_evq'" \
        > "$EV_RUN/replay-command.txt"
fi

# ---- replay-of mode -----------------------------------------------------------
REPLAY_FILE=""
if [ -n "$REPLAY_OF" ]; then
    [ -s "$REPLAY_OF/observations.jsonl" ] || { echo "run-corpus600: replay source missing: $REPLAY_OF/observations.jsonl" >&2; exit 2; }
    # M9-F07: complete replay requires the plan manifest — NO silent
    # fallback to unverified completeness (a manifest-less comparison is
    # a diagnostic only and cannot satisfy the release gate).
    [ -s "$MANIFEST" ] || { echo "run-corpus600: replay REFUSED — no run manifest ($MANIFEST); complete-replay verification requires the plan manifest" >&2; exit 1; }
    REPLAY_FILE="$EV_RUN/replay-result.txt"
    python3 "$ROOT/tests/qual/replay-check-eval.py" --of "$REPLAY_OF/observations.jsonl" --new "$OBS" --manifest "$MANIFEST" --corpus "$CORPUS" \
        > "$REPLAY_FILE" 2>&1
    rr=$?
    echo "REPLAY: $(cat "$REPLAY_FILE")"
    [ $rr -eq 0 ] || exit 1
fi

# ---- summary + aggregate verdict ---------------------------------------------
python3 "$ROOT/tests/qual/summarize-eval.py" --obs "$OBS" --negctl "$NEG" \
    --run-id "$RUN_ID" --rev "$REV" --dirty "$DIRTY" --limit "$STEPS" \
    --ev-dir "$EV_RUN" --build-dir "$BUILD_RUN" --replay-file "$REPLAY_FILE" \
    --manifest "$MANIFEST" --corpus "$CORPUS" \
    --ledger-count "$LEDGER_COUNT" --work M9.3 --verdict-prefix QUAL-CORPUS600 \
    > "$EV_RUN/summary.txt" 2>&1
src=$?
cat "$EV_RUN/summary.txt"
cp "$EV_RUN/summary.txt" "$EV_BASE/qual-corpus600-summary.txt" 2>/dev/null || true
exit $src