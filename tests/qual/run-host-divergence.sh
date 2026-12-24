#!/bin/sh
# BeebCC M9.2 — host-vs-target divergence demonstration (§2.3 increment 2).
#
# Runs the SAME expressions through the HOST C compiler (cc/gcc) and the
# independent target-width evaluator (tests/qual/evaluator.py), then
# classifies each case:
#   DIVERGENT   host value != target value
#   UB-TARGET  target undefined/implementation-defined (ledger class)
#              while host produces a value
#   AGREE      host value == target value (compatible subset)
#
# Purpose: demonstrate concretely WHERE a host C run is useful (the
# compatible subset: h6/h7 here) and where it is NOT (h1..h5 — host int
# width 32 diverges from target int width 16; plain-char signedness).
# Evidence level H (host run) — never conflated with CPU (level C) or
# machine (level E) results.
#
# Usage: run-host-divergence.sh [--out DIR]
# Env:   HOST_DIV_OUT (output dir), HOST_CC (host compiler, default cc)
# Exit:  0 = demonstration integrity holds (all classifications as
#        pre-declared), 1 = divergence from expectation, 2 = usage/env.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
FIXTURE="$ROOT/tests/qual/fixtures/host-divergence.c"
OUT="${HOST_DIV_OUT:-$ROOT/artifacts/qual-eval-hostdiv}"
CC="${HOST_CC:-cc}"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
OUT_RUN="$OUT/$RUN_ID"
mkdir -p "$OUT_RUN" || exit 2

[ -f "$FIXTURE" ] || { echo "run-host-divergence: fixture missing" >&2; exit 2; }
command -v "$CC" >/dev/null 2>&1 || { echo "run-host-divergence: UNAVAILABLE host compiler $CC" >&2; exit 3; }

"$CC" -std=c99 -O0 -o "$OUT_RUN/host-divergence" "$FIXTURE" > "$OUT_RUN/host-build.log" 2>&1 \
    || { echo "run-host-divergence: host build failed (see $OUT_RUN/host-build.log)" >&2; exit 1; }
"$OUT_RUN/host-divergence" > "$OUT_RUN/host-output.txt" 2>&1 || {
    echo "run-host-divergence: host run failed" >&2; exit 1; }

python3 - "$ROOT" "$OUT_RUN" <<'PYEOF'
import json
import os
import subprocess
import sys

root, out_run = sys.argv[1], sys.argv[2]
sys.path.insert(0, os.path.join(root, "tests", "qual"))
import evaluator

host = {}
for line in open(os.path.join(out_run, "host-output.txt")):
    parts = line.split()
    if len(parts) == 2:
        host[parts[0]] = parts[1]

env = evaluator.corpus_env(evaluator.load_corpus())
ev = lambda e: evaluator.eval_expr(tuple(e), env)

# (id, host expectation class, target AST or None for UB cases)
CASES = [
    ("h1", "DIVERGENT",
     ["bin", "+", ["cast", "uint16_t",
                   ["lit", 60000, "unsigned int"]],
      ["cast", "uint16_t", ["lit", 10000, "unsigned int"]]]),
    ("h2", "DIVERGENT",
     ["bin", "<", ["cast", "int16_t", ["lit", -1, "int"]],
      ["cast", "uint16_t", ["lit", 1, "unsigned int"]]]),
    ("h3", "DIVERGENT",
     ["bin", ">", ["cast", "char", ["lit", 200, "int"]],
      ["lit", 128, "int"]]),
    ("h4", "UB-TARGET", None),   # (int16_t)32767 + 1 — int16 overflow on target
    ("h5", "UB-TARGET", None),   # (uint8_t)255u * 255u — int16 overflow on target
    ("h6", "AGREE",
     ["bin", "/", ["un", "-", ["lit", 7, "int"]], ["lit", 3, "int"]]),
    ("h7", "AGREE",
     ["bin", ">>", ["cast", "uint16_t",
                    ["lit", 0xffff, "unsigned int"]], ["lit", 8, "int"]]),
]

expected_class = {c[0]: c[1] for c in CASES}
rows = []
bad = 0
for cid, want_cls, ast in CASES:
    hv = host.get(cid)
    if ast is None:
        tdesc = "UNDEFINED on target (ledger class)"
        tval = None
    else:
        t, v = ev(ast)
        tdesc = "%s %s" % (t.name, v)
        tval = v
    if tval is None:
        cls = "UB-TARGET"
    elif hv is not None and int(hv) == tval:
        cls = "AGREE"
    else:
        cls = "DIVERGENT"
    ok = cls == want_cls
    bad += 0 if ok else 1
    rows.append("%-3s host=%-8s target=%-28s class=%-10s expected=%-10s %s"
                % (cid, hv, tdesc, cls, want_cls, "OK" if ok else "MISMATCH"))

summary = "\n".join(rows)
print(summary)
print()
print("compatible-subset boundary: host C is useful ONLY where the host")
print("data model matches the target (h6: C99 division semantics; h7:")
print("value-equal despite a type-width difference). Everywhere the 32-bit")
print("host int / signed plain char diverges from the 16-bit target int /")
print("unsigned plain char (h1-h3) or the target result is undefined")
print("(h4/h5 — UB ledger class), the host run proves NOTHING about target")
print("behaviour (plan §5 M9.2: 'A host C run is useful only for the")
print("compatible subset').")
with open(os.path.join(out_run, "summary.txt"), "w") as fh:
    fh.write(summary + "\n")
    fh.write("HOST-DIV VERDICT: %s\n" % ("PASS" if not bad else "FAIL"))
print("HOST-DIV VERDICT: %s — %d/%d classifications as pre-declared"
      % ("PASS" if not bad else "FAIL", len(CASES) - bad, len(CASES)))
sys.exit(0 if not bad else 1)
PYEOF