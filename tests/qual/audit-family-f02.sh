#!/bin/sh
# FAMILY-AUDIT-F02 — M9-F02 (Fix-B) DYNAMIC family audit: EVERY
# qualification runner honours the SHARED execution contract
# (tests/qual/exec-validate.py via exec-validate-lib.sh).
#
# Phase-1's family audit was INSPECTION-level (residual risk #1 —
# "run-corpus600.sh / run-random.sh derive rc from status==COMPLETE;
# ... Phase 2 must fix those two and re-verify the family"). This
# script makes it DYNAMIC: each of the nine runners is executed with a
# BRK-injected DISPOSABLE fixture (source-level injection into a
# disposable tree copy; run-reducer/run-random via the disposable
# gen_random.py emitter patch) and MUST FAIL (rc=1) with the adapter
# recording BRK (CPU runners) / the frame absent (machine runner).
# A runner that passes a BRK-injected execution violates the contract.
#
# Runners audited (all nine):
#   run-qual.sh run-qual-eval.sh run-corpus.sh run-corpus600.sh
#   run-random.sh run-sweeps.sh run-optlevels.sh run-reducer.sh
#   run-machine.sh
#
# Evidence: $W (build/qual-regression/<stamp>-<pid>-fam-audit/):
#   per-runner logs ($W/<runner>-N.log), audit summary
#   ($W/audit-family-f02.txt). Run IDs are unique; destructive reuse
#   is refused.
# Exit: 0 = every AVAILABLE runner failed as intended (UNAVAILABLE
#       routes recorded honestly, never a pass), 1 = a runner honoured
#       the violation (passed a BRK run) or failed for the wrong
#       reason, 2 = usage, 3 = environment unavailable.
# Usage: audit-family-f02.sh
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
VENV="$ROOT/build/qual-venv/bin/python"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
BJJ="$ROOT/build/upstream/beebjit/beebjit"
ROM_BASIC="$ROOT/build/upstream/beebjit/roms/basic.rom"
ROM_DFS="$ROOT/build/upstream/beebjit/roms/DFS-0.9.rom"

[ -x "$VENV" ] && [ -x "$NM" ] || {
    echo "FAMILY-AUDIT: UNAVAILABLE (need build/qual-venv + build/toolchain)" >&2
    exit 3; }
"$VENV" -c 'import py65' 2>/dev/null || {
    echo "FAMILY-AUDIT: UNAVAILABLE (py65 not importable)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-fam-audit"
mkdir -p "$W/tree/build" || exit 2
git -C "$ROOT" ls-files -z | tar --null -T - -cf - | tar -x -C "$W/tree" || exit 2
ln -s "$ROOT/build/qual-venv" "$W/tree/build/qual-venv"
ln -s "$ROOT/build/toolchain" "$W/tree/build/toolchain"
ln -s "$ROOT/build/upstream" "$W/tree/build/upstream"
T="$W/tree"

PASSN=0; FAILN=0; UNAVAILN=0

# BRK at the TOP of main (before any output) — both fixture styles
inject_brk_top() {  # $1 fixture path
    python3 - "$1" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
for anchor in ("int main(void) {", "int main(void)\n{"):
    if src.count(anchor) == 1:
        src = src.replace(anchor, anchor + "\n"
            "    __asm__ volatile(\"brk\");"
            " /* FAMILY-AUDIT injection */", 1)
        break
else:
    sys.exit("no unique main anchor in " + p)
open(p, "w").write(src)
PYEOF
}
# patch the disposable gen_random.py emitter so EVERY generated fixture
# carries BRK at the top of main (runtime-generated fixtures: the
# run-reducer demo corpus + the run-random scale corpus). The exact
# marker text matters where a committed fixture is hash-compared — the
# audit injects BOTH sides identically (run-random uses scale mode:
# fresh generation only, no committed-fixture comparison).
patch_gen_random_brk() {  # $1 gen_random.py path
    python3 - "$1" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
line = '    out.append("int main(void) {")'
assert src.count(line) == 1, p
src = src.replace(line, line + "\n"
    '    out.append("    __asm__ volatile(\\"brk\\");'
    ' /* FAMILY-AUDIT injection */")')
open(p, "w").write(src)
PYEOF
}

# audit_ok <name> <rc> <log> <reason-grep> [build-dir] [adapter-file-glob]
# intended reason: rc=1 + the runner's FAIL verdict + (CPU runners) the
# adapter recorded BRK in the disposable build dir.
audit_ok() {
    name=$1; rc=$2; log=$3; reason=$4; bdir=${5:-}; glob=${6:-adapter.json}
    if [ "$rc" != 1 ]; then
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected 1 — a BRK-injected run must FAIL) — see %s\n' \
            "$name" "$rc" "$log"
        return
    fi
    if ! grep -q "$reason" "$log"; then
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=1 but verdict-grep "%s" missing) — see %s\n' \
            "$name" "$reason" "$log"
        return
    fi
    if [ -n "$bdir" ]; then
        nb=$(find "$bdir" -name "$glob" \
            -exec python3 -c \
            "import json,sys;print(json.load(open(sys.argv[1]))['status'])" {} \; \
            2>/dev/null | grep -c "^BRK" || true)
        if [ "$nb" -lt 1 ]; then
            FAILN=$((FAILN + 1))
            printf 'FAIL: %s (FAIL verdict but NO adapter recorded BRK — wrong reason) — see %s\n' \
                "$name" "$log"
            return
        fi
    fi
    PASSN=$((PASSN + 1))
    printf 'PASS: %s (BRK-injected run FAILed for the intended reason)\n' "$name"
}

