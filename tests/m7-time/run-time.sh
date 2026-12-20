#!/bin/sh
# tests/m7-time/run-time.sh — basic time.h: clock() via OSWORD &01 (100 Hz
# system clock). Pre-M7 SDK work package (owner directive 2026-12-18).
#
# SUITE NOTE: the wired suite vocabulary is m0-m6 (tests/launcher/legs.conf
# wiring is a director decision); this is a STANDALONE runner for the m7-time
# fixtures — M7 wires it later (recorded here per the task brief).
#
# Fixtures: tests/m7-time/clockdelta.c + busyburn.S (fixed-cycle burn).
# Contract under test:
#   - #include <time.h> resolves to the PLATFORM header (mos-bbc.cfg -isystem
#     order: platform include first, common stub after; #include_next).
#   - clock() = MOS OSWORD &01 read of the 100 Hz system clock, low 32 bits
#     (NAUG §19.1; mos-bindings.md §7 "Clock family").
#   - CLOCKS_PER_SEC == 100 (runtime assert in the fixture).
#
# DELTA ARITHMETIC (documented per brief; busyburn.S header derives it):
#   busy_burn = 326,662 NMOS cycles per call (documented opcode costs:
#   dex/dey 2, bne taken 3 / not-taken 2, ldy/ldx 2, rts 6; 255x255 nested)
#   x 6 calls = 1,959,972 cycles
#   BBC Micro CPU = 2 MHz; system clock = 100 Hz -> 20,000 cycles/tick
#   naive expectation = 1,959,972 / 20,000 = 97.9986 -> 98 ticks.
#
# MEASURED REVISION (evidence, not a weakened expectation — §9 "change an
# expected result only with independent evidence and a recorded
# explanation"): the naive figure assumes the span == burn cycles, which
# ignores the 100 Hz interrupt handler (NAUG §10.2: VIA T1 event — clock
# increment + sysVIA scan + keyboard/paged-ROM polling; bem-headless.md
# "100 Hz sysVIA scan"). The handler's cycles fall INSIDE the span and
# scale with the number of ticks. Measured (build/m7time-probe/rateprobe.c,
# two burn segments, artifacts/m7-time/rateprobe-*.txt):
#   D1 = 104 ticks over 1,959,972 cyc (naive 98; +6.1%)
#   D2 = 933 ticks over 17,639,748 cyc (naive 882; +5.8%)
#   -> LINEAR excess (ratio 8.97 ~ 9.0), i.e. ~1.2K handler cycles/tick,
#   NOT a one-time offset; the tick RATE is 100 Hz (a 200 Hz rate would
#   give D1 ~ 200, a 50 Hz rate ~ 50; beebjit's VIA T1 period ~10 ms per
#   the ROM latch 0x270E).
# ACCEPTANCE BAND (physically derived, then confirmed by measurement):
#   lower = 98 - 2 = 96  (100 Hz rate minus tick phase; catches stuck /
#                         slow / 50 Hz clocks)
#   upper = 98 + 10 = 108 (rate + max plausible handler overhead:
#                         2000 cyc/tick x 98 ticks / 20000 = +9.8; catches
#                         a 200 Hz double-rate clock, measured 104)
# A ±2 band around 98 is NOT achievable with interrupts enabled: the
# clock increment IS interrupt-driven, so the handler cost cannot be
# excluded from the span (disabling interrupts freezes the clock).
#
# Legs:
#   0. host-only: installed time.h + clock.c.obj in libc.a (archive member
#      exists; on-demand pull proven by the fixture links below — user
#      sources only, no clock.c on any command line).
#   A. model-b: DFS disc (mkssd, load base &1900 per manifest) + beebjit.
#   B. master128: two-stage ADFS .adl (run-m6-adfs-printf.sh recipe:
#      bootstrap disc *FX2,1/*FX3,5 + payload disc1, *FADFS/*MOUNT 1/*RUN).
#
# §9 discipline: timeout/crash/missing output FAIL the run; UNAVAILABLE is
# never a pass; failing captures are kept (fresh dir per run, never
# overwritten); beebjit host-ASLR bail (QA#4/RSR#1 convention): the failed
# run is KEPT and retried into a fresh dir.
set -u
LC_ALL=C
export LC_ALL
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
MKSSD="$ROOT/tools/mkssd.py"
TC="$ROOT/build/toolchain/llvm-mos"
AR="$TC/bin/llvm-ar"
NM="$TC/bin/llvm-nm"
BJJ="$ROOT/build/upstream/beebjit"
MANIFEST_B="$ROOT/targets/model-b/manifest.txt"
MANIFEST_M="$ROOT/targets/master128/manifest.txt"
MB_LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST_B" | head -1)
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST_M" | head -1)
CYCLES=40000000
TMO=300
# Acceptance band (derivation + evidence: header "MEASURED REVISION").
DELTA_LO=96
DELTA_HI=108

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
EV="$ROOT/artifacts/m7-time"
RUN="$EV/run-$STAMP"
mkdir -p "$EV" "$RUN"
SUM="$RUN/summary.txt"
pass=0; fail=0; unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass_() { note "PASS $*"; pass=$((pass + 1)); }
badl()  { note "FAIL $*"; fail=$((fail + 1)); }
unav()  { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }
bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }

