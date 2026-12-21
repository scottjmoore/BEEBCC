#!/bin/sh
# BeebCC self-relocation probe wave — recon §9 items 1-4 (docs/hardware/
# self-relocation-recon.md). Closes §7 items 2/5/6/7 with measured evidence.
#
# Per probe: build (driver) -> package (mkssd + read-back, rule 7) -> run
# (tools/m0run.sh recorder, ASLR bail retry-once) -> strip beebjit host-log
# lines -> m1check.py byte-exact assertions -> verdict file. PLAN.md §9:
# timeout/crash/missing output FAIL the run; UNAVAILABLE is never a pass;
# rc=124 hung-MOS is evidence, never a pass.
#
# Usage: sh tests/reloc/run-reloc.sh [probe1|probe2|probe3|probe4|all]
#
# Verdict vocabulary (per probe, recorded in verdict.txt):
#   probe1/2: INERT / CLOBBERED (per-interval) / MOS-HEALTH-BROKEN /
#             UNAVAILABLE
#   probe3:   CONTENTS-IDENTIFIED / EXPLODE-ZONE-CONFIRMED / UNAVAILABLE
#   probe4:   HYPOTHESIS-PROMOTED / HYPOTHESIS-DEMOTED / INCONCLUSIVE
#
# Env: BEEBCC_BEEBJIT_FAST=1 adds beebjit -fast (default OFF — reference
# invocation, matching tests/m1/run-neg.sh + tests/m5/run-m5-1.sh).

set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
EV="$ROOT/artifacts/self-relocation-probes"
BJJ="$ROOT/build/upstream/beebjit"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
OD="$ROOT/build/toolchain/llvm-mos/bin/llvm-objdump"
SUM="$EV/summary.txt"
WHICH=${1:-all}

# --- page-sweep config (owner 2026-12-21 expanded window: &0400..below base) ---
# BBC B / MOS 1.20: pages &0400..&1800 (21 pages, base &1900).
# Master / MOS 3.20: pages &0400..&0D00 (10 pages, base &0E00).
SWEEP_EVS="$EV/page-sweep"
BBC_PAGES="0400 0500 0600 0700 0800 0900 0A00 0B00 0C00 0D00 0E00 0F00 1000 1100 1200 1300 1400 1500 1600 1700 1800"
MASTER_PAGES="0400 0500 0600 0700 0800 0900 0A00 0B00 0C00 0D00"
SWEEP_ONLY=${SWEEP_ONLY:-}   # optional single-page filter (smoke testing)

BJJFAST=""
if [ "${BEEBCC_BEEBJIT_FAST:-0}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
fi

mkdir -p "$EV"
: > "$SUM"
{
    echo "# BeebCC self-relocation probe wave — $(date -u +%FT%TZ)"
    echo "# recon: docs/hardware/self-relocation-recon.md §9 items 1-4"
    echo "# tree: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# dirty paths: $(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    echo "# beebjit version: $(sed -n 's/#define BEEBJIT_VERSION \"\(.*\)\"/\1/p' "$BJJ/version.h" 2>/dev/null || echo unknown)"
    echo "# BJJFAST: ${BJJFAST:-<off>}"
} | tee -a "$SUM"

note() { echo "$1" | tee -a "$SUM"; }
pass() { note "PASS $1"; }
fail() { note "FAIL $1"; }
unav() { note "UNAVAILABLE $1"; }

# ---- strip beebjit host-log lines (tests/m5/run-m5-1.sh IMPL#5b pattern) ----
strip_bjj() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
}

# ============================================================================
# 0. Prerequisites — rule 7: validate EVERY path BEFORE any emulator launch.
#    Fail-fast loud; a missing/broken path skips the launch, never consumes
#    emulator time, and is recorded UNAVAILABLE (not a pass).
# ============================================================================
echo >> "$SUM"
echo "== 0. prerequisites (rule 7 path validation) ==" | tee -a "$SUM"

prereq_ok=1

if [ ! -x "$BJJ/beebjit" ]; then
    fail "beebjit binary missing at build/upstream/beebjit/beebjit"
    prereq_ok=0
else
    pass "beebjit binary present ($(wc -c < "$BJJ/beebjit") bytes)"
fi

if [ ! -x "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang" ]; then
    fail "toolchain missing (mos-bbc-clang)"
    prereq_ok=0
else
    pass "toolchain present (mos-bbc-clang)"
fi

for t in "$ROOT/tools/mkssd.py" "$ROOT/tools/m0run.sh" "$ROOT/tools/m1check.py" "$ROOT/driver/beebcc.py"; do
    [ -f "$t" ] || { fail "tooling missing: $t"; prereq_ok=0; }
done
[ "$prereq_ok" -eq 1 ] && pass "tooling present (mkssd/m0run/m1check/driver)"

# ROM hashes — pinned expectations from the 2026-12-20 session (run-m5-1.sh
# pattern); every hash recorded in rom-hashes.txt whether pinned or not.
ROMHASH="$EV/rom-hashes.txt"
{
    echo "# ROM hashes — $(date -u +%FT%TZ)"
    echo "# pinned: os12/basic/DFS-0.9/mos3.20-mos/mos3.20-dfs (expected values"
    echo "# recorded 2026-12-20, matching run-m5-1.sh/docs prefixes)"
    echo "# model-b run ROMs (beebjit defaults, main.c:98/467/489):"
} > "$ROMHASH"

pin_check() {
    # $1 rom path (relative to $BJJ), $2 expected sha256, $3 label
    if [ ! -s "$BJJ/$1" ]; then
        echo "$3: MISSING/EMPTY ($BJJ/$1)" >> "$ROMHASH"
        fail "$3 ROM missing/empty — $1"
        return 1
    fi
    h=$(sha256sum "$BJJ/$1" | cut -d' ' -f1)
    echo "$3: $1 sha256=$h" >> "$ROMHASH"
    if [ "$h" = "$2" ]; then
        echo "  pinned-match: OK" >> "$ROMHASH"
        return 0
    else
        echo "  pinned-match: MISMATCH (expected $2)" >> "$ROMHASH"
        fail "$3 ROM hash mismatch — $1"
        return 1
    fi
}

roms_ok=1
pin_check "roms/os12.rom" \
    "2d9fea69017864f6962704481829f95fee08446c8c3a13826d5d4e44000ac9de" "os12" || roms_ok=0
pin_check "roms/basic.rom" \
    "45bd55dc0f6f0f8f1fe9e2481de7def206565eec8f600ba3068b849ca4132079" "basic" || roms_ok=0
pin_check "roms/DFS-0.9.rom" \
    "ea8230cf0e93bd874df81d12f797a2cbd5038dca6b3cdd05d4193673086f9a6c" "DFS-0.9" || roms_ok=0
pin_check "roms/mos3.20/mos.rom" \
    "3ddd234beca13cef755cb7be9dbefe66511b2aec1a30f906ac8b82fdb864bb17" "mos3.20-mos" || roms_ok=0
pin_check "roms/mos3.20/dfs.rom" \
    "dea28edbd297244384c694879b5c36f830da122b141028236c03544361e1d5e7" "mos3.20-dfs" || roms_ok=0

