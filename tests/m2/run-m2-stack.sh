#!/bin/sh
# BeebCC M2 stack direction/alignment runner — freeze-prep P2 (ABI §1
# "Stack direction / alignment" [P residual] row; PLAN §6:165 "Budget
# page-one return addresses, nested MOS calls and interrupt headroom
# separately from the RAM-based C stack. Measure both with debug
# instrumentation"; docs/hwsp-adjudication.md §5.3 context).
#
# WHY A SEPARATE RUNNER (run-m2-osword.sh precedent): every existing m2
# runner either writes FIXED RUNID dirs or is deprecated (run-m2.sh
# guard). This runner touches ONLY new paths:
#   build/m2/stack-*   artifacts/m2/bjj-stk-*[-N][-retry]
#   artifacts/m2/m2-stack-summary[-N].txt
# fresh_rid picks a NEW dir for EVERY path including the bail-retry.
#
# Sections:
#   I. Build (stkprobe.c -O0 + stkprobe-asm.S): zp-clean proofs (.zp
#      sizes 0, __rc31=8f), __rc4/__rc5 ADJACENCY (the indirect-addressing
#      assumption — imag-regs.ld consecutive pair; the runner verifies
#      before trusting the probe's staged-pointer read), stack region
#      from the link map, call-site listing, NMOS scan, NOP-encoding.
#   II. DFS packaging (mkssd build + read-back; !BOOT route (a)).
#   III. beebjit run (plain — no paced input) + verdict derivation:
#      direction / addressing / balance / entry cross-reference (run-4
#      HWSP=&F1) / per-frame hw+sw costs / SWSP-vs-__stack convention /
#      alignment parity record. Bail-retry convention (QA#4/RSR#1).
#   IV. verdict
#
# §9: timeout/crash/missing output fail the run; UNAVAILABLE is never
# counted as a pass. ADR 0003: the measurements are the evidence; the
# 6502-architecture claims are cited, and divergences are recorded.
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
DFSROM="$BJJ/roms/DFS-0.9.rom"
DFSEXP="ea8230cf"          # m0-inventory general/dfs09.rom sha256 prefix

SUM="$EV/m2-stack-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-stack-summary-$sn.txt"; done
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

# Documented NMOS 6502 mnemonic allowlist — same set as the other m2
# runners.
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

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

gval() { grep -aoE "$2" "$1" 2>/dev/null | head -1 | cut -d= -f2; }

# DFS ROM hash — header + per-run meta.txt (P2/D3 convention).
if [ -f "$DFSROM" ]; then
    DFSSH=$(sha256sum "$DFSROM" | cut -d' ' -f1)
    case "$DFSSH" in
        "$DFSEXP"*) DFSHOK=1 ;;
        *)          DFSHOK=0 ;;
    esac
else
    DFSSH="MISSING"
    DFSHOK=0
fi

# beebjit version per run (git metadata; pins.md: v0.9.8 = 0921eda).
if [ -d "$BJJ/.git" ]; then
    BJJSHORT=$(git -C "$BJJ" rev-parse --short HEAD 2>/dev/null || echo unknown)
    BJJTAG=$(git -C "$BJJ" describe --tags 2>/dev/null || echo none)
else
    BJJSHORT="nogit"
    BJJTAG="nogit"
fi

