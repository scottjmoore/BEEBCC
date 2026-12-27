#!/bin/bash
# REG-M9PRK — D-3 program-counting consistency (PR-K).
# ONE counting definition across all summarizers:
#   programs          = compiled program instances = manifest batch_count
#                       x distinct executed configs (legacy/no-manifest
#                       fallback 1 batch; never a bare hardcoded 1);
#   configs           = executed configs (distinct observed);
#   attempted-configs = configs DECLARED by the manifest (v2/v3), else
#                       the observed count (divergence only under quota);
#   expressions       = distinct executed cases; comparisons = total.
# Historical records are never rewritten (FQA1/2 recorded-evidence pin
# is re-run as a leg). Discriminating against the old summarize.py
# `programs = 1` hardcode and the conflated attempted-configs.
#
# Usage: bash tests/qual/regression-m9prk-program-counting.sh
# Exit: 0 all legs pass; 1 any leg fails.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
QUAL="$ROOT/tests/qual"
TS=$(date -u +%Y%m%dT%H%M%SZ)-$$-prk
W="$ROOT/build/qual-regression/$TS"
mkdir -p "$W" || exit 2

PASSN=0; FAILN=0
chk() { # $1 name, $2 expected_rc, $3 grep-pattern, $4 output file
    local name=$1 erc=$2 pat=$3 out=$4 rc
    rc=$(sed -n 's/^rc=//p' "$W/last.out.meta" 2>/dev/null)
    if [ "$rc" = "$erc" ] && grep -q "$pat" "$out"; then
        PASSN=$((PASSN + 1)); echo "PASS: $name (rc=$rc, $pat)"
    else
        FAILN=$((FAILN + 1))
        echo "FAIL: $name (rc=$rc expected $erc, pattern '$pat') out:"
        head -4 "$out" | sed 's/^/  /'
    fi
}
exec_chk() { # $1 name, $2 erc, $3 pat — rest: command
    local name=$1 erc=$2 pat=$3
    shift 3
    "$@" > "$W/last.out" 2>&1; local rc=$?
    printf 'rc=%s\n' "$rc" > "$W/last.out.meta"
    chk "$name" "$erc" "$pat" "$W/last.out"
}

python3 - "$QUAL" "$W" <<'PYEOF'
import json, os, sys
QUAL, W = sys.argv[1], sys.argv[2]
sys.path.insert(0, QUAL)
import evaluator as EV

CONFIGS = [
    {"id": "O0-flto", "opt_requested": "-O0", "lto_requested": "-flto",
     "opt_effective": "-O0", "lto_effective": "-flto"},
    {"id": "O2-noflto", "opt_requested": "-O2", "lto_requested": "-fno-lto",
     "opt_effective": "-O2", "lto_effective": "-fno-lto"}]
CASES = ["A", "B", "C"]
GOOD_NC = "".join("NC%d check: DETECTED (diag)\n" % i
                  for i in range(1, 8))

def rec(case, cfg, **over):
    c = next(x for x in CONFIGS if x["id"] == cfg)
    r = {"schema": 2, "work": "M9.PRK", "run": "RUN1", "case": case,
         "category": "arith", "expr_c": "1+1", "config": cfg,
         "corpus_version": "2", "rule": "x", "case_type": "int",
         "case_value": 2, "expected_hex": "0002", "observed_hex": "0002",
         "verdict": "PASS",
         "opt_requested": c["opt_requested"],
         "lto_requested": c["lto_requested"],
         "opt_effective": c["opt_effective"],
         "lto_effective": c["lto_effective"],
         "adapter_status": "COMPLETE", "file_size_bytes": 100,
         "steps": 10, "cycles": 10, "fixture_sha256": "f" * 64,
         "corpus_sha256": "c" * 64, "bin_sha256": "d" * 64,
         "manifest_sha256": "b" * 64, "linker_sha256": "a" * 64,
         "revision": "REV1", "completion": "__after_main@1900",
         "limit_steps": 100, "oracle_version": EV.EVALUATOR_VERSION,
         "frame_len": 14, "seed": "N/A", "target": "model-b", "mode": 7,
         "engine": "py65", "engine_version": "1.2.0",
         "evidence_level": "C", "batch_count": 2, "rc": 0}
    r.update(over); return r

