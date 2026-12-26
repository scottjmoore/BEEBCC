#!/bin/sh
# BeebCC M9.4 — generated-cases runner (pilot leg + scale/nightly capability).
#
# Plan §5 M9.4: seeded deterministic random typed-expression corpora
# (tests/qual/gen_random.py) executed against the INDEPENDENT evaluator
# oracle (tests/qual/evaluator.py), batch-split into small target images
# (gen_corpus batch discipline: <= 200 cases/batch, ~23 KB planning
# budget, the driver/lld enforce the real fit loudly).
#
# Modes:
#   PILOT (default): the COMMITTED corpus random100-seed20261225
#                    (frozen pilot; regeneration hash gate required).
#   SCALE:           --count N --seed S — generate fresh into the build
#                    dir. The DETERMINISM GATE (same seed -> same bytes)
#                    runs FIRST and blocks scale-up (§5 M9.4 item 3).
#   Nightly capability: --wall-time-secs / --disk-quota-mb quotas stop
#   the run at the fixed quota; completed/rejected/unrun counts are
#   published (a quota stop is PARTIAL — incomplete by design, never a
#   pass). The 100k/night run itself is an owner ops decision.
#
# Startup gates (fail-closed, §3.1): evaluator self-test (frozen corpus),
# target width assertion, ledger sanity, generation determinism/check
# gate, independent corpus cross-check (every record re-evaluated; frame
# reconstructed from recorded hex).
# Negative controls (7, pre-declared EVAL-DIAG diagnostics §3.1) on
# DISPOSABLE copies. Clean replay via --replay-of (separate invocation).
#
# Runner contract (§3.4): exit 0 PASS / 1 FAIL / 3 PARTIAL.
# Usage: run-random.sh [--ev DIR] [--build DIR] [--steps N]
#                      [--count N] [--seed S] [--configs SPEC]
#                      [--wall-time-secs N] [--disk-quota-mb N]
#                      [--replay-of DIR]
#   --configs SPEC: space-free colon list "name:opt:lto name:opt:lto"
#                   (default: O0-flto + Os-noflto — bounded leg).
# Env overrides: QUAL_RANDOM_EV, QUAL_RANDOM_BUILD.
# Evidence: build/qual-random/<run>/random/<cfg>/batch-k/ +
#           artifacts/qual-random/<run>/.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
EVALUATOR="$QUAL/evaluator.py"
GENRANDOM="$QUAL/gen_random.py"
ADAPTER="$QUAL/adapter-py65.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
MOS_CLANG="$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"
VENV="$ROOT/build/qual-venv/bin/python"
DRIVER="$ROOT/driver/beebcc.py"
LINKLD="$ROOT/targets/platform/bbc/link.ld"

EV_BASE="$ROOT/artifacts/qual-random"
BUILD_BASE="$ROOT/build/qual-random"
REPLAY_OF=""
STEPS=2000000
COUNT=0                 # 0 = pilot mode (committed corpus)
SEED=""
CONFIGS="O0-flto:-O0:-flto Os-noflto:-Os:-fno-lto"
WALL_SECS=3600
DISK_MB=512

# F-QA1: capture the original invocation before the parse loop
# consumes $@ (used to write a reproducible replay-command.txt).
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
        --count)     COUNT=$2; shift 2 ;;
        --seed)      SEED=$2; shift 2 ;;
        --configs)   CONFIGS=$2; shift 2 ;;
        --wall-time-secs) WALL_SECS=$2; shift 2 ;;
        --disk-quota-mb)  DISK_MB=$2; shift 2 ;;
        --replay-of) REPLAY_OF=$2; shift 2 ;;
        *) echo "run-random: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "${QUAL_RANDOM_EV:-}" ] && EV_BASE=$QUAL_RANDOM_EV
[ -n "${QUAL_RANDOM_BUILD:-}" ] && BUILD_BASE=$QUAL_RANDOM_BUILD

if [ "$COUNT" -gt 0 ] && [ -z "$SEED" ]; then
    echo "run-random: --count requires --seed" >&2; exit 2
fi
if [ "$COUNT" -eq 0 ]; then
    SEED=20261225          # pilot corpus seed (committed corpus identity)
fi

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
BUILD_RUN="$BUILD_BASE/$RUN_ID"
EV_RUN="$EV_BASE/$RUN_ID"
T0=$(date +%s)

