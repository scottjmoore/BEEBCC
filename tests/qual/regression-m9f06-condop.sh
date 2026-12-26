#!/bin/sh
# REG-M9F06-CONDOP — M9-F06 regression (HIGH, M9 corrective PR-A;
# ADR 0020 test-first defect correction):
# the evaluator `cond` node COUPLED type to value — it EXECUTED pure
# unselected branches to establish their type (rejecting well-defined
# programs: unselected div-by-zero / invalid shift / remainder) and
# ASSUMED compatible branch types when the unselected branch was impure
# (selected branch type returned verbatim — no promotion, no usual
# arithmetic conversion, no destination conversion).
#
# External audit reproductions at 4c057a1 (pinned compiler O0 AND O2,
# normal completion — compiler NOT implicated; independent expected
# results hand-derived from C99 + the declared target model):
#   E1 sizeof(c ? x : (y = 1))        correct 2 (promoted int, 2 bytes)
#                                     at 4c057a1: 1 (uint8_t verbatim)
#   E2 (c ? -1 : (u = 1u)) < 0        correct 0 (unsigned int wins,
#                                     -1 -> 65535)
#                                     at 4c057a1: 1 (int -1 verbatim)
#   E3 c ? 7 : (1 / zero)             correct 7 (unselected branch is
#                                     NEVER evaluated — no UB reached)
#                                     at 4c057a1: Reject (executed it)
#
# Fix (evaluator v2.2): PURE type analysis type_of() + cond_common_type()
# (C99 6.5.15: promotions + usual arithmetic conversions; pointer/null
# subset; fail-closed Reject — never guessed); condition evaluated
# EXACTLY ONCE; ONLY the selected branch executed; selected value
# converted to the established common type. Type/value/effects separated.
#
# Legs (accounted SEPARATELY — repeated legs are not new coverage):
#   F  fixed tree   — ALL 38 cases must PASS (type+value+state checks)
#   O  base 4c057a1 — discriminating power: the 16 `repro` cases MUST
#                     mismatch there; the 19 `boundary` cases MUST still
#                     PASS (behaviour the fix must not change); the 3
#                     `newcap` cases are NOTEs (type_of API absent at
#                     base — new capability, NOT defect reproducers)
#   T  tamper       — type-analysis-mutation probe (ADR 0020 rule 4):
#                     a DISPOSABLE evaluator copy whose type_of()
#                     evaluates (assign handler) must be DETECTED by
#                     the state/separation cases (F06-15/35/36 FAIL)
#   M  mutations    — QA PR-A planned mutations N3-N6 (N2 = leg T),
#                     each injected into a DISPOSABLE copy and DETECTED
#                     by the expected detector cases:
#                     N3 cond_common_type skips promotion (raw-type
#                        ladder)      -> F06-01/02/17/36 FAIL
#                     N4 selected type returned without to_common
#                                      -> F06-03/12 FAIL
#                     N5 unselected pure branch evaluated
#                                      -> 14 state/UB cases FAIL
#                     N6 Reject swallowed on unsupported kind
#                                      -> F06-37 FAIL
#   Mutation-survival note (ADR 0020 rule 4): the promote-ONLY N3
#   variant (skip promote() but KEEP the represents_all_of fallback)
#   SURVIVED the original 38-case set (verified 2026-12-25: rc=0).
#   PR-H (v1.0.42): F06-39..44 detect it permanently (N3P leg).
#   type_of pre-promotes in most operand positions (assign/un/bin-
#   shift), and for the corpus-exercised pairings the target promotion
#   coincides with the fallback (unsigned_version(int) ==
#   promote(uint16_t) == unsigned int) — that coincidence is
#   CORPUS-LOCAL, not general: QA counterexample
#   cond(1,(int8_t)-1,(uchar)200) diverges (real evaluator int -1 per
#   C99; mutant unsigned char 255), so this is a REAL deviation, not a
#   benign mutant. The shipped N3 injection skips the promote step
#   (raw-type ladder incl. no fallback) — DETECTED 4/4. Follow-up
#   (QUEUED, F06 scope): add the case cond(1,(int8_t)-1,(uchar)200)
#   expecting int/-1 so the promote-ONLY variant is detected in future.
#
# Fails against 4c057a1 by design (leg O repro cases mismatch there;
# evidence preserved: build/qual-regression/f06-evidence/).
# Usage: regression-m9f06-condop.sh [F|O|T|M]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable (base SHA / git / corpus missing).
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
QUAL="$ROOT/tests/qual"
DRIVER="$QUAL/regression-m9f06-condop-driver.py"
CORPUS600="$QUAL/corpus600.json"
BASE_SHA=4c057a1
ONLY="${1:-ALL}"