# Master-mode secondary ROMs (loaded by beebjit -master; existence + hash
# recorded, not pinned — no expected values recorded for these).
{
    echo "# master-mode secondary ROMs (existence + recorded hash, unpinned):"
    for r in viewsht edit basic4 adfs view terminal; do
        f="$BJJ/roms/mos3.20/$r.rom"
        if [ -s "$f" ]; then
            echo "mos3.20-$r: sha256=$(sha256sum "$f" | cut -d' ' -f1)"
        else
            echo "mos3.20-$r: MISSING/EMPTY"
        fi
    done
} >> "$ROMHASH"
for r in viewsht edit basic4 adfs view terminal; do
    [ -s "$BJJ/roms/mos3.20/$r.rom" ] || { fail "mos3.20/$r.rom missing"; roms_ok=0; }
done
[ "$roms_ok" -eq 1 ] && pass "ROMs present + pinned hashes match (rom-hashes.txt)"

if [ "$prereq_ok" -ne 1 ] || [ "$roms_ok" -ne 1 ]; then
    note "PREREQUISITES FAILED — no probe launched (UNAVAILABLE, never a pass)"
    exit 1
fi

# ============================================================================
# run_probe RUNDIR TIMEOUT CYCLES MASTER_FLAG BJJ_ARGS_DISC — recorded run
# with ASLR bail retry-once (tests/m1/run-neg.sh QA#4 convention).
# Sets: RC (final exit status), RUNDIR (final rundir used).
# ============================================================================
run_probe() {
    rd_base=$1; to=$2; cyc=$3; mflag=$4; disc=$5
    attempt=1
    while :; do
        run="$rd_base-$attempt"
        M0RUN_EXPECTED="$6" \
            sh "$ROOT/tools/m0run.sh" "$run" "$to" "$BJJ" -- \
            ./beebjit $BJJFAST $mflag -headless -terminal -autoboot \
            -disc0 "$disc" -cycles "$cyc" >> "$SUM" 2>&1
        RC=$?
        echo "   beebjit exit: $RC (attempt $attempt)" >> "$SUM"
        if grep -aq "BAILING" "$run/stderr.txt" 2>/dev/null || \
           { [ ! -s "$run/stdout.txt" ] && [ "$RC" -ne 0 ]; }; then
            if [ "$attempt" -eq 1 ]; then
                note "  ASLR startup bail (attempt 1) — retrying once into a fresh rundir (QA#4)"
                attempt=2
                continue
            fi
        fi
        break
    done
    RUNDIR="$run"
    strip_bjj "$run/stdout.txt" "$run/stdout-assert.txt"
}

# ============================================================================
# PROBE 1 — BBC B &0800-&18FF clobber (recon §9-1, closes §7-2)
# ============================================================================
probe1() {
    echo >> "$SUM"
    echo "== probe 1: BBC B &0800-&18FF clobber (§9-1, closes §7-2) ==" | tee -a "$SUM"
    P="$EV/probe1-bbc"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "probe1" ] && return 0

    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            "$ROOT/tests/reloc/probe1-bbc.c" -o "$P/probe1.bin" \
            < /dev/null > "$P/build.txt" 2>&1; then
        fail "probe1 build"
        sed 's/^/   /' "$P/build.txt" 2>/dev/null >> "$SUM"
        return
    fi
    pass "probe1 build (model-b, .bin + .elf/.map/.inf byproducts)"

    NAME=P1
    LOAD=0x1900
    BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$P/$NAME.ssd" -t "RELOC P1" \
            --boot "$BOOT" "$NAME:$LOAD:$LOAD:$P/probe1.bin" \
            > "$P/disc.txt" 2>&1 \
        || ! python3 "$ROOT/tools/mkssd.py" read "$P/$NAME.ssd" >> "$P/disc.txt" 2>&1; then
        fail "probe1 disc build/read-back (rule 7 — launch skipped)"
        sed 's/^/   /' "$P/disc.txt" >> "$SUM"
        return
    fi
    if [ ! -s "$P/$NAME.ssd" ]; then
        fail "probe1 disc missing/empty after build — launch skipped"
        return
    fi
    pass "probe1 disc built + mkssd read-back verified (sha256=$(sha256sum "$P/$NAME.ssd" | cut -d' ' -f1))"

    run_probe "$P/bjj" 60 20000000 "" "$P/$NAME.ssd" \
        "probe1: BBC B &0800-&18FF clobber; report before risky HA; RET-OK return health"

    # core assertions: the evidence-critical report block (channel restored)
    python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
        'P1-START:1' 'P1-CH:1' 'P1 I08:1' 'P1 I18:1' 'P1-REP-OK:1' \
        > "$RUNDIR/m1check-core.txt" 2>&1
    core_rc=$?
    # health/data assertions: return health + recovery markers (outcome data)
    python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
        'P1-OSHWM1=1900:1' 'P1-OSHWM2=1900:1' 'P1-HA:1' 'P1-END:1' 'RET-OK:1' \
        > "$RUNDIR/m1check-health.txt" 2>&1
    health_rc=$?

    # per-interval survival accounting (data, not pass/fail)
    {
        echo "# probe1 per-interval survival (mismatch counts, m=0000 = survived):"
        grep -a "P1 I" "$RUNDIR/stdout-assert.txt" 2>/dev/null
    } > "$RUNDIR/intervals.txt"

    # verdict
    {
        echo "# probe 1 verdict — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "repro: sh tests/reloc/run-reloc.sh probe1  (full command in $RUNDIR/meta.txt)"
        echo "rc: $RC"
        if [ "$core_rc" -ne 0 ]; then
            start_ct=$(grep -ao 'P1-START' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
            if [ "$start_ct" -ge 2 ]; then
                echo "VERDICT: RUN-FAILED (crash/reset) — machine rebooted mid-report (P1-START"
                echo "  found ${start_ct}x); clobber of &0800-&18FF is destructive — the region is"
                echo "  LIVE (NMI workspace &0D00-&0DFF, paged-ROM &0E00-&0EFF, RS423 o/p buffer"
                echo "  &0900-&09FF all lie inside it). Partial interval data in intervals.txt;"
                echo "  NO P1-END/RET-OK. §9: a crash fails the run — never a pass."
                echo "  §7-2 finding: &0800-&18FF is NOT safe to clobber on BBC B / MOS 1.20."
            else
                echo "VERDICT: UNAVAILABLE — no measurable report stream (core assertions failed;"
                echo "  run failed per §9: rc=$RC. Never a pass.)"
            fi
        elif [ "$RC" -eq 124 ]; then
            if grep -aq "P1-END" "$RUNDIR/stdout-assert.txt" && grep -aq "RET-OK" "$RUNDIR/stdout-assert.txt"; then
                echo "VERDICT: RUN-FAILED-TIMEOUT (rc=124, but FULL stream incl. P1-END + RET-OK"
                echo "  captured — hang came after the program finished; data provisional."
                echo "  §9: a timeout fails the run — never a pass. Interval data: intervals.txt.)"
            else
                echo "VERDICT: MOS-HEALTH-BROKEN (timeout rc=124 — hung MOS; stream truncated:"
                echo "  HA=$(grep -ac 'P1-HA' "$RUNDIR/stdout-assert.txt") END=$(grep -ac 'P1-END' "$RUNDIR/stdout-assert.txt")"
                echo "  RET=$(grep -ac 'RET-OK' "$RUNDIR/stdout-assert.txt"). Evidence, not a pass.)"
            fi
        elif ! grep -aq "P1-HA" "$RUNDIR/stdout-assert.txt"; then
            echo "VERDICT: MOS-HEALTH-BROKEN — P1-HA lost/dropped under the full clobber"
            echo "  (output path broken by clobber; P1-END/RET-OK state: $(grep -ac 'P1-END' "$RUNDIR/stdout-assert.txt")/$(grep -ac 'RET-OK' "$RUNDIR/stdout-assert.txt"))"
        elif [ "$(grep -a 'P1 I' "$RUNDIR/stdout-assert.txt" | grep -av ' m=0000 ' | wc -l)" -ne 0 ]; then
            echo "VERDICT: CLOBBERED — some intervals rewritten (per-interval data in intervals.txt):"
            grep -a 'P1 I' "$RUNDIR/stdout-assert.txt" | grep -av ' m=0000 ' | sed 's/^/  /'
            echo "  MOS-health sub-state: HA=$(grep -ac 'P1-HA' "$RUNDIR/stdout-assert.txt") END=$(grep -ac 'P1-END' "$RUNDIR/stdout-assert.txt") RET=$(grep -ac 'RET-OK' "$RUNDIR/stdout-assert.txt")"
        elif ! grep -aq "RET-OK" "$RUNDIR/stdout-assert.txt"; then
            echo "VERDICT: MOS-HEALTH-BROKEN — intervals inert + output path OK, but return"
            echo "  to BASIC broken (RET-OK missing; paged-ROM workspace &0E00-&0EFF clobbered)"
        else
            echo "VERDICT: INERT — all 17 intervals survived (m=0000), output path survived the"
            echo "  full clobber (P1-HA), channel restore + return health OK (P1-END, RET-OK)."
        fi
        # entry-SP safety gate — empirical cross-check from probe4's TSX measurement
        # at .init.040 (model-b leg). If SP landed inside the fill region, interval
        # data would be artifact-confounded (stack/fill collision), not hardware.
        spv=$(head -1 "$EV/probe4-page1/bbc/sp.txt" 2>/dev/null)
        case "$spv" in ''|*[!0-9A-Fa-f]*) spv="";; esac
        if [ -n "$spv" ]; then
            if [ $((0x$spv)) -ge $((0x0800)) ] && [ $((0x$spv)) -le $((0x18FF)) ]; then
                echo "SP-GATE: WARNING — entry SP=&$spv lands INSIDE probe1 fill &0800-&18FF;"
                echo "  interval data artifact-confounded (stack/fill collision), not hardware."
            else
                echo "SP-GATE: OK — entry SP=&$spv outside probe1 fill &0800-&18FF (probe4 TSX)."
            fi
        else
            echo "SP-GATE: no probe4 SP data — structural argument only (fill below load;"
            echo "  soft stack at __stack; hardware SP expected in page 1 at *RUN entry)."
        fi
    } > "$P/verdict.txt"
    sed 's/^/   /' "$P/verdict.txt" >> "$SUM"
    grep -q "^VERDICT:" "$P/verdict.txt" && note "probe1 verdict recorded: $(grep '^VERDICT:' "$P/verdict.txt" | head -1)"
}

