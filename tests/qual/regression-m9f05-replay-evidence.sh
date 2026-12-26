#!/bin/sh
# REG-M9F05-REPLAYEVID — M9-F05 regression (MEDIUM, M9 corrective
# Phase 1; EXTENDED by the Fix-A package, v1.0.27): replay checkers
# must VALIDATE evidence before comparing.
#
# Finding (audit M9-F05): tests/qual/replay-check.py and
# replay-check-eval.py accept two EMPTY evidence files (0 records;
# whitespace-only files behave identically — blank lines are skipped)
# and report "IDENTICAL — 0 records × N stable fields" with rc=0. No
# evidence validation precedes comparison: two equally-broken sets
# establish a "successful" replay of nothing.
#
# First-principles expectation (plan §3.1: "A passing build plus an
# unavailable execution remains incomplete"; §3.4: FAIL includes
# "invalid evidence"; a replay check proves a recorded run was
# reproduced — an empty stream reproduces nothing):
#   E1  empty + empty                      REJECT rc=2 EMPTY-EVIDENCE
#   E2  whitespace-only + whitespace-only  REJECT rc=2 EMPTY-EVIDENCE
#   E3  truncated JSON line                REJECT rc=2 MALFORMED-JSON
#   E4  malformed line                     REJECT rc=2 MALFORMED-JSON
#   E5  records missing mandatory fields   REJECT rc=2 MISSING-FIELD
#   E6  duplicate (case, config) records   REJECT rc=2 DUPLICATE-RECORD
#   E7  manifest-inconsistent stream       REJECT rc=2
#       IDENTITY-INCONSISTENT:manifest
#   E8  invalid field type (steps="abc")   REJECT rc=2 FIELD-TYPE:steps
#   E9  unsupported schema (schema=3)      REJECT rc=2 UNSUPPORTED-SCHEMA
#   E10 missing required cases vs manifest REJECT rc=2 MANIFEST-CASES
#   E11 identically-incomplete both sides  REJECT rc=2 MANIFEST-COUNT
#       (manifest record_count=3, both sides carry 2 — two equally
#       broken sets must NEVER establish success)
#   E12 cross-stream identity mismatch     REJECT rc=2
#       IDENTITY-INCOMPATIBLE:oracle_version
#   K1  two valid identical streams        IDENTICAL (rc=0, preserved)
#   K2  faithful replay of a FAILED run    IDENTICAL (rc=0 — replay
#       identity is not test success; preserved)
#   K3  genuine drift (one stable field)   DRIFT (rc=1, preserved)
#   K4  record-count mismatch between      DRIFT (rc=1, preserved —
#       sides (2 vs 1)                    behavior already correct)
#
# QA tightening (Phase-1 verdict): every reject case must fail for the
# INTENDED specific validation diagnostic (rc=2 + grep), not a crash
# or a nonzero exit of any kind; K4 preserves the count-mismatch
# behavior. Required-field sets are codified from the obs/obs-eval
# emitters + §3.3 (21 stable schema-1 fields; 30 schema-2 fields =
# 29 stable + seed) — fixtures carry the FULL sets.
#
# Fails against c6a0dcf by design (E1/E2/E5/E6/E7/E8/E9/E10/E11/E12:
# rc=0 or wrong diagnostic there). Intended Phase-3 wiring:
# evidence-discipline leg (NOT wired in Phase 1). Runtime < 2 s.
# Usage: regression-m9f05-replay-evidence.sh
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
[ -f "$QUAL/replay-check.py" ] && [ -f "$QUAL/replay-check-eval.py" ] \
    && [ -f "$QUAL/replay-validate.py" ] || {
    echo "REG-M9F05: UNAVAILABLE (checkers missing)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f05"
mkdir -p "$W" || exit 2

python3 - "$W" <<'PYEOF'
import json, os, sys
W = sys.argv[1]

# FULL required-field sets — codified from obs.py (schema 1: 21 stable
# fields) / obs-eval.py (schema 2: 29 stable + seed) + identity.
def s1(case, config="O0-flto", verdict="PASS", man="m1", steps=100, **over):
    r = {"schema": 1, "work": "M9.1", "run": "r1",
         "case": case, "config": config,
         "opt_requested": "-O0", "lto_requested": "-flto",
         "opt_effective": "-O0", "lto_effective": "-flto",
         "expected_ascii": "0001", "observed_ascii": "0001",
         "verdict": verdict, "adapter_status": "COMPLETE",
         "file_size_bytes": 512, "steps": steps, "cycles": 1000,
         "fixture_sha256": "f" * 64, "bin_sha256": "b" * 64,
         "manifest_sha256": man, "linker_sha256": "l" * 64,
         "revision": "r" * 40, "completion": "__after_main@1900",
         "limit_steps": 1000000, "oracle_version": "1.0"}
    r.update(over)
    return r

def s2(case, config="O0-flto", verdict="PASS", man="m1", steps=100, **over):
    r = {"schema": 2, "work": "M9.2", "run": "r1",
         "case": case, "category": "arith", "expr_c": "(uint8_t)1+1",
         "config": config, "corpus_version": "2", "rule": "promote",
         "case_type": "int", "case_value": 2,
         # PR-J fixture alignment: expected_hex/observed_hex are the
         # emitter contract (obs-eval.py emit_hex: value mod 2^(8w) as
         # w*2 uppercase hex digits; int = 16-bit target type -> w=2 ->
         # "0002" for value 2). The previous "30303032" (8 chars) was
         # ASCII-of-digits, not the target emission — the new ABI-width
         # check (E07, verified against genuine 30,180-record evidence)
         # rejects it. Mutation intent of every leg unchanged.
         "expected_hex": "0002", "observed_hex": "0002",
         "verdict": verdict,
         "opt_requested": "-O0", "lto_requested": "-flto",
         "opt_effective": "-O0", "lto_effective": "-flto",
         "adapter_status": "COMPLETE",
         "file_size_bytes": 512, "steps": steps, "cycles": 1000,
         "fixture_sha256": "f" * 64, "corpus_sha256": "c" * 64,
         "bin_sha256": "b" * 64, "manifest_sha256": man,
         "linker_sha256": "l" * 64, "revision": "r" * 40,
         "completion": "__after_main@1900", "limit_steps": 1000000,
         "oracle_version": "1.0", "frame_len": 10, "seed": "N/A"}
    r.update(over)
    return r

def write(name, recs_a, recs_b, manifest=None):
    d = os.path.join(W, "ev", name)
    os.makedirs(d, exist_ok=True)
    for tag, recs in (("a", recs_a), ("b", recs_b)):
        with open(os.path.join(d, tag + ".jsonl"), "w") as fh:
            for r in recs:
                fh.write(json.dumps(r, sort_keys=True) + "\n")
    if manifest is not None:
        with open(os.path.join(d, "manifest.json"), "w") as fh:
            json.dump(manifest, fh, sort_keys=True)
    return d

def raw(name, text_a, text_b):
    d = os.path.join(W, "ev", name)
    os.makedirs(d, exist_ok=True)
    for tag, t in (("a", text_a), ("b", text_b)):
        open(os.path.join(d, tag + ".jsonl"), "w").write(t)
    return d

# case sets (built twice: schema-1 records under s1, schema-2 under s2)
for schema2 in (False, True):
    pfx = "s2" if schema2 else "s1"
    mk = s2 if schema2 else s1
    # E1 empty / E2 whitespace: zero records
    raw("%s-E1-empty" % pfx, "", "")
    raw("%s-E2-ws" % pfx, "\n  \n\t\n", "\n  \n\t\n")
    # E3 truncated / E4 malformed
    good = "".join(json.dumps(mk(c), sort_keys=True) + "\n"
                   for c in ("A", "B"))
    raw("%s-E3-truncated" % pfx, good, good[:-14] + '{"case": "B",')
    raw("%s-E4-malformed" % pfx, "not json at all\n", "not json at all\n")
    # E5 missing mandatory fields (case + verdict absent)
    miss_a = mk("A"); del miss_a["case"]; del miss_a["verdict"]
    write("%s-E5-missing" % pfx, [miss_a], [miss_a])
    # E6 duplicate (case, config)
    write("%s-E6-dup" % pfx, [mk("A"), mk("A")], [mk("A"), mk("A")])
    # E7 manifest-inconsistent (two manifests, one stream)
    man = [mk("A", man="m1"), mk("B", man="m2")]
    write("%s-E7-manifest" % pfx, man, man)
    # E8 invalid field type (steps must be int-or-null)
    bad = [mk("A", steps="abc")]
    write("%s-E8-type" % pfx, bad, bad)
    # E9 unsupported schema
    odd = [mk("A", schema=3)]
    write("%s-E9-schema" % pfx, odd, odd)
    # E10 missing required cases vs the declared manifest
    write("%s-E10-missingcases" % pfx, [mk("A"), mk("B")],
          [mk("A"), mk("B")],
          manifest={"record_count": 2, "cases": ["A", "B", "C"]})
    # E11 identically-incomplete both sides (manifest expects 3)
    write("%s-E11-identically-incomplete" % pfx, [mk("A"), mk("B")],
          [mk("A"), mk("B")],
          manifest={"record_count": 3, "cases": ["A", "B"]})
    # E12 cross-stream generator/execution identity mismatch
    write("%s-E12-identity" % pfx, [mk("A"), mk("B")],
          [mk("A", oracle_version="9.9"), mk("B", oracle_version="9.9")])
    # K1 valid identical / K2 failed-run replay / K3 drift / K4 count
    k1 = [mk("A"), mk("B")]
    write("%s-K1-valid" % pfx, k1, k1)
    k2 = [mk("A", verdict="FAIL"), mk("B", verdict="FAIL")]
    write("%s-K2-failedrun" % pfx, k2, k2)
    k3b = mk("B"); k3b["steps"] = 999
    write("%s-K3-drift" % pfx, k1, [k1[0], k3b])
    write("%s-K4-count" % pfx, k1, [k1[0]])
PYEOF

PASSN=0; FAILN=0
chk() { # chk <checker> <case> <expect-rc> <diag-grep>
    ck=$1; case=$2; exprc=$3; diag=$4
    # schema-1 record sets exercise replay-check.py; schema-2 sets
    # exercise replay-check-eval.py (the eval checker's schema gate
    # would — correctly — reject schema-1 records).
    case $ck in
        replay-check.py)      prefix=s1 ;;
        replay-check-eval.py) prefix=s2 ;;
    esac
    d="$W/ev/$prefix-$case"
    [ -d "$d" ] || { echo "REG-M9F05: missing fixture $d"; exit 2; }
    if [ "$ck" = replay-check.py ]; then c="$QUAL/replay-check.py"; else c="$QUAL/replay-check-eval.py"; fi
    mflag=""
    [ -f "$d/manifest.json" ] && mflag="--manifest $d/manifest.json"
    # shellcheck disable=SC2086
    out=$(python3 "$c" --of "$d/a.jsonl" --new "$d/b.jsonl" $mflag 2>&1); rc=$?
    if [ "$rc" = "$exprc" ] && { [ -z "$diag" ] || printf '%s' "$out" | grep -q "$diag"; }; then
        PASSN=$((PASSN + 1))
        printf 'PASS: %s %s (rc=%s, diag "%s")\n' "$ck" "$case" "$rc" "$diag"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s %s (rc=%s expected %s, diag "%s") out: %s\n' \
            "$ck" "$case" "$rc" "$exprc" "$diag" "$out"
    fi
}

for ck in replay-check.py replay-check-eval.py; do
    chk "$ck" E1-empty 2 EMPTY-EVIDENCE
    chk "$ck" E2-ws 2 EMPTY-EVIDENCE
    chk "$ck" E3-truncated 2 MALFORMED-JSON
    chk "$ck" E4-malformed 2 MALFORMED-JSON
    chk "$ck" E5-missing 2 MISSING-FIELD
    chk "$ck" E6-dup 2 DUPLICATE-RECORD
    chk "$ck" E7-manifest 2 IDENTITY-INCONSISTENT:manifest
    chk "$ck" E8-type 2 FIELD-TYPE:steps
    chk "$ck" E9-schema 2 UNSUPPORTED-SCHEMA
    chk "$ck" E10-missingcases 2 MANIFEST-CASES
    chk "$ck" E11-identically-incomplete 2 MANIFEST-COUNT
    chk "$ck" E12-identity 2 IDENTITY-INCOMPATIBLE:oracle_version
    chk "$ck" K1-valid 0 IDENTICAL
    chk "$ck" K2-failedrun 0 IDENTICAL
    chk "$ck" K3-drift 1 DRIFT
    chk "$ck" K4-count 1 "record count"
done

echo "REG-M9F05-REPLAYEVID: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0