# ---- 1. run-qual.sh (widths.c) ----
inject_brk_top "$T/tests/qual/fixtures/widths.c"
( cd "$T" && sh tests/qual/run-qual.sh \
    --ev "$W/ev-qual" --build "$W/build-qual" ) > "$W/run-qual-1.log" 2>&1
rc=$?
audit_ok "run-qual.sh" "$rc" "$W/run-qual-1.log" "QUAL VERDICT: FAIL" \
    "$W/build-qual"
cp "$ROOT/tests/qual/fixtures/widths.c" "$T/tests/qual/fixtures/widths.c"

# ---- 2. run-qual-eval.sh (corpus30.c) ----
inject_brk_top "$T/tests/qual/fixtures/corpus30.c"
( cd "$T" && sh tests/qual/run-qual-eval.sh \
    --ev "$W/ev-eval" --build "$W/build-eval" ) > "$W/run-qual-eval-2.log" 2>&1
rc=$?
audit_ok "run-qual-eval.sh" "$rc" "$W/run-qual-eval-2.log" "VERDICT: FAIL" \
    "$W/build-eval"
cp "$ROOT/tests/qual/fixtures/corpus30.c" "$T/tests/qual/fixtures/corpus30.c"

# ---- 3. run-corpus.sh (corpus150.c) ----
inject_brk_top "$T/tests/qual/fixtures/corpus150.c"
( cd "$T" && sh tests/qual/run-corpus.sh \
    --ev "$W/ev-corpus" --build "$W/build-corpus" ) > "$W/run-corpus-3.log" 2>&1
rc=$?
audit_ok "run-corpus.sh" "$rc" "$W/run-corpus-3.log" "VERDICT: FAIL" \
    "$W/build-corpus"
cp "$ROOT/tests/qual/fixtures/corpus150.c" "$T/tests/qual/fixtures/corpus150.c"

# ---- 4. run-corpus600.sh (corpus600-b2.c — intermediate batch) ----
inject_brk_top "$T/tests/qual/fixtures/corpus600-b2.c"
( cd "$T" && sh tests/qual/run-corpus600.sh \
    --ev "$W/ev-c600" --build "$W/build-c600" ) > "$W/run-corpus600-4.log" 2>&1
rc=$?
audit_ok "run-corpus600.sh" "$rc" "$W/run-corpus600-4.log" "VERDICT: FAIL" \
    "$W/build-c600"
cp "$ROOT/tests/qual/fixtures/corpus600-b2.c" "$T/tests/qual/fixtures/corpus600-b2.c"

# ---- 5. run-random.sh (scale mode; disposable gen_random emitter) ----
patch_gen_random_brk "$T/tests/qual/gen_random.py"
( cd "$T" && sh tests/qual/run-random.sh --count 20 --seed 777 \
    --ev "$W/ev-random" --build "$W/build-random" ) > "$W/run-random-5.log" 2>&1