[ -f "$DRIVER" ] && [ -f "$CORPUS600" ] || {
    echo "REG-M9F06: UNAVAILABLE (driver or corpus600 missing)" >&2
    exit 3; }
command -v git >/dev/null 2>&1 || {
    echo "REG-M9F06: UNAVAILABLE (git required for the base leg)" >&2
    exit 3; }
git -C "$ROOT" cat-file -e "${BASE_SHA}^{commit}" 2>/dev/null || {
    echo "REG-M9F06: UNAVAILABLE (base SHA $BASE_SHA not in history)" \
        >&2
    exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f06"
mkdir -p "$W" || exit 2
PASSN=0; FAILN=0

res() { # res <name> <expect-rc> <actual-rc>
    if [ "$2" = "$3" ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s (rc=%s)\n' "$1" "$3"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected %s)\n' "$1" "$3" "$2"
    fi
}

note_count() { grep -c '^NOTE' "$1" 2>/dev/null || true; }

# run_driver <evaluator-dir> <outfile> [extra driver args...]
run_driver() {
    d="$1"; out="$2"; shift 2
    python3 "$DRIVER" --evaluator-dir "$d" --corpus600 "$CORPUS600" "$@" \
        > "$W/$out" 2> "$W/$out.err"
    printf '%s' "$?"
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "F" ]; then
    rc=$(run_driver "$QUAL" leg-fixed.json)
    res "F fixed tree: driver rc=0" 0 "$rc"
    python3 - "$W/leg-fixed.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
bad = [c["case"]["id"] for c in cases if c["case"]["verdict"] != "PASS"]
print("LEG-F: %d cases executed, failures: %s" % (len(cases), bad or "none"),
      file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "F fixed tree: every case verdict PASS (44 cases)" 0 $?
    nc=$(note_count "$W/leg-fixed.json.err")
    if [ "$nc" = "0" ]; then
        PASSN=$((PASSN + 1))
        printf 'PASS: F fixed tree: no NOTEs (type_of present)\n'
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: F fixed tree: unexpected NOTEs (%s)\n' "$nc"
    fi
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "O" ]; then
    mkdir -p "$W/eval-base" || exit 2
    git -C "$ROOT" show "${BASE_SHA}:tests/qual/evaluator.py" \
        > "$W/eval-base/evaluator.py" || {
        echo "REG-M9F06: UNAVAILABLE (cannot extract base evaluator)" \
            >&2
        exit 3; }
    rc=$(run_driver "$W/eval-base" leg-base.json)
    # At the base the repro cases MUST mismatch -> driver rc=1.
    res "O base $BASE_SHA: driver rc=1 (repro cases mismatch)" 1 "$rc"
    nc=$(note_count "$W/leg-base.json.err")
    if [ "$nc" = "3" ]; then
        PASSN=$((PASSN + 1))
        printf 'PASS: O base: 3 newcap NOTEs (type_of API absent — new capability, not reproducers)\n'
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: O base: expected 3 newcap NOTEs, got %s\n' "$nc"
    fi
    python3 - "$W/leg-base.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
repro = [c["case"] for c in cases if c["case"]["cls"] == "repro"]
boundary = [c["case"] for c in cases if c["case"]["cls"] == "boundary"]
bad = []
if len(repro) != 16:
    bad.append("repro count %d != 16" % len(repro))
if len(boundary) != 25:
    bad.append("boundary count %d != 25" % len(boundary))
for c in repro:
    if c["verdict"] != "FAIL":
        bad.append("%s: repro case PASSED at base — NOT a discriminating "
                   "reproducer" % c["id"])
for c in boundary:
    if c["verdict"] != "PASS":
        bad.append("%s: boundary case FAILED at base — fix changed "
                   "non-defect behaviour" % c["id"])
for b in bad:
    print("LEG-O-FAIL: %s" % b, file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "O base: 16 repro mismatch + 25 boundary preserve" 0 $?
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "T" ]; then
    # ADR 0020 rule 4 — mutation probe on a DISPOSABLE copy (the real
    # evaluator and permanent evidence are NEVER mutated): make
    # type_of() EVALUATE (assign handler) -> type analysis mutates env
    # and produces side effects. The state/separation cases must
    # DETECT it (F06-15/35/36 must FAIL).
    mkdir -p "$W/eval-tamper" || exit 2
    cp "$QUAL/evaluator.py" "$W/eval-tamper/evaluator.py" || exit 2
    python3 - "$W/eval-tamper/evaluator.py" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
anchor = ('        if e[1] not in env["statics"]:\n'
          '            raise Reject("type analysis: unknown static %r" '
          '% e[1])\n'
          '        return promote(ty(env["statics"][e[1]]["type"]))')
assert src.count(anchor) == 1, "tamper anchor not found exactly once"
mutant = anchor.replace(
    '        return promote(ty(env["statics"][e[1]]["type"]))',
    '        eval_expr(["assign", e[1], e[2]], env)  # TAMPER PROBE\n'
    '        return promote(ty(env["statics"][e[1]]["type"]))')
open(p, "w").write(src.replace(anchor, mutant))
PYEOF
    if [ $? != 0 ]; then
        echo "REG-M9F06: UNAVAILABLE (tamper injection failed)" >&2
        exit 3
    fi
    rc=$(run_driver "$W/eval-tamper" leg-tamper.json \
        --only F06-15,F06-35,F06-36)
    res "T tamper: driver rc=1 (mutation detected)" 1 "$rc"
    python3 - "$W/leg-tamper.json" <<'PYEOF'
import json, sys
cases = [json.loads(l) for l in open(sys.argv[1]) if l.strip()]
bad = []
if len(cases) != 3:
    bad.append("expected 3 tamper-probe cases, got %d" % len(cases))
for c in cases:
    cid = c["case"]["id"]
    if c["case"]["verdict"] != "FAIL":
        bad.append("%s: TAMPER SURVIVED (verdict %s)"
                   % (cid, c["case"]["verdict"]))
for b in bad:
    print("LEG-T-FAIL: %s" % b, file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
    res "T tamper: F06-15/35/36 all detect the type-analysis mutation" 0 $?
fi

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "M" ]; then
    # ADR 0020 rule 4 — QA PR-A planned mutations N3-N6 (N2 = leg T):
    # inject each into a DISPOSABLE copy (the real evaluator and the
    # permanent evidence are NEVER mutated); every mutation must be
    # DETECTED — driver rc=1 AND every expected detector case FAIL.
    python3 - "$QUAL" "$W" "$CORPUS600" "$DRIVER" > "$W/leg-mut.txt" \
        2>&1 <<'PYEOF'
import json, os, shutil, subprocess, sys

qual, w, corpus, driver = sys.argv[1:5]
MUTATIONS = [
    ("N3", "cond_common_type skips promotion",
     '    return usual_arith(t1, t2)               # promotions inside',
     '    # TAMPER N3: skip integer promotions — raw-type ladder\n'
     '    if t1.signed == t2.signed:\n'
     '        return t1 if t1.rank > t2.rank else t2\n'
     '    s, u = (t1, t2) if t1.signed else (t2, t1)\n'
     '    if u.rank >= s.rank:\n'
     '        return u\n'
     '    return unsigned_version(s)',
     ["F06-01", "F06-02", "F06-17", "F06-36"]),
    ("N3P", "promote-ONLY skip (raw ladder + represents_all_of fallback)",
     '    return usual_arith(t1, t2)               # promotions inside',
     '    # TAMPER N3P: skip promote() — raw-type ladder with fallback\n'
     '    if t1.name == t2.name:\n'
     '        return t1\n'
     '    if t1.signed == t2.signed:\n'
     '        return t1 if t1.rank > t2.rank else t2\n'
     '    s, u = (t1, t2) if t1.signed else (t2, t1)\n'
     '    if u.rank >= s.rank:\n'
     '        return u\n'
     '    if s.represents_all_of(u):\n'
     '        return s\n'
     '    return unsigned_version(s)',
     ["F06-39", "F06-40", "F06-41", "F06-42", "F06-43", "F06-44"]),
    ("N4", "selected type returned without to_common",
     '        return common, to_common(v, common)',
     '        return common, v  # TAMPER N4: no to_common',
     ["F06-03", "F06-12"]),
    ("N5", "unselected pure branch evaluated",
     '        chosen = e[2] if cv not in (0, None) else e[3]',
     '        chosen = e[2] if cv not in (0, None) else e[3]\n'
     '        unchosen = e[3] if cv not in (0, None) else e[2]\n'
     '        eval_expr(tuple(unchosen), env)  # TAMPER N5',
     ["F06-01", "F06-03", "F06-05", "F06-06", "F06-08", "F06-09",
      "F06-10", "F06-15", "F06-16", "F06-17", "F06-20", "F06-21",
      "F06-26", "F06-27"]),
    ("N6", "Reject swallowed on unsupported kind",
     '    raise Reject("type analysis: no rule for AST node kind %r — "\n'
     '                 "unsupported (fail-closed; extension: add a pure "\n'
     '                 "handler + self-test)" % (kind,))',
     '    return INT  # TAMPER N6: Reject swallowed',
     ["F06-37"]),
]

src = open(os.path.join(qual, "evaluator.py")).read()
rc_all = 0
for name, desc, anchor, mutant, detectors in MUTATIONS:
    n = src.count(anchor)
    if n != 1:
        print("MUT %s SURVIVED anchor found %d times (expected 1)"
              % (name, n))
        rc_all = 1
        continue
    d = os.path.join(w, "eval-mut-" + name)
    os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, "evaluator.py"), "w") as fh:
        fh.write(src.replace(anchor, mutant))
    r = subprocess.run(
        [sys.executable, driver, "--evaluator-dir", d,
         "--corpus600", corpus],
        capture_output=True, text=True,
        env={**os.environ, "PYTHONDONTWRITEBYTECODE": "1"})
    verdicts = {}
    for line in r.stdout.splitlines():
        c = json.loads(line)["case"]
        verdicts[c["id"]] = c["verdict"]
    ndet = sum(1 for i in detectors if verdicts.get(i) == "FAIL")
    ok = (r.returncode == 1 and ndet == len(detectors)
          and len(verdicts) == 44)
    print("MUT %s (%s): %s — driver rc=%d, %d/%d expected detectors FAIL"
          % (name, desc, "DETECTED" if ok else "SURVIVED",
             r.returncode, ndet, len(detectors)))
    if not ok:
        rc_all = 1
    shutil.rmtree(d)
sys.exit(rc_all)
PYEOF
    for m in N3 N3P N4 N5 N6; do
        line=$(grep "^MUT $m " "$W/leg-mut.txt" 2>/dev/null || true)
        case "$line" in
            "MUT $m "*DETECTED*)
                PASSN=$((PASSN + 1))
                printf 'PASS: M %s: %s\n' "$m" "$line" ;;
            *)
                FAILN=$((FAILN + 1))
                printf 'FAIL: M %s: %s\n' "$m" "${line:-no result line}" ;;
        esac
    done
    cat "$W/leg-mut.txt" >&2
fi

echo "REG-M9F06-CONDOP: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0