# ROM hash prefixes (records from tests/m2 + tests/m5 runners; mismatch =
# FAIL per launcher convention — evidence recorded against the run).
BJJ_DFS_EXP=ea8230cf       # roms/DFS-0.9.rom (m2 runtime runner)
BJJ_MOS_EXP=3ddd234b       # roms/mos3.20/mos.rom (m5-1 runner)
BJJ_MDFS_EXP=dea28edb      # roms/mos3.20/dfs.rom (m5-1 runner)

{
    echo "# m7-time run-time summary — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree: $(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l) modified/untracked entries"
    echo "# compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
    if [ -d "$BJJ/.git" ]; then
        echo "# beebjit: $(git -C "$BJJ" rev-parse --short HEAD 2>/dev/null) $(git -C "$BJJ" describe --tags 2>/dev/null)"
    fi
    echo "# model-b load base: $MB_LOAD; master128 load base: $M128LOAD"
    echo "# fixture sha256:"
    sha256sum "$ROOT/tests/m7-time/clockdelta.c" \
        "$ROOT/tests/m7-time/busyburn.S" "$ROOT/tests/m7-time/run-time.sh" \
        "$ROOT/targets/platform/bbc/clock.c" \
        "$ROOT/targets/platform/bbc/include/time.h" 2>/dev/null | sed 's/^/   /'
    echo "# expected delta band: $DELTA_LO..$DELTA_HI ticks (naive 98; see header MEASURED REVISION)"
} >> "$SUM"

# ---- ROM hashes + availability -------------------------------------------------
romcheck() {   # romcheck FILE EXPECT_PREFIX LABEL
    f=$1; exp=$2; lab=$3
    if [ ! -s "$f" ]; then
        unav "$lab: ROM missing/empty $f"; return 1
    fi
    h=$(sha256sum "$f" | cut -d' ' -f1)
    case "$h" in
        "$exp"*) note "   ROM $lab: $h (prefix $exp OK)" ;;
        *) badl "$lab: ROM hash $h (want prefix $exp)"; return 1 ;;
    esac
    return 0
}
BJJ_OK=0
if [ -x "$BJJ/beebjit" ]; then BJJ_OK=1; else
    unav "beebjit not found at $BJJ/beebjit — on-target legs not performed (not passes)"
fi

# ---- Leg 0: host-only install checks --------------------------------------------
note "== 0. host-only: installed time.h + clock.c.obj in libc.a =="
PLAT_INC="$TC/mos-platform/bbc/include"
LIBC="$TC/mos-platform/bbc/lib/libc.a"
if [ -f "$PLAT_INC/time.h" ]; then
    pass_ "0a: $PLAT_INC/time.h installed"
