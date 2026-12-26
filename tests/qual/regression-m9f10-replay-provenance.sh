#!/bin/sh
# REG-M9F10-REPLAYPROVENANCE — M9-F10 regression (HIGH, external audit):
# replay provenance must bind every declared identity, per batch.
#
# Finding (audit, reproduced at da3ce79 / v1.0.38): incorrect linker
# SHA-256, incorrect work-package identity and swapped batch membership
# were accepted; all observations attributed to the first fixture were
# accepted; a substituted-linker pilot replay returned STRUCTURE VALID,
# SCOPE VERIFIED and IDENTICAL. Root causes: manifest inputs were
# never validated (linker/work/target-manifest unbound), fixture
# binding was set-membership only, batch validation was batch_count
# equality only, and obs-eval --batches inherited fixture/bin/sizes
# from batch 1 for every record.
#
# Fix (v1.0.40): manifest_schema 3 — strict inputs (linker/target-
# manifest hex64, fixtures), per-batch fixture bindings, generator v2;
# replay-validate binds work/linker/target-manifest/batch attribution
# (batch_id, batch membership, batch fixture, batch bin hex64) on both
# sides; obs-eval attributes every record to its own batch; v2
# manifests are labelled LEGACY-V2 (not a complete-replay gate);
# run-qual.sh pilot manifest integrated (pilot-plan.json).
#
# Battery: P1/P2 positives + N1-N9 negatives + G1 generator
# attribution refusal + O1 obs-eval batch attribution unit.
# Fails against da3ce79 by design (v3 unknown; substitutions pass).
# Usage: regression-m9f10-replay-provenance.sh
# Exit: 0 = expectations met, 1 = regression violated, 3 = unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
[ -f "$QUAL/replay-check-eval.py" ] && [ -f "$QUAL/gen-run-manifest.py" ] \
    && [ -f "$QUAL/obs-eval.py" ] || {
    echo "REG-M9F10: UNAVAILABLE (checkers missing)" >&2; exit 3; }
W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f10"
mkdir -p "$W" || exit 2
PASSN=0; FAILN=0
chk() { # $1 label $2 expect-rc $3 diag-substr $4 output
    if [ "$2" = "$4rc" ]; then :; fi
    if printf '%s' "$4" | grep -q "$3" && [ "$2" = "$RC" ]; then
        PASSN=$((PASSN+1)); echo "PASS: $1 (rc=$RC, diag $3)"
    else
        FAILN=$((FAILN+1)); echo "FAIL: $1 (rc=$RC expected $2, diag $3)"; printf '%s\n' "$4" | head -4 | sed 's/^/  /'
    fi; }
run_chk() { # $1 dir
    RC=0
    out=$(python3 "$QUAL/replay-check-eval.py" --of "$W/$1/a.jsonl" --new "$W/$1/b.jsonl" --manifest "$W/$1/manifest.json" 2>&1); RC=$?; OUT="$out"; }

python3 - "$W" "$QUAL" <<'PYEOF'
import json, os, sys
W, QUAL = sys.argv[1], sys.argv[2]
CASES = ["A", "B", "C"]
CONFIGS = [
    {"id": "O0-flto", "opt_requested": "-O0", "lto_requested": "-flto",
     "opt_effective": "-O0", "lto_effective": "-flto"}]
F1, F2, L, M, C = "f" * 64, "e" * 64, "a" * 64, "b" * 64, "c" * 64
BATCHES = [{"id": "batch-1", "cases": ["A", "B"], "fixture": "fix-b1.c",
            "fixture_sha256": F1},
           {"id": "batch-2", "cases": ["C"], "fixture": "fix-b2.c",
            "fixture_sha256": F2}]
