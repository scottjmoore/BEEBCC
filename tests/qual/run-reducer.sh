#!/bin/sh
# BeebCC M9.4b — reducer demo runner (inject -> detect -> reduce -> classify).
#
# Plan §5 M9.4 items 5-7 + M9 gate line 328 criterion 4 ("QA reproduces
# at least one intentional failure independently"):
#   * INJECT: deterministic AST-level operator swap on the first swappable
#     executed case of a seeded generated corpus (gen_random.py v1, seed
#     20261225, count 8 — demo-sized; the oracle corpus JSON is NEVER
#     modified; only a disposable fixture copy is edited).
#   * DETECT: repo driver build (O0 -flto) + adapter-py65 CPU run +
#     compare-eval.py — the pre-declared EXPECTED-MISMATCH diagnostic MUST
#     appear (a non-detected injection fails the runner: harness integrity).
#   * REDUCE: stage A (isolate the faulty case — unused statements removed)
#     + stage B (bounded simplification: keep-left/right, literal ->
#     boundary, cast-type; evaluator-validated preconditions + failure
#     preservation + build verification; minimisation objective).
#   * CLASSIFY: driver vs DIRECT pinned-clang (the driver's own echoed
#     command, -o/-Map rewritten) + CPU (py65) vs EMULATOR (beebjit via
#     the run-machine.sh discipline — HARD RULE 7 path validation BEFORE
#     launch). Classes: frontend/optimisation/backend/ABI/library/loader/
#     harness/unresolved.
#
# Startup gates (fail-closed): target-assert, evaluator self-test,
# generation determinism gate, corpus cross-check, reducer self-check
# (NC3 failure-preservation + NC4 precondition gates).
# Negative controls: NC1/NC2 comparator strictness on the DETECT frame
# (disposable copies); NC3/NC4 = reducer self-check (recorded).
#
# Verdict (§3.4): REDUCER VERDICT: exit 0 PASS / 1 FAIL / 3 PARTIAL
# (PARTIAL = honest UNAVAILABLE machine route; never a pass).
#
# Usage: run-reducer.sh [--ev DIR] [--build DIR] [--seed N] [--count N]
#                       [--no-machine] [--replay-of DIR]
# Env overrides: QUAL_REDUCER_EV, QUAL_REDUCER_BUILD.
# Evidence: build/qual-reducer/<run>/ + artifacts/qual-reducer/<run>/.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
. "$QUAL/exec-validate-lib.sh"   # F02 shared execution contract (single source)
EVALUATOR="$QUAL/evaluator.py"
GENRANDOM="$QUAL/gen_random.py"
REDUCER="$QUAL/reducer.py"
ADAPTER="$QUAL/adapter-py65.py"
COMPARE="$QUAL/compare-eval.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
OBJDUMP="$ROOT/build/toolchain/llvm-mos/bin/llvm-objdump"
MOS_CLANG="$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"
VENV="$ROOT/build/qual-venv/bin/python"
DRIVER="$ROOT/driver/beebcc.py"
MKSSD="$ROOT/tools/mkssd.py"
M1CHECK="$ROOT/tools/m1check.py"
M0RUN="$ROOT/tools/m0run.sh"
BJJ_DIR="$ROOT/build/upstream/beebjit"
BJJ="$BJJ_DIR/beebjit"
ROM_BASIC="$BJJ_DIR/roms/basic.rom"
ROM_DFS="$BJJ_DIR/roms/DFS-0.9.rom"

EV_BASE="$ROOT/artifacts/qual-reducer"
BUILD_BASE="$ROOT/build/qual-reducer"
SEED=20261225
COUNT=8
MACHINE=1
REPLAY_OF=""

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
        --seed)      SEED=$2; shift 2 ;;
        --count)     COUNT=$2; shift 2 ;;
        --no-machine) MACHINE=0; shift ;;
        --replay-of) REPLAY_OF=$2; shift 2 ;;
        *) echo "run-reducer: unknown argument $1" >&2; exit 2 ;;
    esac
