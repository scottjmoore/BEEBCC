#!/bin/sh
# DEPRECATED (IMPL#5b, 2026-12-16) — DO NOT EXECUTE without reading the
# guard below: fixed RUNIDs + m2-summary.txt truncation would overwrite
# recorded M2 evidence (QA#5 audit baseline). Successors: tests/m2/
# run-m2-bindings.sh (OSRDCH/OSCLI/VERPROB) and tests/m2/run-m2-files.sh
# (BRK probes/OSFIND) — fresh-name evidence policy on ALL paths.
# BeebCC M2 runner — PLAN.md §7 (M2 priorities 1-3): OSBYTE binding +
# on-target measurement, layout probes (ABI [P]->[M] feed), C<->asm interop
# + link-time refusal.
#
# Strategy (AGENTS.md step-budget rule): write once, run once, interpret once.
# Sources: tests/m2/{layout,osbyte,interop-*,neg-zp-asm*}.c/.S.
# Build products: build/m2/<prog>-<opt>/ ; evidence: artifacts/m2/.
#
# Sections:
#   A. host-oracle cross-check (model-independent oracle subset, host gcc)
#   B. layout probe suite x {-O0,-O2,-Os}: per-TU listing, link, NMOS scan,
#      nop-encoding check, measured-value extraction
#   C. osbyte measurement x {-O0,-O2,-Os}: wrapper disassembly proof
#      (osbyte = ldy __rc2 + jmp $FFF4; osbyte16 = jsr sequence), call-site
#      inspection (third arg in __rc2 at all opt levels), NMOS scan
#   D. interop + multi-TU: separately compiled TUs at MIXED opt levels
#      (main -O0, cfuncs -O2, tu2 -Os, asm hand-written), NMOS scan
#   E. negative fixture: asm .zeropage over-allocation MUST fail at link
#      with lld's region/excess report; no image produced (§6 portable
#      profile; run-neg.sh pattern from tests/m1)
#   F. DFS packaging (tools/mkssd.py build + read-back; info.pl optional)
#   G. beebjit runs via tools/m0run.sh (§9 recording) + tools/m1check.py
#      byte-exact counting. BAIL-RETRY CONVENTION (QA#4 addendum,
#      2026-12-16): a beebjit startup bail (exit != 0 + "BAILING" in
#      stderr — host ASLR mmap, not fixture/code) is recorded as a FAILED
#      run (kept, never overwritten) and retried into a FRESH run dir.
#   H. verdict
#
# Verdict: PASS only when every build/scan/negative/run assertion holds.
# UNAVAILABLE is reported honestly and never counted as a pass (§9).
#
# GUARD (IMPL#5b, 2026-12-16): this runner writes FIXED RUNID dirs
# (bjj-osbyte-*, bjj-layout-*, ...) and TRUNCATES artifacts/m2/
# m2-summary.txt on every invocation — re-running it overwrites recorded
# M2 evidence (the IMPL#4 run-2 lesson: fresh naming must cover EVERY
# path, primary and retry). Execution is therefore BLOCKED by default;
# the escape hatch BEEBCC_M2_LEGACY_RUN=1 is for intentional legacy
# reproduction ONLY, and such a re-run must be recorded
# (docs/progress.md). New M2 work: run-m2-bindings.sh / run-m2-files.sh.
if [ "${BEEBCC_M2_LEGACY_RUN:-0}" != "1" ]; then
    echo "run-m2.sh: DEPRECATED — fixed RUNIDs + m2-summary.txt truncation would overwrite recorded M2 evidence." >&2
    echo "Use tests/m2/run-m2-bindings.sh or tests/m2/run-m2-files.sh (fresh-name evidence policy)." >&2
    echo "Intended legacy re-run (record it in docs/progress.md): BEEBCC_M2_LEGACY_RUN=1 sh tests/m2/run-m2.sh" >&2
    exit 1
fi
set -u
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
SUM="$EV/m2-summary.txt"
mkdir -p "$OUT" "$EV"
: > "$SUM"

fail=0
unavail=0

note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }

# Documented NMOS 6502 mnemonic allowlist — same set as tests/m0 and m1.
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

# nmos_scan ELF — allowlist scan of the linked instruction stream
# (executable sections only; embedded data excluded). Sets global FLAGGED.
FLAGGED=""
# Same scan pattern as tests/m1/run-m1.sh (no `local` — M1 style, POSIX sh).
# Sets global FLAGGED (space-separated flagged mnemonics).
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
    echo "# M2 summary — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

