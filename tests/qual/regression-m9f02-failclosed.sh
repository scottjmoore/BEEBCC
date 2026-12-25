#!/bin/sh
# REG-M9F02-FAILCLOSED — M9-F02 regression (HIGH, M9 corrective
# Phase 1): qualification runners must FAIL CLOSED on adapter
# crash/BRK/illegal-opcode — a correct frame does not excuse a
# crashed execution.
#
# Finding (audit M9-F02): run-optlevels.sh / run-sweeps.sh read only
# captured_hex from adapter-py65.py output and compare frames; the
# adapter's exit code and status field (BRK executed / ILLEGAL opcode /
# UNRECOGNISED call / VECTOR-FETCH / STEP-LIMIT) are never consulted.
# Audit repro: `__asm__ volatile("brk");` immediately after the final
# expected output char of corpus150.c — the adapter records BRK in all
# 12 configs (rc=2), the frame is complete, and the runner still
# returned OPTLEVELS VERDICT: PASS.
# Adapter family audit (Phase 1, recorded): run-corpus600.sh /
# run-random.sh derive rc from status==COMPLETE; run-reducer.sh uses
# `|| fail`; run-corpus.sh / run-qual.sh / run-qual-eval.sh fail closed
# via obs-eval.py / obs.py (adapter_ok requires rc==0 AND
# status==COMPLETE). NOT fail-closed: run-optlevels.sh, run-sweeps.sh
# (dynamic legs below). Phase 2 must fix those two and re-verify the
# family.
#
# First-principles expectation (plan §3.1: "a timeout after a process
# starts, crash, failed assertion, malformed trace or missing expected
# result is a failure"; §3.4: FAIL = "Wrong result, crashed run, ..."):
#   L1  corpus150 + BRK after final char -> run-optlevels.sh FAIL
#   L2  sweep-pairs + BRK after final char -> run-sweeps.sh FAIL
#   L3  correct sweep -> run-sweeps.sh PASS (positive control)
#   L4  correct corpus150 -> run-optlevels.sh PASS (positive control)
#   L5  adapter signal leg: illegal-opcode variant emits ILLEGAL
#       status (the signal the fixed runner must consume; runner-level
#       FAIL for illegal opcode/crash follows the same fix as BRK)
# Each negative leg also asserts the adapter actually recorded the
# declared failure status in the run (the FAIL cannot be blamed on a
# build error).
#
# Fails against c6a0dcf by design (L1/L2: verdict PASS there).
# Intended Phase-3 wiring: harness-integrity leg (NOT wired in Phase
# 1). Runtime ~15 min (four full runner matrices).
# Usage: regression-m9f02-failclosed.sh [L1|L2|L3|L4|L5]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
VENV="$ROOT/build/qual-venv/bin/python"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
ONLY="${1:-ALL}"

[ -x "$VENV" ] && [ -x "$NM" ] || {
    echo "REG-M9F02: UNAVAILABLE (need build/qual-venv + build/toolchain)" >&2
    exit 3; }