else
    badl "0a: platform time.h NOT installed at $PLAT_INC/time.h"
fi
if [ -f "$LIBC" ] && "$AR" t "$LIBC" 2>/dev/null | grep -q '^clock\.c\.obj$'; then
    pass_ "0b: libc.a contains clock.c.obj (on-demand archive member)"
else
    badl "0b: clock.c.obj missing from libc.a"
fi
# on-demand pull proof: link a clock() program from USER SOURCES ONLY (no
# clock.c anywhere on the command line) with -fno-lto (the platform default
# -flto would inline clock() — the pull must be observable as a symbol) and
# find clock/osword defined in the image (clock.c.obj + bbc.S.obj members).
cat > "$RUN/ondemand.c" <<'EOF'
#include <time.h>
long probe(void) { return clock(); }
int main(void) { return (int)probe(); }
EOF
if "$TC/bin/mos-bbc-clang" -O2 -fno-lto "$RUN/ondemand.c" -o "$RUN/ondemand.img" \
        > "$RUN/ondemand-build.txt" 2>&1; then
    if "$NM" "$RUN/ondemand.img.elf" 2>/dev/null | grep -qE ' [TtWw] clock$' \
            && "$NM" "$RUN/ondemand.img.elf" 2>/dev/null | grep -qE ' [TtWw] osword$'; then
        pass_ "0c: clock() links from user source only (clock.c.obj + bbc.S.obj pulled on demand)"
    else
        badl "0c: clock/osword symbols not defined in the linked image"
    fi
else
    badl "0c: clock() program failed to link — see $RUN/ondemand-build.txt"
    sed 's/^/   /' "$RUN/ondemand-build.txt" >> "$SUM"
fi

# ---- shared assertion helper ------------------------------------------------------
# assert_run RID — token + delta checks on the recorded stdout capture.
assert_run() {
    ar_rid=$1; ar_leg=$2
    ar_out="$ar_rid/stdout.txt"
    if [ ! -s "$ar_out" ]; then
        badl "$ar_leg: capture missing/empty ($ar_out) — §9: missing output fails the run"
        return
    fi
    # strip host-log lines from the assertion basis (m2 rt_run convention);
    # raw capture kept untouched.
    python3 - "$ar_out" "$RUN/$ar_leg-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
    ar_soa="$RUN/$ar_leg-assert.txt"
    for tok in "CLOCK-BEGIN" "CPS=100" "CLOCK-END"; do
        if grep -aq "$tok" "$ar_soa"; then :; else
            badl "$ar_leg: token '$tok' ABSENT"; return
        fi
    done
    if grep -aq "CPS-FAIL" "$ar_soa"; then
        badl "$ar_leg: CPS-FAIL — CLOCKS_PER_SEC != 100 at runtime"; return
    fi
    if grep -aq "CLOCK-FAIL" "$ar_soa"; then
        badl "$ar_leg: CLOCK-FAIL — clock() did not advance (delta < 1)"; return
    fi
    ar_delta=$(grep -ao "DELTA=[0-9]*" "$ar_soa" | head -1 | cut -d= -f2)
    ar_t0=$(grep -ao "T0=[0-9]*" "$ar_soa" | head -1 | cut -d= -f2)
    ar_t1=$(grep -ao "T1=[0-9]*" "$ar_soa" | head -1 | cut -d= -f2)
    note "   $ar_leg evidence: T0=$ar_t0 T1=$ar_t1 DELTA=$ar_delta"
    if [ -z "${ar_delta:-}" ]; then
        badl "$ar_leg: DELTA token missing"; return
    fi
    ar_lo=$DELTA_LO; ar_hi=$DELTA_HI
    if [ "$ar_delta" -ge "$ar_lo" ] && [ "$ar_delta" -le "$ar_hi" ]; then
        pass_ "$ar_leg: delta $ar_delta within band $ar_lo..$ar_hi (naive 98 + handler overhead; see header)"
    else
        badl "$ar_leg: delta $ar_delta OUTSIDE band $ar_lo..$ar_hi (naive 98; header MEASURED REVISION)"
    fi
}