done
[ -n "${QUAL_REDUCER_EV:-}" ] && EV_BASE=$QUAL_REDUCER_EV
[ -n "${QUAL_REDUCER_BUILD:-}" ] && BUILD_BASE=$QUAL_REDUCER_BUILD

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
BUILD_RUN="$BUILD_BASE/$RUN_ID"
EV_RUN="$EV_BASE/$RUN_ID"
CORPUS_ID="random${COUNT}-seed${SEED}"

REV=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)
DIRTY=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')

sha() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$1"; }

# ---- preflight (explicit UNAVAILABLE, never silent) --------------------------
UNAVAIL=""
[ -x "$VENV" ] || UNAVAIL="$UNAVAIL py65-venv($VENV)"
[ -x "$NM" ] || UNAVAIL="$UNAVAIL llvm-nm($NM)"
[ -x "$OBJDUMP" ] || UNAVAIL="$UNAVAIL llvm-objdump($OBJDUMP)"
[ -x "$MOS_CLANG" ] || UNAVAIL="$UNAVAIL mos-bbc-clang($MOS_CLANG)"
[ -f "$DRIVER" ] || UNAVAIL="$UNAVAIL driver($DRIVER)"
for f in "$EVALUATOR" "$GENRANDOM" "$REDUCER" "$ADAPTER" "$COMPARE"; do
    [ -f "$f" ] || UNAVAIL="$UNAVAIL $f"
done
if [ -z "$UNAVAIL" ]; then
    "$VENV" -c 'import py65' 2>/dev/null || UNAVAIL="$UNAVAIL py65-import($VENV)"
fi
if [ -n "$UNAVAIL" ]; then
    echo "run-reducer: UNAVAILABLE:$UNAVAIL — CPU route cannot run" >&2
    exit 3
fi

if [ -d "$EV_RUN" ] && [ -n "$(ls -A "$EV_RUN" 2>/dev/null)" ]; then
    echo "run-reducer: REFUSED destructive reuse of $EV_RUN" >&2; exit 2
fi
mkdir -p "$EV_RUN" "$BUILD_RUN/work" || exit 2

SUM="$EV_RUN/summary.txt"
{
    echo "# BeebCC M9.4b reducer demo — run $RUN_ID — $(date -u +%FT%TZ)"
    echo "# plan §5 M9.4 items 5-7; M9 gate criterion 4 material"
} > "$SUM"

fail() { cp "$SUM" "$EV_BASE/qual-reducer-summary.txt" 2>/dev/null; echo "REDUCER VERDICT: FAIL — $1" >> "$SUM"; cat "$SUM"; exit 1; }

# ---- startup gates (fail-closed) ---------------------------------------------
GATES="$EV_RUN/startup-gates.txt"
: > "$GATES"
python3 "$EVALUATOR" --assert-target >> "$GATES" 2>&1 \
    || fail "target assertion (see $GATES)"
python3 "$EVALUATOR" --self-test >> "$GATES" 2>&1 \
    || fail "evaluator self-test (see $GATES)"
python3 "$GENRANDOM" --seed "$SEED" --count "$COUNT" --determinism-gate \
    >> "$GATES" 2>&1 || fail "generation determinism gate (see $GATES)"
python3 "$GENRANDOM" --seed "$SEED" --count "$COUNT" --out "$BUILD_RUN" \
    >> "$GATES" 2>&1 || fail "demo generation (see $GATES)"
CORPUS="$BUILD_RUN/$CORPUS_ID.json"
FIXTURE="$BUILD_RUN/fixtures/$CORPUS_ID.c"
[ -s "$CORPUS" ] && [ -s "$FIXTURE" ] || fail "demo corpus/fixture missing"
# independent corpus cross-check (every record re-evaluated; frame from hex)
python3 - "$CORPUS" "$QUAL" >> "$GATES" 2>&1 <<'PYEOF' \
    || fail "corpus cross-check (see $GATES)"
import sys
sys.path.insert(0, sys.argv[2])
import evaluator as EV
corpus = EV.load_corpus(sys.argv[1])
bad = 0
for case in corpus["cases"]:
    res = EV.eval_case(case, corpus)
    if res["type"] != case["type"] or res["value"] != case["value"]:
        bad += 1
print("REDUCER CORPUS CROSS-CHECK: %s (%d cases)"
      % ("PASS" if not bad else "FAIL", len(corpus["cases"])))
