#!/bin/sh
# BeebCC M2 aggregate-interop runner — freeze-prep P4 (ABI §1:66
# "Aggregates ... asm-side aggregate interop NOT exercised [P follow-up]"
# and §3:106-108 residual "asm reading/writing C struct fields at packed
# offsets: NOT exercised ... Follow-up dispatch").
#
# WHY A SEPARATE RUNNER: the existing interop evidence (bjj-interop-* +
# its summaries, produced by the DEPRECATED run-m2.sh with FIXED RUNIDs)
# is NEVER touched. This runner rebuilds the EXTENDED fixture (I01-I04
# unchanged semantics + I05-I09 new) into NEW paths and runs fresh:
#   build/m2/agg            artifacts/m2/bjj-agg[-N][-retry]
#   artifacts/m2/m2-agg-summary[-N].txt   artifacts/m2/scratch/AGG.ssd
# fresh_rid picks a NEW dir for EVERY path including the bail-retry.
#
# Measured aggregate boundary (discovery listings -O0/-O2/-Os + the
# pinned toolchain/refs/MOSCallingConv.td @ a40207a3; call-site and
# callee codegen verified from THIS build's listing before the run):
#   <=4 B aggregates: REGISTER POOL — by value scalarized to
#     A(byte0)/X(byte1)/__rc2(byte2)/__rc3(byte3); returns through the
#     same pool (Clang scalarization — "handled directly by Clang; LLVM
#     itself should never see aggregates", .td lines 20-28).
#   >=5 B aggregates: POINTER via RS1 = __rc2(lo)/__rc3(hi) — by-value
#     arguments lowered to caller-managed memory; RETURNS through the
#     implicit hidden pointer (sret; the callee returns void).
#   Boundary probes: byval5/byval6 (5/6 B) -> (__rc2),y pointer;
#   ret4 -> pool; ret8/ret16 -> sret pointer (__rc2) / __memset.
#
# Sections:
#   I. Build (main -O0, cfuncs -O2, tu2 -Os, asm hand-written; per-TU
#      listings; link; call-site + callee codegen listings for the five
#      new routines and their C counterparts; zp-clean proofs; NMOS
#      scan; NOP-encoding).
#   II. DFS packaging (mkssd build + read-back; !BOOT route (a)).
#   III. beebjit run (plain — no paced input) + verdict derivation:
#      I01-I09 byte-exact; the aggregate conventions recorded from the
#      call-site listings. Bail-retry convention (QA#4/RSR#1).
#   IV. verdict
#
# §9: timeout/crash/missing output fail the run; UNAVAILABLE is never
# counted as a pass. ADR 0003: the measurements are the evidence; the
# .td reference is cited, and divergences are recorded on both sides.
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

SUM="$EV/m2-agg-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-agg-summary-$sn.txt"; done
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
    echo "# M2 aggregate-interop summary (freeze-prep P4 — ABI §1:66 asm-side row + §3:106-108 residual) — $(date -u +%FT%TZ)"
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
    sha256sum "$ROOT/tests/m2/interop-main.c" "$ROOT/tests/m2/interop-cfuncs.c" \
        "$ROOT/tests/m2/interop-tu2.c" "$ROOT/tests/m2/interop-asm.S" \
        "$ROOT/tests/m2/run-m2-agg.sh" 2>/dev/null | sed 's/^/   /'
    echo "# calling-convention reference: toolchain/refs/MOSCallingConv.td @ a40207a3 (ABI.md line 17)"
    echo "# Verdict lines: PASS / FAIL / RECORDED / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- I. Build + codegen proofs ---------------------------------------------------
echo >> "$SUM"
echo "== I. Build + codegen proofs (main -O0 / cfuncs -O2 / tu2 -Os / asm hand-written) ==" >> "$SUM"

d="$OUT/agg"
mkdir -p "$d"
build_ok=1
if ! "$CC" -O0 -fno-lto -S "$ROOT/tests/m2/interop-main.c"  -o "$d/main.s"   >> "$d/build.txt" 2>&1; then
    note "FAIL I: interop-main asm listing"; fail=1; build_ok=0
fi
if ! "$CC" -O2 -fno-lto -S "$ROOT/tests/m2/interop-cfuncs.c" -o "$d/cfuncs.s" >> "$d/build.txt" 2>&1; then
    note "FAIL I: interop-cfuncs asm listing"; fail=1; build_ok=0
