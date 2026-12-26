#!/bin/sh
# REG-M9F09-COMPLETENESS — M9-F09 regression (CRITICAL, external audit):
# summarizers must not return PASS on incomplete/invalid evidence.
#
# Finding (audit, reproduced at da3ce79 / v1.0.38): summarize-eval.py
# counted whatever was present — empty obs + empty negctl -> PASS 0/0;
# duplicate records -> PASS; missing observations -> PASS; duplicate
# negative controls -> PASS. A disposable obs-eval.py emitting only the
# first observation per configuration made the genuine random pilot
# return PASS 2/2 instead of rejecting 198 missing observations.
# Root cause: no expected case/config matrix, no duplicate/missing/
# unexpected checks, no negative-control completeness, no semantic
# consistency (a PASS string was sufficient).
#
# Fix (v1.0.39): shared fail-closed contract in evidence-validate.py
# used by both summarizers — structural validation (replay-validate),
# run/revision identity, semantic consistency, manifest-scope
# completeness (required --manifest for summarize-eval), and
# negative-control completeness. Quota stops are PARTIAL (partial-scope
# mode), distinguishable from evidence loss.
#
# Battery: P1 positive + N1-N18 negatives + E1 end-to-end first-
# observation-only mutation (disposable tree; requires toolchain).
# Fails against da3ce79 by design (empty/duplicate/missing -> PASS).
# Usage: regression-m9f09-completeness.sh
# Exit: 0 = expectations met, 1 = regression violated, 3 = unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
[ -f "$QUAL/evidence-validate.py" ] && [ -f "$QUAL/summarize-eval.py" ] || {
    echo "REG-M9F09: UNAVAILABLE (summarizers missing)" >&2; exit 3; }
W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f09"
mkdir -p "$W" || exit 2
PASSN=0; FAILN=0
res() { # $1 label $2 expected-rc $3 actual-rc $4 output
    if [ "$2" = "$3" ]; then PASSN=$((PASSN+1)); echo "PASS: $1 (rc=$3)";
    else FAILN=$((FAILN+1)); echo "FAIL: $1 (rc=$3 expected $2)"; echo "$4" | head -5 | sed 's/^/  /'; fi; }
chk_diag() { # $1 label $2 rc $3 expected-diagnostic-substring $4 output
    case "$4" in *"$3"*)
        if [ "$2" = 1 ]; then PASSN=$((PASSN+1)); echo "PASS: $1 (rc=$2, diag $3)";
        else FAILN=$((FAILN+1)); echo "FAIL: $1 (rc=$2 expected 1, diag $3)"; fi ;;
        *) FAILN=$((FAILN+1)); echo "FAIL: $1 (rc=$2, missing diag $3)"; echo "$4" | head -5 | sed 's/^/  /' ;; esac; }

python3 - "$W" "$QUAL" <<'PYEOF'
import json, os, sys
W, QUAL = sys.argv[1], sys.argv[2]
CASES = ["A", "B"]
CONFIGS = [
    {"id": "O0-flto", "opt_requested": "-O0", "lto_requested": "-flto",
     "opt_effective": "-O0", "lto_effective": "-flto"},
    {"id": "O2-noflto", "opt_requested": "-O2", "lto_requested": "-fno-lto",
     "opt_effective": "-O2", "lto_effective": "-fno-lto"},
]
MAN = {"manifest_schema": 2, "work": "M9.4", "plan": "regression-f09",
       "corpus": {"id": "f09-fixture", "version": "2", "sha256": "c" * 64},
       "target": "model-b", "mode": 7, "engine": "py65",
       "engine_version": "1.2.0", "evidence_level": "C", "seed": "N/A",
       "generator": {"name": "gen-run-manifest.py", "version": "1"},
       "configs": CONFIGS, "cases": CASES,
       "membership": {"O0-flto": CASES, "O2-noflto": CASES},
       "batches": [{"id": "batch-1", "cases": CASES}], "batch_count": 1,
       "record_count": 4,
       "inputs": {"linker_sha256": "l" * 64, "fixtures": {"fix.c": "f" * 64}}}
def rec(case, cfg, **over):
    c = next((x for x in CONFIGS if x["id"] == cfg),
             {"id": cfg, "opt_requested": "-O3", "lto_requested": "-flto",
              "opt_effective": "-O3", "lto_effective": "-flto"})
    r = {"schema": 2, "work": "M9.4", "run": "RUN1", "case": case,
         "category": "arith", "expr_c": "1+1", "config": cfg,
         "corpus_version": "2", "rule": "x", "case_type": "int",
         "case_value": 2, "expected_hex": "0002", "observed_hex": "0002",
         "verdict": "PASS", "opt_requested": c["opt_requested"],
         "lto_requested": c["lto_requested"], "opt_effective": c["opt_effective"],
         "lto_effective": c["lto_effective"], "adapter_status": "COMPLETE",
         "file_size_bytes": 100, "steps": 10, "cycles": 10,
         "fixture_sha256": "f" * 64, "corpus_sha256": "c" * 64,
         "bin_sha256": "b" * 64, "manifest_sha256": "m" * 64,
         "linker_sha256": "l" * 64, "revision": "REV1",
         "completion": "__after_main@1900", "limit_steps": 100,
         "oracle_version": "v2.3", "frame_len": 4, "seed": "N/A",
         "target": "model-b", "mode": 7, "engine": "py65",
         "engine_version": "1.2.0", "evidence_level": "C", "batch_count": 1,
         "rc": 0}
    r.update(over)
    return r
