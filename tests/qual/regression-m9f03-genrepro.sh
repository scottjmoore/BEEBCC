#!/bin/sh
# REG-M9F03-GENREPRO — M9-F03 regression (HIGH, M9 corrective Phase 1;
# extended Phase 2 with the full mandatory matrix):
# the generator regeneration gate must separate CANONICAL IDENTITY from
# ENVIRONMENTAL PROVENANCE.
#
# Finding (audit M9-F03): the committed corpus random100-seed20261225.json
# embeds "python_version" (the generating interpreter). gen_random.py
# --check compared whole-file sha256, so regenerating under a DIFFERENT
# Python (audit: 3.12.16 vs committed 3.14.10) failed the gate with the
# ONLY diff being python_version — the C fixture was byte-identical.
# Environmental provenance was coupled to canonical identity.
#
# Fix (Phase 2): gen_random.py --check now compares CANONICAL IDENTITY —
# sha256 of the stable serialisation of CANONICAL_IDENTITY_FIELDS (seed,
# generator_version, params, statics, cases incl. expressions/values/
# types, batches, reject_histogram, ...) + whole-file sha256 of the
# fixtures — and records the interpreter as run evidence (provenance,
# never identity). Supported-Python policy: CPython 3.12.x / 3.14.x
# (verified 3.12.16 + 3.14.10 on the audit host; 3.13.x UNAVAILABLE
# there — recorded honestly, unverified).
#
# First-principles expectation (plan §5 M9.4 item 3: "the same seed
# yields the same bytes"; §3.3: Python version is RECORDED per run —
# recorded provenance is metadata, not identity):
#   L1a  regeneration gate under the default interpreter -> PASS
#   L1b  same seed + same interpreter REPEATED -> PASS (idempotent)
#   L2a  same seed across EVERY AVAILABLE supported Python -> PASS each
#        (honest UNAVAILABLE note per missing interpreter; 3.13.x was
#        UNAVAILABLE on the audit host)
#   L2b1 environmental-metadata-only difference (committed python_version
#        edited on a DISPOSABLE copy to simulate a foreign interpreter)
#        -> gate must still PASS
#   L2b2 additional provenance field (host metadata) -> gate must still
#        PASS (allow-list identity: unknown provenance is not content)
#   L3a  SEMANTIC change: added key + reformat (disposable copy) -> FAIL
#   L3v  SEMANTIC change: VALUE-FLIP — a case's expected hex AND value
#        tampered (QA gap; stronger than L3a) -> FAIL
#   L3e  SEMANTIC change: expression (expr_c) -> FAIL
#   L3t  SEMANTIC change: result type -> FAIL
#   L3p  SEMANTIC change: generation parameter (max_depth) -> FAIL
#   L3h  SEMANTIC change: reject histogram count -> FAIL
#   L3g  generator-version field change -> FAIL (versioning is identity)
#   L3b  SEMANTIC change in a fixture .c -> FAIL
#
# Fails against c6a0dcf by design (L1b/L2a/L2b*: whole-file gate FAILs
# there on metadata-only differences). Phase-3 wiring: generator
# reproducibility leg (run-random.sh pilot gate consumes --check; the
# leg wiring stays documentation-only until Phase 3). Runtime < 15 s.
# Usage: regression-m9f03-genrepro.sh [L1|L2a|L2b|L3a|L3v|L3e|L3t|L3p|L3h|L3g|L3b]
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

# tamper_copy <suffix> — disposable copy of tests/qual; echoes the dir.
tamper_copy() {
    d="$W/qual-$1"; rm -rf "$d"; cp -a "$QUAL" "$d"; printf '%s' "$d"
}
check_in() { # check_in <dir> <logfile> — run --check from a tree copy
    python3 "$1/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/$2" 2>&1
    printf '%s' "$?"
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L1" ]; then
    python3 "$QUAL/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/check-default-1.txt" 2>&1
    res "L1a regeneration gate under default interpreter passes" 0 $?
    python3 "$QUAL/gen_random.py" --seed $SEED --count $COUNT --check \
        > "$W/check-default-2.txt" 2>&1
    res "L1b same seed + same interpreter repeated passes" 0 $?
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L2a" ]; then
    # same seed across every AVAILABLE interpreter (dedup by version);
    # supported policy 3.12.x/3.14.x — a missing one is an honest note,
    # never a silent pass.
    SEEN=""
    for cand in python3.12 python3.13 python3.14 python3; do
        command -v "$cand" >/dev/null 2>&1 || continue
        ver=$("$cand" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null) || continue
        case " $SEEN " in *" $ver "*) continue ;; esac
        SEEN="$SEEN $ver"
        "$cand" "$QUAL/gen_random.py" --seed $SEED --count $COUNT --check \
            > "$W/check-py$ver.txt" 2>&1
        res "L2a regeneration gate under python $ver passes (provenance excluded)" 0 $?
    done
    case "$SEEN" in
        *" 3.13 "*) : ;;
        *) note "L2a: python 3.13.x UNAVAILABLE on this host (audit host" \
               "recorded the same) — honest UNAVAILABLE, not a pass" ;;
    esac
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L2b" ]; then
    # L2b1: environmental-metadata-only difference on a DISPOSABLE copy:
    # simulate a corpus committed under a foreign interpreter.
    d=$(tamper_copy env1)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import re, sys
