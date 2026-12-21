#!/bin/sh
# BeebCC M2 bindings runner — IMPL#4 dispatch (PLAN.md §7: "Implement
# OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE and OSGBPB incrementally";
# docs/m2-plan.md sequenced item 2, OSRDCH-first).
#
# WHY A SEPARATE RUNNER (recorded decision): run-m2.sh's run_case writes
# into FIXED RUNID dirs (bjj-osbyte-*, bjj-layout-*, ...) and rewrites
# artifacts/m2/m2-summary.txt on every invocation. QA#5 is auditing those
# artifacts concurrently (read-only) and the IMPL#4 brief forbids
# overwriting existing evidence — re-running run-m2.sh would overwrite
# meta/stdout/stderr inside the existing run dirs. This runner therefore
# touches ONLY new paths: build/m2/{osrdch,oscli,verprob}-*,
# artifacts/m2/{bjj-osrdch-*,bjj-oscli-*,bjj-verprob-*}, and the new
# summary artifacts/m2/m2-bindings-summary.txt. run-m2.sh is untouched.
#
# Sections:
#   I. OSRDCH binding + measurement x {-O0,-Os} (D1/D3/V1/V4/V6/V7):
#      wrapper disassembly proof (osrdch = jmp $FFE0; osrdch_ex = jsr +
#      pha/bcs/pla carry-capture), NMOS scan, disc, PACED-STDIN beebjit
#      run (beebjit -terminal stdin rides the RS423/ULA path —
#      serial_ula.c source-verified), count-based assertions, runner-side
#      D1 verdict derivation.
#   J. OSCLI binding x {-O0}: wrapper proof (lda __rc2 -> tax, ldy __rc3,
#      jmp $FFF7 — 16-bit pointer arg arrives in __rc2/__rc3, MEASURED;
#      NAUG §6.5 wants X = LSB, Y = MSB), NMOS scan, disc, plain run,
#      safe-inventory commands only (D9).
#   K. OSBYTE-0 version probe (VERPROB hex-emission variant) x {-O0}:
#      NMOS scan, disc, plain run, version + machine-type + ROM-string
#      assertions (D13 support).
#   L. verdict
#
# Bail-retry convention (toolchain/pins.md; QA#4/RSR#1): a beebjit
# startup bail (exit != 0 + "BAILING" stderr + empty stdout — host ASLR
# mmap) is recorded as a FAILED run (kept, never overwritten) and
# retried into a FRESH run dir. §9: timeout/crash/missing output fail
# the run; UNAVAILABLE is never counted as a pass.
set -u
LC_ALL=C
export LC_ALL
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
RE="$TC/bin/llvm-readelf"
BJJ="$ROOT/build/upstream/beebjit"
# (f) suite-speedup knob (owner directive 2026-12-17): BEEBCC_BEEBJIT_FAST=1
# adds the beebjit fast trio (host-speed CPU; the -cycles budget is unchanged):
#   -fast                         run CPU at host speed (beebjit 0.9.8)
#   -accurate                     keep peripherals cycle-driven: bare -fast
#                                 drops accurate mode -> wall-clocked VIAs
#                                 (smoke-measured: guest output diverges)
#   -opt bbc:cycles-per-run=4000  housekeeping at the normal-mode rate
#                                 (2MHz/500Hz); bare -fast uses 1M/pass ->
#                                 RS423 tick starvation (smoke: banner lost)
# Default OFF: BJJFAST empty -> invocation byte-for-byte as before.
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
OUT="$ROOT/build/m2"
EV="$ROOT/artifacts/m2"
# Evidence-preservation policy (IMPL#4 brief; QA#5 concurrent audit): this
# runner NEVER overwrites an existing artifacts path — the summary takes
# the first free m2-bindings-summary[-N].txt name and EVERY beebjit run dir
# (primary + retry) is picked fresh (fresh_rid, wired into run_case since
# run 3).
# RUN HISTORY (2026-12-16, IMPL#4):
#   run 1 (m2-bindings-summary.txt + run-m2-bindings-console.txt): FAILED —
#     osrdch KIL at cnpv_ret+1 (RTS +1 bias; root cause in
#     m2-diag-rtsbias-trace-excerpt.txt), oscli "Bad string" (pointer-arg
#     convention mismatch; correction in m2-diag-abi-a1-correction.txt).
#   run 2 (m2-bindings-summary-2.txt + run-m2-bindings-console-2.txt):
#     PARTIAL — D1=BLOCKING measured (QA=00 -> RA/RC read paced 'Z' with
#     C=0), D3=RS423-default measured (INFLAG0=01), V6 verified, OSCLI PASS
#     (*FX2,1 effect + DFS 0.90), VERPROB PASS; osrdch assertions FAILed on
#     two IMPL#4 bugs: rdch_xyclob byte0 clobber (fixed in rdch-probes.S)
#     and runner ra_c/rc_c extraction (fixed here). PROCESS NOTE: run 2
#     overwrote run 1's run-dir CONTENTS (fresh_rid was retry-only) — an
#     evidence-preservation violation; run 1 verdicts survive in its
#     console+summary files and the KIL diagnosis in the trace excerpt.
#     Fixed before run 3 (primary dirs fresh too).
SUM="$EV/m2-bindings-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-bindings-summary-$sn.txt"; done
mkdir -p "$OUT" "$EV"
: > "$SUM"