VALID = [rec(c, cfg) for cfg in ("O0-flto", "O2-noflto") for c in CASES]
def write(name, recs, nc=None):
    with open(os.path.join(W, name + ".jsonl"), "w") as fh:
        for r in recs:
            fh.write((r if isinstance(r, str) else json.dumps(r)) + "\n")
    if nc is not None:
        with open(os.path.join(W, name + ".nc"), "w") as fh:
            fh.write(nc)
GOOD_NC = "".join("NC%d check: DETECTED (diag)\n" % i for i in range(1, 8))
write("valid", VALID, GOOD_NC)
write("dup", VALID + [VALID[0]], GOOD_NC)
write("missing", VALID[:-1], GOOD_NC)
extra = rec("A", "O3-flto", opt_requested="-O3", lto_requested="-flto",
            opt_effective="-O3", lto_effective="-flto")
write("extra", VALID + [extra], GOOD_NC)
write("dupnc", VALID, GOOD_NC + "NC1 check: DETECTED (diag)\n")
write("missingnc", VALID, "".join("NC%d check: DETECTED (diag)\n" % i for i in range(1, 7)))
write("unknownnc", VALID, GOOD_NC + "NC8 check: DETECTED (diag)\n")
write("notdetected", VALID, GOOD_NC.replace("NC3 check: DETECTED", "NC3 check: NOT-DETECTED"))
write("passonly", [dict(r, observed_hex="03") if i == 0 else r for i, r in enumerate(VALID)], GOOD_NC)
write("missingfield", [ {k: v for k, v in r.items() if k != "steps"} if i == 0 else r for i, r in enumerate(VALID)], GOOD_NC)
write("malformed", ["{not json"] + [json.dumps(r) for r in VALID], GOOD_NC)
write("emptync", VALID, "")
write("badsettings", [dict(r, opt_effective="-O2") if r["config"] == "O0-flto" and r["case"] == "A" else r for r in VALID], GOOD_NC)
write("quota", VALID[:-1], "NC1-NC7: SKIPPED — quota stop (wall); unrun published\n")
write("quotaextra", VALID[:-1] + [extra], "NC1-NC7: SKIPPED — quota stop (wall); unrun published\n")
write("buildfail", VALID + [{"schema": 2, "work": "M9.4", "run": "RUN1",
        "case": "BUILD", "config": "O0-flto", "verdict": "FAIL",
        "diagnostic": "BUILD-FAIL(rc=1)", "revision": "REV1", "dirty": "0"}], GOOD_NC)
open(os.path.join(W, "manifest.json"), "w").write(json.dumps(MAN, sort_keys=True) + "\n")
open(os.path.join(W, "empty.jsonl"), "w").close()
open(os.path.join(W, "empty.nc"), "w").close()
PYEOF
[ $? -eq 0 ] || { echo "REG-M9F09: UNAVAILABLE (fixture build failed)" >&2; exit 3; }

run_eval() { # $1 obs $2 nc $3 extra-args... sets OUT and RC
    obs="$1"; nc="$2"; shift 2
    OUT=$(python3 "$QUAL/summarize-eval.py" --obs "$W/$obs" --negctl "$W/$nc" \
        --run-id RUN1 --rev REV1 --dirty 0 --limit 100 --ev-dir "$W" \
        --build-dir "$W" --manifest "$W/manifest.json" "$@" 2>&1); RC=$?; }