REV=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
DIRTY=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')

sha() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"; }

# corpus resolution: pilot = committed; scale = generated into BUILD_RUN
if [ "$COUNT" -gt 0 ]; then
    CORPUS_ID="random${COUNT}-seed${SEED}"
    CORPUS="$BUILD_RUN/$CORPUS_ID.json"
    MODE_LABEL="scale(count=$COUNT,seed=$SEED)"
else
    CORPUS_ID="random100-seed20261225"
    CORPUS="$QUAL/$CORPUS_ID.json"
    MODE_LABEL="pilot(committed)"
fi
FIXPREFIX="$BUILD_RUN/fixture"

# ---- preflight (explicit UNAVAILABLE, never silent) --------------------------
UNAVAIL=""
[ -x "$VENV" ] || UNAVAIL="$UNAVAIL py65-venv($VENV)"
[ -x "$NM" ] || UNAVAIL="$UNAVAIL llvm-nm($NM)"
[ -x "$MOS_CLANG" ] || UNAVAIL="$UNAVAIL mos-bbc-clang($MOS_CLANG)"
[ -f "$DRIVER" ] || UNAVAIL="$UNAVAIL driver($DRIVER)"
[ -f "$EVALUATOR" ] || UNAVAIL="$UNAVAIL evaluator($EVALUATOR)"
[ -f "$GENRANDOM" ] || UNAVAIL="$UNAVAIL gen_random($GENRANDOM)"
[ -f "$LINKLD" ] || UNAVAIL="$UNAVAIL linker-script($LINKLD)"
[ "$COUNT" -gt 0 ] || [ -f "$CORPUS" ] || UNAVAIL="$UNAVAIL corpus($CORPUS)"
if [ -z "$UNAVAIL" ]; then
    "$VENV" -c 'import py65' 2>/dev/null || UNAVAIL="$UNAVAIL py65-import($VENV)"
fi
if [ -n "$UNAVAIL" ]; then
    echo "run-random: UNAVAILABLE:$UNAVAIL — CPU route cannot run" >&2
    exit 3
fi

# unique run dirs; refuse destructive reuse
if [ -d "$EV_RUN" ] && [ -n "$(ls -A "$EV_RUN" 2>/dev/null)" ]; then
    echo "run-random: REFUSED destructive reuse of $EV_RUN" >&2; exit 2
fi
mkdir -p "$EV_RUN" "$BUILD_RUN" || exit 2

OBS="$EV_RUN/observations.jsonl"
: > "$OBS"

fail_record() { # $1 config, $2 reason
    printf '{"schema":2,"work":"M9.4","run":"%s","case":"BUILD","config":"%s","verdict":"FAIL","diagnostic":"%s","revision":"%s","dirty":"%s"}\n' \
        "$RUN_ID" "$1" "$2" "$REV" "$DIRTY" >> "$OBS"
}

# ---- startup gates (fail-closed) ---------------------------------------------
GATE_LOG="$EV_RUN/startup-gates.txt"
: > "$GATE_LOG"
if ! python3 "$EVALUATOR" --assert-target >> "$GATE_LOG" 2>&1; then
    echo "run-random: TARGET ASSERTION FAILED — see $GATE_LOG" >&2
    exit 1
fi
if ! python3 "$EVALUATOR" --self-test >> "$GATE_LOG" 2>&1; then
    echo "run-random: EVALUATOR SELF-TEST FAILED — see $GATE_LOG" >&2
    exit 1
fi
if ! python3 "$EVALUATOR" --ledger >> "$GATE_LOG" 2>&1; then
    echo "run-random: LEDGER SANITY FAILED — see $GATE_LOG" >&2
    exit 1
fi
LEDGER_COUNT=$(grep -c '^ledger ' "$GATE_LOG" || true)

# generation gate: pilot = regeneration hash check; scale = determinism gate
# (same seed -> same bytes) BEFORE any scale execution (§5 M9.4 item 3)
if [ "$COUNT" -gt 0 ]; then
    if ! python3 "$GENRANDOM" --seed "$SEED" --count "$COUNT" \
            --determinism-gate >> "$GATE_LOG" 2>&1; then
        echo "run-random: DETERMINISM GATE FAILED — see $GATE_LOG" >&2
        exit 1
    fi
    if ! python3 "$GENRANDOM" --seed "$SEED" --count "$COUNT" \
            --out "$BUILD_RUN" >> "$GATE_LOG" 2>&1; then
        echo "run-random: SCALE GENERATION FAILED — see $GATE_LOG" >&2
        exit 1
    fi