MAN3 = {"manifest_schema": 3, "work": "M9.4", "plan": "regression-f10",
        "corpus": {"id": "f10-fixture", "version": "2", "sha256": C},
        "target": "model-b", "mode": 7, "engine": "py65",
        "engine_version": "1.2.0", "evidence_level": "C", "seed": "N/A",
        "generator": {"name": "gen-run-manifest.py", "version": "2"},
        "configs": CONFIGS, "cases": CASES,
        "membership": {"O0-flto": CASES}, "batches": BATCHES,
        "batch_count": 2, "record_count": 3,
        "inputs": {"linker_sha256": L, "target_manifest_sha256": M,
                   "fixtures": {"fix-b1.c": F1, "fix-b2.c": F2}}}
MAN2 = dict(MAN3, manifest_schema=2,
            generator={"name": "gen-run-manifest.py", "version": "1"},
            batches=[{"id": "batch-1", "cases": ["A", "B"]},
                     {"id": "batch-2", "cases": ["C"]}])
BATCH_OF = {"A": ("batch-1", F1, "1" * 64), "B": ("batch-1", F1, "1" * 64),
            "C": ("batch-2", F2, "2" * 64)}
def rec(case, **over):
    bid, fx, bn = BATCH_OF[case]
    r = {"schema": 2, "work": "M9.4", "run": "RUN1", "case": case,
         "category": "arith", "expr_c": "1+1", "config": "O0-flto",
         "corpus_version": "2", "rule": "x", "case_type": "int",
         "case_value": 2, "expected_hex": "0002", "observed_hex": "0002",
         "verdict": "PASS", "opt_requested": "-O0", "lto_requested": "-flto",
         "opt_effective": "-O0", "lto_effective": "-flto",
         "adapter_status": "COMPLETE", "file_size_bytes": 100,
         "steps": 10, "cycles": 10, "fixture_sha256": fx,
         "batch_fixture_sha256": fx, "batch_bin_sha256": bn,
         "batch_id": bid, "corpus_sha256": C, "bin_sha256": bn,
         "manifest_sha256": M, "linker_sha256": L, "revision": "REV1",
         "completion": "__after_main@1900", "limit_steps": 100,
         "oracle_version": "v2.3", "frame_len": 6, "seed": "N/A",
         "target": "model-b", "mode": 7, "engine": "py65",
         "engine_version": "1.2.0", "evidence_level": "C",
         "batch_count": 2, "rc": 0}
    r.update(over)
    return r
VALID = [rec(c) for c in CASES]
def write(name, a, b, man):
    d = os.path.join(W, name); os.makedirs(d)
    for fn, recs in (("a.jsonl", a), ("b.jsonl", b)):
        with open(os.path.join(d, fn), "w") as fh:
            for r in recs:
                fh.write(json.dumps(r) + "\n")
    with open(os.path.join(d, "manifest.json"), "w") as fh:
        json.dump(man, fh, sort_keys=True)
write("P1-valid", VALID, VALID, MAN3)
write("N1-linker", [dict(r, linker_sha256="9" * 64) for r in VALID],
      [dict(r, linker_sha256="9" * 64) for r in VALID], MAN3)
write("N2-work", [dict(r, work="M9.9") for r in VALID],
      [dict(r, work="M9.9") for r in VALID], MAN3)
write("N3-swapbatch", [dict(r, batch_id="batch-2") if r["case"] == "A" else r for r in VALID],
      [dict(r, batch_id="batch-2") if r["case"] == "A" else r for r in VALID], MAN3)
write("N4-firstfixture", [dict(r, fixture_sha256=F1, batch_fixture_sha256=F1) if r["case"] == "C" else r for r in VALID],
      [dict(r, fixture_sha256=F1, batch_fixture_sha256=F1) if r["case"] == "C" else r for r in VALID], MAN3)
write("N5-nobatchid", [{k: v for k, v in r.items() if k != "batch_id"} for r in VALID],
      [{k: v for k, v in r.items() if k != "batch_id"} for r in VALID], MAN3)
write("N6-binnull", [dict(r, bin_sha256=None) for r in VALID],
      [dict(r, bin_sha256=None) for r in VALID], MAN3)