run_eval valid.jsonl valid.nc; out="$OUT"; rc="$RC"; res "P1 valid complete PASS" 0 "$rc" "$out"
run_eval empty.jsonl empty.nc; out="$OUT"; rc="$RC"; chk_diag "N1 empty obs FAIL" "$rc" "EMPTY-EVIDENCE" "$out"
run_eval dup.jsonl dup.nc; out="$OUT"; rc="$RC"; chk_diag "N2 duplicate record FAIL" "$rc" "DUPLICATE-RECORD" "$out"
run_eval missing.jsonl missing.nc; out="$OUT"; rc="$RC"; chk_diag "N3 missing pair FAIL" "$rc" "MANIFEST" "$out"
run_eval extra.jsonl extra.nc; out="$OUT"; rc="$RC"; chk_diag "N4 unexpected config FAIL" "$rc" "MANIFEST-CONFIG-UNKNOWN" "$out"
run_eval dupnc.jsonl dupnc.nc; out="$OUT"; rc="$RC"; chk_diag "N5 duplicate NC FAIL" "$rc" "NEGCTL-DUPLICATE" "$out"
run_eval missingnc.jsonl missingnc.nc; out="$OUT"; rc="$RC"; chk_diag "N6 missing NC FAIL" "$rc" "NEGCTL-MISSING" "$out"
run_eval unknownnc.jsonl unknownnc.nc; out="$OUT"; rc="$RC"; chk_diag "N7 unknown NC FAIL" "$rc" "NEGCTL-UNKNOWN" "$out"
run_eval notdetected.jsonl notdetected.nc; out="$OUT"; rc="$RC"; chk_diag "N8 NC NOT-DETECTED FAIL" "$rc" "NEGCTL-NOT-DETECTED" "$out"
run_eval passonly.jsonl passonly.nc; out="$OUT"; rc="$RC"; chk_diag "N9 PASS-string-only FAIL" "$rc" "VERDICT-INCONSISTENT" "$out"
run_eval missingfield.jsonl missingfield.nc; out="$OUT"; rc="$RC"; chk_diag "N10 missing field FAIL" "$rc" "MISSING-FIELD" "$out"
run_eval malformed.jsonl malformed.nc; out="$OUT"; rc="$RC"; chk_diag "N11 malformed JSON FAIL" "$rc" "MALFORMED-JSON" "$out"
run_eval emptync.jsonl emptync.nc; out="$OUT"; rc="$RC"; chk_diag "N12 empty NC FAIL" "$rc" "NEGCTL-EMPTY" "$out"
run_eval badsettings.jsonl badsettings.nc; out="$OUT"; rc="$RC"; chk_diag "N13 substituted settings FAIL" "$rc" "MANIFEST-CONFIG-SETTINGS" "$out"
run_eval quota.jsonl quota.nc --extra unrun=1 --extra completed=3 --extra rejected=0 --extra quota-stop=wall; out="$OUT"; rc="$RC"; res "N14 declared quota stop PARTIAL not PASS" 3 "$rc" "$out"
run_eval quotaextra.jsonl quotaextra.nc --extra unrun=1 --extra completed=3 --extra rejected=0 --extra quota-stop=wall; out="$OUT"; rc="$RC"; chk_diag "N15 quota stop + unexpected pair FAIL" "$rc" "MANIFEST" "$out"
out=$(python3 "$QUAL/summarize-eval.py" --obs "$W/valid.jsonl" --negctl "$W/valid.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 --ev-dir "$W" --build-dir "$W" 2>&1); rc=$?; res "N16 no --manifest is usage error" 2 "$rc" "$out"
out=$(python3 "$QUAL/summarize.py" --obs "$W/empty.jsonl" --negctl "$W/empty.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 --ev-dir "$W" --build-dir "$W" 2>&1); rc=$?; chk_diag "N17 summarize.py empty FAIL" "$rc" "EMPTY-EVIDENCE" "$out"
run_eval buildfail.jsonl buildfail.nc; out="$OUT"; rc="$RC"; res "N18 BUILD failure record FAIL" 1 "$rc" "$out"

# E1 end-to-end: first-observation-only obs-eval mutation (audit's 2/200)
if [ -x "$ROOT/build/qual-venv/bin/python" ] && [ -x "$ROOT/build/toolchain/llvm-mos/bin/llvm-nm" ]; then
    mkdir -p "$W/tree/build" || exit 2
    git -C "$ROOT" ls-files -z | tar --null -T - -cf - | tar -x -C "$W/tree" || exit 2
    # git ls-files misses uncommitted candidate files — copy them in
    # explicitly so the E1 tree runs the candidate, not the base.
    cp "$QUAL/evidence-validate.py" "$QUAL/summarize-eval.py" "$QUAL/summarize.py" "$QUAL/replay-validate.py" "$W/tree/tests/qual/" || exit 2
    ln -s "$ROOT/build/qual-venv" "$W/tree/build/qual-venv"
    ln -s "$ROOT/build/toolchain" "$W/tree/build/toolchain"
    python3 - "$W/tree/tests/qual/obs-eval.py" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
anchor = '        print(json.dumps(rec))'
assert src.count(anchor) == 1, "E1 anchor not unique"
mutant = anchor + '\n        break  # TAMPER E1: first observation only'
open(p, "w").write(src.replace(anchor, mutant))
PYEOF
    if [ $? -ne 0 ]; then echo "FAIL: E1 tamper injection failed"; FAILN=$((FAILN+1));
    else
        ( cd "$W/tree" && sh tests/qual/run-random.sh --ev "$W/tree-ev" --build "$W/tree-build" > "$W/e1.log" 2>&1 ); rc=$?
        if [ "$rc" != 0 ] && grep -q "VERDICT: FAIL" "$W/e1.log"; then
            PASSN=$((PASSN+1)); echo "PASS: E1 first-observation-only mutation detected (runner rc=$rc FAIL)"
        else
            FAILN=$((FAILN+1)); echo "FAIL: E1 mutation survived (runner rc=$rc)"; tail -5 "$W/e1.log" | sed 's/^/  /'
        fi
    fi
else
    echo "SKIPPED: E1 end-to-end (toolchain unavailable) — counted as SKIPPED, not PASS"
fi
echo "REG-M9F09-COMPLETENESS: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0
