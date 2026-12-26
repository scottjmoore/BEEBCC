#!/bin/bash
# REG-M9PRJ — PR-J evidence-integrity regressions (D-1, D-2, D-5, D-6, D-7
# + adjacent classes). Permanent regression for the M9 PR-J package.
#
# Original defective base: milestone/m9 @ 4ef56cb (v1.0.43) — the
# original-revision reproductions are preserved unchanged at
# /tmp/opencode/m9-prj-repro (repro.sh + D*.txt + attempt logs); the
# post-fix real-evidence re-runs are at /tmp/opencode/m9-prj-verify.
#
# Every leg: a disposable mutated copy (E10/E11 — originals never
# modified), the PRE-DECLARED diagnostic, the expected exit code, and
# a legitimate-neighbour leg proving no false rejection. Fixture
# encodings follow the emitter contract (obs-eval.py emit_hex: value
# mod 2^(8w) as w*2 uppercase hex digits, w = target type width in
# bytes; int = 16-bit on the BeebCC target).
#
# Usage: bash tests/qual/regression-m9prj-evidence-integrity.sh
# Exit: 0 all legs pass; 1 any leg fails.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
QUAL="$ROOT/tests/qual"
TS=$(date -u +%Y%m%dT%H%M%SZ)-$$-prj
W="$ROOT/build/qual-regression/$TS"
mkdir -p "$W" || exit 2

PASSN=0; FAILN=0
chk() { # $1 name, $2 expected_rc, $3 diagnostic-substring, $4 output-file
    local name=$1 erc=$2 diag=$3 out=$4 rc
    rc=$(sed -n 's/^rc=//p' "$W/last.out.meta" 2>/dev/null)
    if [ "$rc" = "$erc" ] && grep -q "$diag" "$out"; then
        PASSN=$((PASSN + 1)); echo "PASS: $name (rc=$rc, $diag)"
    else
        FAILN=$((FAILN + 1))
        echo "FAIL: $name (rc=$rc expected $erc, diag '$diag') out:"
        head -4 "$out" | sed 's/^/  /'
    fi
}
# run the command, capture rc + output, then chk
exec_chk() { # $1 name, $2 expected_rc, $3 diag — rest: command
    local name=$1 erc=$2 diag=$3
    shift 3
    "$@" > "$W/last.out" 2>&1; local rc=$?
    printf 'rc=%s\n' "$rc" > "$W/last.out.meta"
    chk "$name" "$erc" "$diag" "$W/last.out"
}

# ---------------------------------------------------------------- fixtures
python3 - "$QUAL" "$W" <<'PYEOF'
import hashlib, json, os, sys
QUAL, W = sys.argv[1], sys.argv[2]
sys.path.insert(0, QUAL)
import evaluator as EV

CASES = ["A", "B", "C"]
CONFIGS = [
    {"id": "O0-flto", "opt_requested": "-O0", "lto_requested": "-flto",
     "opt_effective": "-O0", "lto_effective": "-flto"},
    {"id": "O2-noflto", "opt_requested": "-O2", "lto_requested": "-fno-lto",
     "opt_effective": "-O2", "lto_effective": "-fno-lto"}]

def rec(case, cfg, **over):
    c = next(x for x in CONFIGS if x["id"] == cfg)
    r = {"schema": 2, "work": "M9.PRJ", "run": "RUN1", "case": case,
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
         "evidence_level": "C", "batch_count": 1, "rc": 0}
    r.update(over); return r

VALID = [rec(c, cfg) for cfg in ("O0-flto", "O2-noflto") for c in CASES]
def write(name, recs, nc=None, manifest=None):
    with open(os.path.join(W, name + ".jsonl"), "w") as fh:
        for r in recs:
            fh.write(json.dumps(r) + "\n")
    if nc is not None:
        with open(os.path.join(W, name + ".nc"), "w") as fh:
            fh.write(nc)
    if manifest is not None:
        with open(os.path.join(W, name + ".manifest.json"), "w") as fh:
            json.dump(manifest, fh, sort_keys=True)

GOOD_NC = "".join("NC%d check: DETECTED (diag)\n" % i
                  for i in range(1, 8))