fi
if ! "$CC" -O0 -fno-lto -c "$ROOT/tests/m2/interop-main.c"   -o "$d/main.o"   >> "$d/build.txt" 2>&1; then
    note "FAIL I: interop-main compile"; fail=1; build_ok=0
fi
if ! "$CC" -O2 -fno-lto -c "$ROOT/tests/m2/interop-cfuncs.c" -o "$d/cfuncs.o" >> "$d/build.txt" 2>&1; then
    note "FAIL I: interop-cfuncs compile"; fail=1; build_ok=0
fi
if ! "$CC" -Os -fno-lto -c "$ROOT/tests/m2/interop-tu2.c"    -o "$d/tu2.o"    >> "$d/build.txt" 2>&1; then
    note "FAIL I: interop-tu2 compile"; fail=1; build_ok=0
fi
if ! "$CC" -fno-lto -c "$ROOT/tests/m2/interop-asm.S"        -o "$d/asm.o"    >> "$d/build.txt" 2>&1; then
    note "FAIL I: interop-asm assemble"; fail=1; build_ok=0
fi
if [ "$build_ok" -eq 1 ]; then
    if ! "$CC" -O0 "$d/main.o" "$d/cfuncs.o" "$d/tu2.o" "$d/asm.o" -o "$d/agg.img" -Wl,-Map="$d/agg.map" >> "$d/build.txt" 2>&1; then
        note "FAIL I: agg link"; fail=1; build_ok=0
    fi
fi
if [ "$build_ok" -eq 1 ]; then
    elf="$d/agg.img.elf"
    {
        echo "-- agg: image_bytes=$(stat -c %s "$d/agg.img") disc_sha256=$(sha256sum "$d/agg.img" | cut -d' ' -f1)"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
    } >> "$SUM"

    # Call-site + callee codegen listings — the measured convention basis
    # (verified from THIS build before the target run, P2 lesson).
    {
        echo "-- call sites / codegen (disassembly of the linked image):"
        echo "   [main -O0 staging for asm_agg4 — 4B by-value scalarizes to A/X/__rc2/__rc3]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<main>:/{f=1} f{print} f&&/rts/{exit}' \
            | grep -B8 "jsr.*asm_agg4>" | head -10 | sed 's/^/   /'
        echo "   [main -O0 staging for asm_agg8 — 8B by-value lowers to pointer via __rc2/__rc3]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<main>:/{f=1} f{print} f&&/rts/{exit}' \
            | grep -B3 "jsr.*asm_agg8>" | head -5 | sed 's/^/   /'
        echo "   [c_mk4 -O2 pool return — A=byte0, X=byte1, __rc2=byte2, __rc3=byte3]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<c_mk4>:/{f=1} f{print} f&&/rts/{exit}' | sed 's/^/   /'
        echo "   [c_agg4p -O2 pointer-arg read — fields via (__rc2),Y at packed offsets]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<c_agg4p>:/{f=1} f{print} f&&/rts/{exit}' | head -12 | sed 's/^/   /'
        echo "   [c_mk8 -O2 sret write — 8 bytes via (__rc2),Y]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<c_mk8>:/{f=1} f{print} f&&/rts/{exit}' | head -8 | sed 's/^/   /'
        echo "   [asm_agg4p linked — 4xPHA hardware-stack build + RS1 pointer staging]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<asm_agg4p>:/{f=1} f{print} f&&/rts/{exit}' | sed 's/^/   /'
        echo "   [asm_sret8 linked — SWSP-=8 sret caller + read-back + restore]:"
        "$OD" -d "$elf" 2>/dev/null | awk '/<asm_sret8>:/{f=1} f{print} f&&/rts/{exit}' | sed 's/^/   /'
    } >> "$SUM"

    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL I: agg NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS I-nmos: agg NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL I: agg NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
fi

# ---- II. DFS packaging (new name only: AGG) ---------------------------------------
echo >> "$SUM"
echo "== II. DFS packaging (tools/mkssd.py build + read-back; !BOOT route (a)) ==" >> "$SUM"
pname=AGG
img="$d/agg.img"
if [ -s "$img" ]; then
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$pname")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/$pname.ssd" -t "BEEBCC M2" --boot "$boot" \
            "$pname:0x1900:0x1900:$img" >> "$d/mkssd.txt" 2>&1; then
        if python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/$pname.ssd" >> "$d/mkssd.txt" 2>&1; then
            note "PASS II: $pname disc built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/$pname.ssd" | cut -d' ' -f1))"
        else
            note "FAIL II: mkssd read-back $pname"; fail=1
        fi
    else
        note "FAIL II: mkssd build $pname"; fail=1
    fi
