#!/bin/sh
# REG-M9F05-REPLAYEVID — M9-F05 regression (MEDIUM, M9 corrective
# Phase 1): replay checkers must VALIDATE evidence before comparing.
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
#   E1  empty + empty                      REJECT (rc != 0)
#   E2  whitespace-only + whitespace-only  REJECT (rc != 0)
#   E3  truncated JSON line                REJECT (rc=2, preserved)
#   E4  malformed line                     REJECT (rc=2, preserved)
#   E5  records missing required fields (case/verdict)  REJECT
#   E6  duplicate (case, config) records   REJECT
#   E7  manifest-inconsistent stream (two manifests in one stream) REJECT
#   K1  two valid identical streams        IDENTICAL (rc=0, preserved)
#   K2  faithful replay of a FAILED run (verdict=FAIL records)
#                                          IDENTICAL (rc=0 — replay
#      identity is not test success; preserved)
#   K3  genuine drift (one stable field)   DRIFT (rc=1, preserved)
#
# Fails against c6a0dcf by design (E1/E2/E5/E6/E7: rc=0 there).
# Intended Phase-3 wiring: evidence-discipline leg (NOT wired in
# Phase 1). Runtime < 2 s.
# Usage: regression-m9f05-replay-evidence.sh
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
[ -f "$QUAL/replay-check.py" ] && [ -f "$QUAL/replay-check-eval.py" ] || {
    echo "REG-M9F05: UNAVAILABLE (checkers missing)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f05"
mkdir -p "$W" || exit 2

python3 - "$W" <<'PYEOF'
import json, os, sys
W = sys.argv[1]

def s1(case, config="O0-flto", verdict="PASS", man="m1", steps=100):
    return {"case": case, "config": config, "verdict": verdict,
            "manifest_sha256": man, "steps": steps, "cycles": 1000,
            "observed_ascii": "AB"}

def s2(case, config="O0-flto", verdict="PASS", man="m1", steps=100):
    r = s1(case, config, verdict, man, steps)
    r["schema"] = 2
    r["observed_hex"] = "4142"
    del r["observed_ascii"]
    return r

def write(name, recs_a, recs_b, schema2):
    d = os.path.join(W, "ev", name)
    os.makedirs(d, exist_ok=True)
    for tag, recs in (("a", recs_a), ("b", recs_b)):
        with open(os.path.join(d, tag + ".jsonl"), "w") as fh:
            for r in recs:
                fh.write(json.dumps(r, sort_keys=True) + "\n")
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
    # E5 missing required fields (case + verdict absent)
    miss = [{"config": "O0-flto", "steps": 1}]
    if schema2:
        miss[0]["schema"] = 2
    write("%s-E5-missing" % pfx, miss, miss, schema2)
    # E6 duplicate (case, config)
    dup = [mk("A"), mk("A")]
    write("%s-E6-dup" % pfx, dup, dup, schema2)
    # E7 manifest-inconsistent (two manifests, one stream)
    man = [mk("A", man="m1"), mk("B", man="m2")]
    write("%s-E7-manifest" % pfx, man, man, schema2)
    # K1 valid identical / K2 failed-run replay / K3 drift
    k1 = [mk("A"), mk("B")]
    write("%s-K1-valid" % pfx, k1, k1, schema2)
    k2 = [mk("A", verdict="FAIL"), mk("B", verdict="FAIL")]
    write("%s-K2-failedrun" % pfx, k2, k2, schema2)
    k3b = mk("B"); k3b["steps"] = 999
    write("%s-K3-drift" % pfx, k1, [k1[0], k3b], schema2)
PYEOF

PASSN=0; FAILN=0
chk() { # chk <checker> <case> <expect: nonzero|2|0|1>
    ck=$1; case=$2; exprc=$3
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
    out=$(python3 "$c" --of "$d/a.jsonl" --new "$d/b.jsonl" 2>&1); rc=$?
    case $exprc in
        nonzero) good=$([ "$rc" != 0 ] && echo yes || echo no) ;;
        *)       good=$([ "$rc" = "$exprc" ] && echo yes || echo no) ;;
    esac
    if [ "$good" = yes ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s %s (rc=%s)\n' "$ck" "$case" "$rc"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s %s (rc=%s expected %s) out: %s\n' "$ck" "$case" "$rc" "$exprc" "$out"
    fi
}

for ck in replay-check.py replay-check-eval.py; do
    chk "$ck" E1-empty nonzero
    chk "$ck" E2-ws nonzero
    chk "$ck" E3-truncated 2
    chk "$ck" E4-malformed 2
    chk "$ck" E5-missing nonzero
    chk "$ck" E6-dup nonzero
    chk "$ck" E7-manifest nonzero
    chk "$ck" K1-valid 0
    chk "$ck" K2-failedrun 0
    chk "$ck" K3-drift 1
done

echo "REG-M9F05-REPLAYEVID: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0