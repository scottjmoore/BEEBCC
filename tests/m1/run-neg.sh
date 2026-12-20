#!/bin/sh
# BeebCC M1 — negative fixtures + policy checks + decimal-entry measurement.
# PLAN.md §5 acceptance items 6-7, §6 memory rules, open question Q3.
#
# Companion runner to run-m1.sh — NEVER modifies it, nor the hello/startup
# fixtures. Sections:
#   A. zero-page overflow fixture (neg-zp-overflow.c): link MUST fail nonzero
#      with lld's region/excess report (§5 item 6).
#   B. RAM loaded-overflow: the M0 fixture (tests/m0/overflow-ram.c, 26,000 B
#      loaded array > 25,344 B capacity) under the M1 platform — MUST still
#      fail (§5 item 7). Read-only use of tests/m0.
#   C. runtime-footprint overflow (neg-footprint.c): small load image but
#      .bss + stack exceed the declared capacity — MUST fail (§6:153 file
#      size vs runtime footprint; failing interval + excess reported).
#   D. heap policy: no malloc/free/calloc/realloc symbols in M1 images
#      (§6:165 heap disabled; manifest heap = disabled).
#   E. decimal-entry measurement (Q3): .init.040 probe reads D via PHP/PLA
#      BEFORE crt0's CLD (.init.050), emits 'D0'/'D1', falls through to
#      normal startup; beebjit run records the entry D state with a
#      negative control on the opposite marker.
#
# Products: build/m1/neg-* and build/m1/decimal-*; evidence:
# artifacts/m1/neg-* and artifacts/m1/decimal-*.
# Verdict: PASS only when every negative is rejected as required, the heap
# policy holds, and the decimal state is measured. UNAVAILABLE is reported
# honestly (missing tool) and never counted as a pass (PLAN §9).
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
OUT="$ROOT/build/m1"
EV="$ROOT/artifacts/m1"
SUM="$EV/neg-summary.txt"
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
mkdir -p "$OUT" "$EV"
: > "$SUM"

fail=0
unavail=0

note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }

