#!/bin/sh
# BeebCC FP §13.1 Phase 1 — P2 differential runner (host oracle + on-target).
# P1 runner (run-p1-diff.sh) and pin stay untouched: P1 is the regression
# guard; P2 has its OWN model/pin/fixture (tests/host/fixtures/fp-delta2-*,
# tests/fp/fp-target2.c) and markers <<<FPDIFF2-BEGIN/END>>>.
#
#   I.   host leg: tests/host/fixtures/fp-delta2-model.c (gcc) must reproduce
#        the pinned oracle table tests/host/fixtures/fp-delta2.expected
#        byte-for-byte (the model IS the declared-delta specification in C).
#   II.  target leg: tests/fp/fp-target2.c built against build/fp/libfp.a
#        (user position), packaged (mkssd build + read-back), run on beebjit
#        (SERIAL; m0run.sh recorded; BAILING = ASLR startup bail -> FAILED
#        run kept per §9 + retry ONCE into a FRESH run dir). The captured
#        table (markers + KEY=VALUE lines, \r stripped) must cmp byte-exact
#        against the same expected table.
#
# Verdicts: PASS / FAIL / UNAVAILABLE (beebjit or DFS ROM missing — recorded,
# never counted as a pass). Evidence: build/fp-p2/diff-runs/<run-id>/.
set -u
LC_ALL=C
export LC_ALL
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
BJJ="$ROOT/build/upstream/beebjit"
DFSROM="$BJJ/roms/DFS-0.9.rom"
EV="$ROOT/build/fp-p2/diff-runs"
WORK="$ROOT/build/fp-p2/diff-work"
LIBFP="$ROOT/build/fp/libfp.a"
EXP="$ROOT/tests/host/fixtures/fp-delta2.expected"
TMO=90
CYC=60000000
mkdir -p "$EV" "$WORK" || exit 1
fail=0
unavail=0

note() { printf '%s\n' "$@"; }
chk() { if [ "$1" = 0 ]; then note "PASS: $2"; else note "FAIL: $2"; fail=1; fi; }

fresh_rid() {
    fr_base=$1; fr_rid=$fr_base; fr_n=1
    while [ -e "$EV/$fr_rid" ]; do
        fr_n=$((fr_n + 1)); fr_rid="$fr_base-$fr_n"
    done
    printf '%s\n' "$fr_rid"
}

note "# FP P2 differential — $(date -u +%FT%TZ)"
note "# host compiler: $(gcc --version 2>/dev/null | head -1)"

# ---- I. host oracle leg ----
note ""
note "== I. host delta-model vs pinned oracle table =="
if ! gcc -O0 -Wall -Wextra -I "$ROOT/tests/fp" \
        "$ROOT/tests/host/fixtures/fp-delta2-model.c" -o "$WORK/fpmodel2" \
        2> "$WORK/fpmodel2.err"; then
    note "FAIL I: host model compile"; sed 's/^/   /' "$WORK/fpmodel2.err"; fail=1
else
    "$WORK/fpmodel2" > "$WORK/model2.out" 2>&1
    if [ ! -s "$EXP" ]; then
        note "FAIL I: expected table missing/empty"; fail=1
    elif diff -u "$EXP" "$WORK/model2.out" > "$WORK/model2.diff" 2>&1; then
        chk 0 "host model reproduces fp-delta2.expected ($(wc -l < "$EXP") lines)"
    else
        note "FAIL I: model differs from pin:"; sed 's/^/   /' "$WORK/model2.diff" | head -20
        fail=1
    fi
fi

# ---- II. target leg ----
note ""
note "== II. on-target differential (beebjit; libfp.a at user position) =="
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE: beebjit not found at $BJJ/beebjit — on-target leg not performed (not a pass)"
    unavail=1
elif [ ! -s "$DFSROM" ]; then
    note "UNAVAILABLE: DFS ROM missing/empty at $DFSROM — on-target leg not performed (not a pass; §9 pre-launch path validation)"
    unavail=1
