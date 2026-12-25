#!/bin/sh
# REG-M9F02-FAILCLOSED — M9-F02 regression (HIGH, M9 corrective
# Phase 1; EXTENDED by Fix-B v1.0.28): qualification runners must FAIL
# CLOSED on adapter crash/BRK/illegal-opcode/step-limit — a correct
# frame does not excuse a crashed execution, and the SHARED execution
# contract (tests/qual/exec-validate.py) must consume EVERY declared
# failure class — not just BRK.
#
# Finding (audit M9-F02): run-optlevels.sh / run-sweeps.sh read only
# captured_hex from adapter-py65.py output and compare frames; the
# adapter's exit code and status field (BRK executed / ILLEGAL opcode /
# UNRECOGNISED call / VECTOR-FETCH / STEP-LIMIT) are never consulted.
# Audit repro: `__asm__ volatile("brk");` immediately after the final
# expected output char of corpus150.c — the adapter records BRK in all
# 12 configs (rc=2), the frame is complete, and the runner still
# returned OPTLEVELS VERDICT: PASS.
# Fix-A (v1.0.27) made run-sweeps.sh fail-closed; Fix-B (v1.0.28)
# closed run-optlevels.sh + the SHARED validator across every runner
# (exec-validate.py / exec-validate-lib.sh) + the dynamic family
# audit (audit-family-f02.sh).
#
# First-principles expectation (plan §3.1: "a timeout after a process
# starts, crash, failed assertion, malformed trace or missing expected
# result is a failure"; §3.4: FAIL = "Wrong result, crashed run, ..."):
#   L1  corpus150 + BRK after final char -> run-optlevels.sh FAIL
#   L2  sweep-pairs + BRK after final char -> run-sweeps.sh FAIL
#   L3  correct sweep -> run-sweeps.sh PASS (positive control)
#   L4  correct corpus150 -> run-optlevels.sh PASS (positive control)
#   L5  adapter signal leg: illegal-opcode variant emits ILLEGAL
#       status (the signal the fixed runner must consume)
#   L6  corpus150 + BRK BEFORE output -> run-optlevels.sh FAIL
#   L7  corpus150 + BRK MIDWAY through output -> run-optlevels.sh FAIL
#   L8  sweep-unary + illegal opcode (.byte $02) AFTER correct output
#       -> run-sweeps.sh FAIL (QA-devised; runner level — closes the
#       Phase-1 coverage gap: a fix consuming BRK but NOT ILLEGAL must
#       fail this leg)
#   L9  sweep-unary + infinite loop AFTER correct output -> STEP-LIMIT
#       -> run-sweeps.sh FAIL (QA-devised; runner level)
#   L10 evidence injection: adapter nonzero rc with apparently valid
#       JSON -> exec-validate.py ADAPTER-RC (rc captured immediately,
#       never reconstructed from JSON)
#   L11 evidence injection: adapter rc=0 with failure status
#       (STEP-LIMIT + COMPLETE frame = "correct output with
#       incomplete execution") -> STATUS-NOT-COMPLETE
#   L12 evidence injection: missing / truncated / malformed JSON ->
#       EVIDENCE-MISSING / EVIDENCE-MALFORMED / EVIDENCE-SCHEMA
#   L13 evidence injection: missing mandatory fields -> EVIDENCE-SCHEMA
#   L14 completion symbol ZERO occurrences (llvm-nm wrapper injection
#       in the disposable tree) -> run-optlevels.sh SYMBOL-AMBIGUITY FAIL
#   L15 completion symbol MULTIPLE occurrences (source-level injection:
#       static void __after_main — llvm-nm shows T + t) -> run-optlevels
#       .sh SYMBOL-AMBIGUITY FAIL
#   L16 failed INTERMEDIATE batch (corpus600-b2 BRK before output;
#       batches 1/3/4 valid) -> run-corpus600.sh FAIL (no silent
#       omission; owner contract item 12)
# Each negative leg also asserts the adapter actually recorded the
# declared failure status in the run (the FAIL cannot be blamed on a
# build error). Source-level injection uses DISPOSABLE tree copies;
# evidence-level injection (L10-L13) uses disposable evidence files —
# golden data is never modified.
#
# Fails against c6a0dcf by design (L1/L2: verdict PASS there).
# Intended Phase-3 wiring: harness-integrity leg (NOT wired in Phase
# 1). Runtime ~15 min (four full runner matrices + the Fix-B legs).
# Usage: regression-m9f02-failclosed.sh [L1..L16|ALL]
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
UNARY="$T/tests/qual/fixtures/sweep-unary.c"
cp "$C150" "$W/corpus150.clean.c"; cp "$PAIRS" "$W/sweep-pairs.clean.c"
cp "$UNARY" "$W/sweep-unary.clean.c"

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
# BRK at the TOP of main (before any output) — both fixture styles
inject_brk_top() {  # $1 fixture path
    python3 - "$1" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
for anchor in ("int main(void) {", "int main(void)\n{"):
    if src.count(anchor) == 1:
        src = src.replace(anchor, anchor + "\n"
            "    __asm__ volatile(\"brk\");"
            " /* REGRESSION M9-F02 corruption */", 1)
        break
else:
    sys.exit("no unique main anchor in " + p)
open(p, "w").write(src)
PYEOF
}
inject_brk_mid_c150() {  # BRK after the FIRST case output (R1)
    python3 - "$C150" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
a = "    /* R1 */\n    emit_n((uint64_t)(uint16_t)((uint16_t)(va + vb)), 2);\n"
assert src.count(a) == 1
open(p, "w").write(src.replace(
    a, a + "    __asm__ volatile(\"brk\");"
           " /* REGRESSION M9-F02 corruption */\n"))
PYEOF
}
inject_illegal_unary() {  # NMOS-illegal opcode $02 after final '!'
    python3 - "$UNARY" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
a = "    oswrch('!');\n    return 0;\n"
i = src.rindex(a)
open(p, "w").write(src[:i] + "    oswrch('!');\n"
    "    __asm__ volatile(\".byte $02\");"
    " /* REGRESSION M9-F02 corruption */\n    return 0;\n" + src[i + len(a):])
PYEOF
}
inject_loop_unary() {  # infinite loop after final '!' -> STEP-LIMIT
    python3 - "$UNARY" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
a = "    oswrch('!');\n    return 0;\n"
i = src.rindex(a)
open(p, "w").write(src[:i] + "    oswrch('!');\n"
    "    { volatile unsigned lv = 1u; while (lv) { } }"
    " /* REGRESSION M9-F02 corruption */\n    return 0;\n" + src[i + len(a):])
PYEOF
}
inject_dup_after_main_c150() {  # second __after_main (local static)
    python3 - "$C150" <<'PYEOF'
import sys
p = sys.argv[1]; src = open(p).read()
anchor = "int main(void) {"
assert src.count(anchor) == 1
src = src.replace(
    "static volatile uint16_t va",
    "static void __after_main(void) { } /* REGRESSION M9-F02 corruption */\n"
    "static volatile uint16_t va", 1)
src = src.replace(anchor, anchor + "\n"
    "    __after_main(); /* REGRESSION M9-F02 corruption */", 1)
open(p, "w").write(src)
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
# validator-level negative control: <name> <expect-diag> <args...>
vres() { # vres <name> <expect-diag> -- args for exec-validate.py
    local_name=$1; shift
    expect=$1; shift
    [ "$1" = "--" ] && shift
    python3 "$T/tests/qual/exec-validate.py" "$@" \
        > "$W/vres-$local_name.log" 2>&1
    vrc=$?
    if [ $vrc -eq 1 ] && grep -q "$expect" "$W/vres-$local_name.log"; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s (%s)\n' "$local_name" "$expect"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s (rc=%s expected diag "%s") — see %s\n' \
            "$local_name" "$vrc" "$expect" "$W/vres-$local_name.log"
    fi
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
# ---- Fix-B extension: owner negative-control matrix --------------------------
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L6" ]; then
    inject_brk_top "$C150"   # BRK before ANY output
    ( cd "$T" && sh tests/qual/run-optlevels.sh \
        --ev "$W/ev-l6" --build "$W/build-l6" ) > "$W/optlevels-l6.log" 2>&1
    rc=$?
    res "L6 corpus150+BRK-before-output must fail run-optlevels.sh" 1 "$rc" \
        "OPTLEVELS VERDICT: FAIL" "$W/optlevels-l6.log"
    nb=$(adapter_statuses "$W/build-l6" "BRK executed")
    if [ "$nb" -ge 1 ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L6b adapter recorded BRK in %s config(s)\n' "$nb"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L6b adapter did not record BRK\n'
    fi
    cp "$W/corpus150.clean.c" "$C150"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L7" ]; then
    inject_brk_mid_c150   # BRK midway through output
    ( cd "$T" && sh tests/qual/run-optlevels.sh \
        --ev "$W/ev-l7" --build "$W/build-l7" ) > "$W/optlevels-l7.log" 2>&1
    rc=$?
    res "L7 corpus150+BRK-midway must fail run-optlevels.sh" 1 "$rc" \
        "OPTLEVELS VERDICT: FAIL" "$W/optlevels-l7.log"
    nb=$(adapter_statuses "$W/build-l7" "BRK executed")
    if [ "$nb" -ge 1 ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L7b adapter recorded BRK in %s config(s)\n' "$nb"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L7b adapter did not record BRK\n'
    fi
    cp "$W/corpus150.clean.c" "$C150"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L8" ]; then
    # QA-devised RUNNER-level illegal opcode: .byte $02 AFTER the correct
    # output — a fix consuming BRK but NOT ILLEGAL would pass this leg.
    inject_illegal_unary
    ( cd "$T" && sh tests/qual/run-sweeps.sh \
        --ev "$W/ev-l8" --build "$W/build-l8" ) > "$W/sweeps-l8.log" 2>&1
    rc=$?
    res "L8 sweep-unary+illegal-opcode must fail run-sweeps.sh" 1 "$rc" \
        "SWEEPS VERDICT: FAIL" "$W/sweeps-l8.log"
    nb=$(adapter_statuses "$W/build-l8" "ILLEGAL opcode" "unary.json")
    if [ "$nb" -ge 1 ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L8b adapter recorded ILLEGAL opcode in %s config(s)\n' "$nb"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L8b adapter did not record ILLEGAL opcode\n'
    fi
    cp "$W/sweep-unary.clean.c" "$UNARY"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L9" ]; then
    # QA-devised RUNNER-level step-limit: infinite loop AFTER the correct
    # output -> STEP-LIMIT exhausted -> the runner must FAIL.
    inject_loop_unary
    ( cd "$T" && sh tests/qual/run-sweeps.sh \
        --ev "$W/ev-l9" --build "$W/build-l9" ) > "$W/sweeps-l9.log" 2>&1
    rc=$?
    res "L9 sweep-unary+infinite-loop must fail run-sweeps.sh (STEP-LIMIT)" 1 "$rc" \
        "SWEEPS VERDICT: FAIL" "$W/sweeps-l9.log"
    nb=$(adapter_statuses "$W/build-l9" "STEP-LIMIT" "unary.json")
    if [ "$nb" -ge 1 ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L9b adapter recorded STEP-LIMIT in %s config(s)\n' "$nb"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L9b adapter did not record STEP-LIMIT\n'
    fi
    cp "$W/sweep-unary.clean.c" "$UNARY"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L10" ]; then
    # evidence injection: adapter NONZERO rc with apparently valid JSON
    printf '{"status":"COMPLETE","captured_hex":"45313221","steps":1,"cycles":1}\n' \
        > "$W/ev-inj.json"
    vres "L10 nonzero-rc-valid-JSON" "EXEC-DIAG: ADAPTER-RC" \
        -- --rc 1 --adapter-json "$W/ev-inj.json" --expected-len 4
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L11" ]; then
    # evidence injection: rc=0 with failure status — correct output with
    # INCOMPLETE execution (STEP-LIMIT status + complete frame)
    printf '{"status":"STEP-LIMIT exhausted (50) — completion missing","captured_hex":"45313221","steps":50,"cycles":50}\n' \
        > "$W/ev-inj2.json"
    vres "L11 rc0-failure-status" "EXEC-DIAG: STATUS-NOT-COMPLETE" \
        -- --rc 0 --adapter-json "$W/ev-inj2.json" --expected-len 4
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L12" ]; then
    vres "L12a missing-evidence" "EXEC-DIAG: EVIDENCE-MISSING" \
        -- --rc 0 --adapter-json "$W/does-not-exist.json"
    printf '{"status": "COMPLETE", "captur' > "$W/ev-inj3.json"
    vres "L12b truncated-JSON" "EXEC-DIAG: EVIDENCE-MALFORMED" \
        -- --rc 0 --adapter-json "$W/ev-inj3.json"
    printf '[1,2,3]\n' > "$W/ev-inj4.json"
    vres "L12c malformed-JSON" "EXEC-DIAG: EVIDENCE-SCHEMA" \
        -- --rc 0 --adapter-json "$W/ev-inj4.json"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L13" ]; then
    printf '{"status":"COMPLETE"}\n' > "$W/ev-inj5.json"
    vres "L13a missing-captured_hex" "EXEC-DIAG: EVIDENCE-SCHEMA" \
        -- --rc 0 --adapter-json "$W/ev-inj5.json"
    printf '{"captured_hex":"4521"}\n' > "$W/ev-inj6.json"
    vres "L13b missing-status" "EXEC-DIAG: EVIDENCE-SCHEMA" \
        -- --rc 0 --adapter-json "$W/ev-inj6.json"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L14" ]; then
    # completion symbol ZERO: llvm-nm wrapper hides __after_main lines
    # (disposable tree; toolchain symlink swapped for this leg only).
    # Layout mirrors the real tree: toolchain/llvm-mos/{bin,lib,...} —
    # bin/llvm-nm is the wrapper, everything else symlinks to the real
    # toolchain.
    FAKE="$W/faketoolchain"
    mkdir -p "$FAKE/llvm-mos/bin" || exit 2
    for e in "$ROOT/build/toolchain/llvm-mos/"*; do
        b=$(basename "$e"); [ "$b" = "bin" ] && continue
        ln -s "$e" "$FAKE/llvm-mos/$b"
    done
    for e in "$ROOT/build/toolchain/llvm-mos/bin/"*; do
        b=$(basename "$e"); [ "$b" = "llvm-nm" ] && continue
        ln -s "$e" "$FAKE/llvm-mos/bin/$b"
    done
    {
        echo '#!/bin/sh'
        echo "# REGRESSION M9-F02 injection: hide __after_main (zero-occurrence test)"
        echo "\"$NM\" \"\$@\" | grep -v '__after_main' || true"
    } > "$FAKE/llvm-mos/bin/llvm-nm"
    chmod +x "$FAKE/llvm-mos/bin/llvm-nm"
    rm "$T/build/toolchain"
    ln -s "$FAKE" "$T/build/toolchain"
    ( cd "$T" && sh tests/qual/run-optlevels.sh \
        --ev "$W/ev-l14" --build "$W/build-l14" ) > "$W/optlevels-l14.log" 2>&1
    rc=$?
    rm "$T/build/toolchain"
    ln -s "$ROOT/build/toolchain" "$T/build/toolchain"
    res "L14 zero-__after_main must fail run-optlevels.sh" 1 "$rc" \
        "OPTLEVELS VERDICT: FAIL" "$W/optlevels-l14.log"
    if grep -rq "FAIL __after_main x0" "$W/ev-l14" 2>/dev/null; then
        PASSN=$((PASSN + 1)); printf 'PASS: L14b SYMBOL-AMBIGUITY x0 recorded\n'
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L14b SYMBOL-AMBIGUITY x0 not recorded\n'
    fi
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L15" ]; then
    # completion symbol MULTIPLE: source-level injection (static void
    # __after_main — llvm-nm shows the global T and the local t)
    inject_dup_after_main_c150
    ( cd "$T" && sh tests/qual/run-optlevels.sh \
        --ev "$W/ev-l15" --build "$W/build-l15" ) > "$W/optlevels-l15.log" 2>&1
    rc=$?
    res "L15 multiple-__after_main must fail run-optlevels.sh" 1 "$rc" \
        "OPTLEVELS VERDICT: FAIL" "$W/optlevels-l15.log"
    if grep -rq "FAIL __after_main x2" "$W/ev-l15" 2>/dev/null; then
        PASSN=$((PASSN + 1)); printf 'PASS: L15b SYMBOL-AMBIGUITY x2 recorded\n'
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L15b SYMBOL-AMBIGUITY x2 not recorded\n'
    fi
    cp "$W/corpus150.clean.c" "$C150"
fi
if [ "$ONLY" = "ALL" ] || [ "$ONLY" = "L16" ]; then
    # failed INTERMEDIATE batch with valid remaining batches: BRK at the
    # top of main of corpus600-b2.c (batches 1/3/4 stay valid)
    cp "$T/tests/qual/fixtures/corpus600-b2.c" "$W/corpus600-b2.clean.c"
    inject_brk_top "$T/tests/qual/fixtures/corpus600-b2.c"
    ( cd "$T" && sh tests/qual/run-corpus600.sh \
        --ev "$W/ev-l16" --build "$W/build-l16" ) > "$W/corpus600-l16.log" 2>&1
    rc=$?
    res "L16 failed-intermediate-batch must fail run-corpus600.sh" 1 "$rc" \
        "QUAL-CORPUS600 VERDICT: FAIL" "$W/corpus600-l16.log"
    # batch-2 = 6 configs BRK; batches 1/3/4 = 18 COMPLETE (per config)
    # (paths carry the runner's unique RUN_ID level — find from the base)
    n2=$(find "$W/build-l16" -path "*/corpus600/*/batch-2/adapter.json" \
        -exec python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['status'])" {} \; \
        2>/dev/null | grep -c "^BRK" || true)
    b2=$(find "$W/build-l16" -path "*/corpus600/*/batch-2/adapter.json" | wc -l | tr -d ' ')
    n134=$(find "$W/build-l16" \( -path "*/corpus600/*/batch-1/adapter.json" -o -path "*/corpus600/*/batch-3/adapter.json" -o -path "*/corpus600/*/batch-4/adapter.json" \) \
        -exec python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['status'])" {} \; \
        2>/dev/null | grep -c "^COMPLETE" || true)
    if [ "$b2" = "6" ] && [ "$n2" = "6" ] && [ "$n134" = "18" ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: L16b batch-2 BRK x%s, batches 1/3/4 COMPLETE x%s (intermediate failed, remainder valid)\n' "$n2" "$n134"
    else
        FAILN=$((FAILN + 1)); printf 'FAIL: L16c batch pattern unexpected (b2=%s brk2=%s rest=%s)\n' "$b2" "$n2" "$n134"
    fi
    cp "$W/corpus600-b2.clean.c" "$T/tests/qual/fixtures/corpus600-b2.c"
fi

echo "REG-M9F02-FAILCLOSED: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0