{
    echo "# M1 negative/policy summary — $(date -u +%FT%TZ)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

# ---- A. zero-page overflow (§5 item 6) ---------------------------------------
echo >> "$SUM"
echo "== A. zp-overflow fixture (tests/m1/neg-zp-overflow.c) ==" >> "$SUM"
d="$OUT/neg-zp-overflow"; r="$EV/neg-zp-overflow"; mkdir -p "$d" "$r"
"$CC" -O0 "$ROOT/tests/m1/neg-zp-overflow.c" -o "$d/neg-zp-overflow.img" \
    > "$r/lld-report.txt" 2>&1
rc=$?
if [ "$rc" -ne 0 ] \
   && grep -qE "will not fit in region|overflowed by" "$r/lld-report.txt" \
   && [ ! -s "$d/neg-zp-overflow.img" ]; then
    note "PASS A: zp-overflow rejected (exit $rc); no image produced"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
else
    note "FAIL A: zp-overflow NOT rejected as required (exit $rc)"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
    fail=1
fi

# ---- B. RAM loaded-overflow: M0 fixture under the M1 platform (§5 item 7) ----
echo >> "$SUM"
echo "== B. M0 RAM-overflow fixture under the M1 platform ==" >> "$SUM"
d="$OUT/neg-ram-m0"; r="$EV/neg-ram-m0"; mkdir -p "$d" "$r"
"$CC" -O0 "$ROOT/tests/m0/overflow-ram.c" -o "$d/overflow-ram.img" \
    > "$r/lld-report.txt" 2>&1
rc=$?
if [ "$rc" -ne 0 ] \
   && grep -qE "will not fit in region|overflowed by" "$r/lld-report.txt" \
   && [ ! -s "$d/overflow-ram.img" ]; then
    note "PASS B: M0 fixture still rejected under the M1 platform (exit $rc)"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
else
    note "FAIL B: M0 overflow-ram NOT rejected under the M1 platform (exit $rc)"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
    fail=1
fi

# ---- C. runtime-footprint overflow (§5 item 7, §6:153) -----------------------
echo >> "$SUM"
echo "== C. runtime-footprint overflow (tests/m1/neg-footprint.c) ==" >> "$SUM"
echo "   design: small load image (NOLOAD .bss), footprint bss 25,000 + stack 2,048 > 25,344" >> "$SUM"
d="$OUT/neg-footprint"; r="$EV/neg-footprint"; mkdir -p "$d" "$r"
"$CC" -O0 "$ROOT/tests/m1/neg-footprint.c" -o "$d/neg-footprint.img" \
    > "$r/lld-report.txt" 2>&1
rc=$?
if [ "$rc" -ne 0 ] \
   && grep -qE "will not fit in region|overflowed by" "$r/lld-report.txt" \
   && [ ! -s "$d/neg-footprint.img" ]; then
    note "PASS C: footprint overflow rejected (exit $rc); no image produced"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
else
    note "FAIL C: footprint overflow NOT rejected (exit $rc)"
    sed 's/^/   /' "$r/lld-report.txt" >> "$SUM"
    fail=1
fi

# ---- D. heap policy (§6:165, manifest heap = disabled) -----------------------
echo >> "$SUM"
echo "== D. heap policy: no allocator symbols in M1 images ==" >> "$SUM"
d="$OUT/neg-heap"; r="$EV/neg-heap-policy"; mkdir -p "$d" "$r"
: > "$r/nm-output.txt"
heap_ok=1
for prog in hello startup; do
    if ! "$CC" -O0 "$ROOT/tests/m1/$prog.c" -o "$d/$prog.img" >> "$r/nm-output.txt" 2>&1; then
        note "FAIL D: build of $prog failed"; heap_ok=0; fail=1; continue
    fi
    "$NM" "$d/$prog.img.elf" | awk '{print $NF}' > "$d/$prog.symbols.txt"
    hits=$(grep -xE 'malloc|free|calloc|realloc|__malloc|__free|__calloc|__realloc' "$d/$prog.symbols.txt" | tr '\n' ' ')
    bnd=$(grep -xE '__heap_start|__heap_default_limit|__heap_end' "$d/$prog.symbols.txt" | tr '\n' ' ')
    {
        echo "-- $prog (fresh -O0 build)"
        echo "   allocator_hits: [${hits:-none}]"
        echo "   boundary_markers_info: [${bnd:-none}] (SDK noinit-sections.ld linker markers; not allocator code)"
    } >> "$r/nm-output.txt"
    if [ -n "$hits" ]; then
        note "FAIL D: $prog contains allocator symbols: $hits"; heap_ok=0; fail=1
    else
        note "PASS D: $prog has no malloc/free/calloc/realloc symbols"
    fi
done
# Also check the run-m1.sh products when present (same policy, earlier builds).
for elf in "$OUT"/hello-O*/hello.img.elf "$OUT"/startup-O*/startup.img.elf; do
    [ -f "$elf" ] || continue
    hits=$("$NM" "$elf" | awk '{print $NF}' |
           grep -xE 'malloc|free|calloc|realloc|__malloc|__free|__calloc|__realloc' | tr '\n' ' ')
    {
        echo "-- $elf (run-m1 product)"
        echo "   allocator_hits: [${hits:-none}]"
    } >> "$r/nm-output.txt"
    if [ -n "$hits" ]; then
        note "FAIL D: $elf contains allocator symbols: $hits"; heap_ok=0; fail=1
    else
        note "PASS D: $(basename "$(dirname "$elf")") image clean"
    fi
done
[ "$heap_ok" -eq 1 ] && note "HEAP POLICY: PASS (heap disabled by construction; SDK libc.a does contain malloc.cc — the check is meaningful)"

# ---- E. decimal-entry measurement (Q3) ---------------------------------------
echo >> "$SUM"
echo "== E. decimal-entry measurement (Q3): D state at entry, before crt0 CLD ==" >> "$SUM"
d="$OUT/decimal-O0"; r="$EV/decimal-static"; run="$EV/decimal-bjj-1"
mkdir -p "$d" "$r"
: > "$r/build.txt"          # fresh evidence log for this run
: > "$r/checks.txt"
if ! "$CC" -O0 "$ROOT/tests/m1/decimal-main.c" "$ROOT/tests/m1/decimal-probe.S" \
        -o "$d/decimal.img" -Wl,-Map="$d/decimal.map" >> "$r/build.txt" 2>&1; then
    note "FAIL E: decimal build failed"; fail=1
elif [ ! -x "$ROOT/build/upstream/beebjit/beebjit" ]; then
    note "UNAVAILABLE E: beebjit not found at build/upstream/beebjit/beebjit — measurement not performed"
    unavail=1
else
    elf="$d/decimal.img.elf"
    probe=$("$NM" "$elf" | awk '$3=="__bbc_decimal_probe"{print $1}')
    crt0=$("$NM" "$elf" | awk '$3=="__bbc_crt0_init"{print $1}')
    start=$("$NM" "$elf" | awk '$3=="_start"{print $1}')
    first=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
            awk '/<_start>:/{f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{print $2;exit}')
    {
        echo "probe=$probe crt0_init=$crt0 _start=$start first_insn_at_start=$first"
        if [ -n "$probe" ] && [ -n "$crt0" ] && [ -n "$start" ] \
           && [ "$start" = "$probe" ] \
           && [ $(( 0x$probe )) -lt $(( 0x$crt0 )) ] \
           && [ "$first" = "php" ]; then
            echo "STATIC: PASS (_start == probe; probe < crt0 cld; first insn php)"
        else
            echo "STATIC: FAIL (ordering/entry not as designed)"
        fi
    } >> "$r/checks.txt"
    if grep -q "STATIC: PASS" "$r/checks.txt"; then
        sed 's/^/   /' "$r/checks.txt" >> "$SUM"
    else
        sed 's/^/   /' "$r/checks.txt" >> "$SUM"
        note "FAIL E: static ordering check failed"; fail=1
    fi

    # NMOS allowlist scan of the decimal image (same allowlist as run-m1.sh;
    # embedded data excluded — objdump -d decodes executable sections only).
    NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "
    "$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$d/decimal.mnemonics.txt"
    flagged=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WHL" in
            *" $m "*) ;;
            *) flagged="$flagged $m" ;;
        esac
    done < "$d/decimal.mnemonics.txt"
    if [ -n "$flagged" ]; then
        note "FAIL E: decimal image NMOS scan FLAGGED:$flagged"; fail=1
    else
        note "PASS E-nmos: decimal image NMOS-clean ($(tr '\n' ' ' < "$d/decimal.mnemonics.txt"))"
    fi

    # DFS packaging (route (a), opt 3 — same as run-m1.sh hello/startup).
    NAME=DECIMAL               # DFS names: 7 chars max, uppercase
    BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s' "$NAME")
    disc_ok=0
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$d/decimal.ssd" -t "BEEBCC M1" \
            --boot "$BOOT" "$NAME:0x1900:0x1900:$d/decimal.img" >> "$r/build.txt" 2>&1; then
        note "FAIL E: mkssd build"; fail=1
    elif ! python3 "$ROOT/tools/mkssd.py" read "$d/decimal.ssd" >> "$r/build.txt" 2>&1; then
        note "FAIL E: mkssd read-back"; fail=1
    else
        note "PASS E-pre: $NAME disc built + read-back verified"
        disc_ok=1
    fi

    # Recorded run (PLAN §9 discipline via tools/m0run.sh) — only when the
    # disc exists (a missing disc must never be run as if it were evidence).
    if [ "$disc_ok" -eq 1 ]; then
    # ASLR startup-bail retry convention (pins.md QA#4; PLAN §9): beebjit
    # 0.9.8 has an intermittent ASLR-dependent startup bail on this host
    # (BAILING marker in stderr, empty stdout, exit 1) — retry ONCE into
    # a FRESH rundir. Both attempts are recorded in $SUM; a second bail
    # fails the run honestly below.
    attempt=1
    while :; do
        run="$EV/decimal-bjj-$attempt"
        sh "$ROOT/tools/m0run.sh" "$run" 60 "$ROOT/build/upstream/beebjit" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$d/decimal.ssd" \
            -cycles 20000000 >> "$SUM" 2>&1
        runrc=$?
        echo "   beebjit exit: $runrc (attempt $attempt)" >> "$SUM"
        if grep -aq "BAILING" "$run/stderr.txt" 2>/dev/null || \
           { [ ! -s "$run/stdout.txt" ] && [ "$runrc" -ne 0 ]; }; then
            if [ "$attempt" -eq 1 ]; then
                note "E: beebjit ASLR startup bail (attempt 1) — retrying once into a fresh rundir (QA#4 convention)"
                attempt=2
                continue
            fi
        fi
        break
    done
    if [ "$runrc" -ne 0 ]; then
        note "FAIL E: beebjit run failed (exit $runrc — timeout/crash/missing output fail the run, PLAN §9)"
        fail=1
    else
        n0=$(grep -ao 'D0' "$run/stdout.txt" | wc -l)
        n1=$(grep -ao 'D1' "$run/stdout.txt" | wc -l)
        echo "   marker counts: D0=$n0 D1=$n1" >> "$SUM"
        if [ "$n0" -eq 1 ] && [ "$n1" -eq 0 ]; then
            result="ENTRY D=0"
        elif [ "$n1" -eq 1 ] && [ "$n0" -eq 0 ]; then
            result="ENTRY D=1"
        else
            result="UNDETERMINED"
        fi
        # Byte-exact assertion with negative control (m1check.py pattern).
        if [ "$result" = "ENTRY D=0" ]; then
            python3 "$ROOT/tools/m1check.py" "$run/stdout.txt" \
                'D0:1' 'D1:0' 'DECIMAL OK:1' > "$r/m1check.txt" 2>&1
        elif [ "$result" = "ENTRY D=1" ]; then
            python3 "$ROOT/tools/m1check.py" "$run/stdout.txt" \
                'D0:0' 'D1:1' 'DECIMAL OK:1' > "$r/m1check.txt" 2>&1
        else
            echo "ambiguous marker: D0=$n0 D1=$n1" > "$r/m1check.txt"
        fi
        sed 's/^/   /' "$r/m1check.txt" >> "$SUM"
        if grep -q "VERDICT: PASS" "$r/m1check.txt" && [ "$result" != "UNDETERMINED" ]; then
            note "PASS E: decimal-entry measured — $result at MOS 1.20 entry (pre-CLD)"
            {
                echo "# decimal-entry measurement verdict (Q3)"
                echo "result: $result"
                echo "method: .init.040 probe (PHP/PLA, bit 3 = D) before crt0 CLD (.init.050)"
                echo "ordering proof: artifacts/m1/decimal-static/checks.txt (_start == probe < crt0)"
                echo "run record: $run/{meta.txt,stdout.txt}"
                echo "assertions: artifacts/m1/decimal-static/m1check.txt (marker once, opposite marker zero, DECIMAL OK once)"
                echo "ABI note (draft for director): MOS 1.20 leaves D=$([ "$result" = "ENTRY D=0" ] && echo 0 || echo 1) at program entry"
                echo "(measured on beebjit os12.rom, !Boot route *BASIC/MODE 7/*RUN). BeebCC startup"
                echo "forces CLD unconditionally at .init.050 (crt0.S), so the C ABI D=0 requirement"
                echo "holds regardless of caller state; the measured value documents the actual caller"
                echo "state and does not change the contract."
            } > "$EV/decimal-verdict.txt"
            sed 's/^/   /' "$EV/decimal-verdict.txt" >> "$SUM"
        else
            note "FAIL E: decimal measurement inconclusive (result=$result)"; fail=1
        fi
    fi
    fi
fi

# ---- Final verdict ------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — negatives rejected with lld reports; heap policy clean; decimal entry measured." >> "$SUM"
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