# beebjit run + bail-retry (QA#4/RSR#1): failed run KEPT, retry into fresh dir.
# Sets AR_FINAL (evidence dir) and AR_RC.
bjj_run() {   # bjj_run LEG EXTRA_FLAGS FEED
    br_leg=$1; br_flags=$2; br_feed=$3
    br_rid="$br_leg-$(date -u +%s)-$$"
    br_final="$EV/$br_rid"
    M0RUN_EXPECTED="clock() delta fixture ($br_leg): DELTA within $DELTA_LO..$DELTA_HI ticks (naive 98 + 100Hz handler overhead)" \
        sh "$ROOT/tools/m0run.sh" "$br_final" "$TMO" "$BJJ" -- \
        sh -c "${br_feed:+printf '$br_feed' | }timeout $TMO setarch x86_64 -R ./beebjit $br_flags" \
        > "$RUN/$br_leg-rc.txt" 2>&1
    br_rc=$?
    note "   $br_leg: beebjit exit $br_rc (cycles $CYCLES; capture $br_final)"
    if [ "$br_rc" -ne 0 ] && [ -f "$br_final/stderr.txt" ] && grep -aq "BAILING" "$br_final/stderr.txt"; then
        badl "$br_leg: host-ASLR bail — FAILED run kept per §9"
        sed 's/^/   /' "$br_final/stderr.txt" >> "$SUM"
        br_rid="$br_rid-retry"
        br_final="$EV/$br_rid"
        M0RUN_EXPECTED="clock() delta fixture ($br_leg) retry" \
            sh "$ROOT/tools/m0run.sh" "$br_final" "$TMO" "$BJJ" -- \
            sh -c "${br_feed:+printf '$br_feed' | }timeout $TMO setarch x86_64 -R ./beebjit $br_flags" \
            > "$RUN/$br_leg-rc-retry.txt" 2>&1
        br_rc=$?
        note "   $br_leg retry: beebjit exit $br_rc"
    fi
    if [ "$br_rc" -ne 0 ]; then
        badl "$br_leg: beebjit exit $br_rc (§9: timeout/crash/missing output fail the run)"
    fi
    AR_FINAL="$br_final"; AR_RC="$br_rc"
}

# ---- Leg A: model-b ----------------------------------------------------------------
note "== A. model-b: DFS disc (&1900) + beebjit =="
if [ "$BJJ_OK" -eq 0 ]; then
    unav "A: model-b leg not performed (beebjit unavailable)"
else
    a_rom_ok=1
    romcheck "$BJJ/roms/DFS-0.9.rom" "$BJJ_DFS_EXP" "model-b DFS-0.9" >/dev/null || a_rom_ok=0
    if bc -mtarget=model-b -mmode=7 -O2 \
            "$ROOT/tests/m7-time/clockdelta.c" "$ROOT/tests/m7-time/busyburn.S" \
            -o "$RUN/clkdel-mb.bin" > "$RUN/mb-build.txt" 2>&1; then
        note "   build OK: model-b image $(stat -c %s "$RUN/clkdel-mb.bin") B"
        if python3 "$MKSSD" build -o "$RUN/clkdel-mb.ssd" -t "BEEBCC TIME" \
                --boot "$(printf '*BASIC\rMODE 7\r*RUN CLKDEL')" \
                "CLKDEL:$MB_LOAD:$MB_LOAD:$RUN/clkdel-mb.bin" \
                > "$RUN/mb-mkssd.txt" 2>&1 \
                && python3 "$MKSSD" read "$RUN/clkdel-mb.ssd" >> "$RUN/mb-mkssd.txt" 2>&1; then
            if [ "$a_rom_ok" = 1 ]; then
                bjj_run "mb" "-headless -terminal -autoboot -disc0 $RUN/clkdel-mb.ssd -cycles $CYCLES" ""
                [ "$AR_RC" -eq 0 ] && assert_run "$AR_FINAL" "mb"
            else
                badl "A: launch skipped — ROM missing/empty/unverified (§9 pre-launch path validation; not a pass)"
            fi
        else
            badl "A: mkssd build/read-back failed — see $RUN/mb-mkssd.txt"
        fi
    else
        badl "A: driver build failed — see $RUN/mb-build.txt"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