{
    echo "# M2 stack direction/alignment summary (freeze-prep P2 — ABI §1 stack row) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries (uncommitted dispatch work)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP — m0-inventory general/dfs09.rom)"
    echo "# beebjit: $BJJ — git short HEAD $BJJSHORT, describe: $BJJTAG (pins.md v0.9.8 = 0921eda)"
    echo "# seed: N/A (deterministic fixtures — no paced input; runs replay given the same disc+image)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/stkprobe.c" "$ROOT/tests/m2/stkprobe-asm.S" \
        "$ROOT/tests/m2/run-m2-stack.sh" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / RECORDED / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- I. Build + layout proofs ---------------------------------------------------
echo >> "$SUM"
echo "== I. Build + layout proofs (tests/m2/stkprobe.c -O0 + stkprobe-asm.S) ==" >> "$SUM"

d="$OUT/stack"
mkdir -p "$d"
build_ok=1
if ! "$CC" -O0 -fno-lto -S "$ROOT/tests/m2/stkprobe.c" -o "$d/stkprobe.s" >> "$d/build.txt" 2>&1; then
    note "FAIL I: stkprobe asm listing"; fail=1; build_ok=0
fi
if ! "$CC" -O0 -fno-lto -c "$ROOT/tests/m2/stkprobe.c"     -o "$d/stkprobe.o"     >> "$d/build.txt" 2>&1; then
    note "FAIL I: stkprobe compile"; fail=1; build_ok=0
fi
if ! "$CC" -fno-lto -c "$ROOT/tests/m2/stkprobe-asm.S"     -o "$d/stkprobe-asm.o" >> "$d/build.txt" 2>&1; then
    note "FAIL I: stkprobe-asm assemble"; fail=1; build_ok=0
fi
if [ "$build_ok" -eq 1 ]; then
    if ! "$CC" -O0 "$d/stkprobe.o" "$d/stkprobe-asm.o" -o "$d/stack.img" -Wl,-Map="$d/stack.map" >> "$d/build.txt" 2>&1; then
        note "FAIL I: stack link"; fail=1; build_ok=0
    fi
fi
if [ "$build_ok" -eq 1 ]; then
    elf="$d/stack.img.elf"
    {
        echo "-- stack: image_bytes=$(stat -c %s "$d/stack.img") disc_sha256=$(sha256sum "$d/stack.img" | cut -d' ' -f1)"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
    } >> "$SUM"
    # __rc4/__rc5 adjacency — the probe's staged-pointer read relies on the
    # consecutive pair (imag-regs.ld: __rc4=__rc3+1, __rc5=__rc4+1).
    rc4a=$("$NM" "$elf" 2>/dev/null | awk '$3=="__rc4"{print $1}')
    rc5a=$("$NM" "$elf" 2>/dev/null | awk '$3=="__rc5"{print $1}')
    if [ -n "$rc4a" ] && [ -n "$rc5a" ] && [ $((0x$rc5a - 0x$rc4a)) -eq 1 ]; then
        note "PASS I-adj: __rc4=&$rc4a / __rc5=&$rc5a consecutive (indirect-addressing staging legal)"
    else
        note "FAIL I-adj: __rc4/__rc5 not adjacent or absent (rc4=$rc4a rc5=$rc5a) — the probe's ($rc4),Y read would target the wrong pair"
        fail=1
    fi
    # Call-site inspection: the probe calls must appear in the C listing.
    {
        echo "-- call sites (-fno-lto -S listing):"
        grep -E 'jsr[[:space:]]+(stk_sp|stk_hw_sent)' "$d/stkprobe.s" | sed 's/^/   /'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL I: stack NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS I-nmos: stack NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL I: stack NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
    # Software-stack region from the link map (stack.S .noinit).
    {
        echo "-- link-map stack region (stack_start/__stack):"
        grep -aE 'stack_start|__stack' "$d/stack.map" | sed 's/^/   /'
    } >> "$SUM"
fi

# ---- II. DFS packaging (new names only: STK; <=7 uppercase) ----------------------
echo >> "$SUM"
echo "== II. DFS packaging (tools/mkssd.py build + read-back; !BOOT route (a)) ==" >> "$SUM"
pname=STK
pdir="$OUT/stack"
img="$pdir/stack.img"
if [ -s "$img" ]; then
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$pname")
    if python3 "$ROOT/tools/mkssd.py" build -o "$pdir/STK.ssd" -t "BEEBCC M2" --boot "$boot" \
            "$pname:0x1900:0x1900:$img" >> "$pdir/mkssd.txt" 2>&1; then
        if python3 "$ROOT/tools/mkssd.py" read "$pdir/STK.ssd" >> "$pdir/mkssd.txt" 2>&1; then
            note "PASS II: $pname disc built + mkssd read-back (sha256=$(sha256sum "$pdir/STK.ssd" | cut -d' ' -f1))"
        else
            note "FAIL II: mkssd read-back $pname"; fail=1
        fi
    else
        note "FAIL II: mkssd build $pname"; fail=1
    fi
else
    note "FAIL II: missing stack image"; fail=1
fi

# ---- III. beebjit run + verdict derivation ---------------------------------------
echo >> "$SUM"
echo "== III. beebjit run (§9 recorded via tools/m0run.sh; bail-retry convention; beebjit version + DFS ROM hash per run + per-run meta.txt) ==" >> "$SUM"

if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE III: beebjit not found at build/upstream/beebjit/beebjit — on-target run not performed (not passes)"
    unavail=1
else

run_bjj() {   # run_bjj RID DISK TMO CYCLES
    rid=$1; disc=$2; tmo=$3; cyc=$4
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$cyc"
    RUN_RC=$?
    {
        echo "# beebjit_version: $BJJSHORT ($BJJTAG)"
        echo "# rom_sha256: $DFSSH ($DFSROM)"
        echo "# seed: N/A (deterministic fixtures)"
    } >> "$EV/$rid/meta.txt"
    note "   $rid: beebjit exit $RUN_RC (beebjit $BJJSHORT $BJJTAG; DFS ROM sha256 $DFSSH)"
}

run_case() {   # run_case BASE DISK EXPECTED TMO CYCLES — fresh dir + bail-retry
    base=$1; disc=$2; RUN_EXPECTED=$3; tmo=$4; cyc=$5
    rid=$(fresh_rid "$base")
    RUN_FINAL="$EV/$rid"
    run_bjj "$rid" "$disc" "$tmo" "$cyc"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$retry_rid"
        run_bjj "$retry_rid" "$disc" "$tmo" "$cyc"
    fi
    # Assertion basis (IMPL#5b run-2 finding): host-log lines can split
    # guest tokens; assertions run against the host-log-stripped copy.
    if [ -f "$RUN_FINAL/stdout.txt" ]; then
        python3 - "$RUN_FINAL/stdout.txt" "$RUN_FINAL/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
        SOA="$RUN_FINAL/stdout-assert.txt"
    else
        SOA="$RUN_FINAL/stdout.txt"
    fi
}

check_run() {   # check_run RUNDIR LABEL SPECS... — m1check byte-exact counting
    rund=$1; label=$2; shift 2
    cf="$rund/m1check.txt"
    python3 "$ROOT/tools/m1check.py" "$SOA" "$@" > "$cf" 2>&1
    crc=$?
    {
        echo "-- $label assertions ($rund):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$crc" -eq 0 ]; then
        note "PASS III: $label stream assertions"
    else
        note "FAIL III: $label stream assertions (exit $crc)"; fail=1
    fi
}

disc="$OUT/stack/STK.ssd"
if [ -s "$disc" ]; then
    run_case "bjj-stk" "$disc" \
        "STK-BEGIN; S01-S06 PASS; HENTRY/HSENT/HPOST/HD0-4/SD0-4/SENTRY/STKADDR/ALIGN tokens; STK-DONE once; exit 0" \
        60 40000000
    if [ "$RUN_RC" -eq 0 ]; then
        check_run "$RUN_FINAL" "stack" \
            'STK-BEGIN:1' 'SENTRY=:1' 'HENTRY=:1' \
            'HSENT SP=:1' 'R0=:1' 'R1=:1' 'R2=:1' \
            'PROBE-S01-DIRECTION PASS:1' 'PROBE-S01-DIRECTION FAIL:0' \
            'PROBE-S02-ADDR PASS:1' 'PROBE-S02-ADDR FAIL:0' \
            'HPOST=:1' \
            'PROBE-S03-BALANCE PASS:1' 'PROBE-S03-BALANCE FAIL:0' \
            'PROBE-S04-ENTRY PASS:1' 'PROBE-S04-ENTRY FAIL:0' \
            'HD00=:1' 'HD01=:1' 'HD02=:1' 'HD03=:1' 'HD04=:1' \
            'PROBE-S05-HWFRAMES PASS:1' 'PROBE-S05-HWFRAMES FAIL:0' \
            'SD00=:1' 'SD01=:1' 'SD02=:1' 'SD03=:1' 'SD04=:1' \
            'PROBE-S06-SWSTACK PASS:1' 'PROBE-S06-SWSTACK FAIL:0' \
            'STKADDR=:1' 'STKPARITY=:1' 'SWPARITY=:1' 'FRMPARITY=:1' \
            'STK-DONE:1'
        {
            echo "-- stack measured values ($RUN_FINAL):"
            grep -aoE '(SENTRY|STKADDR)=[0-9A-F]{4}|(HENTRY|HPOST|HSENT SP|R0|R1|R2)=[0-9A-F]{2}|HD0[0-4]=[0-9A-F]{2}|SD0[0-4]=[0-9A-F]{4}|STKPARITY=[01]|SWPARITY=[01]|FRMPARITY=[01]' \
                "$SOA" | sed 's/^/   /'
        } >> "$SUM"

        # Verdict derivation — the tokens above are the measurement; the
        # notes below are derived (ADR 0003: divergences recorded, both
        # sides; the 6502-architecture claims are cited, not assumed).
        stk_out=$(python3 - "$SOA" <<'PYEOF'
import re, sys
data = open(sys.argv[1], 'rb').read().decode('ascii', 'replace')
def t2(name):
    m = re.search(name + r'=([0-9A-F]{2})', data)
    return int(m.group(1), 16) if m else None
def t4(name):
    m = re.search(name + r'=([0-9A-F]{4})', data)
    return int(m.group(1), 16) if m else None
def tbit(name):
    m = re.search(name + r'=([01])', data)
    return m.group(1) if m else None
hentry = t2('HENTRY'); hpost = t2('HPOST')
sp = t2('HSENT SP'); r0 = t2('R0'); r1 = t2('R1'); r2 = t2('R2')
sentry = t4('SENTRY'); saddr = t4('STKADDR')
hd = [t2('HD0%d' % i) for i in range(5)]
sd = [t4('SD0%d' % i) for i in range(5)]
print('DIRECTION: R0=%s R1=%s R2=%s (pushed $41,$42,$43; read back at &0100+SP+1/+2/+3 — SP points BELOW the pushed bytes)'\
      % (('%02X' % r0) if r0 is not None else 'ABSENT',
         ('%02X' % r1) if r1 is not None else 'ABSENT',
         ('%02X' % r2) if r2 is not None else 'ABSENT'))
if r0 == 0x43 and r1 == 0x42 and r2 == 0x41:
    print('hw-direction=DESCENDING-LIFO-CONFIRMED (last push at lowest SP+1; 6502 architecture claim measured)')
else:
    print('hw-direction=DIVERGENCE (expected 43/42/41) — recorded, both sides')
if sp is not None and r0 == 0x43 and r1 == 0x42 and r2 == 0x41:
    print('hw-addressing=&0100+SP CONFIRMED: staged-pointer read (independent path) found the PHA-stored sentinels at &0100+SP+1/+2/+3 (SP=%02X -> stack top &%04X; page-1 fixed; docs/hwsp-adjudication.md section 3)' % (sp, 0x100 + sp))
if hentry is not None and hpost is not None:
    print('hw-balance: HENTRY=%02X HPOST=%02X -> %s (6xPHA/6xPLA net zero on target)'
          % (hentry, hpost, 'BALANCED' if hentry == hpost else 'UNBALANCED — recorded'))
if hentry is not None:
    top = 0x100 + hentry
    print('entry: HENTRY=%02X -> stack top &%04X, headroom to &0100 floor = %d bytes (SP-INDEX semantics — docs/hwsp-adjudication.md section 5.3; the entry chain consumed the difference from reset)' % (hentry, top, hentry))
    print('entry-crossref: HENTRY=%02X; run-4 reentr fixture measured HWSP=&F1 (different fixture/chain — delta %+d, recorded both sides per ADR 0003; beebjit reset SP default UNVERIFIED)' % (hentry, hentry - 0xF1))
if all(v is not None for v in hd):
    span = hd[0] - hd[4]
    print('hw-frames: HD0..HD4 span %d bytes over 4 frames = %.1f bytes/frame (JSR/RTS + -O0 frame cost; LAUNCH2 6-B caller-frames precedent, docs/exit-brk-design.md:79)' % (span, span / 4.0))
if all(v is not None for v in sd):
    span = sd[0] - sd[4]
    print('sw-frames: SD0..SD4 span %d bytes over 4 frames = %.1f bytes/frame (reentr.c precedent: ~3 B/frame over 8 depths; software stack descends)' % (span, span / 4.0))
if sentry is not None and saddr is not None:
    print('sw-init-convention: SWSP-entry=%04X vs __stack=%04X (delta %+d; crt0 common-init-stack sets __rc0/__rc1 from __stack)' % (sentry, saddr, sentry - saddr))
print('alignment-parity: STKPARITY=%s SWPARITY=%s FRMPARITY=%s (measured as-is; the data model is PACKED/alignment-1 — ABI section 5 [M] — no alignment assumption in generated code; fixtures operate correctly at the measured parity)'
      % (tbit('STKPARITY'), tbit('SWPARITY'), tbit('FRMPARITY')))
PYEOF
)
        printf '%s\n' "$stk_out" | sed 's/^/   /' >> "$SUM"
        note "NOTE P2: stack direction/alignment measured above — hw DESCENDING (sentinel read-back at SP+1..+3; run-1 proved the PHA geometry: SP points BELOW the pushed bytes) + &0100+SP addressing (staged-pointer proof) + balanced use; sw descends (SD0..SD4) + __stack init convention; alignment: no requirement (packed model) with measured parity recorded. HWSP adjudication context: SP-index semantics (docs/hwsp-adjudication.md) — entry SP -> stack top &0100+SP in page 1, headroom = SP index bytes to the &0100 floor. S04 entry: sanity range (>= \$C0); the run-4 reentr HWSP=&F1 cross-reference is a NOTE, not an equality requirement (different fixture/chain). IRQ caveat: the 100 Hz sysVIA timer is live during the probe (documented limitation, same profile as every M2 fixture; reentr.c P5-(a) note)."
    else
        note "FAIL III: stack run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"
        fail=1
    fi
else
    note "FAIL III: STK.ssd missing — run skipped (not a pass)"
    fail=1
fi

fi

# ---- IV. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — stack direction (descending, measured), &0100+SP addressing (measured), balance, entry sanity range (+ run-4 cross-reference note), per-frame hw/sw costs and alignment parity recorded; ABI §1 stack row measured." >> "$SUM"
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