# ============================================================================
# PROBE 2 — Master &0400-&0D7F clobber (recon §9-2, closes §7-7)
# ============================================================================
probe2() {
    echo >> "$SUM"
    echo "== probe 2: Master &0400-&0D7F clobber (§9-2, closes §7-7) ==" | tee -a "$SUM"
    P="$EV/probe2-master"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "probe2" ] && return 0

    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=master128 -mmode=7 -O0 \
            "$ROOT/tests/reloc/probe2-master.c" -o "$P/probe2.bin" \
            < /dev/null > "$P/build.txt" 2>&1; then
        fail "probe2 build"
        sed 's/^/   /' "$P/build.txt" 2>/dev/null >> "$SUM"
        return
    fi
    pass "probe2 build (master128, .bin)"

    NAME=P2
    LOAD=0xE00
    BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$P/$NAME.ssd" -t "RELOC P2" \
            --boot "$BOOT" "$NAME:$LOAD:$LOAD:$P/probe2.bin" \
            > "$P/disc.txt" 2>&1 \
        || ! python3 "$ROOT/tools/mkssd.py" read "$P/$NAME.ssd" >> "$P/disc.txt" 2>&1; then
        fail "probe2 disc build/read-back (rule 7 — launch skipped)"
        sed 's/^/   /' "$P/disc.txt" >> "$SUM"
        return
    fi
    if [ ! -s "$P/$NAME.ssd" ]; then
        fail "probe2 disc missing/empty — launch skipped"
        return
    fi
    pass "probe2 disc built + read-back verified (sha256=$(sha256sum "$P/$NAME.ssd" | cut -d' ' -f1))"

    run_probe "$P/bjj" 90 40000000 "-master" "$P/$NAME.ssd" \
        "probe2: Master &0400-&0D7F clobber; D80/EVS discriminators last; RET-OK return health"

    python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
        'P2-START:1' 'P2-CH:1' 'P2 I04:1' 'P2 I0D:1' 'P2-REP-OK:1' \
        > "$RUNDIR/m1check-core.txt" 2>&1
    core_rc=$?
    python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
        'P2-OSHWM1=0E00:1' 'P2-D80 m=00:1' 'P2-EVS1=:1' 'P2-HA:1' 'P2-RISKY:1' \
        'P2-EVS2=:1' 'P2-HB OSHWM3=0E00:1' 'P2-OK:1' 'RET-OK:1' \
        > "$RUNDIR/m1check-health.txt" 2>&1
    health_rc=$?

    {
        echo "# probe2 per-interval survival + discriminators:"
        grep -a "P2 I" "$RUNDIR/stdout-assert.txt" 2>/dev/null
        grep -a "P2-D80\|P2-EVS\|P2-HB\|P2-OSHWM" "$RUNDIR/stdout-assert.txt" 2>/dev/null
    } > "$RUNDIR/intervals.txt"

    {
        echo "# probe 2 verdict — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "rc: $RC"
        if [ "$core_rc" -ne 0 ]; then
            start_ct=$(grep -ao 'P2-START' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
            if [ "$start_ct" -ge 2 ]; then
                echo "VERDICT: RUN-FAILED (crash/reset) — machine rebooted mid-report (P2-START"
                echo "  found ${start_ct}x); clobber of &0400-&0D7F is destructive — the region is"
                echo "  LIVE (NMI/Econet workspace &0D00-&0D7F incl. &0D60 Econet lies inside it)."
                echo "  Partial interval data in intervals.txt; NO P2-REP-OK/P2-HA/RET-OK."
                echo "  §9: a crash fails the run — never a pass."
                echo "  §7-7 finding: &0400-&0D7F is NOT safe to clobber on Master / MOS 3.20."
            else
                echo "VERDICT: UNAVAILABLE — no measurable report stream (core failed; §9: rc=$RC)"
            fi
        elif [ "$RC" -eq 124 ]; then
            risky=$(grep -ac 'P2-RISKY' "$RUNDIR/stdout-assert.txt")
            if grep -aq "P2-OK" "$RUNDIR/stdout-assert.txt" && grep -aq "RET-OK" "$RUNDIR/stdout-assert.txt"; then
                echo "VERDICT: RUN-FAILED-TIMEOUT (rc=124, but FULL stream incl. P2-OK + RET-OK"
                echo "  captured — hang came after the program finished; data provisional."
                echo "  §9: a timeout fails the run — never a pass."
                echo "  EVS1=$(grep -ao 'P2-EVS1=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1) EVS2=$(grep -ao 'P2-EVS2=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1)"
            else
                echo "VERDICT: MOS-HEALTH-BROKEN (timeout rc=124 — hung MOS; P2-RISKY present=$risky."
                echo "  If RISKY present: EVS clobber (&0D9F-&0DEF) hung MOS 3.20 = region LIVE"
                echo "  (evidence, not a pass). If RISKY absent: break earlier (HA/EVS1 phase)."
                echo "  EVS1=$(grep -ao 'P2-EVS1=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1) EVS2=$(grep -ao 'P2-EVS2=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1)"
            fi
        elif ! grep -aq "P2-RISKY" "$RUNDIR/stdout-assert.txt"; then
            echo "VERDICT: MOS-HEALTH-BROKEN — output ended before P2-RISKY (HA phase or EVS1)"
            echo "  under the full clobber; last marker: $(tail -c 200 "$RUNDIR/stdout-assert.txt" | tr -d '\0' | tail -1)"
        elif ! grep -aq "P2-OK" "$RUNDIR/stdout-assert.txt" || ! grep -aq "RET-OK" "$RUNDIR/stdout-assert.txt"; then
            echo "VERDICT: MOS-HEALTH-BROKEN — EVS clobber (&0D9F-&0DEF) broke MOS 3.20 after"
            echo "  P2-RISKY: OK=$(grep -ac 'P2-OK' "$RUNDIR/stdout-assert.txt") RET=$(grep -ac 'RET-OK' "$RUNDIR/stdout-assert.txt")"
            echo "  EVS1=$(grep -ao 'P2-EVS1=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1) EVS2=$(grep -ao 'P2-EVS2=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1)"
        else
            echo "VERDICT: INERT (extended-vector region) — EVS clobber did NOT break MOS 3.20"
            echo "  output/OSBYTE; D80 discriminator: $(grep -ao 'P2-D80 m=[0-9A-F]*' "$RUNDIR/stdout-assert.txt" | head -1)"
            echo "  caveat: OSBYTE 168 return-register semantics undocumented in available ARM"
            echo "  excerpt — EVS1/EVS2 recorded raw (before-vs-after is the signal)."
        fi
        # entry-SP safety gate — empirical cross-check from probe4's TSX measurement
        # at .init.040 (master128 leg; probe2 runs on the same machine). If SP landed
        # inside the fill region, interval data would be artifact-confounded.
        spv=$(head -1 "$EV/probe4-page1/master/sp.txt" 2>/dev/null)
        case "$spv" in ''|*[!0-9A-Fa-f]*) spv="";; esac
        if [ -n "$spv" ]; then
            if [ $((0x$spv)) -ge $((0x0400)) ] && [ $((0x$spv)) -le $((0x0D7F)) ]; then
                echo "SP-GATE: WARNING — entry SP=&$spv lands INSIDE probe2 fill &0400-&0D7F;"
                echo "  interval data artifact-confounded (stack/fill collision), not hardware."
            else
                echo "SP-GATE: OK — entry SP=&$spv outside probe2 fill &0400-&0D7F (probe4 TSX)."
            fi
        else
            echo "SP-GATE: no probe4 SP data — structural argument only (fill below load;"
            echo "  soft stack at __stack; hardware SP expected in page 1 at *RUN entry)."
        fi
        echo "intervals: $(grep -a 'P2 I' "$RUNDIR/stdout-assert.txt" | grep -acv ' m=0000 ' || true) non-zero-mismatch intervals (of 10)"
    } > "$P/verdict.txt"
    sed 's/^/   /' "$P/verdict.txt" >> "$SUM"
    grep -q "^VERDICT:" "$P/verdict.txt" && note "probe2 verdict recorded: $(grep '^VERDICT:' "$P/verdict.txt" | head -1)"
}

