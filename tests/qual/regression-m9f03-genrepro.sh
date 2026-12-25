#!/bin/sh
# REG-M9F03-GENREPRO — M9-F03 regression (HIGH, M9 corrective Phase 1):
# the generator regeneration gate must separate CANONICAL IDENTITY from
# ENVIRONMENTAL PROVENANCE.
#
# Finding (audit M9-F03): the committed corpus random100-seed20261225.json
# embeds "python_version" (the generating interpreter). gen_random.py
# --check compares whole-file sha256 of every output, so regenerating
# under a DIFFERENT Python (audit: 3.12.16 / 3.13.5 vs committed
# 3.14.10) fails the gate with the ONLY diff being python_version —
# the C fixture is byte-identical. Environmental provenance is coupled
# to canonical identity: the same corpus cannot be verified across
# interpreters.
#
# First-principles expectation (plan §5 M9.4 item 3: "the same seed
# yields the same bytes"; §3.3: Python version is RECORDED per run —
# recorded provenance is metadata, not identity):
#   L1   regeneration gate under the default interpreter -> PASS
#   L2a  regeneration gate under a second interpreter (if available)
#        -> PASS (honest UNAVAILABLE note if none)
#   L2b  environmental-metadata-only difference (committed python_version
#        edited on a DISPOSABLE copy to simulate a foreign interpreter)
#        -> gate must still PASS (metadata-only change is not a
#        semantic change)
#   L3a  SEMANTIC change (a case's expected_hex tampered on a disposable
#        copy) -> gate must FAIL
#   L3b  SEMANTIC change in a fixture .c -> gate must FAIL
#
# Fails against c6a0dcf by design (L2a/L2b: gate FAILs there on a
# metadata-only difference). Intended Phase-3 wiring: generator
# reproducibility leg (NOT wired in Phase 1). Runtime < 5 s.
# Usage: regression-m9f03-genrepro.sh [L1|L2a|L2b|L3a|L3b]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
ONLY="${1:-ALL}"
SEED=20261225
COUNT=100
CORPUS_JSON="random${COUNT}-seed${SEED}.json"
FIXTURE_C="fixtures/random${COUNT}-seed${SEED}.c"

[ -f "$QUAL/$CORPUS_JSON" ] && [ -f "$QUAL/$FIXTURE_C" ] || {
    echo "REG-M9F03: UNAVAILABLE (committed corpus missing)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f03"
mkdir -p "$W" || exit 2
PY312=$(command -v python3.12 || true)

PASSN=0; FAILN=0
note() { printf 'NOTE: %s\n' "$1"; }
res() { # res <name> <expect-rc> <actual-rc>
    if [ "$2" = "$3" ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s (rc=%s)\n' "$1" "$3"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected %s)\n' "$1" "$3" "$2"
    fi
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L1" ]; then
    python3 "$QUAL/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/check-default.txt" 2>&1
    res "L1 regeneration gate under default interpreter passes" 0 $?
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L2a" ]; then
    if [ -n "$PY312" ]; then
        "$PY312" "$QUAL/gen_random.py" --seed $SEED --count $COUNT --check \
            > "$W/check-py312.txt" 2>&1
        res "L2a regeneration gate under second interpreter passes" 0 $?
    else
        note "L2a UNAVAILABLE: no second interpreter on this host" \
             "(audit used 3.12.16 + 3.13.5; record honestly)"
    fi
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L2b" ]; then
    # environmental-metadata-only difference on a DISPOSABLE copy:
    # simulate a corpus committed under a foreign interpreter.
    rm -rf "$W/qual-copy"; cp -a "$QUAL" "$W/qual-copy"
    python3 - "$W/qual-copy/$CORPUS_JSON" <<'PYEOF'
import re, sys
p = sys.argv[1]
src = open(p).read()
new, n = re.subn(r'("python_version":\s*")[^"]+(")',
                 r'\g<1>3.12.16-simulated\g<2>', src, count=1)
assert n == 1, "python_version field not found"
open(p, "w").write(new)
PYEOF
    python3 "$W/qual-copy/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/check-simulated-env.txt" 2>&1
    res "L2b metadata-only difference must NOT fail the gate" 0 $?
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3a" ]; then
    rm -rf "$W/qual-sem"; cp -a "$QUAL" "$W/qual-sem"
    python3 - "$W/qual-sem/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["cases"][0]["expected_hex"] = "DE"   # semantic tamper (disposable copy)
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    python3 "$W/qual-sem/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/check-semantic-json.txt" 2>&1
    res "L3a semantic JSON change must FAIL the gate" 1 $?
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3b" ]; then
    rm -rf "$W/qual-semc"; cp -a "$QUAL" "$W/qual-semc"
    python3 - "$W/qual-semc/$FIXTURE_C" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
a = "oswrch('E');"
assert src.count(a) == 1
open(p, "w").write(src.replace(a, "oswrch('F');"))  # semantic tamper
PYEOF
    python3 "$W/qual-semc/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/check-semantic-c.txt" 2>&1
    res "L3b semantic fixture change must FAIL the gate" 1 $?
fi

echo "REG-M9F03-GENREPRO: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0