p = sys.argv[1]
src = open(p).read()
new, n = re.subn(r'("python_version":\s*")[^"]+(")',
                 r'\g<1>3.12.16-simulated\g<2>', src, count=1)
assert n == 1, "python_version field not found"
open(p, "w").write(new)
PYEOF
    rc=$(check_in "$d" check-env-metadata.txt)
    res "L2b1 metadata-only difference must NOT fail the gate" 0 "$rc"
    # L2b2: an additional provenance/host-metadata field — the identity
    # allow-list must ignore it (not content).
    d=$(tamper_copy env2)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["host_build_info"] = "simulated-foreign-host-20261226"
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-env-field.txt)
    res "L2b2 extra provenance field must NOT fail the gate" 0 "$rc"
fi

# ---- L3: semantic tampering must FAIL (disposable copies) -----------------
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3a" ]; then
    d=$(tamper_copy sem-a)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["cases"][0]["expected_hex"] = "DE"   # added key + reformat (weak case)
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-semantic-json.txt)
    res "L3a semantic JSON change must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3v" ]; then
    # QA gap: VALUE-FLIP — flip a case's expected hex nibble AND value
    # (stronger than add-key+reformat: the expected result itself moves).
    d=$(tamper_copy sem-v)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
case = c["cases"][0]
nib = case["hex"][-1]
case["hex"] = case["hex"][:-1] + ("1" if nib != "1" else "2")
case["value"] = case["value"] + 1
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-valueflip.txt)
    res "L3v value-flip tamper must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3e" ]; then
    d=$(tamper_copy sem-e)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["cases"][0]["expr_c"] = "(0)"        # expression tamper
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-semantic-expr.txt)
    res "L3e expression change must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3t" ]; then
    d=$(tamper_copy sem-t)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
case = c["cases"][0]
# flip to a type DIFFERENT from the current one (never a no-op tamper)
old = case["type"]
case["type"] = "unsigned int" if old != "unsigned int" else "unsigned long"
assert case["type"] != old
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-semantic-type.txt)
    res "L3t type change must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3p" ]; then
    d=$(tamper_copy sem-p)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["params"]["max_depth"] = 2          # generation-parameter tamper
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-semantic-params.txt)
    res "L3p generation-parameter change must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3h" ]; then
    d=$(tamper_copy sem-h)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
k = sorted(c["reject_histogram"])[0]
c["reject_histogram"][k] += 1         # reject-histogram tamper
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-semantic-histogram.txt)
    res "L3h reject-histogram change must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3g" ]; then
    d=$(tamper_copy sem-g)
    python3 - "$d/$CORPUS_JSON" <<'PYEOF'
import json, sys
p = sys.argv[1]
c = json.load(open(p))
c["generator_version"] = "2"          # generator-version tamper
json.dump(c, open(p, "w"), indent=1, sort_keys=True)
open(p, "a").write("\n")
PYEOF
    rc=$(check_in "$d" check-semantic-genv.txt)
    res "L3g generator-version change must FAIL the gate" 1 "$rc"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3b" ]; then
    d=$(tamper_copy sem-c)
    python3 - "$d/$FIXTURE_C" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
a = "oswrch('E');"
assert src.count(a) == 1
open(p, "w").write(src.replace(a, "oswrch('F');"))  # semantic tamper
PYEOF
    rc=$(check_in "$d" check-semantic-c.txt)
    res "L3b semantic fixture change must FAIL the gate" 1 "$rc"
fi

echo "REG-M9F03-GENREPRO: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0