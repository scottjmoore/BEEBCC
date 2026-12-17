#!/bin/sh
# BeebCC M2 enum layout/representation runner — freeze-prep P3 (ABI §1
# enum representation row; PLAN §7 "Generate layout probes and run them
# on target before freezing SPEC.md"; C99 leaves the enum compatible type
# implementation-defined — this runner records what the toolchain does).
#
# WHY A SEPARATE RUNNER (run-m2-osword.sh/run-m2-stack.sh precedent):
# every existing m2 runner either writes FIXED RUNID dirs or is
# deprecated (run-m2.sh guard). This runner touches ONLY new paths:
#   build/m2/enum-{O0,O2,Os}[-ctrl*]  artifacts/m2/bjj-enum-O*[-N][-retry]
#   artifacts/m2/m2-enum-summary[-N].txt  artifacts/m2/scratch/ENUM{0,2,S}.ssd
# fresh_rid picks a NEW dir for EVERY path including the bail-retry.
# Existing evidence is NEVER modified or overwritten.
#
# Sections:
#   I. Build-time proofs: the canary matrix (enumcontrol.c, 4 cases —
#      two MUST-COMPILE proofs, two MUST-FAIL negative controls), the
#      -v cc1-line capture (explicit flags; compiler defaults leave no
#      flag trace, so the canary matrix is the proof of the default
#      behavior), enumlayout.c builds x {-O0,-O2,-Os} (layout.c runner
#      precedent), zp-clean proofs, NMOS scan, NOP-encoding.
#   II. DFS packaging (mkssd build + read-back; !BOOT route (a); one
#      disc per opt level: ENUM0/ENUM2/ENUMS).
#   III. beebjit runs x 3 opt levels (plain — no paced input) + verdict
#      derivation: size ladder, behavioral signedness proofs, packed
#      struct oracle, array stride, conversion round-trip; cross-opt
#      consistency note. Bail-retry convention (QA#4/RSR#1).
#   IV. verdict
#
# §9: timeout/crash/missing output fail the run; UNAVAILABLE is never
# counted as a pass. ADR 0003: the measurements are the evidence; the
# C99 implementation-defined note and the -fshort-enums default claim are
# cited, and divergences are recorded on both sides.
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

SUM="$EV/m2-enum-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-enum-summary-$sn.txt"; done
mkdir -p "$OUT" "$EV"
: > "$SUM"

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
    echo "# M2 enum layout/representation summary (freeze-prep P3 — ABI §1 enum row) — $(date -u +%FT%TZ)"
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
    sha256sum "$ROOT/tests/m2/enumlayout.c" "$ROOT/tests/m2/enumcontrol.c" \
        "$ROOT/tests/m2/run-m2-enum.sh" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / RECORDED / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- I. Build-time proofs --------------------------------------------------------
echo >> "$SUM"
echo "== I. Build-time proofs (canary matrix + -v capture + builds) ==" >> "$SUM"

# I-a: the canary matrix (enumcontrol.c) — two MUST-COMPILE proofs and
# two MUST-FAIL negative controls. Cases 3/4 are EXPECTED-FAIL: their
# compile error IS the evidence (the flag demonstrably changes layout /
# the default demonstrably is not the 2-byte layout).
d="$OUT/enum"
mkdir -p "$d"
ctrl_case() {   # ctrl_case CASE EXTRA_FLAGS EXPECT COMPILE|FAIL
    c=$1; extra=$2; want=$3
    cf="$d/enum-ctrl-case$c"
    # shellcheck disable=SC2086
    if "$CC" -DCTRL_CASE=$c $extra -c "$ROOT/tests/m2/enumcontrol.c" -o "$cf.o" 2> "$cf.err"; then
        rc=0
    else
        rc=1
    fi
    errline=$(head -1 "$cf.err" 2>/dev/null)
    if [ "$want" = "COMPILE" ]; then
        if [ "$rc" -eq 0 ]; then
            note "PASS I-ctrl$c: CTRL_CASE=$c ($extra) size-canary COMPILES — as required"
        else
            note "FAIL I-ctrl$c: CTRL_CASE=$c ($extra) expected COMPILE, got failure: $errline"
            fail=1
        fi
    else
        if [ "$rc" -ne 0 ]; then
            note "PASS I-ctrl$c: CTRL_CASE=$c ($extra) size-canary FAILS as required (negative control — the failure IS the evidence): $errline"
        else
            note "FAIL I-ctrl$c: CTRL_CASE=$c ($extra) expected FAIL (negative control), got COMPILE — the flag/default is inert or the layout differs"
            fail=1
        fi
    fi
}
ctrl_case 1 ""            COMPILE   # default + size1: MUST COMPILE
ctrl_case 2 "-fno-short-enums" COMPILE   # flag + size2: MUST COMPILE
ctrl_case 3 "-fno-short-enums" FAIL    # flag + size1: MUST FAIL (control)
ctrl_case 4 ""            FAIL    # default + size2: MUST FAIL (control)