def write(name, recs, nc=None, manifest=None, schema=2):
    with open(os.path.join(W, name + ".jsonl"), "w") as fh:
        for r in recs:
            fh.write(json.dumps(r) + "\n")
    if nc is not None:
        with open(os.path.join(W, name + ".nc"), "w") as fh:
            fh.write(nc)
    if manifest is not None:
        with open(os.path.join(W, name + ".manifest.json"), "w") as fh:
            json.dump(manifest, fh, sort_keys=True)

# --- leg 1 fixture: v2 manifest, batch_count 2, 2 cases x 2 configs
MAN2 = {"manifest_schema": 2, "work": "M9.PRK", "plan": "prk",
        "corpus": {"id": "prk", "version": "2", "sha256": "c" * 64},
        "target": "model-b", "mode": 7, "engine": "py65",
        "engine_version": "1.2.0", "evidence_level": "C", "seed": "N/A",
        "generator": {"name": "gen-run-manifest.py", "version": "1"},
        "configs": CONFIGS, "cases": ["A", "B"],
        "membership": {"O0-flto": ["A", "B"], "O2-noflto": ["A", "B"]},
        "batches": [{"id": "batch-1", "cases": ["A"]},
                    {"id": "batch-2", "cases": ["B"]}],
        "batch_count": 2, "record_count": 4,
        "inputs": {"linker_sha256": "a" * 64,
                   "fixtures": {"fix.c": "f" * 64}}}
R2 = [rec(c, cfg) for cfg in ("O0-flto", "O2-noflto") for c in ("A", "B")]
write("multi", R2, GOOD_NC, MAN2)

# --- leg 2 fixture: quota stop — 2 configs declared, 1 executed
MANQ = json.loads(json.dumps(MAN2))
MANQ["membership"] = {"O0-flto": ["A", "B"], "O2-noflto": ["A", "B"]}
MANQ["record_count"] = 4
RQ = [rec(c, "O0-flto") for c in ("A", "B")]
NCQ = ("NC1-NC3: SKIPPED — quota\n"
       "NC4 check: DETECTED (diag)\nNC5 check: DETECTED (diag)\n"
       "NC6 check: DETECTED (diag)\nNC7 check: DETECTED (diag)\n")
write("quota", RQ, NCQ, MANQ)

# --- leg 3 fixture: schema-1 pilot, v1 manifest (no batch_count),
# 2 configs x 3 cases = 6 records; programs must be 1 batch x 2 configs
# (never the old hardcoded 1).
def s1rec(case, cfg):
    c = next(x for x in CONFIGS if x["id"] == cfg)
    return {"schema": 1, "work": "M9.PRK", "run": "RUN1",
            "case": case, "config": cfg,
            "opt_requested": c["opt_requested"],
            "lto_requested": c["lto_requested"],
            "opt_effective": c["opt_effective"],
            "lto_effective": c["lto_effective"],
            "expected_ascii": "0002", "observed_ascii": "0002",
            "verdict": "PASS", "adapter_status": "COMPLETE",
            "file_size_bytes": 100, "steps": 10, "cycles": 10,
            "fixture_sha256": "f" * 64, "bin_sha256": "d" * 64,
            "manifest_sha256": "b" * 64, "linker_sha256": "a" * 64,
            "revision": "REV1", "completion": "__after_main@1900",
            "limit_steps": 100, "oracle_version": "1", "rc": 0}
R1 = [s1rec(c, cfg) for cfg in ("O0-flto", "O2-noflto") for c in CASES]
MANV1 = {"record_count": 6, "cases": CASES}
write("pilot", R1, GOOD_NC, MANV1)