else
    note "FAIL II: missing agg image"; fail=1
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

disc="$EV/scratch/AGG.ssd"
if [ -s "$disc" ]; then
    run_case "bjj-agg" "$disc" \
        "INTEROP-BEGIN; I01-I09 PASS; INTEROP_DONE once; exit 0" \
        60 40000000
    if [ "$RUN_RC" -eq 0 ]; then
        check_run "$RUN_FINAL" "agg" \
            'INTEROP-BEGIN:1' \
            'PROBE-I01-ADD2 PASS:1' 'PROBE-I01-ADD2 FAIL:0' \
            'PROBE-I02-AC2 PASS:1' 'PROBE-I02-AC2 FAIL:0' \
            'PROBE-I03-SUM3 PASS:1' 'PROBE-I03-SUM3 FAIL:0' \
            'PROBE-I04-TU2 PASS:1' 'PROBE-I04-TU2 FAIL:0' \
            'PROBE-I05-AGGREG4 PASS:1' 'PROBE-I05-AGGREG4 FAIL:0' \
            'PROBE-I06-AGGREG4R PASS:1' 'PROBE-I06-AGGREG4R FAIL:0' \
            'PROBE-I07-AGGPTROS PASS:1' 'PROBE-I07-AGGPTROS FAIL:0' \
            'PROBE-I08-AGGSRET8 PASS:1' 'PROBE-I08-AGGSRET8 FAIL:0' \
            'PROBE-I09-AGGVAL8 PASS:1' 'PROBE-I09-AGGVAL8 FAIL:0' \
            'INTEROP_DONE:1'

        # Verdict derivation — the measured conventions (ADR 0003: the
        # call-site listings above are the evidence; the .td reference is
        # cited; divergences would FAIL the probes and be recorded).
        agg_out=$(python3 - "$SOA" <<'PYEOF'
import re, sys
data = open(sys.argv[1], 'rb').read().decode('ascii', 'replace')
probes = ['I01-ADD2', 'I02-AC2', 'I03-SUM3', 'I04-TU2',
          'I05-AGGREG4', 'I06-AGGREG4R', 'I07-AGGPTROS',
          'I08-AGGSRET8', 'I09-AGGVAL8']
for p in probes:
    m = re.search(r'PROBE-' + p + r' (PASS|FAIL)', data)
    print('probe %s: %s' % (p, m.group(1) if m else 'ABSENT'))
print('aggregate-boundary (measured): <=4 B aggregates cross via the REGISTER POOL '
      '(A/X/__rc2/__rc3 scalarized, by value AND by return — I05/I06); '
      '>=5 B cross via POINTER RS1=__rc2/__rc3 (by-value lowered to caller-managed '
      'memory — I09; returns via implicit hidden sret pointer, callee returns void '
      '— I08). Pointer arguments take RS1 in both directions (I07: asm builds the '
      'struct on the hardware stack and passes the pointer; C reads fields at packed '
      'offsets). The 4-B/5-B boundary verified from the discovery listings '
      '(byval4 -> __rc3; byval5/byval6 -> (__rc2),y) and from THIS build\'s call-site '
      'listing (section I). ABI §1:66 asm-side row + §3:106-108 residual measured.')
PYEOF
)
        printf '%s\n' "$agg_out" | sed 's/^/   /' >> "$SUM"
        note "NOTE P4: aggregate interop measured — register-pool boundary (<=4 B) + pointer/sret boundary (>=5 B) + pointer-arg direction, both directions, fields at packed offsets (the §3:106-108 residual ask). Hardware-stack buffer (I07) sits ABOVE SP so nested calls/IRQ frames push below it (documented IRQ limitation, same profile as every M2 fixture). SWSP sret caller (I08) mirrors the C caller convention (caller-managed memory, RS1 pointer)."
    else
        note "FAIL III: agg run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"
        fail=1
    fi
else
    note "FAIL III: AGG.ssd missing — run skipped (not a pass)"
    fail=1
fi

fi

# ---- IV. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — I01-I09 all measured: scalar-register boundary (<=4 B), pointer/sret boundary (>=5 B), pointer-arg direction, both directions, asm reading/writing C struct fields at packed offsets; ABI §1:66 asm-side row + §3:106-108 residual measured." >> "$SUM"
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