fi

# ---- Leg B: master128 (two-stage ADFS) ----------------------------------------------
note "== B. master128: two-stage ADFS (.adl + bootstrap) + beebjit -master =="
if [ "$BJJ_OK" -eq 0 ]; then
    unav "B: master128 leg not performed (beebjit unavailable)"
else
    b_rom_ok=1
    romcheck "$BJJ/roms/mos3.20/mos.rom" "$BJJ_MOS_EXP" "master MOS 3.20" >/dev/null || b_rom_ok=0
    romcheck "$BJJ/roms/mos3.20/dfs.rom" "$BJJ_MDFS_EXP" "master DFS" >/dev/null || b_rom_ok=0
    if bc -mtarget=master128 -mmode=7 -O2 \
            "$ROOT/tests/m7-time/clockdelta.c" "$ROOT/tests/m7-time/busyburn.S" \
            -o "$RUN/clkdel.adl" > "$RUN/m128-build.txt" 2>&1 \
            && [ -s "$RUN/clkdel.adl" ]; then
        # NB: the driver derives the ADFS file name from the output base
        # (uppercased, truncated) — base "clkdel" => file CLKDEL, which is
        # what *RUN below expects (measured: base clkdel-m128 => CLKDEL-M12,
        # *RUN CLKDEL -> "Bad command").
        note "   build OK: master128 .adl $(stat -c %s "$RUN/clkdel.adl") B"
        # bootstrap disc (run-m6-adfs-printf.sh recipe): *FX2,1/*FX3,5 RS423
        # stdio (MOS 3.20 needs the *FX route), dummy file at the load base.
        printf 'dummy\n' > "$RUN/boot-dummy.img"
        if python3 "$MKSSD" build -o "$RUN/boot-m128.ssd" -t "M7TIMEBOOT" \
                --boot "$(printf '*FX2,1\r*FX3,5\r')" \
                "X:$M128LOAD:$M128LOAD:$RUN/boot-dummy.img" \
                > "$RUN/m128-mkssd.txt" 2>&1 \
                && [ -s "$RUN/boot-m128.ssd" ]; then
            if [ "$b_rom_ok" = 1 ]; then
                bjj_run "m128" \
                    "-master -fast -accurate -opt bbc:cycles-per-run=4000 -headless -terminal -autoboot -writeable -mutable -disc0 $RUN/boot-m128.ssd -disc1 $RUN/clkdel.adl -cycles $CYCLES" \
                    '*FADFS\r*MOUNT 1\r*RUN CLKDEL\r'
                [ "$AR_RC" -eq 0 ] && assert_run "$AR_FINAL" "m128"
            else
                badl "B: launch skipped — ROM missing/empty/unverified (§9 pre-launch path validation; not a pass)"
            fi
        else
            badl "B: bootstrap disc build failed/empty — see $RUN/m128-mkssd.txt"
        fi
    else
        badl "B: driver build failed/empty — see $RUN/m128-build.txt"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
fi

note "VERDICT: PASS=$pass FAIL=$fail UNAVAILABLE=$unavail"
[ "$fail" -gt 0 ] && exit 1
[ "$unavail" -gt 0 ] && exit 3
exit 0