else
    if ! python3 "$GENRANDOM" --seed 20261225 --count 100 --check \
            >> "$GATE_LOG" 2>&1; then
        echo "run-random: PILOT REGENERATION CHECK FAILED — see $GATE_LOG" >&2
        exit 1
    fi
fi

# independent corpus cross-check: every record re-evaluated (type+value),
# frame reconstructed from recorded hex (oracle independence — §3.1)
if ! python3 - "$CORPUS" "$QUAL" <<'PYEOF' >> "$GATE_LOG" 2>&1
import sys
sys.path.insert(0, sys.argv[2])
import evaluator as EV
corpus = EV.load_corpus(sys.argv[1])
bad = 0
for case in corpus["cases"]:
    res = EV.eval_case(case, corpus)
    if res["type"] != case["type"] or res["value"] != case["value"]:
        bad += 1
        print("CROSS-CHECK FAIL %s: %r != %r" % (case["id"], res,
              {"type": case["type"], "value": case["value"]}))
frame = EV.expected_frame(corpus)
rec = "E" + "".join(c["hex"] for c in corpus["cases"] if c.get("executed", True)) + "!"
if frame != rec:
    bad += 1
    print("CROSS-CHECK FAIL: frame != recorded-hex reconstruction")
print("RANDOM CORPUS CROSS-CHECK: %s (%d cases, frame %d B)"
      % ("PASS" if not bad else "FAIL", len(corpus["cases"]), len(frame)))
sys.exit(1 if bad else 0)
PYEOF
then
    echo "run-random: CORPUS CROSS-CHECK FAILED — see $GATE_LOG" >&2
    exit 1
fi