elif [ ! -f "$LIBFP" ]; then
    note "FAIL II: libfp.a missing — run tools/build-libfp.sh"; fail=1
else
    for leg in "-O0 -fno-lto" "-O2 -flto"; do
        set -- $leg
        legtag="$1$2"; legtag=$(printf '%s' "$1$2" | tr -d ' -')
        img="$WORK/fptarget2-$legtag.img"
        if ! "$CC" "$1" "$2" -I "$ROOT/lib/include" \
                "$ROOT/tests/fp/fp-target2.c" "$LIBFP" -o "$img" \
                2> "$WORK/fptarget2-$legtag.err"; then
            note "FAIL II ($legtag): target compile/link"
            sed 's/^/   /' "$WORK/fptarget2-$legtag.err" | head -5
            fail=1; continue
        fi
        ddir="$WORK/disc-$legtag"
        mkdir -p "$ddir"
        boot=$(printf '*BASIC\rMODE 7\r*RUN FPTGT')
        ssd="$ddir/FPTGT.ssd"
        if ! python3 "$ROOT/tools/mkssd.py" build -o "$ssd" -t "BEEBCC FP" \
                --boot "$boot" "FPTGT:0x1900:0x1900:$img" \
                > "$ddir/mkssd.txt" 2>&1 \
                || ! python3 "$ROOT/tools/mkssd.py" read "$ssd" >> "$ddir/mkssd.txt" 2>&1; then
            note "FAIL II ($legtag): mkssd build/read-back"; fail=1; continue
        fi
        rid=$(fresh_rid "bjj-fp2-$legtag")
        RUN_FINAL="$EV/$rid"
        M0RUN_EXPECTED="FP P2 differential table (byte-exact vs fp-delta2.expected)" \
            sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$TMO" "$BJJ" -- \
            ./beebjit -headless -terminal -autoboot -disc0 "$ssd" -cycles "$CYC"
        rc=$?
        if [ "$rc" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] \
                && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
            rid=$(fresh_rid "${rid}-retry")
            note "BAIL $rid: ASLR startup bail — FAILED run kept (§9); retry FRESH dir $rid"
            M0RUN_EXPECTED="FP P2 differential table (byte-exact vs fp-delta2.expected)" \
                sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$TMO" "$BJJ" -- \
            ./beebjit -headless -terminal -autoboot -disc0 "$ssd" -cycles "$CYC"
            rc=$?
        fi
        if [ "$rc" -ne 0 ]; then
            note "FAIL II ($legtag): beebjit exit $rc (§9: timeout/crash/missing fail the run)"
            fail=1; continue
        fi
        # capture: marker + table lines only; strip CR; compare byte-exact.
        # P2 tags contain digits (FIX3S, D3TS): [A-Z0-9]{2,5}.
        tr -d '\r' < "$EV/$rid/stdout.txt" 2>/dev/null |
            grep -aE '^(<<<FPDIFF2-(BEGIN|END)>>>|[A-Z0-9]{2,5} [0-9]{1,2}=[0-9A-F-]+$)' \
            > "$WORK/capture2-$legtag.txt"
        if cmp -s "$EXP" "$WORK/capture2-$legtag.txt"; then
            chk 0 "$legtag: target table byte-exact vs oracle (run $rid)"
        else
            note "FAIL II ($legtag): capture differs from oracle:"
            diff -u "$EXP" "$WORK/capture2-$legtag.txt" | head -20 | sed 's/^/   /'
            note "   (run $rid captured $(wc -l < "$WORK/capture2-$legtag.txt") table lines)"
            fail=1
        fi
    done
fi

note ""
if [ "$fail" -ne 0 ]; then
    note "== RESULT: FAILURES PRESENT =="
    exit 1
elif [ "$unavail" -ne 0 ]; then
    note "== RESULT: PARTIAL — UNAVAILABLE legs recorded (NOT passes) =="
    exit 3
else
    note "== RESULT: ALL PASS =="
    exit 0
fi