"$VENV" -c 'import py65' 2>/dev/null || {
    echo "REG-M9F02: UNAVAILABLE (py65 not importable)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f02"
mkdir -p "$W/tree/build" || exit 2
git -C "$ROOT" ls-files -z | tar --null -T - -cf - | tar -x -C "$W/tree" || exit 2
ln -s "$ROOT/build/qual-venv" "$W/tree/build/qual-venv"
ln -s "$ROOT/build/toolchain" "$W/tree/build/toolchain"
T="$W/tree"
C150="$T/tests/qual/fixtures/corpus150.c"
PAIRS="$T/tests/qual/fixtures/sweep-pairs.c"
cp "$C150" "$W/corpus150.clean.c"; cp "$PAIRS" "$W/sweep-pairs.clean.c"

inject_brk_c150() {
    python3 - "$C150" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
a = "    oswrch('!');\n    return 0;\n"
assert src.count(a) == 1
open(p, "w").write(src.replace(
    a, "    oswrch('!');\n"
       "    __asm__ volatile(\"brk\");"
       " /* REGRESSION M9-F02 corruption */\n    return 0;\n"))
PYEOF
}
inject_brk_pairs() {  # last occurrence = checksum-mode main end
    python3 - "$PAIRS" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
a = "    oswrch('!');\n    return 0;\n"
i = src.rindex(a)
open(p, "w").write(src[:i] + "    oswrch('!');\n"
    "    __asm__ volatile(\"brk\");"
    " /* REGRESSION M9-F02 corruption */\n    return 0;\n" + src[i + len(a):])
PYEOF
}
inject_illegal_pairs() {  # NMOS-illegal opcode $02 after final '!'
    python3 - "$PAIRS" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
a = "    oswrch('!');\n    return 0;\n"
i = src.rindex(a)
open(p, "w").write(src[:i] + "    oswrch('!');\n"
    "    __asm__ volatile(\".byte $02\");"
    " /* REGRESSION M9-F02 corruption */\n    return 0;\n" + src[i + len(a):])
PYEOF
}

PASSN=0; FAILN=0
res() { # res <name> <expect-rc> <actual-rc> <verdict-grep> <log>
    if [ "$2" = "$3" ] && grep -q "$4" "$5"; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s (rc=%s)\n' "$1" "$3"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected %s, verdict-grep "%s" missing) — see %s\n' \
            "$1" "$3" "$2" "$4" "$5"
    fi
}
adapter_statuses() { # adapter_statuses <build-dir> <status-prefix> [file-name]
    find "$1" -name "${3:-adapter.json}" -exec python3 -c \
        "import json,sys; print(json.load(open(sys.argv[1]))['status'])" {} \; \
        2>/dev/null | grep -c "^$2" || true
}

if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L1" ]; then
    inject_brk_c150
    ( cd "$T" && sh tests/qual/run-optlevels.sh \
        --ev "$W/ev-l1" --build "$W/build-l1" ) > "$W/optlevels-l1.log" 2>&1
    rc=$?
    res "L1 corpus150+BRK must fail run-optlevels.sh" 1 "$rc" \
        "OPTLEVELS VERDICT: FAIL" "$W/optlevels-l1.log"
    nb=$(adapter_statuses "$W/build-l1" "BRK executed")
    if [ "$nb" -ge 1 ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L1b adapter recorded BRK in %s config(s)\n' "$nb"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L1b adapter did not record BRK\n'
    fi
    cp "$W/corpus150.clean.c" "$C150"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L2" ]; then
    inject_brk_pairs
    ( cd "$T" && sh tests/qual/run-sweeps.sh \
        --ev "$W/ev-l2" --build "$W/build-l2" ) > "$W/sweeps-l2.log" 2>&1
    rc=$?
    res "L2 sweep-pairs+BRK must fail run-sweeps.sh" 1 "$rc" \
        "SWEEPS VERDICT: FAIL" "$W/sweeps-l2.log"
    nb=$(adapter_statuses "$W/build-l2" "BRK executed" "pairs.json")
    if [ "$nb" -ge 1 ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L2b adapter recorded BRK in %s config(s)\n' "$nb"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L2b adapter did not record BRK\n'
    fi
    cp "$W/sweep-pairs.clean.c" "$PAIRS"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L3" ]; then
    cp "$W/sweep-pairs.clean.c" "$PAIRS"
    ( cd "$T" && sh tests/qual/run-sweeps.sh \
        --ev "$W/ev-l3" --build "$W/build-l3" ) > "$W/sweeps-l3.log" 2>&1
    rc=$?
    res "L3 correct sweep must pass run-sweeps.sh" 0 "$rc" \
        "SWEEPS VERDICT: PASS" "$W/sweeps-l3.log"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L4" ]; then
    cp "$W/corpus150.clean.c" "$C150"
    ( cd "$T" && sh tests/qual/run-optlevels.sh \
        --ev "$W/ev-l4" --build "$W/build-l4" ) > "$W/optlevels-l4.log" 2>&1
    rc=$?
    res "L4 correct corpus150 must pass run-optlevels.sh" 0 "$rc" \
        "OPTLEVELS VERDICT: PASS" "$W/optlevels-l4.log"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L5" ]; then
    # adapter-signal leg: the adapter must emit the declared failure
    # statuses the fixed runners must consume (illegal opcode; BRK is
    # already proven by L1/L2b).
    inject_illegal_pairs
    ( cd "$T" && python3 driver/beebcc.py -mtarget=model-b -mmode=7 \
        -O0 -fno-lto tests/qual/fixtures/sweep-pairs.c \
        -o "$W/l5.bin" ) > "$W/l5-build.log" 2>&1
    am=$("$NM" "$W/l5.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    "$VENV" "$T/tests/qual/adapter-py65.py" --bin "$W/l5.bin" --load 0x1900 \
        --after-main "$am" --limit 110000000 > "$W/l5-adapter.json" 2>&1
    arc=$?
    st=$(python3 -c "import json;print(json.load(open('$W/l5-adapter.json'))['status'])" 2>/dev/null)
    if [ "$arc" = 2 ] && printf '%s' "$st" | grep -q "ILLEGAL opcode"; then
        PASSN=$((PASSN + 1)); printf 'PASS: L5 adapter emits ILLEGAL opcode status (rc=%s, %s)\n' "$arc" "$st"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L5 adapter illegal-opcode signal (rc=%s status=%s)\n' "$arc" "$st"
    fi
    cp "$W/sweep-pairs.clean.c" "$PAIRS"
fi

echo "REG-M9F02-FAILCLOSED: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0