# batch plan from the corpus JSON (deterministic, generator-declared)
NB=$(python3 -c "import json;print(len(json.load(open('$CORPUS'))['batches']))")
REJECTED=$(python3 -c "
import json
c = json.load(open('$CORPUS'))
h = c.get('reject_histogram', {})
print(sum(h.values()) - h.get('attempt-cap-exhausted', 0))")
GEN_SHORTFALL=$(python3 -c "
import json
c = json.load(open('$CORPUS'))
print(c['count_requested'] - c['count_generated'])")

# fixture paths per batch (pilot: committed fixtures/; scale: generated)
fixture_for() { # $1 batch index (1-based)
    if [ "$COUNT" -gt 0 ]; then
        if [ "$NB" -eq 1 ]; then echo "$BUILD_RUN/fixtures/$CORPUS_ID.c"
        else echo "$BUILD_RUN/fixtures/$CORPUS_ID-b$1.c"; fi
    else
        if [ "$NB" -eq 1 ]; then echo "$QUAL/fixtures/$CORPUS_ID.c"
        else echo "$QUAL/fixtures/$CORPUS_ID-b$1.c"; fi
    fi
}

# expected frame (evaluator-derived — outside the program under test)
FRAME=$(python3 -c "import sys; sys.path.insert(0,'$QUAL'); import evaluator; print(evaluator.expected_frame(evaluator.load_corpus('$CORPUS')))")
FRAME_LEN=${#FRAME}
{
    echo "startup gates: PASS (target-assert, self-test, ledger x$LEDGER_COUNT, generation-gate, cross-check)"
    echo "mode: $MODE_LABEL — corpus $CORPUS_ID — batches $NB — rejected-at-generation $REJECTED — generation shortfall $GEN_SHORTFALL"
    echo "expected frame length: $FRAME_LEN"
    echo "quotas: wall ${WALL_SECS}s disk ${DISK_MB}MB"
} >> "$GATE_LOG"

# ---- run manifest (M9-F07) — plan-derived BEFORE execution (corpus batch
# plan + config matrix + declared inputs + seed); complete replay requires
# it (no silent fallback to unverified completeness) -----------------------
MANIFEST="$EV_RUN/manifest.json"
cfg_args=""
for cfgspec in $CONFIGS; do cfg_args="$cfg_args --config $cfgspec"; done
fix_args=""
k=1
while [ $k -le "$NB" ]; do
    fix_args="$fix_args --fixture $(fixture_for "$k")"
    k=$((k+1))
done
python3 "$QUAL/gen-run-manifest.py" --corpus "$CORPUS" --work M9.4 \
    --plan run-random $cfg_args --seed "${SEED:-N/A}" \
    --target model-b --mode 7 --engine py65 --engine-version 1.2.0 \
    --evidence-level C --linker "$LINKLD" \
    --target-manifest "$ROOT/targets/model-b/manifest.txt" $fix_args --out "$MANIFEST" \
    || { echo "run-random: MANIFEST GENERATION FAILED — refusing to run without a plan manifest" >&2; exit 1; }

# ---- configuration matrix -----------------------------------------------------
UNRUN_LIST=""          # "cfg:frombatch" entries (quota stops)
QUOTA_STOP=""

for cfgspec in $CONFIGS; do
    cfg=$(echo "$cfgspec" | cut -d: -f1)
    opt=$(echo "$cfgspec" | cut -d: -f2)
    lto=$(echo "$cfgspec" | cut -d: -f3)
    cfgdir="$BUILD_RUN/random/$cfg"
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
        # quota gate (nightly capability: fixed wall-time/disk stop)
        elapsed=$(( $(date +%s) - T0 ))
        if [ "$elapsed" -ge "$WALL_SECS" ]; then
            QUOTA_STOP="wall-time"
            UNRUN_LIST="$UNRUN_LIST $cfg:$k"
            echo "CONFIG $cfg: QUOTA STOP (wall ${elapsed}s >= ${WALL_SECS}s) — batches $k..$NB unrun"
            break
        fi
        used_kb=$(du -sk "$EV_RUN" "$BUILD_RUN" 2>/dev/null | awk '{s+=$1} END {print s+0}')
        if [ "$used_kb" -ge $((DISK_MB * 1024)) ]; then
            QUOTA_STOP="disk"
            UNRUN_LIST="$UNRUN_LIST $cfg:$k"
            echo "CONFIG $cfg: QUOTA STOP (disk ${used_kb}KB >= ${DISK_MB}MB) — batches $k..$NB unrun"
            break
        fi

        bdir="$cfgdir/batch-$k"
        bf=$(fixture_for "$k")
        [ -f "$bf" ] || { cfg_fail="FIXTURE-MISSING-b$k($bf)"; echo "CONFIG $cfg: batch-$k FAIL fixture missing"; break; }
        mkdir -p "$bdir"
        BUILD_ARGV="python3 driver/beebcc.py -mtarget=model-b -mmode=7 $opt $lto $(basename "$bf") -o $(basename "$bf" .c).bin"
        ( cd "$ROOT" && python3 "$DRIVER" -mtarget=model-b -mmode=7 "$opt" "$lto" \
            "$bf" -o "$bdir/$(basename "$bf" .c).bin" ) > "$bdir/build.log" 2>&1
        brc=$?
        bin_name="$(basename "$bf" .c).bin"
        if [ $brc -ne 0 ] || [ ! -s "$bdir/$bin_name" ]; then
            cfg_fail="BUILD-FAIL-b$k(rc=$brc)"
            echo "CONFIG $cfg: batch-$k FAIL build (rc=$brc — $bdir/build.log)"
            break
        fi
        after_lines=$("$NM" "$bdir/$(basename "$bf" .c).elf" 2>/dev/null | awk '$3=="__after_main"')
        after_count=$(echo "$after_lines" | grep -c . || true)
        after_addr=$(echo "$after_lines" | awk '{print $1}' | head -1)
        if [ "$after_count" != "1" ]; then
            cfg_fail="SYMBOL-AMBIGUITY-b$k(count=$after_count)"
            echo "CONFIG $cfg: batch-$k FAIL __after_main x$after_count"
            break
        fi
        "$VENV" "$ADAPTER" --bin "$bdir/$bin_name" --load 0x1900 \
            --after-main "$after_addr" --limit "$STEPS" \
            > "$bdir/adapter.json" 2> "$bdir/adapter.err"
        arc=$?   # F02: capture the adapter rc IMMEDIATELY — NEVER derived
                 # from JSON status (owner execution contract).
        payload=$(python3 -c "import json;print(json.load(open('$bdir/memory-report.json'))['sizes']['file_size_bytes']['raw_image'])" 2>/dev/null || echo 0)
        printf '{"opt_requested":"%s","lto_requested":"%s","whole_program":true,"build_argv":"%s","cwd":"%s","adapter_rc":%d,"after_main":"%s","after_main_count":%d,"bin_sha256":"%s","corpus_sha256":"%s","linker_sha256":"%s","fixture_sha256":"%s","batch":%d,"payload_bytes":%d}\n' \
            "$opt" "$lto" "$BUILD_ARGV" "$ROOT" "$arc" \
            "$after_addr" "$after_count" \
            "$(sha "$bdir/$bin_name")" "$(sha "$CORPUS")" "$(sha "$LINKLD")" \
            "$(sha "$bf")" "$k" "$payload" \
            > "$bdir/meta.json"
        bhex=$(python3 -c "
import json
h = json.load(open('$bdir/adapter.json'))['captured_hex']
print(h[2:-2] if len(h) >= 4 and h[:2] == '45' and h[-2:] == '21' else '')")
        # frame validity (wrapped E/! + rc + status COMPLETE + total
        # length) is the F02 shared contract's job (below) — a
        # failed/missing/invalid batch FAILS the run, never a silent skip.
        concat="$concat$bhex"
        rclist="$rclist $arc"
        echo "CONFIG $cfg: batch-$k ran (rc=$arc, __after_main@$after_addr, payload ${payload}B)"
        k=$((k+1))
    done

    if [ -n "$cfg_fail" ]; then
        fail_record "$cfg" "$cfg_fail"
        continue
    fi
    if [ -n "$QUOTA_STOP" ]; then
        # batches already run in this config are complete; the rest are
        # unrun. Publish a partial frame ONLY if some batch ran (a
        # zero-batch frame would be a bogus 2-byte stub for the NCs).
        # (F02 batch validation is skipped for a quota stop: unrun
        # batches are PUBLISHED, and an incomplete-by-design run is
        # PARTIAL — never judged as a complete-batch contract.)
        if [ -n "$concat" ]; then
            observed_hex="45${concat}21"
            echo "$observed_hex" > "$cfgdir/observed-frame-hex.txt"
        fi
        continue
    fi

    # F02 shared batch contract (single source: exec-validate.py): every
    # batch must produce valid evidence (exists+parses+schema+rc+status
    # COMPLETE+wrapped frame) and the concatenated total must equal the
    # canonical frame length — a failed/missing/invalid batch FAILS the
    # run (§3.1/§3.4).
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
        --limit "$STEPS" --root "$ROOT" --work M9.4 --corpus "$CORPUS" \
        --seed "$SEED" \
        >> "$OBS" || { fail_record "$cfg" OBS-FAIL; continue; }
done

# ---- negative controls (§3.1: pre-declared EVAL-DIAG diagnostics) -------------
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
first=""
for cfgspec in $CONFIGS; do
    cfg=$(echo "$cfgspec" | cut -d: -f1)
    d="$BUILD_RUN/random/$cfg"
    if [ -s "$d/observed-frame-hex.txt" ]; then first="$d"; break; fi
done
if [ -n "$first" ]; then
    observed_hex=$(cat "$first/observed-frame-hex.txt")
    first_batch=$(ls -d "$first"/batch-* 2>/dev/null | head -1)
    first_bin=$(ls "$first_batch"/*.bin 2>/dev/null | head -1)
    first_elf=$(ls "$first_batch"/*.elf 2>/dev/null | head -1)
    after_addr=$("$NM" "$first_elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    EXP_LEN=$FRAME_LEN

    # NC1 corrupt-expected: flip the first hex nibble of a disposable
    # expected copy (frame starts E<first-case-hex> — NOT assumed 'E1')
    corrupted=$(python3 -c "
import sys
f = sys.argv[1]
alt = '1' if f[1] != '1' else '2'
print('E' + alt + f[2:])" "$FRAME")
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
elif [ -n "$QUOTA_STOP" ]; then
    # quota stop before ANY execution: no observed frame exists to corrupt.
    # Nothing failed — the run stopped by design: record SKIPPED (the
    # summarizer's NOT-RUN=FAIL rule does not apply; unrun is published).
    printf 'NC1-NC7: SKIPPED — quota stop (%s) before any execution; unrun published; not a failure\n' "$QUOTA_STOP" > "$NEG"
else
    printf 'NC1 corrupt-expected: NOT-RUN (no successful run)\nNC2 truncate-observed: NOT-RUN\nNC3 duplicate-frame: NOT-RUN\nNC4 deliberate-timeout: NOT-RUN\nNC5 expected-trailing-newline: NOT-RUN\nNC6 expected-short: NOT-RUN\nNC7 expected-extra-byte: NOT-RUN\n' > "$NEG"
fi

# ---- replay command record ----------------------------------------------------
# F-QA1: record the FULL original invocation (count/seed/configs/ev/
# build) so the recorded command reproduces this run; a bare
# --replay-of defaults to pilot mode and cannot replay scale evidence.
if [ -z "$REPLAY_OF" ]; then
    _evq=$(printf '%s' "$EV_RUN" | sed "s/'/'\\''/g")
    printf '%s\n' "sh tests/qual/run-random.sh$ORIG_ARGV --replay-of '$_evq'" \
        > "$EV_RUN/replay-command.txt"
fi

# ---- replay-of mode -----------------------------------------------------------
REPLAY_FILE=""
if [ -n "$REPLAY_OF" ]; then
    [ -s "$REPLAY_OF/observations.jsonl" ] || { echo "run-random: replay source missing: $REPLAY_OF/observations.jsonl" >&2; exit 2; }
    # M9-F07: complete replay requires the plan manifest — no silent fallback
    [ -s "$MANIFEST" ] || { echo "run-random: replay REFUSED — no run manifest ($MANIFEST)" >&2; exit 1; }
    REPLAY_FILE="$EV_RUN/replay-result.txt"
    python3 "$ROOT/tests/qual/replay-check-eval.py" --of "$REPLAY_OF/observations.jsonl" --new "$OBS" --manifest "$MANIFEST" --corpus "$CORPUS" \
        > "$REPLAY_FILE" 2>&1
    rr=$?
    echo "REPLAY: $(cat "$REPLAY_FILE")"
    [ $rr -eq 0 ] || exit 1
fi

# ---- published counts (M9.4 item 4: completed/rejected/unrun) -----------------
# completed = observation records (case x configuration comparisons);
# unrun = CASES in unrun batches x configurations (quota-stop units are
# batch-atomic; the case count is published for comparability).
COMPLETED=$(grep -vc '"case":"BUILD"' "$OBS" || true)
if [ -z "$UNRUN_LIST" ]; then
    UNRUN=0
else
    UNRUN=$(python3 -c "
import sys, json
c = json.load(open('$CORPUS'))
b = c['batches']
tot = 0
for spec in sys.argv[1].split():
    cfg, k = spec.rsplit(':', 1)
    tot += sum(len(b[j]) for j in range(int(k) - 1, len(b)))
print(tot)" "$UNRUN_LIST")
fi
{
    echo "published-counts: completed=$COMPLETED rejected=$REJECTED unrun=$UNRUN quota-stop=${QUOTA_STOP:-none} generation-shortfall=$GEN_SHORTFALL"
} > "$EV_RUN/published-counts.txt"
cat "$EV_RUN/published-counts.txt"

# ---- summary + aggregate verdict ---------------------------------------------
python3 "$ROOT/tests/qual/summarize-eval.py" --obs "$OBS" --negctl "$NEG" \
    --run-id "$RUN_ID" --rev "$REV" --dirty "$DIRTY" --limit "$STEPS" \
    --ev-dir "$EV_RUN" --build-dir "$BUILD_RUN" --replay-file "$REPLAY_FILE" \
    --manifest "$MANIFEST" --corpus "$CORPUS" \
    --ledger-count "$LEDGER_COUNT" --work M9.4 --verdict-prefix QUAL-RANDOM \
    --extra "completed=$COMPLETED" --extra "rejected=$REJECTED" \
    --extra "unrun=$UNRUN" --extra "quota-stop=${QUOTA_STOP:-none}" \
    --extra "generation-shortfall=$GEN_SHORTFALL" \
    > "$EV_RUN/summary.txt" 2>&1
src=$?
cat "$EV_RUN/summary.txt"
cp "$EV_RUN/summary.txt" "$EV_BASE/qual-random-summary.txt" 2>/dev/null || true
exit $src