write("N9-targetmanifest", [dict(r, manifest_sha256="8" * 64) for r in VALID],
      [dict(r, manifest_sha256="8" * 64) for r in VALID], MAN3)
badman = json.loads(json.dumps(MAN3))
badman["batches"][1]["fixture_sha256"] = F1
write("N7-batchhash", VALID, VALID, badman)
write("P2-legacyv2", [dict(r, batch_id="batch-1") for r in VALID],
      [dict(r, batch_id="batch-1") for r in VALID], MAN2)
PYEOF
[ $? -eq 0 ] || { echo "REG-M9F10: UNAVAILABLE (fixture build failed)" >&2; exit 3; }

run_chk P1-valid; chk "P1 valid v3 VERIFIED" 0 "SCOPE: VERIFIED" "$OUT"
run_chk N1-linker; chk "N1 linker substituted both sides" 2 "MANIFEST-LINKER" "$OUT"
run_chk N2-work; chk "N2 work identity substituted" 2 "MANIFEST-WORK" "$OUT"
run_chk N3-swapbatch; chk "N3 swapped batch membership" 2 "MANIFEST-BATCH" "$OUT"
run_chk N4-firstfixture; chk "N4 all attributed to first fixture" 2 "MANIFEST-FIXTURE" "$OUT"
run_chk N5-nobatchid; chk "N5 batch_id absent (2 batches)" 2 "MANIFEST-BATCH" "$OUT"
run_chk N6-binnull; chk "N6 bin_sha256 null" 2 "MANIFEST-BIN" "$OUT"
run_chk N9-targetmanifest; chk "N9 target-manifest substituted" 2 "MANIFEST-TARGET-MANIFEST" "$OUT"
run_chk N7-batchhash; chk "N7 manifest batch fixture_sha256 contradicts inputs" 2 "MANIFEST-BATCHES" "$OUT"
run_chk P2-legacyv2; chk "P2 legacy v2 labelled (not VERIFIED)" 0 "LEGACY-V2" "$OUT"

# G1: generator refuses multi-batch plan with one fixture (attribution)
python3 - "$W" <<'PYEOF'
import json, os, sys
W = sys.argv[1]
corpus = {"corpus_id": "g1", "corpus_version": "2",
          "cases": [{"id": "A", "executed": True}, {"id": "B", "executed": True}],
          "batches": [["A"], ["B"]]}
json.dump(corpus, open(os.path.join(W, "g1.json"), "w"))
open(os.path.join(W, "g1-link.ld"), "w").write("link\n")
open(os.path.join(W, "g1-fix.c"), "w").write("fix\n")
open(os.path.join(W, "g1-tm.txt"), "w").write("tm\n")
PYEOF
out=$(python3 "$QUAL/gen-run-manifest.py" --corpus "$W/g1.json" --work M9.4 \
    --plan g1 --config "O0-flto:-O0:-flto" --target model-b --mode 7 \
    --engine py65 --engine-version 1.2.0 --evidence-level C \
    --linker "$W/g1-link.ld" --target-manifest "$W/g1-tm.txt" --fixture "$W/g1-fix.c" --out "$W/g1-man.json" 2>&1); rc=$?
# PR-J E14 hardening: rc=2 alone could now come from the mandatory
# --target-manifest argparse refusal — require the intended diagnostic.
if [ "$rc" = 2 ] && printf '%s' "$out" | grep -q "per-batch fixture attribution"; then PASSN=$((PASSN+1)); echo "PASS: G1 multi-batch single-fixture refused (rc=2, attribution diagnostic)";
else FAILN=$((FAILN+1)); echo "FAIL: G1 generator rc=$rc expected 2 + attribution diagnostic: $out"; fi