# ---- A. host-oracle cross-check ------------------------------------------------
echo >> "$SUM"
echo "== A. host-oracle cross-check (tests/m2/host-oracle.c) ==" >> "$SUM"
ho="$OUT/host-oracle"
mkdir -p "$ho"
if command -v gcc >/dev/null 2>&1; then
    if gcc -O2 -Wall -Wextra -o "$ho/host-oracle" "$ROOT/tests/m2/host-oracle.c" \
            >> "$ho/build.txt" 2>&1 \
       && "$ho/host-oracle" > "$ho/output.txt" 2>&1; then
        note "PASS A: host oracle compiled + ran (output recorded; compared against layout.c oracles at authoring time)"
        sed 's/^/   /' "$ho/output.txt" >> "$SUM"
    else
        note "FAIL A: host oracle build/run failed"; fail=1
        cat "$ho/build.txt" >> "$SUM" 2>/dev/null
    fi
else
    note "UNAVAILABLE A: host gcc not found — oracle cross-check not performed (not a pass)"
    unavail=1
fi

# ---- B. layout probe suite -----------------------------------------------------
echo >> "$SUM"
echo "== B. layout probes x {-O0,-O2,-Os} (tests/m2/layout.c) ==" >> "$SUM"
PROBE_NAMES="01-WIDTHS 02-CHAR 03-CONV 04-PROMOTE 05-SHIFT 06-DIV 07-ARRAY 08-PTRDIFF 09-STRUCT 10-UNION 11-BITFIELD 12-FPTR 13-STATIC 14-WIDER 15-VARIADIC"
for opt in O0 O2 Os; do
    d="$OUT/layout-$opt"
    mkdir -p "$d"
    if ! "$CC" "-$opt" -fno-lto -S "$ROOT/tests/m2/layout.c" -o "$d/layout.s" >> "$SUM" 2>&1; then
        note "FAIL B: layout asm $opt"; fail=1; continue
    fi
    if ! "$CC" "-$opt" "$ROOT/tests/m2/layout.c" -o "$d/layout.img" -Wl,-Map="$d/layout.map" >> "$SUM" 2>&1; then
        note "FAIL B: layout link $opt"; fail=1; continue
    fi
    elf="$d/layout.img.elf"
    {
        echo "-- layout $opt: image_bytes=$(stat -c %s "$d/layout.img")"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL B: layout $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS B-nmos: layout $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL B: layout $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
done

# ---- C. osbyte measurement ------------------------------------------------------
echo >> "$SUM"
echo "== C. osbyte measurement x {-O0,-O2,-Os} (tests/m2/osbyte.c) ==" >> "$SUM"
for opt in O0 O2 Os; do
    d="$OUT/osbyte-$opt"
    mkdir -p "$d"
    if ! "$CC" "-$opt" -fno-lto -S "$ROOT/tests/m2/osbyte.c" -o "$d/osbyte.s" >> "$SUM" 2>&1; then
        note "FAIL C: osbyte asm $opt"; fail=1; continue
    fi
    if ! "$CC" "-$opt" "$ROOT/tests/m2/osbyte.c" -o "$d/osbyte.img" -Wl,-Map="$d/osbyte.map" >> "$SUM" 2>&1; then
        note "FAIL C: osbyte link $opt"; fail=1; continue
    fi
    elf="$d/osbyte.img.elf"
    # Wrapper disassembly proof.
    w1=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
         awk '/<osbyte>:/{f=1;n=0;next} f&&/^[[:space:]]*[0-9a-f]+:/{n++;print $2,$3; if(n==2)exit}')
    w2=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
         awk '/<osbyte16>:/{f=1;n=0;next} f&&/^[[:space:]]*[0-9a-f]+:/{n++;print $2,$3; if(n==6)exit}')
    {
        echo "-- osbyte $opt: image_bytes=$(stat -c %s "$d/osbyte.img")"
        echo "-- wrapper osbyte   [$(echo $w1)]"
        echo "-- wrapper osbyte16 [$(echo $w2 | tr '\n' ';')]"
    } >> "$SUM"
    echo "$w1" | grep -q "ldy" && echo "$w1" | grep -q "fff4" || {
        note "FAIL C: osbyte wrapper $opt not 'ldy __rc2; jmp \$FFF4'"; fail=1; }
    echo "$w2" | grep -q "jsr" && echo "$w2" | grep -q "fff4" && echo "$w2" | grep -q "txa" || {
        note "FAIL C: osbyte16 wrapper $opt missing jsr/fff4/txa sequence"; fail=1; }
    # Call-site inspection: the third argument must reach __rc2 at every level.
    {
        echo "-- call sites (-fno-lto -S listing, 6 lines before each jsr):"
        grep -B6 -E 'jsr[[:space:]]+osbyte' "$d/osbyte.s" | sed 's/^/   /'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL C: osbyte $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS C-nmos: osbyte $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL C: osbyte $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
done

# ---- D. interop + multi-TU (mixed opt levels) -----------------------------------
echo >> "$SUM"
echo "== D. interop + multi-TU, separately compiled TUs at mixed opt levels ==" >> "$SUM"
d="$OUT/interop"
mkdir -p "$d"
note "   TU opt levels: interop-main.c -O0 | interop-cfuncs.c -O2 | interop-tu2.c -Os | interop-asm.S (hand-written); all -fno-lto -c (no cross-TU inlining)"
interop_ok=1
"$CC" -O0 -fno-lto -c "$ROOT/tests/m2/interop-main.c"  -o "$d/interop-main.o"  >> "$d/build.txt" 2>&1 || { note "FAIL D: interop-main compile"; interop_ok=0; fail=1; }
"$CC" -O2 -fno-lto -c "$ROOT/tests/m2/interop-cfuncs.c" -o "$d/interop-cfuncs.o" >> "$d/build.txt" 2>&1 || { note "FAIL D: interop-cfuncs compile"; interop_ok=0; fail=1; }
"$CC" -Os -fno-lto -c "$ROOT/tests/m2/interop-tu2.c"   -o "$d/interop-tu2.o"   >> "$d/build.txt" 2>&1 || { note "FAIL D: interop-tu2 compile"; interop_ok=0; fail=1; }
"$CC" -fno-lto -c "$ROOT/tests/m2/interop-asm.S"       -o "$d/interop-asm.o"   >> "$d/build.txt" 2>&1 || { note "FAIL D: interop-asm assemble"; interop_ok=0; fail=1; }
if [ "$interop_ok" -eq 1 ]; then
    if ! "$CC" "$d/interop-main.o" "$d/interop-cfuncs.o" "$d/interop-tu2.o" "$d/interop-asm.o" \
            -o "$d/interop.img" -Wl,-Map="$d/interop.map" >> "$d/build.txt" 2>&1; then
        note "FAIL D: interop link"; fail=1; interop_ok=0
    fi
fi
if [ "$interop_ok" -eq 1 ]; then
    elf="$d/interop.img.elf"
    {
        echo "-- interop: image_bytes=$(stat -c %s "$d/interop.img")"
        echo "-- cross-TU symbols present:"
        "$NM" "$elf" 2>/dev/null | grep -E " (asm_add2|asm_sum3|asm_call_c2|asm_call_c3|c_mul2|c_sum3|tu2_double|tu2_accum|tu2_global)$" | awk '{printf "   %s %s\n", $1, $3}'
        echo "-- wrapper check: oswrch/osnewl/osbyte/osbyte16 tail jumps:"
        "$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
            awk '/<(oswrch|osnewl|osbyte|osbyte16)>:/{f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{print "   " $2, $3; f=0}'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL D: interop NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS D-nmos: interop NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL D: interop NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
fi

# ---- E. negative fixture: asm zp over-allocation --------------------------------
echo >> "$SUM"
echo "== E. negative: asm .zeropage over-allocation MUST fail (PLAN §6 portable profile) ==" >> "$SUM"
d="$OUT/neg-zp-asm"; r="$EV/neg-zp-asm"
mkdir -p "$d" "$r"
"$CC" -O0 "$ROOT/tests/m2/neg-zp-asm-main.c" "$ROOT/tests/m2/neg-zp-asm.S" \
    -o "$d/neg-zp-asm.img" > "$r/lld-report.txt" 2>&1
rc=$?
if [ "$rc" -ne 0 ] \
   && grep -qE "will not fit in region|overflowed by" "$r/lld-report.txt" \
   && [ ! -s "$d/neg-zp-asm.img" ]; then
    note "PASS E: asm zp-overflow rejected (exit $rc); no image produced"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
else
    note "FAIL E: asm zp-overflow NOT rejected as required (exit $rc)"; fail=1
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
fi

# ---- F. DFS packaging -----------------------------------------------------------
echo >> "$SUM"
echo "== F. DFS packaging (tools/mkssd.py; !Boot route (a), opt 3) ==" >> "$SUM"
INFO_PL="${BEEBCC_INFO_PL:-}"   # user-supplied external tool (mmb_utils info.pl); no in-repo default — set BEEBCC_INFO_PL to enable, else UNAVAILABLE (owner directive 2026-12-21: nothing outside the repo referenced)
pkg() {   # pkg NAME IMGDIR IMG
    name=$1; pdir=$2; img=$3
    ssd="$pdir/$name.ssd"
    [ -s "$img" ] || { note "FAIL F: missing image for $name"; fail=1; return; }
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$name")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$ssd" -t "BEEBCC M2" --boot "$boot" \
            "$name:0x1900:0x1900:$img" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL F: mkssd build $name"; fail=1; return
    fi
    if ! python3 "$ROOT/tools/mkssd.py" read "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL F: mkssd read-back $name"; fail=1; return
    fi
    if [ -f "$INFO_PL" ]; then
        if perl "$INFO_PL" "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
            note "PASS F: $name disc built + dual-verified (mkssd read + info.pl)"
        else
            note "FAIL F: info.pl $name"; fail=1
        fi
    else
        note "PASS F: $name disc built + mkssd read-back (info.pl UNAVAILABLE — not a second verification)"
        unavail=1
    fi
}
for opt in O0 O2 Os; do pkg LAYOUT "$OUT/layout-$opt" "$OUT/layout-$opt/layout.img"; done
for opt in O0 O2 Os; do pkg OSBYTE "$OUT/osbyte-$opt" "$OUT/osbyte-$opt/osbyte.img"; done
[ -s "$OUT/interop/interop.img" ] && pkg INTEROP "$OUT/interop" "$OUT/interop/interop.img"

# ---- G. beebjit runs + assertions ------------------------------------------------
echo >> "$SUM"
echo "== G. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention) ==" >> "$SUM"
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE G: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# run_case RUNID DISK EXPECTED — records via m0run.sh; on a beebjit startup
# bail (exit != 0 + "BAILING" stderr, host ASLR mmap — QA#4 addendum) keeps
# the failed run and retries into a FRESH run dir. Sets RUN_FINAL.
run_case() {
    rid=$1; disc=$2; expected=$3
    RUN_FINAL="$EV/$rid"
    M0RUN_EXPECTED="$expected" sh "$ROOT/tools/m0run.sh" "$EV/$rid" 60 "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles 20000000
    rc=$?
    note "   $rid: beebjit exit $rc"
    if [ "$rc" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4) — recorded as FAILED run per §9; retrying into fresh RUNDIR ${rid}-retry"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/${rid}-retry"
        M0RUN_EXPECTED="$expected" sh "$ROOT/tools/m0run.sh" "$EV/${rid}-retry" 60 "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles 20000000
        rc=$?
        note "   ${rid}-retry: beebjit exit $rc"
    fi
    RUN_RC=$rc
}

# check_run RUNDIR LABEL SPECS... — m1check byte-exact counting.
check_run() {
    rund=$1; label=$2; shift 2
    cf="$rund/m1check.txt"
    python3 "$ROOT/tools/m1check.py" "$rund/stdout.txt" "$@" > "$cf" 2>&1
    crc=$?
    {
        echo "-- $label assertions ($rund):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$crc" -eq 0 ]; then
        note "PASS G: $label stream assertions"
    else
        note "FAIL G: $label stream assertions (exit $crc)"; fail=1
    fi
}

# --- layout runs ---
for opt in O0 O2 Os; do
    disc="$OUT/layout-$opt/LAYOUT.ssd"
    [ -s "$disc" ] || { note "FAIL G: layout $opt disc missing — run skipped (not a pass)"; fail=1; continue; }
    # Build the spec list as separately-quoted arguments: each spec contains
    # a space ("PROBE-NN NAME PASS:1") and MUST stay one argument (pass-1 bug:
    # unquoted expansion word-split it into bare PASS/FAIL specs).
    set -- 'LAYOUT-BEGIN:1' 'LAYOUT-DONE:1'
    for pn in $PROBE_NAMES; do
        set -- "$@" "PROBE-$pn PASS:1" "PROBE-$pn FAIL:0"
    done
    run_case "bjj-layout-$opt" "$disc" "all 15 PROBE-NN PASS, LAYOUT-DONE once, exit 0"
    if [ "$RUN_RC" -eq 0 ]; then
        # extract measured values (byte-safe, M1 pattern)
        {
            echo "-- layout $opt measured values:"
            grep -aoE '(W-(CHAR|INT|LONG|LL|ST|PD|PTR)|S9-(SIZE|OFFB|OFFC|OFFD)|T10-(SIZE|OFFC)|B11-(SIZE|G2)|CHAR-(LT0|U)|FP-SIZE|PD-LOOPSUM|ST-SEQ|VA-S3|VA-S5|W64-PROD)=[0-9A-F,]+' \
                "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
        } >> "$SUM"
        check_run "$RUN_FINAL" "layout-$opt" "$@"
    else
        note "FAIL G: layout $opt run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"; fail=1
    fi
done

# --- osbyte runs ---
for opt in O0 O2 Os; do
    disc="$OUT/osbyte-$opt/OSBYTE.ssd"
    [ -s "$disc" ] || { note "FAIL G: osbyte $opt disc missing — run skipped (not a pass)"; fail=1; continue; }
    run_case "bjj-osbyte-$opt" "$disc" "OSHWM/HIMEM/HIMEM7 measured; BASE_OK; CEILING_7C00; NO_SHADOW; OSBYTE_DONE once"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- osbyte $opt measured values:"
            grep -aoE '(OSHWM|HIMEM|HIMEM7|AP83)=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | sed 's/^/   /'
        } >> "$SUM"
        check_run "$RUN_FINAL" "osbyte-$opt" \
            'OSHWM=:1' 'HIMEM=:1' 'HIMEM7=:1' 'AP83=:1' \
            'BASE_OK:1' 'BASE_BAD:0' 'HIMEM_MATCH:1' 'HIMEM_DIFF:0' \
            'CEILING_7C00:1' 'CEILING_OTHER:0' 'NO_SHADOW:1' 'SHADOWED:0' \
            'OSBYTE_DONE:1'
        # Independent runner-side check: OSHWM <= load base 0x1900.
        oshwm_hex=$(grep -aoE 'OSHWM=[0-9A-F]+' "$RUN_FINAL/stdout.txt" | head -1 | cut -d= -f2)
        if [ -n "$oshwm_hex" ]; then
            oshwm_dec=$((0x$oshwm_hex))
            if [ "$oshwm_dec" -le $((0x1900)) ]; then
                note "PASS G: osbyte $opt independent check OSHWM=&$oshwm_hex <= &1900 (launcher rule load_base >= OSHWM holds)"
            else
                note "FAIL G: osbyte $opt OSHWM=&$oshwm_hex > &1900 — launcher rule would REFUSE this configuration"; fail=1
            fi
        else
            note "FAIL G: osbyte $opt OSHWM value not extractable"; fail=1
        fi
    else
        note "FAIL G: osbyte $opt run failed (exit $RUN_RC — §9)"; fail=1
    fi
done

# --- interop run ---
disc="$OUT/interop/INTEROP.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G: interop disc missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-interop" "$disc" "I01-I04 PASS, INTEROP_DONE once, exit 0"
    if [ "$RUN_RC" -eq 0 ]; then
        check_run "$RUN_FINAL" "interop" \
            'INTEROP-BEGIN:1' 'INTEROP_DONE:1' \
            'PROBE-I01-ADD2 PASS:1' 'PROBE-I01-ADD2 FAIL:0' \
            'PROBE-I02-AC2 PASS:1' 'PROBE-I02-AC2 FAIL:0' \
            'PROBE-I03-SUM3 PASS:1' 'PROBE-I03-SUM3 FAIL:0' \
            'PROBE-I04-TU2 PASS:1' 'PROBE-I04-TU2 FAIL:0'
    else
        note "FAIL G: interop run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi
fi

# ---- H. verdict -------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 builds verified; NMOS scans clean; negative rejected with lld report; discs built + verified; on-target runs + assertions hold." >> "$SUM"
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