# ============================================================================
# PROBE 3 — BBC B &0F00-&18FF contents + explode (recon §9-3, closes §7-5)
# ============================================================================
probe3() {
    echo >> "$SUM"
    echo "== probe 3: BBC B &0F00-&18FF contents (§9-3, closes §7-5) ==" | tee -a "$SUM"
    P="$EV/probe3-bbc"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "probe3" ] && return 0

    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            "$ROOT/tests/reloc/probe3-bbc.c" -o "$P/probe3.bin" \
            < /dev/null > "$P/build.txt" 2>&1; then
        fail "probe3 build"
        sed 's/^/   /' "$P/build.txt" 2>/dev/null >> "$SUM"
        return
    fi
    pass "probe3 build (model-b, .bin)"

    # EXTENT CHECK (pre-launch safety): the explode phase allocates font RAM
    # UPWARD from the raised OSHWM (GATE_MIN, probe3-bbc.c #define; currently
    # &2c00). The program's RAM (code+data+bss + the fixed 2 KiB libc.a .noinit
    # stack reserve) must end STRICTLY BELOW GATE_MIN, else the explode would
    # clobber the running program. __stack is the top of the .noinit reserve
    # (stack.S: stack_start .fill 0x800; __stack:). The original &2400 target
    # was an underestimate: the measured __stack is ~&2be6, so the gate was
    # raised to &2c00 (first page boundary clear of __stack). Keep GATE_MIN here
    # in sync with probe3-bbc.c #define GATE_MIN.
    GATE_MIN=0x2c00
    stack_addr=$("$NM" "$P/probe3.elf" 2>/dev/null | awk '$3=="__stack"{print $1}')
    {
        echo "# probe3 extent check — $(date -u +%FT%TZ)"
        echo "__stack (top of .noinit reserve) = ${stack_addr:-UNRESOLVED}"
        echo "GATE_MIN (font zone start) = &$(printf '%04x' "$GATE_MIN")"
        if [ -n "$stack_addr" ] && [ "$((0x$stack_addr))" -lt "$((GATE_MIN))" ]; then
            echo "EXTENT: OK (__stack &${stack_addr} < &$(printf '%04x' "$GATE_MIN") gate target —"
            echo "  explode font zone starts at &$(printf '%04x' "$GATE_MIN"), clear of program RAM)"
        else
            echo "EXTENT: FAIL (__stack ${stack_addr:-unknown} >= &$(printf '%04x' "$GATE_MIN") or"
            echo "  unresolved — explode would clobber program RAM; explode phase UNAVAILABLE)"
        fi
    } > "$P/extent-check.txt"
    sed 's/^/   /' "$P/extent-check.txt" >> "$SUM"

    NAME=P3
    LOAD=0x1900
    BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$P/$NAME.ssd" -t "RELOC P3" \
            --boot "$BOOT" "$NAME:$LOAD:$LOAD:$P/probe3.bin" \
            > "$P/disc.txt" 2>&1 \
        || ! python3 "$ROOT/tools/mkssd.py" read "$P/$NAME.ssd" >> "$P/disc.txt" 2>&1; then
        fail "probe3 disc build/read-back (rule 7 — launch skipped)"
        sed 's/^/   /' "$P/disc.txt" >> "$SUM"
        return
    fi
    if [ ! -s "$P/$NAME.ssd" ]; then
        fail "probe3 disc missing/empty — launch skipped"
        return
    fi
    pass "probe3 disc built + read-back verified (sha256=$(sha256sum "$P/$NAME.ssd" | cut -d' ' -f1))"

    extent_ok=0
    grep -q "^EXTENT: OK" "$P/extent-check.txt" && extent_ok=1

    if [ "$extent_ok" -eq 1 ]; then
        run_probe "$P/bjj" 60 20000000 "" "$P/$NAME.ssd" \
            "probe3: BBC B &0F00-&18FF digest; &B4 gate to &2c00 verified via &83 before explode; RET-OK"
    else
        RC=-1
        RUNDIR="$P"
        : > "$RUNDIR/stdout-assert.txt"
        note "probe3 NOT launched — extent check failed (explode would clobber program RAM)"
    fi

    python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
        'P3-START:1' 'P3-OSHWM1=:1' 'P3-STATE=:1' 'P3 0F:1' 'P3 18:1' 'P3-GATE=:1' 'P3-OK:1' \
        > "$RUNDIR/m1check-core.txt" 2>&1
    core_rc=$?
    python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
        'P3-GATE-OK:1' 'P3-GATE-FAIL:0' 'P3-X01hi=:1' 'P3-X06hi=:1' 'P3-OSHWM3=:1' 'P3-STATE2=:1' 'RET-OK:1' \
        > "$RUNDIR/m1check-health.txt" 2>&1
    health_rc=$?

    {
        echo "# probe3 digests (pre=P3, post-explode=P3B, font zone=P3F):"
        grep -a "P3 \|P3B \|P3F \|P3-X\|P3-STATE\|P3-OSHWM\|P3-GATE" \
            "$RUNDIR/stdout-assert.txt" 2>/dev/null
    } > "$RUNDIR/digests.txt"

    # verdict
    gate_ok=$(grep -ac 'P3-GATE-OK' "$RUNDIR/stdout-assert.txt" 2>/dev/null || true)
    [ -n "$gate_ok" ] || gate_ok=0
    {
        echo "# probe 3 verdict — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "extent-check: $(grep '^EXTENT:' "$P/extent-check.txt")"
        if [ "$extent_ok" -ne 1 ]; then
            echo "VERDICT: UNAVAILABLE — extent check failed pre-launch; explode phase not"
            echo "  attempted (program RAM would be clobbered). Digest phase also not run."
        elif [ "$core_rc" -ne 0 ]; then
            echo "VERDICT: UNAVAILABLE — no measurable stream (core assertions failed; §9: rc=$RC)"
        elif [ "$gate_ok" -eq 0 ]; then
            echo "VERDICT: CONTENTS-PARTIAL — &B4 gate FAILED (OSHWM not raised); explode"
            echo "  phase UNAVAILABLE (never attempted with program RAM at risk). Pre-explode"
            echo "  digest of &0F00-&18FF recorded in digests.txt."
        elif [ "$RC" -eq 124 ]; then
            if grep -aq 'P3-OK' "$RUNDIR/stdout-assert.txt" && grep -aq 'RET-OK' "$RUNDIR/stdout-assert.txt"; then
                echo "VERDICT: RUN-FAILED-TIMEOUT (rc=124, but FULL stream incl. P3-OK + RET-OK"
                echo "  captured — hang came after the program finished; data provisional."
                echo "  §9: a timeout fails the run — never a pass. Digests: digests.txt.)"
            else
                echo "VERDICT: MOS-HEALTH-BROKEN (timeout rc=124 — explode phase hung MOS 3.20/1.20;"
                echo "  pre-explode digest + gate state recorded in digests.txt; evidence, not a pass)"
            fi
        elif ! grep -aq 'P3-OK' "$RUNDIR/stdout-assert.txt" || ! grep -aq 'RET-OK' "$RUNDIR/stdout-assert.txt"; then
            echo "VERDICT: MOS-HEALTH-BROKEN — explode phase ran but OK/RET-OK missing (rc=$RC)"
        else
            echo "VERDICT: CONTENTS-IDENTIFIED + EXPLODE-ZONE-CONFIRMED (see digests.txt):"
            echo "  pre-explode digest answers §7-5 (what &0F00-&18FF holds on stock boot);"
            echo "  P3B (post-explode, unchanged => not font zone) + P3F (font landed at/above"
            echo "  raised OSHWM &2c00) confirm the explode allocation route."
        fi
    } > "$P/verdict.txt"
    sed 's/^/   /' "$P/verdict.txt" >> "$SUM"
    grep -q "^VERDICT:" "$P/verdict.txt" && note "probe3 verdict recorded: $(grep '^VERDICT:' "$P/verdict.txt" | head -1)"
}