# --- schema-3 manifest (target-manifest binding MANDATORY, PR-J D-1)
MAN = {"manifest_schema": 3, "work": "M9.PRJ", "plan": "prj",
       "corpus": {"id": "prj-corpus", "version": "2",
                  "sha256": "c" * 64},
       "target": "model-b", "mode": 7, "engine": "py65",
       "engine_version": "1.2.0", "evidence_level": "C", "seed": "N/A",
       "generator": {"name": "gen-run-manifest.py", "version": "2"},
       "configs": CONFIGS, "cases": CASES,
       "membership": {c["id"]: CASES for c in CONFIGS},
       "batches": [{"id": "batch-1", "cases": CASES, "fixture": "fix.c",
                    "fixture_sha256": "f" * 64}],
       "batch_count": 1, "record_count": 6,
       "inputs": {"linker_sha256": "a" * 64,
                  "target_manifest_sha256": "b" * 64,
                  "fixtures": {"fix.c": "f" * 64}}}
write("valid", VALID, GOOD_NC, MAN)

# --- D-1 mutations
m = json.loads(json.dumps(MAN)); del m["inputs"]["target_manifest_sha256"]
write("d1a-nobinding", VALID, GOOD_NC, m)
write("d1b-substituted", [rec(c, cfg, manifest_sha256="d" * 64)
                          for cfg in ("O0-flto", "O2-noflto")
                          for c in CASES], GOOD_NC, MAN)

# --- D-2 mutations (frame metadata)
write("d2a-framelen999", [dict(VALID[0], frame_len=999)] + VALID[1:],
      GOOD_NC, MAN)
write("d2b-framelenull", [dict(VALID[0], frame_len=None)] + VALID[1:],
      GOOD_NC, MAN)
write("d2c-uniform-wrong", [dict(r, frame_len=999) for r in VALID],
      GOOD_NC, MAN)

# --- D-5 mutations (hex evidence)
write("d5a-bogus", [dict(r, expected_hex="bogus", observed_hex="bogus")
                    for r in VALID], GOOD_NC, MAN)
write("d5b-wide", [dict(r, expected_hex="ab" * 40, observed_hex="ab" * 40)
                   for r in VALID], GOOD_NC, MAN)
write("d5c-lower", [dict(r, expected_hex="00ab", observed_hex="00ab")
                    for r in VALID], GOOD_NC, MAN)

# --- D-6 mutations (case metadata)
write("d6a-value", [dict(VALID[0], case_value=9999)] + VALID[1:],
      GOOD_NC, MAN)
write("d6b-badtype", [dict(VALID[0], case_type="frobnicate_t")] + VALID[1:],
      GOOD_NC, MAN)
# coordinated substitution: type+value+expected mutually consistent but
# contradicting the corpus (only the corpus/oracle binding can catch it)
write("d6c-coordinated", [dict(VALID[0], case_type="unsigned long",
                               case_value=9999,
                               expected_hex="0000270F",
                               observed_hex="0000270F")] + VALID[1:],
      GOOD_NC, MAN)

# --- D-7 mutations (execution statistics)
write("d7a-negsteps", [dict(VALID[0], steps=-1)] + VALID[1:], GOOD_NC, MAN)
write("d7b-nolimit", [dict(VALID[0], limit_steps=None)] + VALID[1:],
      GOOD_NC, MAN)
write("d7c-overlimit", [dict(VALID[0], steps=100001)] + VALID[1:],
      GOOD_NC, MAN)

# --- legitimate neighbours (must NOT be rejected)
# signed boundary: int16 -1 emits FFFF (two's complement mod 2^16)
NEG = dict(VALID[0], case_type="int", case_value=-1,
           expected_hex="FFFF", observed_hex="FFFF")
# FAIL record: observed garbage is legitimate failure evidence; the
# expected side must still be valid
FAILED = dict(VALID[1], verdict="FAIL", observed_hex="dead")
# multi-record stream with a legitimately different frame length is NOT
# possible in one run (one frame per run) — instead: uniform 14 everywhere
write("neigh-legal", [NEG] + VALID[1:], GOOD_NC, MAN)
write("neigh-failrec", [VALID[0], FAILED] + VALID[2:], GOOD_NC, MAN)