sys.exit(1 if bad else 0)
PYEOF
python3 "$REDUCER" --self-check --corpus "$CORPUS" >> "$GATES" 2>&1 \
    || fail "reducer self-check NC3/NC4 (see $GATES)"
echo "gates: PASS (target-assert, self-test, determinism, generation, cross-check, reducer-self-check)" >> "$GATES"

# ---- reducer pipeline (inject -> detect -> reduce -> final verify) -----------
python3 "$REDUCER" --corpus "$CORPUS" --fixture "$FIXTURE" \
    --workdir "$BUILD_RUN/work" >> "$GATES" 2>&1 || fail "reducer pipeline (see $GATES)"
REC="$BUILD_RUN/work/reducer-record.json"
[ -s "$REC" ] || fail "reducer record missing"

# evidence copies (disposable sources preserved; committed corpora untouched)
cp "$CORPUS" "$EV_RUN/demo-corpus.json"
cp "$FIXTURE" "$EV_RUN/demo-original.c"
cp "$BUILD_RUN/work/demo-injected.c" "$EV_RUN/demo-injected.c"
cp "$BUILD_RUN/work/demo-reduced.c" "$EV_RUN/demo-reduced.c"
cp "$REC" "$EV_RUN/reducer-record.json"

# ---- disassembly (pinned llvm-objdump on BOTH built ELFs) --------------------
"$OBJDUMP" -d "$(python3 -c "import json;print(json.load(open('$REC'))['detect']['elf'])")" \
    > "$EV_RUN/disasm-injected.txt" 2>&1 || fail "disassembly (injected)"
"$OBJDUMP" -d "$(python3 -c "import json;print(json.load(open('$REC'))['final']['elf'])")" \
    > "$EV_RUN/disasm-reduced.txt" 2>&1 || fail "disassembly (reduced)"