# O1: obs-eval batch attribution — synthetic 2-batch corpus30 prefix
python3 - "$W" "$QUAL" <<'PYEOF'
import json, os, sys
W, QUAL = sys.argv[1], sys.argv[2]
sys.path.insert(0, QUAL)
import evaluator as EV
c = json.load(open(os.path.join(QUAL, "corpus30.json")))
c["cases"] = c["cases"][:3]
c["batches"] = [[c["cases"][0]["id"], c["cases"][1]["id"]], [c["cases"][2]["id"]]]
json.dump(c, open(os.path.join(W, "synth.json"), "w"))
frame = EV.expected_frame(c)
# slices: case widths from types
off, slices = 1, {}
for case in c["cases"][:3]:
    w = EV.ty(case["type"]).width // 8
    slices[case["id"]] = frame[off:off + 2 * w]; off += 2 * w
def batch_dir(name, ids, fx, bn, size):
    d = os.path.join(W, name); os.makedirs(d)
    json.dump({"opt_requested": "-O0", "lto_requested": "-flto",
               "whole_program": True, "build_argv": "x", "cwd": "/x",
               "adapter_rc": 0, "after_main": "1900", "after_main_count": 1,
               "bin_sha256": bn, "corpus_sha256": "c" * 64,
               "linker_sha256": "l" * 64, "fixture_sha256": fx}, open(os.path.join(d, "meta.json"), "w"))
    hexd = ("E" + "".join(slices[i] for i in ids) + "!").encode().hex()
    json.dump({"status": "COMPLETE", "steps": 10, "cycles": 10,
               "captured_hex": hexd}, open(os.path.join(d, "adapter.json"), "w"))
    json.dump({"sizes": {"file_size_bytes": {"raw_image": size},
                         "runtime_footprint_bytes": size,
                         "reserved_stack": {"bytes": 256}},
               "provenance": {"toolchain": {}, "target_manifest": {"sha256": "m" * 64}},
               "checks": {"status": "ok"}}, open(os.path.join(d, "memory-report.json"), "w"))
    open(os.path.join(d, "build.log"), "w").write("mos-bbc-clang -O0 -flto -o x.bin\n")
batch_dir("b1", c["batches"][0], "f" * 64, "1" * 64, 1000)
batch_dir("b2", c["batches"][1], "e" * 64, "2" * 64, 2000)
PYEOF
if [ $? -ne 0 ]; then echo "FAIL: O1 fixture build"; FAILN=$((FAILN+1));
else
    out=$(python3 "$QUAL/obs-eval.py" --batches "$W/b1,$W/b2" --config O0-flto \
        --run-id RUN1 --rev REV1 --dirty 0 --limit 100 --root "$ROOT" \
        --work M9.4 --corpus "$W/synth.json" 2>&1); rc=$?
    ok=$(printf '%s\n' "$out" | python3 -c "
import json, sys
recs = [json.loads(l) for l in sys.stdin if l.strip()]
by = {r['case']: r for r in recs}
assert len(recs) == 3, len(recs)
assert by[sorted(by)[0]]['fixture_sha256'] == 'f'*64 and by[sorted(by)[0]]['bin_sha256'] == '1'*64 and by[sorted(by)[0]]['batch_id'] == 'batch-1'
assert by[sorted(by)[2]]['fixture_sha256'] == 'e'*64 and by[sorted(by)[2]]['bin_sha256'] == '2'*64 and by[sorted(by)[2]]['batch_id'] == 'batch-2' and by[sorted(by)[2]]['file_size_bytes'] == 2000
assert all(r['verdict'] == 'PASS' for r in recs), [r['verdict'] for r in recs]
print('OK')")
    if [ "$rc" = 0 ] && [ "$ok" = OK ]; then PASSN=$((PASSN+1)); echo "PASS: O1 per-batch attribution (fixture/bin/sizes/batch_id, PASS verdicts)";
    else FAILN=$((FAILN+1)); echo "FAIL: O1 obs-eval rc=$rc ok=$ok"; printf '%s\n' "$out" | head -3 | sed 's/^/  /'; fi
fi
echo "REG-M9F10-REPLAYPROVENANCE: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0