# ============================================================================
# PROBE 4 — page-one extent, MOS 1.20 vs 3.20 (recon §9-4, closes §7-6)
# ============================================================================
probe4() {
    echo >> "$SUM"
    echo "== probe 4: page-one extent, MOS 1.20 vs MOS 3.20 (§9-4, closes §7-6) ==" | tee -a "$SUM"
    P="$EV/probe4-page1"
    mkdir -p "$P/bbc" "$P/master"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "probe4" ] && return 0

    brc=0
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            "$ROOT/tests/reloc/probe4-page1.c" "$ROOT/tests/reloc/probe4-sp.S" \
            -o "$P/bbc/probe4.bin" < /dev/null > "$P/bbc/build.txt" 2>&1; then
        fail "probe4 model-b build"; brc=1
    else
        pass "probe4 build model-b (C + .init.040 TSX helper)"
    fi
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=master128 -mmode=7 -O0 \
            "$ROOT/tests/reloc/probe4-page1.c" "$ROOT/tests/reloc/probe4-sp.S" \
            -o "$P/master/probe4.bin" < /dev/null > "$P/master/build.txt" 2>&1; then
        fail "probe4 master128 build"; brc=1
    else
        pass "probe4 build master128"
    fi
    [ "$brc" -ne 0 ] && return

    # static ordering proof (decimal-probe pattern): _start == helper < crt0
    {
        echo "# probe4 static ordering (_start must be the .init.040 helper)"
        for m in bbc master; do
            elf="$P/$m/probe4.elf"
            st=$("$NM" "$elf" 2>/dev/null | awk '$3=="_start"{print $1}')
            hp=$("$NM" "$elf" 2>/dev/null | awk '$3=="__bbc_p4_entry"{print $1}')
            ct=$("$NM" "$elf" 2>/dev/null | awk '$3=="__bbc_crt0_init"{print $1}')
            first=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
                    awk '/<_start>:/{f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{print $2;exit}')
            echo "$m: _start=$st helper=$hp crt0=$ct first_insn=$first (informational)"
            if [ -n "$st" ] && [ "$st" = "$hp" ] && [ -n "$ct" ] \
               && [ $((0x$hp)) -lt $((0x$ct)) ]; then
                echo "$m: STATIC OK (_start == helper; helper < crt0 by address — the real gate)"
            else
                echo "$m: STATIC FAIL — entry ordering not as designed (_start=$st helper=$hp crt0=$ct)"
            fi
        done
    } > "$P/static-checks.txt"
    sed 's/^/   /' "$P/static-checks.txt" >> "$SUM"
    if grep -q "STATIC FAIL" "$P/static-checks.txt"; then
        fail "probe4 static ordering — runs skipped (UNAVAILABLE, never a pass)"
        return
    fi

    # discs + runs (both machines)
    for m in bbc master; do
        d="$P/$m"
        [ "$m" = "bbc" ] && { LOAD=0x1900; TO=60; CYC=20000000; MF=""; \
            BOOT=$(printf '*BASIC\rMODE 7\r*RUN P4\rPRINT "RET-"+"OK"'); } \
                       || { LOAD=0xE00; TO=90; CYC=40000000; MF="-master"; \
            BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN P4\rPRINT "RET-"+"OK"'); }
        if ! python3 "$ROOT/tools/mkssd.py" build -o "$d/P4.ssd" -t "RELOC P4" \
                --boot "$BOOT" "P4:$LOAD:$LOAD:$d/probe4.bin" \
                > "$d/disc.txt" 2>&1 \
            || ! python3 "$ROOT/tools/mkssd.py" read "$d/P4.ssd" >> "$d/disc.txt" 2>&1 \
            || [ ! -s "$d/P4.ssd" ]; then
            fail "probe4 $m disc build/read-back (rule 7 — launch skipped)"
            sed 's/^/   /' "$d/disc.txt" >> "$SUM"
            continue
        fi
        pass "probe4 $m disc built + read-back verified"
        run_probe "$d/bjj" "$TO" "$CYC" "$MF" "$d/P4.ssd" \
            "probe4 $m: page-0/page-1 entry snapshot + entry SP (TSX at .init.040)"
        python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
            'P4-START:1' 'P4-SP=:1' 'P4-0 00:1' 'P4-1 00:1' 'P4-OK:1' 'RET-OK:1' \
            > "$RUNDIR/m1check.txt" 2>&1
        mrc=$?
        if [ "$mrc" -eq 0 ] && [ "$RC" -eq 0 ]; then
            pass "probe4 $m: entry snapshot + SP + return health asserted"
        else
            fail "probe4 $m: assertions (rc=$RC, m1check rc=$mrc) — §9: failed run"
        fi
        # extract the measurement data: SP line + the full dump region
        # (P4-0 header, 16 data lines, P4-1 header, 16 data lines) through P4-OK.
        {
            echo "# probe4 $m measurement data:"
            sed -n '/P4-SP=/,/P4-OK/p' "$RUNDIR/stdout-assert.txt" 2>/dev/null
        } > "$d/measurements.txt"
        # entry SP (4-hex) for the probe1/probe2 fill-region safety gate
        grep -aoE 'P4-SP=[0-9A-F]{4}' "$RUNDIR/stdout-assert.txt" 2>/dev/null \
            | head -1 | sed 's/P4-SP=//' > "$d/sp.txt"
    done

    # comparison (both legs must have produced data)
    if [ -s "$P/bbc/measurements.txt" ] && [ -s "$P/master/measurements.txt" ] \
       && grep -aq "P4-SP=" "$P/bbc/measurements.txt" 2>/dev/null \
       && grep -aq "P4-SP=" "$P/master/measurements.txt" 2>/dev/null; then
        python3 - "$P/bbc/measurements.txt" "$P/master/measurements.txt" \
                "$P/comparison.txt" <<'PYEOF'
import re, sys
def parse(path):
    # new dump format: "P4-0 00:" header line, then 16 lines of EXACTLY 32 hex
    # chars (16 bytes each, rows implicit in order); then "P4-1 00:" + 16 lines.
    txt = open(path, 'rb').read().decode('ascii', 'replace')
    sp = re.search(r'P4-SP=([0-9A-F]{4}) P4-SP-DEPTH=(\S+)', txt)
    pages = {}
    i0 = txt.find('P4-0 00:')
    i1 = txt.find('P4-1 00:')
    if i0 >= 0 and i1 > i0:
        pages['0'] = re.findall(r'[0-9A-F]{32}', txt[i0:i1])[:16]
        tail = txt[i1:]
        e = tail.find('P4-OK')
        pages['1'] = re.findall(r'[0-9A-F]{32}', tail[:e] if e >= 0 else tail)[:16]
    return sp, pages
sp_b, pg_b = parse(sys.argv[1])
sp_m, pg_m = parse(sys.argv[2])
def nz(page_lines):
    # count NONZERO BYTES (2-hex-char chunks != "00"); the old per-char count
    # double-counted bytes like "11" (each nonzero char counted per occurrence).
    s = ''.join(page_lines)
    return sum(1 for i in range(0, len(s) - 1, 2) if s[i:i + 2] != '00')
out = []
out.append("# probe 4 comparison — MOS 1.20 (model-b) vs MOS 3.20 (master128)")
out.append("# entry-SP + page snapshots captured at .init.040 (before crt0), both legs.")
if sp_b and sp_m:
    out.append(f"entry SP:  model-b=&{sp_b.group(1)} depth={sp_b.group(2)}   master128=&{sp_m.group(1)} depth={sp_m.group(2)}")
    out.append("  (depth = &0200 - SP = page-1 bytes above the caller's stack pointer at entry)")
for pg in ('0', '1'):
    lb, lm = pg_b.get(pg, []), pg_m.get(pg, [])
    if lb and lm:
        out.append(f"page {pg} nonzero bytes: model-b={nz(lb)}  master128={nz(lm)}")
        # byte-level diff count
        diff = sum(1 for a, b in zip(''.join(lb), ''.join(lm)) if a != b)
        out.append(f"page {pg} differing hex chars: {diff} of {len(''.join(lb))}")
# page-0 &00D0-&00FF specifically (ARM p77: Master differs there)
def slice_page(pages, pg, lo_line, hi_line):
    lines = pages.get(pg, [])
    return ''.join(lines[lo_line:hi_line+1]) if lines else ''
sb0, sm0 = slice_page(pg_b, '0', 13, 15), slice_page(pg_m, '0', 13, 15)  # lines 13-15 = &00D0-&00FF
if sb0 and sm0:
    out.append(f"page-0 &00D0-&00FF: model-b={sb0}  master128={sm0}")
    out.append(f"  identical: {sb0 == sm0}")
open(sys.argv[3], 'w').write('\n'.join(out) + '\n')
print('\n'.join(out))
PYEOF
        sed 's/^/   /' "$P/comparison.txt" >> "$SUM"
        {
            echo "# probe 4 verdict — $(date -u +%FT%TZ)"
            echo "data: comparison.txt (entry SP depth + page nonzero counts + &00D0-&00FF diff)"
            echo "CONFUNDER (recorded): Master boot chain carries *FX2,1/*FX3,5 CLI calls"
            echo "  before *BASIC (beebjit does not patch MOS 3.20); those calls leave stack"
            echo "  residue in page 1. BBC B gets the same routing via ROM-patch defaults"
            echo "  (beebjit main.c OS 1.2 patch) with NO runtime CLI — boot-chain residue"
            echo "  differs by construction. The comparison is suggestive, not a clean A/B;"
            echo "  promote/demote must weigh the SP-depth + page-1 nonzero evidence against"
            echo "  this confounder (and the inherent MOS-version difference)."
        } >> "$P/verdict.txt"
        sed 's/^/   /' "$P/verdict.txt" >> "$SUM"
    else
        fail "probe4 comparison — one or both legs produced no data (UNAVAILABLE, never a pass)"
        {
            echo "# probe 4 verdict — UNAVAILABLE: one/both legs produced no measurement data"
        } >> "$P/verdict.txt"
    fi
}