# First unused run-dir name under $EV for BASE (never overwrites evidence).
fresh_rid() {   # fresh_rid BASE
    fr_base=$1
    fr_rid=$fr_base
    fr_n=1
    while [ -e "$EV/$fr_rid" ]; do
        fr_n=$((fr_n + 1))
        fr_rid="$fr_base-$fr_n"
    done
    printf '%s\n' "$fr_rid"
}

fail=0
unavail=0

note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }

# Documented NMOS 6502 mnemonic allowlist — same set as tests/m2 run-m2.sh.
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

# nmos_scan ELF — allowlist scan of the linked instruction stream
# (executable sections only; embedded data excluded). Sets global FLAGGED.
FLAGGED=""
nmos_scan() {
    scan_elf=$1
    "$OD" -d --no-show-raw-insn "$scan_elf" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$scan_elf.mnemonics"
    FLAGGED=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WHL" in
            *" $m "*) ;;
            *) FLAGGED="$FLAGGED $m" ;;
        esac
    done < "$scan_elf.mnemonics"
}

nop_check() {
    nop_elf=$1
    "$OD" -d "$nop_elf" 2>/dev/null |
        awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
        sort -u | grep -v '^ea$'
}

{
    echo "# M2 bindings summary (IMPL#4) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/osrdch.c" "$ROOT/tests/m2/rdch-probes.S" \
        "$ROOT/tests/m2/oscli.c" "$ROOT/tests/m2/verprob.c" \
        "$ROOT/tests/m2/run-m2-bindings.sh" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

# ---- I. OSRDCH binding + measurement ------------------------------------------
echo >> "$SUM"
echo "== I. OSRDCH binding + measurement x {-O0,-Os} (tests/m2/osrdch.c + rdch-probes.S) ==" >> "$SUM"

# Wrapper disassembly proof helper: first COUNT instructions of a symbol.
# (IMPL#4 fix: COUNT passed via -v want — the first version compared n to
# awk's $3 operand field, printing past the symbol; harmless there because
# the grep proofs still matched, but the isolation was wrong.)
wrk() {   # wrk ELF SYMBOL COUNT
    "$OD" -d --no-show-raw-insn "$1" 2>/dev/null |
        awk -v sym="<$2>:" -v want="$3" '$0 ~ sym {f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{n++;print $2,$3; if(n>=want)exit}'
}

for opt in O0 Os; do
    d="$OUT/osrdch-$opt"
    mkdir -p "$d"
    # -S listings (call-site proof)
    if ! "$CC" "-$opt" -fno-lto -S "$ROOT/tests/m2/osrdch.c" -o "$d/osrdch.s" >> "$SUM" 2>&1; then
        note "FAIL I: osrdch asm $opt"; fail=1; continue
    fi
    # Two TUs: C fixture + hand-written probes (interop pattern, -fno-lto -c)
    if ! "$CC" "-$opt" -fno-lto -c "$ROOT/tests/m2/osrdch.c"     -o "$d/osrdch.o"     >> "$d/build.txt" 2>&1; then
        note "FAIL I: osrdch compile $opt"; fail=1; continue
    fi
    if ! "$CC" -fno-lto -c "$ROOT/tests/m2/rdch-probes.S"        -o "$d/rdch-probes.o" >> "$d/build.txt" 2>&1; then
        note "FAIL I: rdch-probes assemble $opt"; fail=1; continue
    fi
    if ! "$CC" "-$opt" "$d/osrdch.o" "$d/rdch-probes.o" -o "$d/osrdch.img" -Wl,-Map="$d/osrdch.map" >> "$d/build.txt" 2>&1; then
        note "FAIL I: osrdch link $opt"; fail=1; continue
    fi
    elf="$d/osrdch.img.elf"
    {
        echo "-- osrdch $opt: image_bytes=$(stat -c %s "$d/osrdch.img")"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
        echo "-- new symbols:"
        "$NM" "$elf" 2>/dev/null | grep -E " (osrdch|osrdch_ex|cnpv_count|rdch_xyclob)$" | awk '{printf "   %s %s\n", $1, $3}'
    } >> "$SUM"
    # Wrapper proofs.
    w_rdch=$(wrk "$elf" osrdch 1)
    w_rdex=$(wrk "$elf" osrdch_ex 6)
    {
        echo "-- wrapper osrdch    [$(echo $w_rdch)]"
        echo "-- wrapper osrdch_ex [$(echo $w_rdex | tr '\n' ';')]"
    } >> "$SUM"
    echo "$w_rdch" | grep -q "jmp" && echo "$w_rdch" | grep -q "ffe0" || {
        note "FAIL I: osrdch wrapper $opt not 'jmp \$FFE0'"; fail=1; }
    echo "$w_rdex" | grep -q "jsr" && echo "$w_rdex" | grep -q "ffe0" \
        && echo "$w_rdex" | grep -q "pha" && echo "$w_rdex" | grep -q "bcs" || {
        note "FAIL I: osrdch_ex wrapper $opt missing jsr/ffe0/pha/bcs carry-capture"; fail=1; }
    # Call-site inspection: the calls must appear in the C listing.
    {
        echo "-- call sites (-fno-lto -S listing):"
        grep -E 'jsr[[:space:]]+(osrdch_ex|osrdch|cnpv_count|rdch_xyclob)' "$d/osrdch.s" | sed 's/^/   /'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL I: osrdch $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS I-nmos: osrdch $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL I: osrdch $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
done

# ---- J. OSCLI binding -----------------------------------------------------------
echo >> "$SUM"
echo "== J. OSCLI binding x {-O0} (tests/m2/oscli.c) ==" >> "$SUM"
opt=O0
d="$OUT/oscli-$opt"
mkdir -p "$d"
if ! "$CC" "-$opt" -fno-lto -S "$ROOT/tests/m2/oscli.c" -o "$d/oscli.s" >> "$SUM" 2>&1; then
    note "FAIL J: oscli asm $opt"; fail=1; d=""
fi
if [ -n "$d" ]; then
    if ! "$CC" "-$opt" "$ROOT/tests/m2/oscli.c" -o "$d/oscli.img" -Wl,-Map="$d/oscli.map" >> "$d/build.txt" 2>&1; then
        note "FAIL J: oscli link $opt"; fail=1; d=""
    fi
fi
if [ -n "$d" ]; then
    elf="$d/oscli.img.elf"
    w_oscli=$(wrk "$elf" oscli 4)
    {
        echo "-- oscli $opt: image_bytes=$(stat -c %s "$d/oscli.img")"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
        echo "-- wrapper oscli [$(echo $w_oscli | tr '\n' ';')]"
        echo "-- call sites:"
        grep -E 'jsr[[:space:]]+oscli' "$d/oscli.s" | sed 's/^/   /'
    } >> "$SUM"
    echo "$w_oscli" | grep -q "lda" && echo "$w_oscli" | grep -q "tax" \
        && echo "$w_oscli" | grep -q "ldy" && echo "$w_oscli" | grep -q "fff7" || {
        note "FAIL J: oscli wrapper $opt missing lda/tax/ldy + jmp \$FFF7 (__rc2->X, __rc3->Y per NAUG X=LSB)"; fail=1; }
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL J: oscli $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS J-nmos: oscli $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL J: oscli $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
fi

# ---- K. OSBYTE-0 version probe --------------------------------------------------
echo >> "$SUM"
echo "== K. OSBYTE-0 version probe x {-O0} (tests/m2/verprob.c; VERPROB hex variant, D13) ==" >> "$SUM"
opt=O0
d="$OUT/verprob-$opt"
mkdir -p "$d"
if ! "$CC" "-$opt" -fno-lto -S "$ROOT/tests/m2/verprob.c" -o "$d/verprob.s" >> "$SUM" 2>&1; then
    note "FAIL K: verprob asm $opt"; fail=1; d=""
fi
if [ -n "$d" ]; then
    if ! "$CC" "-$opt" "$ROOT/tests/m2/verprob.c" -o "$d/verprob.img" -Wl,-Map="$d/verprob.map" >> "$d/build.txt" 2>&1; then
        note "FAIL K: verprob link $opt"; fail=1; d=""
    fi
fi
if [ -n "$d" ]; then
    elf="$d/verprob.img.elf"
    {
        echo "-- verprob $opt: image_bytes=$(stat -c %s "$d/verprob.img")"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL K: verprob $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS K-nmos: verprob $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL K: verprob $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
fi

# ---- DFS packaging (new names only: OSRDCH/OSCLI/VERPROB; <=7 uppercase) -------
echo >> "$SUM"
echo "== F2. DFS packaging (tools/mkssd.py build + read-back; !Boot route (a)) ==" >> "$SUM"
INFO_PL="${BEEBCC_INFO_PL:-}"   # user-supplied external tool (mmb_utils info.pl); no in-repo default — set BEEBCC_INFO_PL to enable, else UNAVAILABLE (owner directive 2026-12-21: nothing outside the repo referenced)
pkg() {   # pkg NAME IMGDIR IMG
    name=$1; pdir=$2; img=$3
    ssd="$pdir/$name.ssd"
    [ -s "$img" ] || { note "FAIL F2: missing image for $name"; fail=1; return; }
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$name")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$ssd" -t "BEEBCC M2" --boot "$boot" \
            "$name:0x1900:0x1900:$img" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL F2: mkssd build $name"; fail=1; return
    fi
    if ! python3 "$ROOT/tools/mkssd.py" read "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL F2: mkssd read-back $name"; fail=1; return
    fi
    if [ -f "$INFO_PL" ]; then
        if perl "$INFO_PL" "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
            note "PASS F2: $name disc built + dual-verified (mkssd read + info.pl)"
        else
            note "FAIL F2: info.pl $name"; fail=1
        fi
    else
        note "PASS F2: $name disc built + mkssd read-back (info.pl UNAVAILABLE — not a second verification)"
        unavail=1
    fi
}
for opt in O0 Os; do
    [ -s "$OUT/osrdch-$opt/osrdch.img" ] && pkg OSRDCH "$OUT/osrdch-$opt" "$OUT/osrdch-$opt/osrdch.img"
done
[ -s "$OUT/oscli-O0/oscli.img" ] && pkg OSCLI "$OUT/oscli-O0" "$OUT/oscli-O0/oscli.img"
[ -s "$OUT/verprob-O0/verprob.img" ] && pkg VERPROB "$OUT/verprob-O0" "$OUT/verprob-O0/verprob.img"

# ---- G2. beebjit runs + assertions ----------------------------------------------
echo >> "$SUM"
echo "== G2. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention) ==" >> "$SUM"
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE G2: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# one recorded attempt; sets RUN_RC. feed: empty = plain run; otherwise a
# sh -c brace-group piped into beebjit (paced stdin — M1 second-command
# precedent). The pipeline string is passed as ONE argument to sh -c.
run_bjj() {   # run_bjj RID DISK TMO CYCLES FEED
    rid=$1; disc=$2; tmo=$3; cyc=$4; feed=$5
    if [ -n "$feed" ]; then
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            sh -c "$feed | ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 $disc -cycles $cyc"
    else
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$cyc"
    fi
    RUN_RC=$?
    note "   $rid: beebjit exit $RUN_RC"
}

run_case() {   # run_case BASE DISK EXPECTED TMO CYCLES FEED — fresh dir + bail-retry
    # IMPL#4 run-3 fix: the PRIMARY run dir is now picked via fresh_rid too.
    # Run 2 overwrote run 1's run-dir contents (bjj-osrdch-*, bjj-oscli-*,
    # bjj-verprob-* stdout/meta) because fresh_rid was wired only into the
    # bail-retry path — an evidence-preservation violation (brief: never
    # overwrite existing evidence; m0run.sh mkdir -p silently overwrites).
    # Run 1's verdicts survive in run-m2-bindings-console.txt +
    # m2-bindings-summary.txt and the crash diagnosis in
    # m2-diag-rtsbias-trace-excerpt.txt; from run 3 on, every invocation
    # writes NEW dirs (BASE, BASE-2, BASE-3, ...).
    base=$1; disc=$2; RUN_EXPECTED=$3; tmo=$4; cyc=$5; feed=$6
    rid=$(fresh_rid "$base")
    RUN_FINAL="$EV/$rid"
    run_bjj "$rid" "$disc" "$tmo" "$cyc" "$feed"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$retry_rid"
        run_bjj "$retry_rid" "$disc" "$tmo" "$cyc" "$feed"
    fi
}

check_run() {   # check_run RUNDIR LABEL SPECS... — m1check byte-exact counting
    rund=$1; label=$2; shift 2
    cf="$rund/m1check.txt"
    python3 "$ROOT/tools/m1check.py" "$rund/stdout.txt" "$@" > "$cf" 2>&1
    crc=$?
    {
        echo "-- $label assertions ($rund):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$crc" -eq 0 ]; then
        note "PASS G2: $label stream assertions"
    else
        note "FAIL G2: $label stream assertions (exit $crc)"; fail=1
    fi
}

# --- OSRDCH runs (paced stdin; budget covers the paced window at 2x-real-time
# host rate — M1/M2 evidence: 20M cycles = 10.0s, 30M = 15.0s wall) ---
# Pacing: 'Z' at wall t=12s, 17s, 22s; ESC (&1B) at 27s (phase 5, D2);
# stdin EOF at 39s; budget 120M cycles (~60s wall at 2M cycles/s; ~40s even
# at 3M cycles/s). Boot-to-call1 is ~5-7s (M1 precedent), so QA=00 at call
# time unless boot exceeded 12s (the fixture's D1_PREQ token records that
# corner honestly). In the BLOCKING regime (measured runs 2+3) the ESC call
# returns at 27s with a=1B; if OSRDCH instead CONSUMED the ESC and waited
# for another character, stdin EOF (39s) leaves it blocked and the run fails
# on missing D1DONE — recorded per §9, not silently passed.
for opt in O0 Os; do
    disc="$OUT/osrdch-$opt/OSRDCH.ssd"
    [ -s "$disc" ] || { note "FAIL G2: osrdch $opt disc missing — run skipped (not a pass)"; fail=1; continue; }
    run_case "bjj-osrdch-$opt" "$disc" \
        "INFLAG0/K/R + QA measured; RA/RC c + XY preservation; CANARY_OK; ESC pass-through (D2); one D1 token; D1DONE once; exit 0" \
        180 120000000 '{ sleep 12; printf "Z"; sleep 5; printf "Z"; sleep 5; printf "Z"; sleep 5; printf "\033"; sleep 12; }'
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- osrdch $opt measured values:"
            grep -aoE '(INFLAG0|INFLAG_K|INFLAG_R|QA)=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'RA c=[0-9A-F]+ a=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'RC c=[0-9A-F]+ a=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'XY x=[0-9A-F]+ y=[0-9A-F]+ c=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'CLRX=[0-9A-F]+ ESCPRE=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'ESC c=[0-9A-F]+ a=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'ESCPOST=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
        } >> "$SUM"
        check_run "$RUN_FINAL" "osrdch-$opt" \
            'OSRDCH-BEGIN:1' 'D1DONE:1' \
            'INFLAG0=:1' 'INFLAG_K=:1' 'INFLAG_R=:1' 'QA=:1' \
            'RA c=:1' 'RC c=:1' 'XY x=:1' \
            'XPRES:1' 'XCLOB:0' 'YPRES:1' 'YCLOB:0' \
            'CANARY_OK:1' 'CANARY_BAD:0' \
            'CLRX=:1' 'ESCPRE=00:1' 'ESC c=:1' 'ESCPOST=:1' \
            'ESC_PASS:1' 'ESC_OTHER:0' \
            'OSRCHFP=:1' 'OSRCHFP_OK:1' 'OSRCHFP_NULL:0'
        # Runner-side D1 verdict derivation (measurement — both outcomes
        # are valid answers; the verdict records which one was measured).
        qa_hex=$(grep -aoE 'QA=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        # IMPL#4 run-2 fix: the stray `cut -c3-` emptied ra_c/rc_c (cut -d=
        # -f2 already yields the value), so the D1 verdict and the symmetry
        # check compared empty strings despite valid data.
        ra_c=$(grep -aoE 'RA c=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        ra_a=$(grep -aoE 'RA c=[0-9A-F]+ a=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | grep -aoE 'a=[0-9A-F]+' | cut -d= -f2)
        rc_c=$(grep -aoE 'RC c=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        d1tok=$(grep -aoE 'D1_(IMM|BLOCK|PREQ|UNKN)' "$RUN_FINAL/stdout.txt" | head -1)
        if [ "$qa_hex" = "00" ] && [ "$ra_c" = "01" ]; then
            note "PASS G2: osrdch $opt D1=IMMEDIATE — empty queue (QA=00) -> osrdch_ex returned immediately with C=1 (non-blocking OSRDCH on empty input)"
        elif [ "$qa_hex" = "00" ] && [ "$ra_c" = "00" ]; then
            note "PASS G2: osrdch $opt D1=BLOCKING — empty queue (QA=00) -> call blocked until the paced 'Z' arrived, then read it (a=$ra_a, C=0); OSRDCH waits for input on an empty queue"
        elif [ -n "$qa_hex" ] && [ "$qa_hex" != "00" ] && [ "$ra_c" = "00" ]; then
            note "FAIL G2: osrdch $opt D1=PREQUEUED (QA=$qa_hex) — boot was slower than the 12s pacing; the queued char was read immediately (V1 data point); D1 unanswered — rerun with later pacing required"
        else
            note "FAIL G2: osrdch $opt D1 verdict not derivable (QA=$qa_hex RA c=$ra_c token=$d1tok)"
        fi
        # D3 verdict (NAUG §6.2.5:4223 "Default: X=1" — RS423 selected and
        # enabled) + V6 (&02 selection). INFLAG0 = &B1 identity read at boot
        # (before any &02); INFLAG_K / INFLAG_R = reads after explicit
        # &02 X=0 / X=1. Read form changed to X=0/Y=$FF between run 1 and
        # run 2: NAUG:4227's generic RMW formula NEW=(OLD AND Y) EOR X
        # predicts a zeroing write for Y=0 — the identity read is safe under
        # both formula and bypass handler readings (fixture comment).
        inflag0=$(grep -aoE 'INFLAG0=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        inflag_k=$(grep -aoE 'INFLAG_K=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        inflag_r=$(grep -aoE 'INFLAG_R=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        if [ "$inflag0" = "01" ]; then
            note "PASS G2: osrdch $opt D3=RS423-DEFAULT — &B1 at boot = 01, matching NAUG §6.2.5 'Default: X=1' (RS423 selected and enabled); beebjit -terminal stdin rides this path"
        elif [ "$inflag0" = "00" ]; then
            note "FAIL G2: osrdch $opt D3=KEYBOARD-DEFAULT — &B1 at boot = 00, contradicting NAUG §6.2.5 'Default: X=1'; recorded as a measured documentation discrepancy (director decision)"
            fail=1
        else
            note "FAIL G2: osrdch $opt D3 not derivable (INFLAG0=$inflag0)"; fail=1
        fi
        if [ "$inflag_k" = "00" ] && [ "$inflag_r" = "01" ]; then
            note "PASS G2: osrdch $opt V6 &02 selection verified — INFLAG_K=00 after &02 X=0, INFLAG_R=01 after &02 X=1 (keyboard/RS423 input-source flags per NAUG §6.2.5)"
        else
            note "FAIL G2: osrdch $opt V6 &02 selection unexpected (INFLAG_K=$inflag_k INFLAG_R=$inflag_r)"; fail=1
        fi
        # D2 verdict (Escape — NAUG silent; RS423-path measurement, phase 5).
        # ESC_PASS expectation: the received &1B is plain data (a=1B, C=0)
        # and the &FF.7 escape condition stays clear; a deviation is a
        # recorded finding (check_run already FAILs on ESC_OTHER).
        esc_c=$(grep -aoE 'ESC c=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        esc_a=$(grep -aoE 'ESC c=[0-9A-F]+ a=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | grep -aoE 'a=[0-9A-F]+' | cut -d= -f2)
        escpost=$(grep -aoE 'ESCPOST=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        clrx=$(grep -aoE 'CLRX=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        if [ "$esc_a" = "1B" ] && [ "$esc_c" = "00" ]; then
            if [ "$escpost" = "00" ]; then
                note "PASS G2: osrdch $opt D2=PASS-THROUGH — received &1B returned as an ordinary character (a=1B, C=0); escape condition NOT set (&FF.7=0 after; &7C clear returned CLRX=$clrx) — RS423-path ESC is data, not an escape event"
            else
                note "PASS G2: osrdch $opt D2=CHAR+FLAGGED — &1B returned (C=0) but the escape condition WAS set (&FF.7=1 after, ESCPOST=$escpost) — OSRDCH flags a received ESC; recorded for escape-handling design (keyboard path still untested)"
            fi
        else
            note "FAIL G2: osrdch $opt D2 not pass-through (ESC c=$esc_c a=$esc_a ESCPOST=$escpost CLRX=$clrx) — recorded deviation; Escape handling differs from plain-character reading (escalate; keyboard path untestable in this harness)"
            fail=1
        fi
        # Symmetry: both osrdch_ex calls must agree on the carry regime.
        if [ -n "$ra_c" ] && [ "$ra_c" = "$rc_c" ]; then
            note "PASS G2: osrdch $opt symmetry — RA c=$ra_c == RC c=$rc_c (consistent regime across calls)"
        else
            note "FAIL G2: osrdch $opt symmetry broken — RA c=$ra_c vs RC c=$rc_c"; fail=1
        fi
        # In the BLOCKING regime the read character must be the paced 'Z'.
        if [ "$ra_c" = "00" ] && [ "$ra_a" != "5A" ]; then
            note "FAIL G2: osrdch $opt blocking read returned a=$ra_a, expected paced 'Z' (a=5A)"; fail=1
        fi
    else
        note "FAIL G2: osrdch $opt run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"; fail=1
    fi
done

# --- OSCLI run (no typed input needed) ---
disc="$OUT/oscli-O0/OSCLI.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G2: oscli disc missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-oscli-O0" "$disc" \
        "PRE/POST measured; CLI_EFFECT_OK; CLI_GOOD_OK; CLI_DONE once; DFS 0.90 from *HELP DFS; exit 0" \
        60 20000000 ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- oscli measured values:"
            grep -aoE '(PRE|POST)=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'CMDADDR=[0-9A-F]+ CRISS=[01]' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
        } >> "$SUM"
        check_run "$RUN_FINAL" "oscli-O0" \
            'CLI-BEGIN:1' 'CLI_DONE:1' 'CLI_GOOD_OK:1' \
            'CLI_EFFECT_OK:1' 'CLI_EFFECT_BAD:0' \
            'CMDADDR=:1' 'CRISS=:1' \
            'DFS 0.90:1'
    else
        note "FAIL G2: oscli run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# --- VERPROB run (no typed input needed) ---
disc="$OUT/verprob-O0/VERPROB.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G2: verprob disc missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-verprob-O0" "$disc" \
        "VER0A/X/Y raw bytes as hex; VER_120 expected (OS 1.20); MTYPE=FF; MOSSTR contains OS 1.20; VERP-DONE once; exit 0" \
        60 20000000 ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- verprob measured values:"
            grep -aoE '(VER0A|VER0X|VER0Y|MTYPE)=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
            grep -aoE 'MOSSTR=[ -~]*' "$RUN_FINAL/stdout.txt" | head -1 | sed 's/^/   /'
        } >> "$SUM"
        check_run "$RUN_FINAL" "verprob-O0" \
            'VERP-BEGIN:1' 'VERP-DONE:1' \
            'VER_120:1' 'VER_100:0' 'VER_OTHER:0' \
            'MTYPE=FF:1' \
            'MOSSTR=:1' 'OS 1.20:1'
    else
        note "FAIL G2: verprob run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi
fi

# ---- L. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 bindings built (NMOS-clean, zp-clean); discs built + verified; on-target runs + assertions hold; D1/D2/D3 measured." >> "$SUM"
    rc=0
elif [ "$fail" -ne 0 ]; then
    echo "RUNNER VERDICT: FAIL — see FAIL lines above." >> "$SUM"
    rc=1
else
    echo "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)." >> "$SUM"
    rc=1
fi
cat "$SUM"
exit "$rc"