rc=$?
audit_ok "run-random.sh" "$rc" "$W/run-random-5.log" "VERDICT: FAIL" \
    "$W/build-random"
cp "$ROOT/tests/qual/gen_random.py" "$T/tests/qual/gen_random.py"

# ---- 6. run-sweeps.sh (sweep-unary.c — unary stage runs first) ----
inject_brk_top "$T/tests/qual/fixtures/sweep-unary.c"
( cd "$T" && sh tests/qual/run-sweeps.sh \
    --ev "$W/ev-sweeps" --build "$W/build-sweeps" ) > "$W/run-sweeps-6.log" 2>&1
rc=$?
audit_ok "run-sweeps.sh" "$rc" "$W/run-sweeps-6.log" "SWEEPS VERDICT: FAIL" \
    "$W/build-sweeps" "unary.json"
cp "$ROOT/tests/qual/fixtures/sweep-unary.c" "$T/tests/qual/fixtures/sweep-unary.c"

# ---- 7. run-optlevels.sh (corpus150.c) ----
inject_brk_top "$T/tests/qual/fixtures/corpus150.c"
( cd "$T" && sh tests/qual/run-optlevels.sh \
    --ev "$W/ev-opt" --build "$W/build-opt" ) > "$W/run-optlevels-7.log" 2>&1
rc=$?
audit_ok "run-optlevels.sh" "$rc" "$W/run-optlevels-7.log" "OPTLEVELS VERDICT: FAIL" \
    "$W/build-opt"
cp "$ROOT/tests/qual/fixtures/corpus150.c" "$T/tests/qual/fixtures/corpus150.c"

# ---- 8. run-reducer.sh (demo corpus generated at runtime; emitter patch) ----
patch_gen_random_brk "$T/tests/qual/gen_random.py"
( cd "$T" && sh tests/qual/run-reducer.sh \
    --ev "$W/ev-reducer" --build "$W/build-reducer" ) > "$W/run-reducer-8.log" 2>&1
rc=$?
audit_ok "run-reducer.sh" "$rc" "$W/run-reducer-8.log" "REDUCER VERDICT: FAIL" \
    "$W/build-reducer" "*adapter.json"
cp "$ROOT/tests/qual/gen_random.py" "$T/tests/qual/gen_random.py"

# ---- 9. run-machine.sh (widths.c; level E — frame absent in capture) ----
if [ -x "$BJJ" ] && [ -s "$ROM_BASIC" ] && [ -s "$ROM_DFS" ]; then
    inject_brk_top "$T/tests/qual/fixtures/widths.c"
    ( cd "$T" && sh tests/qual/run-machine.sh "$W/ev-machine" ) \
        > "$W/run-machine-9.log" 2>&1
    rc=$?
    if [ "$rc" = 3 ]; then
        UNAVAILN=$((UNAVAILN + 1))
        printf 'UNAVAILABLE: run-machine.sh (emulator route refused mid-run) — recorded, never a pass — see %s\n' \
            "$W/run-machine-9.log"
    else
        audit_ok "run-machine.sh" "$rc" "$W/run-machine-9.log" "MACHINE VERDICT: FAIL"
    fi
    cp "$ROOT/tests/qual/fixtures/widths.c" "$T/tests/qual/fixtures/widths.c"
else
    UNAVAILN=$((UNAVAILN + 1))
    printf 'UNAVAILABLE: run-machine.sh (beebjit/ROMs missing: %s) — recorded, never a pass\n' \
        "$BJJ"
fi

{
    echo "FAMILY-AUDIT-F02 — dynamic family audit (M9-F02 Fix-B)"
    echo "workspace: $W"
    echo "runners: 9 — every runner executed with a BRK-injected disposable fixture"
    echo "cases $((PASSN + FAILN + UNAVAILN)): PASS $PASSN / FAIL $FAILN / UNAVAILABLE $UNAVAILN"
    echo "a PASS here means: the BRK-injected run FAILED for the intended reason"
    echo "(rc=1 + FAIL verdict + adapter recorded BRK / frame absent). UNAVAILABLE"
    echo "routes are recorded honestly and never count as passes."
} > "$W/audit-family-f02.txt"
cat "$W/audit-family-f02.txt"
[ "$FAILN" = 0 ] || exit 1
exit 0