# ---- classification ------------------------------------------------------------
# hex A = final observed (reducer final verify); hex X = oracle expected hex.
HEX_A=$(python3 -c "import json;print(json.load(open('$REC'))['final']['observed_hex'])")
HEX_X=$(python3 -c "import json;print(json.load(open('$REC'))['fault']['expected_hex'])")
FW=$(python3 -c "import json;print(json.load(open('$REC'))['fault']['W'])")
# F02: frame length of the REDUCED fixture (direct-clang route) — the
# reducer's stage A ISOLATES the faulty case, so the final frame is
# 'E' + fault-case hex (HEX_X = 2W chars) + '!'. (NOT the detect frame
# — that is the full un-isolated corpus frame.)
RED_EXP_LEN=$(( ${#HEX_X} + 2 ))
FINAL_BIN=$(python3 -c "import json;print(json.load(open('$REC'))['final']['bin'])")
FINAL_LOG=$(python3 -c "import json;print(json.load(open('$REC'))['final']['build_log'])")

# Route B: DIRECT pinned-clang — the driver's own echoed build command,
# -o/-Map rewritten to this route's dir (everything else IDENTICAL).
DIRECT="$BUILD_RUN/direct-clang"
mkdir -p "$DIRECT"
python3 - "$FINAL_LOG" "$DIRECT/direct.img" "$DIRECT/direct.map" \
    > "$DIRECT/command.txt" 2>&1 <<'PYEOF' || fail "direct-clang command extraction"
import shlex, sys
log, outimg, outmap = sys.argv[1], sys.argv[2], sys.argv[3]
cmd = None
for line in open(log):
    if line.startswith("+ "):
        toks = shlex.split(line[2:])
        if "-o" in toks and any(t.endswith(".img") for t in toks):
            cmd = toks
if cmd is None:
    sys.exit("no echoed build command found in %s" % log)
i = cmd.index("-o")
cmd[i + 1] = outimg
cmd = [t if not t.startswith("-Wl,-Map=") else "-Wl,-Map=" + outmap
       for t in cmd]
print(shlex.join(cmd))
PYEOF
( cd "$ROOT" && eval "$(cat "$DIRECT/command.txt")" ) \
    > "$DIRECT/direct-build.log" 2>&1 || fail "direct clang build (see $DIRECT/direct-build.log)"
[ -s "$DIRECT/direct.img" ] || fail "direct clang produced no image"
AFTER_B=$("$NM" "$DIRECT/direct.img.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
[ -n "$AFTER_B" ] || fail "direct clang ELF __after_main missing"
"$VENV" "$ADAPTER" --bin "$DIRECT/direct.img" --load 0x1900 \
    --after-main "$AFTER_B" --limit 2000000 > "$DIRECT/adapter.json" 2>&1
arc=$?   # F02: capture the adapter rc IMMEDIATELY (before anything)
# F02 shared execution contract (single source: exec-validate.py) —
# evidence + schema + rc + status COMPLETE + frame length.
vout=$(exec_validate_run "$arc" "$DIRECT/adapter.json" \
    --expected-len "$RED_EXP_LEN"); vrc=$?
[ $vrc -eq 0 ] || fail "direct clang CPU run exec-validate rc=$arc ($vout)"
HEX_B=$(python3 -c "
import json
h = json.load(open('$DIRECT/adapter.json'))['captured_hex']
assert h[:2] == '45' and h[-2:] == '21', h
print(h[2:-2])")
SHA_A=$(sha "$FINAL_BIN")
SHA_B=$(sha "$DIRECT/direct.img")

# Machine route: CPU (py65) vs EMULATOR (beebjit) — run-machine.sh
# discipline: HARD RULE 7 path validation FIRST, disc read-back, recorded
# run, ASLR bail-retry. Missing prereqs => honest UNAVAILABLE (PARTIAL).
MACHINE_STATE="unavailable"
MACHINE_REASON=""
HEX_E=""
if [ "$MACHINE" -eq 0 ]; then
    MACHINE_REASON="explicit --no-machine (CPU routes only)"
fi
if [ "$MACHINE" -eq 1 ]; then
    MACHINE_PRE=""
    [ -x "$BJJ" ] || MACHINE_PRE="$MACHINE_PRE beebjit($BJJ)"
    [ -s "$ROM_BASIC" ] || MACHINE_PRE="$MACHINE_PRE rom-basic($ROM_BASIC)"
    [ -s "$ROM_DFS" ] || MACHINE_PRE="$MACHINE_PRE rom-dfs($ROM_DFS)"
    [ -f "$MKSSD" ] || MACHINE_PRE="$MACHINE_PRE mkssd($MKSSD)"
    [ -f "$M1CHECK" ] || MACHINE_PRE="$M1CHECK m1check($M1CHECK)"
    [ -f "$M0RUN" ] || MACHINE_PRE="$M0RUN m0run($M0RUN)"
    if [ -n "$MACHINE_PRE" ]; then
        MACHINE_REASON="prereqs missing:$MACHINE_PRE"
    else
        {
            echo "# engine: beebjit ($BJJ)"
            echo "# beebjit sha256: $(sha "$BJJ")"
            echo "# rom basic.rom sha256: $(sha "$ROM_BASIC")"
            echo "# rom DFS-0.9.rom sha256: $(sha "$ROM_DFS")"
        } >> "$SUM"
        NAME=REDUCER   # DFS names: 7 chars max, uppercase
        SSD="$BUILD_RUN/machine/$CORPUS_ID.ssd"
        mkdir -p "$BUILD_RUN/machine"
        BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s' "$NAME")
        python3 "$MKSSD" build -o "$SSD" -t "BEEBCC M9.4b" --boot "$BOOT" \
            "$NAME:0x1900:0x1900:$FINAL_BIN" > "$BUILD_RUN/machine/mkssd.log" 2>&1 \
            || fail "mkssd build (see $BUILD_RUN/machine/mkssd.log)"
        python3 "$MKSSD" read "$SSD" >> "$BUILD_RUN/machine/mkssd.log" 2>&1 \
            || fail "mkssd read-back (disc_ok discipline)"
        attempt=1
        run=""
        while :; do
            run="$EV_RUN/machine-bjj-$attempt"
            sh "$M0RUN" "$run" 60 "$BJJ_DIR" -- \
                ./beebjit -headless -terminal -autoboot -disc0 "$SSD" \
                -cycles 20000000 >> "$SUM" 2>&1
            rc=$?
            if [ $rc -eq 0 ] || ! grep -q BAILING "$run/stderr.txt" 2>/dev/null \
                    || [ $attempt -ge 2 ]; then
                break
            fi
            attempt=$((attempt + 1))
        done
        echo "# machine run rc=$rc (attempt $attempt)" >> "$SUM"
        [ $rc -eq 0 ] || fail "beebjit exit $rc (see $run/meta.txt)"
        HEX_E=$(python3 - "$run/stdout.txt" "$FW" <<'PYEOF'
import re, sys
data = open(sys.argv[1], "rb").read()
w = int(sys.argv[2])
ms = re.findall(rb'E([0-9A-F]{%d})!' % (2 * w), data)
if len(ms) != 1:
    sys.exit("frame extraction: %d matches (expected exactly 1)" % len(ms))
# encode like the adapter capture: the frame bytes oswrch wrote are ASCII
# hex digits; captured_hex is their hex representation.
print(ms[0].hex().upper())
PYEOF
        ) || fail "machine frame extraction (see $run/stdout.txt)"
        MACHINE_STATE="ran"
    fi
fi

# ---- decision (honest chain; 8 classes) ---------------------------------------
python3 - "$REC" "$HEX_A" "$HEX_B" "$HEX_X" "$HEX_E" "$MACHINE_STATE" \
    "$MACHINE_REASON" "$SHA_A" "$SHA_B" > "$EV_RUN/classify.json" 2>&1 <<'PYEOF' \
    || fail "classification (see classify.json)"
import json, sys
rec_p, hex_a, hex_b, hex_x, hex_e, mstate, mreason, sha_a, sha_b = sys.argv[1:10]
rec = json.load(open(rec_p))
chain = []
a_raw = bytes.fromhex(hex_a).decode()   # decoded case hex for display
chain.append("fault alive: final observed %s != oracle %s (reducer final "
             "verify)" % (a_raw, hex_x))
images_identical = (sha_a == sha_b)
chain.append("driver raw image %s vs direct-clang raw image %s — %s"
             % (sha_a[:16], sha_b[:16],
                "IDENTICAL" if images_identical else "DIFFER"))
if hex_b != hex_a:
    cls = "unresolved"
    chain.append("ROUTE DIVERGENCE: driver %s != direct-clang %s — the two"
                 " pinned-compiler routes disagree; investigate frontend/"
                 "optimisation/backend" % (hex_a, hex_b))
elif mstate == "ran" and hex_e and hex_e != hex_a:
    cls = "loader"
    chain.append("CPU %s != emulator %s — machine-specific divergence"
                 % (a_raw, bytes.fromhex(hex_e).decode()))
else:
    cls = "harness"
    e_raw = bytes.fromhex(hex_e).decode() if hex_e else None
    if mstate == "ran":
        chain.append("CPU %s == emulator %s (beebjit, validated paths)"
                     % (a_raw, e_raw))
    else:
        chain.append("machine comparison UNAVAILABLE (%s) — CPU routes only"
                     % mreason)
    chain.append("both compiler routes agree on the reduced source; the"
                 " divergence from the oracle is fully explained by the"
                 " recorded injection recipe (%s %s->%s) + evaluator-"
                 "validated simplification moves" % (
                     rec["fault"]["case_id"], rec["fault"]["op_from"],
                     rec["fault"]["op_to"]))
    chain.append("oracle is INDEPENDENT (evaluator over the unmodified"
                 " corpus JSON); the fixture source was deliberately"
                 " broken — no toolchain/loader/machine divergence detected"
                 " for this case")
out = {"schema": "classify-1",
       "routes": {"hex_driver": hex_a, "hex_direct_clang": hex_b,
                  "hex_emulator": hex_e or None, "hex_oracle": hex_x,
                  "machine": mstate, "machine_reason": mreason or None,
                  "images_identical": images_identical,
                  "driver_bin_sha256": sha_a, "direct_img_sha256": sha_b},
       "decision_chain": chain,
       "classification": cls}
print(json.dumps(out, indent=1))
PYEOF

CLASS=$(python3 -c "import json;print(json.load(open('$EV_RUN/classify.json'))['classification'])")
[ "$CLASS" = "harness" ] || fail "classification $CLASS (expected harness for the demo; chain in classify.json)"

# ---- negative controls (disposable copies; golden data never modified) --------
NEG="$EV_RUN/negative-controls.txt"
: > "$NEG"
DET_HEX=$(python3 -c "import json;print(json.load(open('$REC'))['detect']['observed_hex'])")
DET_FRAME_LEN=$(python3 -c "import json;print(json.load(open('$REC'))['detect']['expected_frame'])" | wc -c)
DET_FRAME_LEN=$((DET_FRAME_LEN - 1))
OBS_FULL="45${DET_HEX}21"
trunc=$(printf '%s' "$OBS_FULL" | sed 's/..$//')
out=$(python3 "$COMPARE" --expected "$(python3 -c "import json;print(json.load(open('$REC'))['detect']['expected_frame'])")" \
    --observed-hex "$trunc" --expected-len "$DET_FRAME_LEN"); rc=$?
if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((DET_FRAME_LEN - 1)) expected $DET_FRAME_LEN"; then
    echo "NC1 truncate-observed: DETECTED ($out)" >> "$NEG"
else
    echo "NC1 truncate-observed: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
fi
dup="$OBS_FULL$OBS_FULL"
out=$(python3 "$COMPARE" --expected "$(python3 -c "import json;print(json.load(open('$REC'))['detect']['expected_frame'])")" \
    --observed-hex "$dup" --expected-len "$DET_FRAME_LEN"); rc=$?
if [ $rc -eq 1 ] && echo "$out" | grep -q "OBSERVED-LENGTH:$((DET_FRAME_LEN * 2)) expected $DET_FRAME_LEN"; then
    echo "NC2 duplicate-frame: DETECTED ($out)" >> "$NEG"
else
    echo "NC2 duplicate-frame: NOT-DETECTED (rc=$rc out=$out)" >> "$NEG"
fi
grep -q "SELF-CHECK: PASS" "$GATES" \
    && echo "NC3 failure-preservation gate: DETECTED (reducer self-check)" >> "$NEG" \
    || echo "NC3 failure-preservation gate: NOT-DETECTED" >> "$NEG"
grep -q "SELF-CHECK: PASS" "$GATES" \
    && echo "NC4 precondition gate: DETECTED (reducer self-check)" >> "$NEG" \
    || echo "NC4 precondition gate: NOT-DETECTED" >> "$NEG"
if grep -q "NOT-DETECTED" "$NEG"; then
    fail "negative control NOT-DETECTED (harness integrity — $NEG)"
fi

# ---- QA reproduction record (M9 gate criterion 4 material) --------------------
FAULT_ID=$(python3 -c "import json;print(json.load(open('$REC'))['fault']['case_id'])")
FAULT_FROM=$(python3 -c "import json;print(json.load(open('$REC'))['fault']['op_from'])")
FAULT_TO=$(python3 -c "import json;print(json.load(open('$REC'))['fault']['op_to'])")
DET_DIAG=$(python3 -c "import json;print(json.load(open('$REC'))['detect']['diagnostic'])")
ADOPTED=$(python3 -c "import json;print(json.load(open('$REC'))['stageB']['adopted'])")
FINAL_EXPR=$(python3 -c "import json;print(json.load(open('$REC'))['final']['expr_c'])")
{
    echo "# M9 gate criterion 4 — QA INDEPENDENT REPRODUCTION (M9.4b reducer demo)"
    echo "# Command (deterministic: seed $SEED, count $COUNT, gen_random.py v1, O0 -flto):"
    echo "#   sh tests/qual/run-reducer.sh"
    echo "# Expected outcome (evidence run $RUN_ID; recorded values):"
    echo "#   1. startup gates PASS; NC 4/4 DETECTED"
    echo "#   2. REDUCER INJECT: fault $FAULT_ID ($FAULT_FROM -> $FAULT_TO) ..."
    echo "#   3. REDUCER DETECT: $DET_DIAG"
    echo "#   4. REDUCER STAGE-B: adopted $ADOPTED moves; REDUCER FINAL expr $FINAL_EXPR (preserved)"
    echo "#   5. REDUCER CLASSIFY: harness (driver==direct-clang; cpu==emulator)"
    echo "#   6. REDUCER VERDICT: PASS"
    echo "# QA: run the command from this branch; every line above must reproduce"
    echo "# exactly (deterministic seed). A missing/changed diagnostic = gate"
    echo "# criterion 4 NOT satisfied."
} > "$EV_RUN/qa-reproduction.txt"

# ---- replay command record ------------------------------------------------------
# F-QA1: record the FULL original invocation (configs/ev/build/...)
# so the recorded command reproduces this run; replay mode writes
# no record of its own.
if [ -z "$REPLAY_OF" ]; then
    _evq=$(printf '%s' "$EV_RUN" | sed "s/'/'\\''/g")
    printf '%s\n' "sh tests/qual/run-reducer.sh$ORIG_ARGV --replay-of '$_evq'" \
        > "$EV_RUN/replay-command.txt"
fi

# ---- replay-of mode: re-run + stable-field comparison ---------------------------
if [ -n "$REPLAY_OF" ]; then
    [ -s "$REPLAY_OF/reducer-record.json" ] || { echo "run-reducer: replay source missing: $REPLAY_OF/reducer-record.json" >&2; exit 2; }
    python3 - "$REPLAY_OF" "$EV_RUN" > "$EV_RUN/replay-result.txt" 2>&1 <<'PYEOF'
import json, sys
old_ev, new_ev = sys.argv[1], sys.argv[2]
def stable(ev):
    r = json.load(open(ev + "/reducer-record.json"))
    c = json.load(open(ev + "/classify.json"))
    return {"fault_case": r["fault"]["case_id"],
            "op_from": r["fault"]["op_from"], "op_to": r["fault"]["op_to"],
            "expected_hex": r["fault"]["expected_hex"],
            "detect_diag": r["detect"]["diagnostic"],
            "adopted": r["stageB"]["adopted"],
            "final_expr": r["final"]["expr_c"],
            "classification": c["classification"]}
a, b = stable(old_ev), stable(new_ev)
diffs = [k for k in a if a[k] != b[k]]
if diffs:
    print("REPLAY: DIFFER %s: %r vs %r" % (diffs, {k: a[k] for k in diffs},
                                           {k: b[k] for k in diffs}))
    sys.exit(1)
print("REPLAY: IDENTICAL (%d stable fields: %s)" % (len(a), ", ".join(sorted(a))))
sys.exit(0)
PYEOF
    rr=$?
    echo "REPLAY: $(cat "$EV_RUN/replay-result.txt")" | tee -a "$SUM"
    [ $rr -eq 0 ] || { echo "REDUCER VERDICT: FAIL — replay differs" >> "$SUM"; cp "$SUM" "$EV_BASE/qual-reducer-summary.txt" 2>/dev/null; cat "$SUM"; exit 1; }
fi

# ---- verdict --------------------------------------------------------------------
{
    echo "reducer: inject $FAULT_ID ($FAULT_FROM -> $FAULT_TO) — detect $DET_DIAG"
    echo "reduce: stage-A isolated + stage-B adopted $ADOPTED moves — final $FINAL_EXPR (preserved)"
    echo "classify: $CLASS — $(python3 -c "import json;c=json.load(open('$EV_RUN/classify.json'));print(c['decision_chain'][1])")"
    if [ "$MACHINE_STATE" = "ran" ]; then
        echo "machine: beebjit CPU-vs-emulator comparison ran (paths validated; frame extracted)"
        echo "REDUCER VERDICT: PASS — intentional fault injected+detect+reduced+classified harness; evidence: $EV_RUN" >> "$SUM"
        cp "$SUM" "$EV_BASE/qual-reducer-summary.txt" 2>/dev/null
        cat "$SUM"
        exit 0
    fi
    echo "machine: UNAVAILABLE — $MACHINE_REASON"
    echo "REDUCER VERDICT: PARTIAL — UNAVAILABLE: machine route ($MACHINE_REASON); CPU-route classification harness recorded (outstanding qualification item, NOT a pass)" >> "$SUM"
    cp "$SUM" "$EV_BASE/qual-reducer-summary.txt" 2>/dev/null
    cat "$SUM"
    exit 3
} 