# I-b: -v cc1-line capture (explicit flags only — compiler defaults leave
# no flag trace; the canary matrix above is the proof of the default).
"$CC" -v -O0 -fno-lto -c "$ROOT/tests/m2/enumlayout.c" -o "$d/enum-vcheck.o" 2> "$d/enum-v.txt"
{
    echo "-- -v capture (tests/m2/enumlayout.c -O0; explicit flags only):"
    grep -a "mos-bbc-clang\|-cc1\|clang" "$d/enum-v.txt" 2>/dev/null | head -6 | sed 's/^/   /'
    echo "   NOTE: -fshort-enums/-fno-signed-char are compiler DEFAULTS on the mos target (not in clang.cfg, not on the cc1 line) — the canary matrix (I-a) is the proof of the default behavior; the cc1 line records the explicit flag set + compiler version."
} >> "$SUM"

# I-c: enumlayout builds x {O0,O2,Os} (layout.c runner precedent) + proofs.
for opt in O0 O2 Os; do
    od="$d/enum-$opt"
    mkdir -p "$od"
    bok=1
    if ! "$CC" -$opt -fno-lto -S "$ROOT/tests/m2/enumlayout.c" -o "$od/enumlayout.s" >> "$od/build.txt" 2>&1; then
        note "FAIL I-$opt: enumlayout asm listing"; fail=1; bok=0
    fi
    if ! "$CC" -$opt "$od/enumlayout.s" -o "$od/enum.img" -Wl,-Map="$od/enum.map" >> "$od/build.txt" 2>&1; then
        note "FAIL I-$opt: enumlayout link"; fail=1; bok=0
    fi
    if [ "$bok" -eq 1 ]; then
        elf="$od/enum.img.elf"
        {
            echo "-- enum-$opt: image_bytes=$(stat -c %s "$od/enum.img") disc_sha256=$(sha256sum "$od/enum.img" | cut -d' ' -f1)"
            echo "-- zp region sizes (must be 0):"
            "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
            echo "-- __rc31 (must be 8f):"
            "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
        } >> "$SUM"
        nmos_scan "$elf"
        if [ -n "$FLAGGED" ]; then
            note "FAIL I-$opt: enum NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
        else
            note "PASS I-$opt-nmos: enum-$opt NMOS-clean"
        fi
        nops=$(nop_check "$elf")
        if [ -n "$nops" ]; then
            note "FAIL I-$opt: enum NOP-ENCODING FLAGGED:$nops"; fail=1
        fi
    fi
done

# ---- II. DFS packaging (new names only: ENUM0/ENUM2/ENUMS) -----------------------
echo >> "$SUM"
echo "== II. DFS packaging (tools/mkssd.py build + read-back; !BOOT route (a)) ==" >> "$SUM"
for opt in O0 O2 Os; do
    case "$opt" in O0) pn=ENUM0 ;; O2) pn=ENUM2 ;; Os) pn=ENUMS ;; esac
    od="$d/enum-$opt"
    img="$od/enum.img"
    if [ -s "$img" ]; then
        boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$pn")
        if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/$pn.ssd" -t "BEEBCC M2" --boot "$boot" \
                "$pn:0x1900:0x1900:$img" >> "$od/mkssd.txt" 2>&1; then
            if python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/$pn.ssd" >> "$od/mkssd.txt" 2>&1; then
                note "PASS II-$opt: $pn disc built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/$pn.ssd" | cut -d' ' -f1))"
            else
                note "FAIL II-$opt: mkssd read-back $pn"; fail=1
            fi
        else
            note "FAIL II-$opt: mkssd build $pn"; fail=1
        fi
    else
        note "FAIL II-$opt: missing enum-$opt image"; fail=1
    fi
done

# ---- III. beebjit runs + verdict derivation ---------------------------------------
echo >> "$SUM"
echo "== III. beebjit runs x 3 opt levels (§9 recorded via tools/m0run.sh; bail-retry convention; beebjit version + DFS ROM hash per run + per-run meta.txt) ==" >> "$SUM"

if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE III: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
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