# --- E14 harness challenges (false PASS must be rejected)
write("e14-empty", [], GOOD_NC, MAN)
write("e14-dup", VALID + [dict(VALID[0])], GOOD_NC, MAN)

# --- corpus fixture for the binding legs: random100 (v2, stage-carrying)
# prefix, oracle-derived slices. corpus30 is v1 (no 'stage') and would
# fail the §3.2 version gate — random100 is the v2 corpus.
c30 = EV.load_corpus(os.path.join(QUAL, "random100-seed20261225.json"))
pref = c30["cases"][:3]
corpus = {"corpus_id": "prj-corpus", "corpus_version": "2",
          "cases": [dict(c, executed=True) for c in pref],
          "batches": [[c["id"] for c in pref]],
          "statics": c30.get("statics", {}), "arrays": c30.get("arrays", {}),
          "funcs": c30.get("funcs", {}),
          "abi_facts": c30.get("abi_facts", {}),
          "unions": c30.get("unions", {}), "structs": c30.get("structs", {})}
cpath = os.path.join(W, "prj-corpus.json")
with open(cpath, "w") as fh:
    json.dump(corpus, fh, sort_keys=True)
csha = hashlib.sha256(open(cpath, "rb").read()).hexdigest()
# oracle-derived records: expected_hex = evaluator slices of the corpus30
# prefix frame (independent oracle side; widths from the ABI table)
frame = EV.expected_frame(corpus)
off, slices = 1, {}
for c in pref:
    w = EV.ty(c["type"]).width // 8
    slices[c["id"]] = frame[off:off + 2 * w]
    off += 2 * w