# ============================================================================
# PAGE SWEEP — per-page MOS-free clobber+survival test (&0400..below base)
# Owner 2026-12-21 expanded window. One independent run per page; verdict from
# survival (boot-chain RET-OK + single boot). Fixture: tests/reloc/reprobe-page.c
# (NO MOS service calls — clobber+readback+RTS-exit only). Extent guard: the
# probe footprint must sit ABOVE the sweep region (fail-fast, skip launch).
# ============================================================================

# extent guard: load base (and hence the whole footprint, which grows up from it)
# must be strictly above the sweep region's top page byte. Returns 0 if safe.
verify_extent() {
    local elf="$1" top="$2" start heap
    start=$("$NM" "$elf" 2>/dev/null | awk '$3=="_start"{print $1}')
    heap=$("$NM" "$elf" 2>/dev/null | awk '$3=="__heap_start"{print $1}')
    [ -z "$start" ] && return 1
    [ $((0x$start)) -le $((top)) ] && return 1
    if [ -n "$heap" ] && [ $((0x$heap)) -le $((top)) ]; then return 1; fi
    return 0
}

# sweep_one <page-hex> <target> <extra-flags> <cycles> <timeout> <load> <top> <mach>
sweep_one() {
    local page="$1" target="$2" extra="$3" cycles="$4" timeout="$5" load="$6" top="$7" mach="$8"
    local P="$SWEEP_EVS/$mach/page-$page"
    mkdir -p "$P"
    local hex="0x$page"

    # rule-7 build: fail-fast, no launch on build failure
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget="$target" -mmode=7 -O0 \
            -DSWEEP_PAGE="$hex" "$ROOT/tests/reloc/reprobe-page.c" \
            -o "$P/probe.bin" < /dev/null > "$P/build.txt" 2>&1; then
        fail "sweep $mach &$page build (launch skipped)"
        sed 's/^/   /' "$P/build.txt" 2>/dev/null >> "$SUM"
        echo "$page UNAVAILABLE build-fail" >> "$SWEEP_EVS/$mach/matrix.txt"
        return
    fi

    # extent guard: footprint above sweep region (fail-fast, skip launch)
    if ! verify_extent "$P/probe.elf" "$top"; then
        fail "sweep $mach &$page extent — footprint not above &$(printf '%04X' "$top") (launch skipped)"
        echo "$page UNAVAILABLE extent-fail" >> "$SWEEP_EVS/$mach/matrix.txt"
        return
    fi

    # disc build + read-back + rule-7 validate (skip launch on any failure)
    local NAME=S
    local BOOT
    if [ "$mach" = "master" ]; then
        BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    else
        BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    fi
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$P/$NAME.ssd" -t "RELOC SWEEP" \
            --boot "$BOOT" "$NAME:$load:$load:$P/probe.bin" \
            > "$P/disc.txt" 2>&1 \
        || ! python3 "$ROOT/tools/mkssd.py" read "$P/$NAME.ssd" >> "$P/disc.txt" 2>&1; then
        fail "sweep $mach &$page disc build/read-back (launch skipped)"
        sed 's/^/   /' "$P/disc.txt" >> "$SUM"
        echo "$page UNAVAILABLE disc-fail" >> "$SWEEP_EVS/$mach/matrix.txt"
        return
    fi
    if [ ! -s "$P/$NAME.ssd" ]; then
        fail "sweep $mach &$page disc missing/empty (launch skipped)"
        echo "$page UNAVAILABLE disc-empty" >> "$SWEEP_EVS/$mach/matrix.txt"
        return
    fi

    # run (ASLR retry-once, meta recorded by run_probe)
    run_probe "$P/bjj" "$timeout" "$cycles" "$extra" "$P/$NAME.ssd" \
        "sweep $mach page &$page (MOS-free clobber+survival)"

    # survival verdict: RET-OK present + single boot = SAFE; reboot/missing = LIVE
    local run_ct ret_ct verdict
    run_ct=$(grep -aoF '>*RUN' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    ret_ct=$(grep -aoF 'RET-OK' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    if [ "$RC" -eq 124 ]; then
        if [ "$ret_ct" -ge 1 ] && [ "$run_ct" -le 1 ]; then
            verdict="RUN-FAILED-TIMEOUT"   # §9: timeout fails; RET-OK present = survived (provisional)
        else
            verdict="MOS-HEALTH-BROKEN"    # hung, no clean return
        fi
    elif [ "$run_ct" -ge 2 ] || [ "$ret_ct" -eq 0 ]; then
        verdict="LIVE"                     # crash/reset: re-boot or missing RET-OK
    elif [ "$RC" -eq 0 ] && [ "$ret_ct" -eq 1 ] && [ "$run_ct" -eq 1 ]; then
        verdict="SAFE"
    else
        verdict="UNAVAILABLE"
    fi

    {
        echo "# sweep $mach page &$page verdict — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "repro: SWEEP_ONLY=$page sh tests/reloc/run-reloc.sh sweep-$mach  (full cmd in $RUNDIR/meta.txt)"
        echo "rc=$RC  *RUN-count=$run_ct  RET-OK-count=$ret_ct"
        echo "VERDICT: $verdict"
    } > "$P/verdict.txt"
    echo "$page $verdict rc=$RC RUN=$run_ct RET=$ret_ct" >> "$SWEEP_EVS/$mach/matrix.txt"
    note "sweep $mach &$page -> $verdict (rc=$RC RUN=$run_ct RET=$ret_ct)"
}

sweep_machine() {
    local mach="$1" pages="$2" target="$3" extra="$4" cycles="$5" timeout="$6" load="$7" top="$8"
    echo >> "$SUM"
    echo "== page sweep: $mach ($target), pages &$pages.., base &$(printf '%04X' "$load") ==" | tee -a "$SUM"
    mkdir -p "$SWEEP_EVS/$mach"
    : > "$SWEEP_EVS/$mach/matrix.txt"
    {
        echo "# page-sweep matrix — $mach — $(date -u +%FT%TZ)"
        echo "# beebjit: $(sed -n 's/#define BEEBJIT_VERSION \"\(.*\)\"/\1/p' "$BJJ/version.h" 2>/dev/null || echo unknown)"
        echo "# ROM hashes: $ROMHASH (pinned-match verified at prereq; see file)"
        echo "# format: <page-hex> <verdict> rc=<rc> RUN=<*RUN-count> RET=<RET-OK-count>"
    } >> "$SWEEP_EVS/$mach/matrix.txt"
    for page in $pages; do
        if [ -n "$SWEEP_ONLY" ] && [ "$page" != "$SWEEP_ONLY" ]; then continue; fi
        sweep_one "$page" "$target" "$extra" "$cycles" "$timeout" "$load" "$top" "$mach"
    done
}

sweep() {
    mkdir -p "$SWEEP_EVS"
    {
        echo "# tree: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
        echo "# dirty paths: $(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    } >> "$SWEEP_EVS/tree-state.txt"
    sweep_machine "bbc"      "$BBC_PAGES"    model-b    ""           20000000 60 0x1900 0x18FF
    sweep_machine "master"   "$MASTER_PAGES" master128  "-master"    40000000 90 0x0E00 0x0DFF
}

# ============================================================================
# PHASE-2 — execution-from-safe-page: copy a benign routine into a selected safe
# page and JSR into it; clean return (RET-OK) proves execution works there.
# Fixture: tests/reloc/exec-from-page.c. Runs on the first page of each machine's
# largest contiguous safe range (cleanly-released language workspace &0400).
# ============================================================================
phase2_one() {
    local page="$1" target="$2" extra="$3" cycles="$4" timeout="$5" load="$6" mach="$7"
    local P="$EV/phase2-exec/$mach/page-$page"
    mkdir -p "$P"
    local hex="0x$page"

    if ! python3 "$ROOT/driver/beebcc.py" -mtarget="$target" -mmode=7 -O0 \
            -DEXEC_PAGE="$hex" "$ROOT/tests/reloc/exec-from-page.c" \
            -o "$P/probe.bin" < /dev/null > "$P/build.txt" 2>&1; then
        fail "phase2 $mach &$page build (launch skipped)"
        sed 's/^/   /' "$P/build.txt" 2>/dev/null >> "$SUM"
        echo "$mach &$page UNAVAILABLE build-fail" >> "$EV/phase2-exec/matrix.txt"
        return
    fi
    # guard: footprint (load base) above EXEC_PAGE so the 3-byte copy can't clobber
    # the running program.
    if ! verify_extent "$P/probe.elf" "$((0x$page))"; then
        fail "phase2 $mach &$page extent — footprint not above exec page (launch skipped)"
        echo "$mach &$page UNAVAILABLE extent-fail" >> "$EV/phase2-exec/matrix.txt"
        return
    fi

    local NAME=S BOOT
    if [ "$mach" = "master" ]; then
        BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    else
        BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s\rPRINT "RET-"+"OK"' "$NAME")
    fi
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$P/$NAME.ssd" -t "RELOC P2X" \
            --boot "$BOOT" "$NAME:$load:$load:$P/probe.bin" \
            > "$P/disc.txt" 2>&1 \
        || ! python3 "$ROOT/tools/mkssd.py" read "$P/$NAME.ssd" >> "$P/disc.txt" 2>&1; then
        fail "phase2 $mach &$page disc build/read-back (launch skipped)"
        sed 's/^/   /' "$P/disc.txt" >> "$SUM"
        echo "$mach &$page UNAVAILABLE disc-fail" >> "$EV/phase2-exec/matrix.txt"
        return
    fi
    if [ ! -s "$P/$NAME.ssd" ]; then
        fail "phase2 $mach &$page disc missing/empty (launch skipped)"
        echo "$mach &$page UNAVAILABLE disc-empty" >> "$EV/phase2-exec/matrix.txt"
        return
    fi

    run_probe "$P/bjj" "$timeout" "$cycles" "$extra" "$P/$NAME.ssd" \
        "phase2 $mach: JSR into &$page (exec-from-safe-page), clean return"

    local run_ct ret_ct verdict
    run_ct=$(grep -aoF '>*RUN' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    ret_ct=$(grep -aoF 'RET-OK' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    if [ "$RC" -eq 124 ]; then
        verdict="RUN-FAILED-TIMEOUT"
    elif [ "$run_ct" -ge 2 ] || [ "$ret_ct" -eq 0 ]; then
        verdict="LIVE"
    elif [ "$RC" -eq 0 ] && [ "$ret_ct" -eq 1 ] && [ "$run_ct" -eq 1 ]; then
        verdict="EXEC-OK"
    else
        verdict="UNAVAILABLE"
    fi
    {
        echo "# phase2 $mach exec from &$page — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "repro: sh tests/reloc/run-reloc.sh phase2  (full cmd in $RUNDIR/meta.txt)"
        echo "rc=$RC  *RUN-count=$run_ct  RET-OK-count=$ret_ct"
        echo "VERDICT: $verdict"
    } > "$P/verdict.txt"
    echo "$mach &$page $verdict rc=$RC RUN=$run_ct RET=$ret_ct" >> "$EV/phase2-exec/matrix.txt"
    note "phase2 $mach &$page -> $verdict (rc=$RC RUN=$run_ct RET=$ret_ct)"
}

phase2() {
    mkdir -p "$EV/phase2-exec"
    : > "$EV/phase2-exec/matrix.txt"
    {
        echo "# phase2 execution-from-safe-page matrix — $(date -u +%FT%TZ)"
        echo "# format: <machine> <page> <verdict> rc=<rc> RUN=<n> RET=<n>"
    } >> "$EV/phase2-exec/matrix.txt"
    phase2_one 0400 model-b    ""       20000000 60 0x1900 bbc
    phase2_one 0400 master128  "-master" 40000000 90 0x0E00 master
}

# ============================================================================
# dispatch — probe4 runs FIRST in `all`/probe1 (entry-SP cross-check for the
# fill-region stack-safety argument). Sweep branches run ONLY the sweep.
# ============================================================================
case "$WHICH" in
    all)          probe4; probe1; probe2; probe3 ;;
    probe1)       probe1 ;;
    probe2)       probe2 ;;
    probe3)       probe3 ;;
    probe4)       probe4 ;;
    sweep)        sweep ;;
    sweep-bbc)    sweep_machine "bbc"    "$BBC_PAGES"    model-b    ""       20000000 60 0x1900 0x18FF ;;
    sweep-master) sweep_machine "master" "$MASTER_PAGES" master128 "-master" 40000000 90 0x0E00 0x0DFF ;;
    phase2)       phase2 ;;
    *)            echo "usage: run-reloc.sh [probe1|probe2|probe3|probe4|sweep|sweep-bbc|sweep-master|phase2|all]" >&2; exit 2 ;;
esac

echo >> "$SUM"
echo "== wave complete — $(date -u +%FT%TZ) ==" | tee -a "$SUM"
echo "evidence: $EV" | tee -a "$SUM"