# Hand-computed oracles (C99 implementation-defined enum type; the
# toolchain's measured behavior is what the row records — divergences
# would FAIL here and be recorded, both sides, per ADR 0003):
#   sizes: {0..3}/{ -1,0,1 }/{0,255}=1 B; {0,256}/{-300,300}=2 B;
#          {0,65536}=4 B (smallest-type-fits — the -fshort-enums default)
#   signedness (behavioral): -1 round-trip => signed underlying;
#          255 round-trip => unsigned-capable underlying
#   struct (packed, alignment 1 — ABI §5 [M]): offsets 0/1/2/3, sizeof 5
#   array stride == sizeof(enum) == 1; conversion round-trip preserves.
for opt in O0 O2 Os; do
    case "$opt" in O0) pn=ENUM0 ;; O2) pn=ENUM2 ;; Os) pn=ENUMS ;; esac
    disc="$EV/scratch/$pn.ssd"
    if [ -s "$disc" ]; then
        run_case "bjj-enum-$opt" "$disc" \
            "ENUM-BEGIN; S1=1..S9=4; PROBE-E01..E09 PASS; RTN=FFFF..RTW/OF*/SZS=5/ARR=1/CONVOK=1; ENUM-DONE once; exit 0" \
            60 40000000
        if [ "$RUN_RC" -eq 0 ]; then
            check_run "$RUN_FINAL" "enum-$opt" \
                'ENUM-BEGIN:1' \
                'S1=1:1' 'S2=1:1' 'S3=1:1' 'S4=2:1' 'S5=2:1' 'S9=4:1' \
                'PROBE-E01-SMALL PASS:1' 'PROBE-E01-SMALL FAIL:0' \
                'PROBE-E02-SIGNED PASS:1' 'PROBE-E02-SIGNED FAIL:0' \
                'PROBE-E03-UPPER255 PASS:1' 'PROBE-E03-UPPER255 FAIL:0' \
                'PROBE-E04-OVER255 PASS:1' 'PROBE-E04-OVER255 FAIL:0' \
                'PROBE-E05-RT16 PASS:1' 'PROBE-E05-RT16 FAIL:0' \
                'PROBE-E06-STRUCT PASS:1' 'PROBE-E06-STRUCT FAIL:0' \
                'PROBE-E07-ARRAY PASS:1' 'PROBE-E07-ARRAY FAIL:0' \
                'PROBE-E08-CONV PASS:1' 'PROBE-E08-CONV FAIL:0' \
                'PROBE-E09-WIDE PASS:1' 'PROBE-E09-WIDE FAIL:0' \
                'RTN=FFFF:1' 'RTU=00FF:1' 'RT256=0100:1' \
                'RTM300=FED4:1' 'RTP300=012C:1' 'RTW=00010000:1' \
                'OF1=0:1' 'OFC=1:1' 'OF3=2:1' 'OF4=3:1' \
                'SZS=5:1' 'ARR=1:1' 'CONVOK=1:1' \
                'ENUM-DONE:1'
            {
                echo "-- enum-$opt measured values ($RUN_FINAL):"
                grep -aoE 'S[123459]=[0-9]+|RT[A-Z0-9]*=[0-9A-F]+|OF[1C34]=[0-9]+|SZS=[0-9]+|ARR=[0-9]+|CONVOK=[01]' \
                    "$SOA" | sed 's/^/   /'
            } >> "$SUM"
            enum_out=$(python3 - "$SOA" <<'PYEOF'
import re, sys
data = open(sys.argv[1], 'rb').read().decode('ascii', 'replace')
def tok(name):
    m = re.search(name + r'=([0-9A-F]+)', data)
    return m.group(1) if m else None
def dec(name):
    m = re.search(name + r'=([0-9]+)', data)
    return int(m.group(1)) if m else None
print('size-ladder: S1=%s S2=%s S3=%s S4=%s S5=%s S9=%s (bytes; smallest-type-fits = the -fshort-enums default behavior, proven by the canary matrix)'
      % (dec('S1'), dec('S2'), dec('S3'), dec('S4'), dec('S5'), dec('S9')))
rtn = tok('RTN')
if rtn:
    v = int(rtn, 16)
    if v >= 0x8000: v -= 0x10000
    print('signedness-low: RTN=%s -> %d (-1 round-trips as -1 => UNDERLYING IS SIGNED for enums with negative enumerators)' % (rtn, v))
rtu = tok('RTU')
if rtu:
    print('signedness-high: RTU=%s -> %d (255 round-trips as 255 => UNDERLYING IS UNSIGNED-CAPABLE for 0..255 enums; 255 does not fit int8)' % (rtu, int(rtu, 16)))
of = [dec('OF1'), dec('OFC'), dec('OF3'), dec('OF4')]
szs = dec('SZS')
print('struct-packed: OF1=%s OFC=%s OF3=%s OF4=%s SZS=%s (hand-computed oracle 0/1/2/3/5 from the PACKED data model, alignment 1 — ABI section 5 [M]; measured == oracle => PASS or the FAIL line above carries the divergence)'
      % (of[0], of[1], of[2], of[3], szs))
print('array-stride: ARR=%s == sizeof(enum) (stride == element size; no padding between elements)' % dec('ARR'))
print('conversion: CONVOK=%s (volatile-loaded enum -> int16 -> enum round-trip preserves the value; conversions are value-preserving within the underlying range)' % dec('CONVOK'))
PYEOF
)
            printf '%s\n' "$enum_out" | sed 's/^/   /' >> "$SUM"
        else
            note "FAIL III: enum-$opt run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"
            fail=1
        fi
    else
        note "FAIL III: $pn.ssd missing — run skipped (not a pass)"
        fail=1
    fi
done

fi

# ---- IV. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — enum size ladder (1/2/4 bytes, smallest-type-fits default), behavioral signedness proofs, packed struct oracle, array stride and conversion round-trip measured at O0/O2/Os; canary matrix proves the default IS -fshort-enums behavior; ABI §1 enum row measured." >> "$SUM"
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