CANON = 2 + sum(2 * (EV.ty(c["type"]).width // 8) for c in pref)
MAN_C = json.loads(json.dumps(MAN))
MAN_C["corpus"]["sha256"] = csha
MAN_C["cases"] = [c["id"] for c in pref]
MAN_C["membership"] = {cf["id"]: [c["id"] for c in pref] for cf in CONFIGS}
MAN_C["batches"][0]["cases"] = [c["id"] for c in pref]
CVALID = []
for cfg in ("O0-flto", "O2-noflto"):
    for c in pref:
        CVALID.append(rec(c["id"], cfg,
                          category=c.get("category", "arith"),
                          expr_c=c.get("expr_c", "1+1"),
                          rule=c.get("rule", "x"),
                          case_type=c["type"], case_value=c["value"],
                          expected_hex=slices[c["id"]],
                          observed_hex=slices[c["id"]],
                          corpus_sha256=csha,
                          corpus_version="2",
                          frame_len=CANON))
write("corpus-valid", CVALID, GOOD_NC, MAN_C)
# coordinated substitution on R0002 (corpus type "int"): declare a
# different type + matching value/expected — structurally consistent
# (only the corpus/oracle binding can catch it).
write("corpus-d6c", [CVALID[0],
                     dict(CVALID[1], case_type="unsigned long",
                          case_value=9999,
                          expected_hex="0000270F",
                          observed_hex="0000270F")] + CVALID[2:],
      GOOD_NC, MAN_C)
write("corpus-d2c", [dict(r, frame_len=999) for r in CVALID], GOOD_NC,
      MAN_C)
with open(os.path.join(W, "corpus-path.txt"), "w") as fh:
    fh.write(cpath + "\n")
print("fixtures written: valid/d1a/d1b/d2a-c/d5a-c/d6a-c/d7a-c/"
      "neigh/e14/corpus-*")
PYEOF
[ $? -eq 0 ] || { echo "FAIL: fixture generation"; exit 1; }

RQ="python3 $QUAL/replay-check-eval.py"
SE="python3 $QUAL/summarize-eval.py"
CORP=$(cat "$W/corpus-path.txt")
MANF="$W/valid.manifest.json"

echo "== structural / replay legs (no corpus — encoding+counter+frame-uniformity) =="
exec_chk "P1-valid-replay" 0 "IDENTICAL" \
    $RQ --of "$W/valid.jsonl" --new "$W/valid.jsonl" --manifest "$MANF"
exec_chk "D1a-binding-removed" 2 "MANIFEST-MALFORMED:inputs.target_manifest_sha256" \
    $RQ --of "$W/d1a-nobinding.jsonl" --new "$W/d1a-nobinding.jsonl" \
    --manifest "$W/d1a-nobinding.manifest.json"
exec_chk "D1b-hash-substituted" 2 "MANIFEST-TARGET-MANIFEST" \
    $RQ --of "$W/d1b-substituted.jsonl" --new "$W/d1b-substituted.jsonl" \
    --manifest "$MANF"
exec_chk "D2a-framelen999" 2 "FRAME-LEN-UNIFORM" \
    $RQ --of "$W/d2a-framelen999.jsonl" --new "$W/d2a-framelen999.jsonl" \
    --manifest "$MANF"
exec_chk "D2b-framelenull" 2 "FRAME-LEN:" \
    $RQ --of "$W/d2b-framelenull.jsonl" --new "$W/d2b-framelenull.jsonl" \
    --manifest "$MANF"
exec_chk "D5a-bogus-matching" 2 "HEX-ENCODING" \
    $RQ --of "$W/d5a-bogus.jsonl" --new "$W/d5a-bogus.jsonl" --manifest "$MANF"
exec_chk "D5b-oversized-hex" 2 "HEX-ENCODING" \
    $RQ --of "$W/d5b-wide.jsonl" --new "$W/d5b-wide.jsonl" --manifest "$MANF"
exec_chk "D5c-lowercase-hex" 2 "HEX-ENCODING" \
    $RQ --of "$W/d5c-lower.jsonl" --new "$W/d5c-lower.jsonl" --manifest "$MANF"
exec_chk "D6a-contradictory-value" 2 "ORACLE-EXPECTED" \
    $RQ --of "$W/d6a-value.jsonl" --new "$W/d6a-value.jsonl" --manifest "$MANF"
exec_chk "D6b-unknown-case-type" 2 "CASE-TYPE-UNKNOWN" \
    $RQ --of "$W/d6b-badtype.jsonl" --new "$W/d6b-badtype.jsonl" \
    --manifest "$MANF"
exec_chk "D7a-negative-steps" 2 "STATS-INVALID" \
    $RQ --of "$W/d7a-negsteps.jsonl" --new "$W/d7a-negsteps.jsonl" \
    --manifest "$MANF"
exec_chk "D7b-complete-null-limit" 2 "STATS-LIMIT" \
    $RQ --of "$W/d7b-nolimit.jsonl" --new "$W/d7b-nolimit.jsonl" \
    --manifest "$MANF"
exec_chk "D7c-steps-over-limit" 2 "STATS-LIMIT" \
    $RQ --of "$W/d7c-overlimit.jsonl" --new "$W/d7c-overlimit.jsonl" \
    --manifest "$MANF"
exec_chk "N1-signed-boundary-legal" 0 "IDENTICAL" \
    $RQ --of "$W/neigh-legal.jsonl" --new "$W/neigh-legal.jsonl" \
    --manifest "$MANF"
exec_chk "N2-fail-record-garbage-legal" 0 "IDENTICAL" \
    $RQ --of "$W/neigh-failrec.jsonl" --new "$W/neigh-failrec.jsonl" \
    --manifest "$MANF"
exec_chk "E14a-empty-stream" 2 "EMPTY-EVIDENCE" \
    $RQ --of "$W/e14-empty.jsonl" --new "$W/e14-empty.jsonl" --manifest "$MANF"
exec_chk "E14b-duplicate-record" 2 "DUPLICATE-RECORD" \
    $RQ --of "$W/e14-dup.jsonl" --new "$W/e14-dup.jsonl" --manifest "$MANF"
# documented limitation (NOT a pass of corrupted data as evidence):
# mutually consistent type+value+expected corruption passes the
# corpus-free structural layer — the corpus binding (S4) is what makes
# it detectable. This leg pins the limitation so it can never be
# mistaken for verified semantic integrity.
exec_chk "L1-coordinated-no-corpus-limitation" 0 "IDENTICAL" \
    $RQ --of "$W/d6c-coordinated.jsonl" --new "$W/d6c-coordinated.jsonl" \
    --manifest "$MANF"

echo "== summariser legs (corpus binding + canonical frame) =="
sum_run() { # $1 name, $2 expected_rc, $3 diag, $4 stream, $5 corpus-or-empty
    local name=$1 erc=$2 diag=$3 stream=$4 corp=$5
    local cargs=""
    [ -n "$corp" ] && cargs="--corpus $corp"
    exec_chk "$name" "$erc" "$diag" \
        python3 "$QUAL/summarize-eval.py" --obs "$stream" \
        --negctl "$W/valid.nc" --run-id RUN1 --rev REV1 --dirty 0 \
        --limit 100 --ev-dir "$W" --build-dir "$W" \
        --manifest "$MANF" $cargs
}
# note: corpus legs need their own manifest (corpus sha differs)
sum_corpus() { # $1 name, $2 erc, $3 diag, $4 stream
    local name=$1 erc=$2 diag=$3 stream=$4
    exec_chk "$name" "$erc" "$diag" \
        python3 "$QUAL/summarize-eval.py" --obs "$stream" \
        --negctl "$W/valid.nc" --run-id RUN1 --rev REV1 --dirty 0 \
        --limit 100 --ev-dir "$W" --build-dir "$W" \
        --manifest "$W/corpus-valid.manifest.json" --corpus "$CORP"
}
sum_run "S1-valid-nocorpus-limitation" 0 "VERDICT: PASS" "$W/valid.jsonl" ""
# corpus legs carry their own manifest (corpus sha differs from the
# synthetic "c"*64 placeholder in the no-corpus manifest):
sum_corpus() { # $1 name, $2 erc, $3 diag, $4 stream
    local name=$1 erc=$2 diag=$3 stream=$4
    exec_chk "$name" "$erc" "$diag" \
        python3 "$QUAL/summarize-eval.py" --obs "$stream" \
        --negctl "$W/valid.nc" --run-id RUN1 --rev REV1 --dirty 0 \
        --limit 100 --ev-dir "$W" --build-dir "$W" \
        --manifest "$W/corpus-valid.manifest.json" --corpus "$CORP"
}
sum_corpus "S2-corpus-manifest-verified" 0 "corpus-binding: VERIFIED" \
    "$W/corpus-valid.jsonl"
sum_corpus "S3-uniform-wrong-framelen" 1 "FRAME-WIDTH" "$W/corpus-d2c.jsonl"
sum_corpus "S4-coordinated-substitution" 1 "CORPUS-TYPE" "$W/corpus-d6c.jsonl"
# no-corpus limitation is explicit, never a silent pass:
if grep -q "NOT-RUN" <(python3 "$QUAL/summarize-eval.py" --obs "$W/valid.jsonl" \
    --negctl "$W/valid.nc" --run-id RUN1 --rev REV1 --dirty 0 --limit 100 \
    --ev-dir "$W" --build-dir "$W" --manifest "$MANF" 2>&1); then
    PASSN=$((PASSN + 1)); echo "PASS: S5-no-corpus-limitation-explicit"
else
    FAILN=$((FAILN + 1)); echo "FAIL: S5-no-corpus-limitation-explicit"
fi

echo "== generator leg (D-1 generation-side enforcement) =="
printf 'dummy corpus\n' > "$W/gen-corpus.json"
python3 - "$QUAL" "$W" <<'PYEOF'
import json, sys
QUAL, W = sys.argv[1], sys.argv[2]
c = json.load(open(QUAL + "/corpus30.json"))
c["cases"] = c["cases"][:2]
c["batches"] = [[x["id"] for x in c["cases"]]]
json.dump(c, open(W + "/gen-corpus.json", "w"))
PYEOF
printf 'dummy target manifest\n' > "$W/gen-tm.txt"
printf 'dummy linker\n' > "$W/gen-link.ld"
printf 'dummy fixture\n' > "$W/gen-fix.c"
exec_chk "G1-generator-requires-target-manifest" 2 "target-manifest" \
    python3 "$QUAL/gen-run-manifest.py" --corpus "$W/gen-corpus.json" \
    --work M9.PRJ --plan prj --config "O0-flto:-O0:-flto" \
    --target model-b --mode 7 --engine py65 --engine-version 1.2.0 \
    --evidence-level C --linker "$W/gen-link.ld" --fixture "$W/gen-fix.c"

echo
echo "REG-M9PRJ-EVIDENCE-INTEGRITY: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" -eq 0 ] || exit 1
exit 0