# --- legs 5/6 (QA-PRK LOW finding): malformed legacy v1 batch_count on
# the schema-2 summarizer must fall back to 1 batch (D-3 legacy
# semantics), never crash and never publish programs=0.
R2B = [rec(c, "O0-flto") for c in ("A", "B")]
MANV1X = {"record_count": 2, "cases": ["A", "B"], "batch_count": "x"}
write("v1-badstr", R2B, GOOD_NC, MANV1X)
MANV1Z = {"record_count": 2, "cases": ["A", "B"], "batch_count": 0}
write("v1-zero", R2B, GOOD_NC, MANV1Z)
print("prk fixtures written")
PYEOF
[ $? -eq 0 ] || { echo "FAIL: fixture generation"; exit 1; }

# Leg 1: programs = batch_count(2) x configs(2) = 4; attempted == 2
exec_chk "P1-multi-batch-programs" 0 "programs=4 expressions=2 configs=2 attempted-configs=2 comparisons=4" \
    python3 "$QUAL/summarize-eval.py" --obs "$W/multi.jsonl" \
    --negctl "$W/multi.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 \
    --ev-dir "$W" --build-dir "$W" --manifest "$W/multi.manifest.json"
# Leg 2: quota stop — configs(executed)=1 vs attempted(declared)=2 diverge
exec_chk "P2-quota-attempted-diverges" 3 "configs=1 attempted-configs=2" \
    python3 "$QUAL/summarize-eval.py" --obs "$W/quota.jsonl" \
    --negctl "$W/quota.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 \
    --ev-dir "$W" --build-dir "$W" --manifest "$W/quota.manifest.json" \
    --extra "unrun=2" --extra "quota-stop=wall-time"
# Leg 3: schema-1 pilot — programs = 1 batch x 2 configs = 2 (old: 1)
exec_chk "P3-pilot-programs-not-hardcoded" 0 "programs=2 expressions=3 configs=2 attempted-configs=2 comparisons=6" \
    python3 "$QUAL/summarize.py" --obs "$W/pilot.jsonl" \
    --negctl "$W/pilot.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 \
    --ev-dir "$W" --build-dir "$W" --manifest "$W/pilot.manifest.json"
# Leg 5/6: malformed legacy v1 batch_count — fallback to 1, no crash,
# never programs=0 (QA-PRK LOW finding regression).
exec_chk "P5-v1-batchcount-str-fallback" 0 "programs=1 expressions=2 configs=1 attempted-configs=1 comparisons=2" \
    python3 "$QUAL/summarize-eval.py" --obs "$W/v1-badstr.jsonl" \
    --negctl "$W/v1-badstr.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 \
    --ev-dir "$W" --build-dir "$W" --manifest "$W/v1-badstr.manifest.json"
exec_chk "P6-v1-batchcount-zero-fallback" 0 "programs=1 expressions=2 configs=1 attempted-configs=1 comparisons=2" \
    python3 "$QUAL/summarize-eval.py" --obs "$W/v1-zero.jsonl" \
    --negctl "$W/v1-zero.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 \
    --ev-dir "$W" --build-dir "$W" --manifest "$W/v1-zero.manifest.json"
# Leg 4: historical recorded-evidence pin unchanged (FQA1/2)
bash "$QUAL/regression-m9fqa1fqa2-recorded-evidence.sh" > "$W/fqa.log" 2>&1
fqa_rc=$?
if [ "$fqa_rc" = 0 ]; then
    PASSN=$((PASSN + 1)); echo "PASS: P4-historical-pin-unchanged (FQA1/2 rc=0)"
else
    FAILN=$((FAILN + 1)); echo "FAIL: P4-historical-pin-unchanged (FQA1/2 rc=$fqa_rc)"
    tail -3 "$W/fqa.log" | sed 's/^/  /'
fi

echo
echo "REG-M9PRK-PROGRAM-COUNTING: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" -eq 0 ] || exit 1
exit 0