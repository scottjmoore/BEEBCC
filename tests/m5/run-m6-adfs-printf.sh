#!/bin/sh
# tests/m5/run-m6-adfs-printf.sh — M6-era regression: master128 printf
# specifier emission on two-stage ADFS (owner-probe root cause, 2026-12-18).
#
# Bug class: mkadfs wrote file data as one contiguous container slice; the
# .adl container is track-major/sides-alternating while ADFS logical sector
# numbering is side-major, so a file straddling the 16-sector track boundary
# had its tail written into the track-0 upper-head gap — the guest ADFS read
# zeros (no error) and executed a corrupted image. printf programs (~4.8 KB,
# 19 sectors) always straddle; small programs (<= 8 sectors from sector 8)
# never did — which is why M2-era printf PASSes (model-b DFS) and the M5-5
# 8-sector demo never exposed it.
#
# Legs:
#   A. host straddle round-trip (tests/m5/adfs/straddle-roundtrip.py) —
#      independent guest-mapping oracle; no emulator. FAILS on the pre-fix
#      builder (verified 2026-12-18: first mismatch logical sector 16).
#   B. beebjit two-stage ADFS (owner recipe): adfs-printf.c -> master128
#      .adl -> *FADFS/*MOUNT 1/*RUN PCT -> streamcheck token
#      "PCT-START 42-OK-END". Pre-fix: token absent (payload tail zeroed).
#
# §9 discipline: timeout/crash/missing output FAIL the run; UNAVAILABLE is
# never a pass; the failing pre-fix case is preserved (leg A reverts nothing
# in-tree — the oracle mapping is re-implemented independently).
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DRIVER="$ROOT/driver/beebcc.py"
BJJ="$ROOT/build/upstream/beebjit"
MKSSD="$ROOT/tools/mkssd.py"
STREAMCHECK="$ROOT/tools/streamcheck.py"
MANIFEST="$ROOT/targets/master128/manifest.txt"
# M6-E00: payload base from the manifest (owner directive 2026-12-18: &E00)
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST" | head -1)
CYCLES=20000000
RUN=/tmp/opencode/beebcc-check/m6-adfs-printf-$(date -u +%Y%m%dT%H%M%SZ)
mkdir -p "$RUN"
SUM="$RUN/summary.txt"
pass=0; fail=0; unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass_() { note "PASS $*"; pass=$((pass + 1)); }
badl()  { note "FAIL $*"; fail=$((fail + 1)); }
unav()  { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }
bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }

note "== M6-era ADFS printf regression — $(date -u +%Y-%m-%dT%H:%M:%SZ) =="
note "RUN: $RUN"

# ---- A. host straddle round-trip ------------------------------------------------
note "== A. host straddle round-trip (independent guest-mapping oracle) =="
if python3 "$ROOT/tests/m5/adfs/straddle-roundtrip.py" \
        > "$RUN/straddle.txt" 2>&1; then
    pass_ "A: straddle round-trip OK (guest-mapping oracle, pre-fix FAIL case preserved)"
else
    badl "A: straddle round-trip FAILED — see $RUN/straddle.txt"
    sed 's/^/   /' "$RUN/straddle.txt" >> "$SUM"
fi

# ---- B. beebjit two-stage ADFS run ------------------------------------------------
note "== B. beebjit two-stage ADFS: master128 .adl + printf payload =="
if [ ! -x "$BJJ/beebjit" ]; then
    unav "B: beebjit not found at build/upstream/beebjit — run not performed (not a pass)"
else
    b_disc_ok=1   # §9 pre-launch path validation: payload + bootstrap disc gates
    if bc -mtarget=master128 -O2 "$ROOT/tests/m5/adfs-printf.c" \
            -o "$RUN/pct.adl" > "$RUN/build.txt" 2>&1 \
            && [ -s "$RUN/pct.adl" ]; then
        note "   build OK: $RUN/pct.adl"
    else
        badl "B: driver build failed/empty — see $RUN/build.txt"; b_disc_ok=0
    fi
    # straddle precondition: payload must cross the 16-sector track boundary
    # (!Boot 1 sector at 7 -> payload starts 8; >= 9 sectors reaches 16).
    nsect=$(python3 -c "import json;print(json.load(open('$RUN/pct.meta.json'))['files'][0]['sectors'])" 2>/dev/null)
    if [ -n "${nsect:-}" ] && [ "$nsect" -ge 9 ]; then
        note "   payload $nsect sectors (straddles track boundary: yes)"
    else
        badl "B: payload sector count $nsect < 9 — fixture does NOT exercise the straddle (FAIL, not PASS)"
    fi
    # bootstrap disc (m55 recipe): !Boot = *FX2,1 + *FX3,5 (RS423 stdio)
    BOOT_SSD="$RUN/boot.ssd"
    printf 'dummy\n' > "$RUN/boot-dummy.img"
    if ! python3 "$MKSSD" build -o "$BOOT_SSD" -t "M6PCTBOOT" \
            --boot "$(printf '*FX2,1\r*FX3,5\r')" \
            "X:$M128LOAD:$M128LOAD:$RUN/boot-dummy.img" > "$RUN/mkssd.txt" 2>&1 \
            || [ ! -s "$BOOT_SSD" ]; then
        badl "B: bootstrap disc build failed/empty — see $RUN/mkssd.txt"; b_disc_ok=0
    fi
    if [ "$b_disc_ok" = 1 ]; then
    BJJ_OUT="$RUN/bjj"
    # 2026-12-20 hygiene fix (guard-audit report): the old form was
    # M0RUN_EXPECTED="..." \ + BRC=0 — a bare assignment pair (never
    # exported), so m0run never saw the expected-marker record.
    export M0RUN_EXPECTED="PCT-START 42-OK-END appears in the guest stream (printf %d/%s emission on master128 two-stage ADFS)"
    BRC=0
    sh "$ROOT/tools/m0run.sh" "$BJJ_OUT" 300 "$BJJ" -- \
        sh -c "printf '*FADFS\r*MOUNT 1\r*RUN PCT\r' | timeout 60 setarch x86_64 -R ./beebjit -master -fast -accurate -opt bbc:cycles-per-run=4000 -headless -terminal -autoboot -writeable -mutable -disc0 '$BOOT_SSD' -disc1 '$RUN/pct.adl' -cycles $CYCLES" \
        > "$RUN/bjj-rc.txt" 2>&1 || BRC=$?
    note "   beebjit run RC=$BRC (§9: timeout/crash/missing fails the run)"
    if [ "$BRC" -ne 0 ]; then
        badl "B: beebjit run failed (RC=$BRC)"
    elif grep -aq "PCT-START 42-OK-END" "$BJJ_OUT/stdout.txt" 2>/dev/null; then
        pass_ "B: token 'PCT-START 42-OK-END' present — printf %d/%s emit on master128 ADFS"
    else
        badl "B: token ABSENT (pre-fix signature: payload tail zeroed, no emission)"
        tail -c 200 "$BJJ_OUT/stdout.txt" 2>/dev/null | xxd | tail -4 >> "$SUM"
    fi
    else
        badl "B: launch skipped — missing/empty payload/bootstrap disc (§9 pre-launch path validation; not a pass)"
    fi
fi

note "VERDICT: PASS=$pass FAIL=$fail UNAVAILABLE=$unavail"
[ "$fail" -gt 0 ] && exit 1
[ "$unavail" -gt 0 ] && exit 3
exit 0
