#!/bin/sh
# BeebCC M2 files runner — M2 CLOSE-OUT dispatch (D1 fix + clean armed
# re-measurement + runner conventions + D5-delete/D8-depth).
# Companion runner (evidence-preservation policy, IMPL#4/#5b/#5c lesson):
# run-m2.sh / run-m2-bindings.sh / run-m2-files.sh / run-m2-files5c.sh are
# NOT touched and NOT re-run — this runner touches ONLY new paths:
# build/m2/{syn2dp,osfile6}-O0, artifacts/m2/{bjj-syn2dp-*,bjj-osf6-*},
# artifacts/m2/scratch/{SYN2DP,OSF6}.ssd (write-test discs ONLY — every
# existing scratch disc is NEVER touched), and the fresh-named summary
# artifacts/m2/m2-closeout-summary[-N].txt. fresh_rid covers the PRIMARY
# run dir AND every retry path (the run-1 violation lesson, twice-learned).
#
# RUNNER CONVENTIONS (close-out P2 / defect D3 — recorded per §9):
#   - beebjit version per run: git metadata of build/upstream/beebjit
#     (rev-parse --short HEAD + describe --tags) in the header, EVERY run
#     line, and the per-run meta.txt (5b never recorded it — D3).
#   - DFS ROM sha256 in the header, EVERY run line, AND the per-run
#     meta.txt (5b had it on summary lines only).
#   - seed: N/A (deterministic fixtures) in header + per-run meta.txt.
#
# DFS ROM discipline (mos-bindings.md §5.3): the ROM beebjit loads is
# build/upstream/beebjit/roms/DFS-0.9.rom; prefix mismatch FAILS the run.
#
# Bail-retry convention (toolchain/pins.md): bailed run = exit != 0 +
# "BAILING" stderr + empty stdout — recorded as a FAILED run (§9), KEPT,
# retried into a FRESH RUNDIR; never patch the pinned source.
#
# Sections:
#   S. syn2dp.c + files-probes.S (D1-fix binary proof + clean ARMED
#      re-measurement): brk_osfind_syntax NOW raw-entry (jsr $FFCE —
#      wrapper-clobber defect D1 fixed in place; asserted at object-listing
#      AND machine-code level — gc-sections drops the unused probe from
#      the syn2dp image, so the object file carries the ELF-grade proof);
#      armed double-open verdict (BRK-rescue vs plain vs FATAL-armed —
#      the attribution 5b got wrong) measured FIRST on pristine state
#      (run-2 ordering; run 1 measured it on dirty state — superseded),
#      then armed digit-initial-name rate (3 iterations). Empty-name
#      armed: cited from 5c syn1rep (4/5), NOT re-proved.
#   V. osfile6.c + files-probes.S (queued close-out items): D5-delete
#      (second locked file — does delete op 6 honor bit 3?) and D8-depth
#      (op-7 returned A value + op-5 catalogue check of the created file).
#   P. verdict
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

SUM="$EV/m2-closeout-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-closeout-summary-$sn.txt"; done
mkdir -p "$OUT" "$EV" "$EV/scratch"
: > "$SUM"

# First unused run-dir name under $EV for BASE (never overwrites evidence;
# used for the PRIMARY run AND every retry).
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

# Documented NMOS 6502 mnemonic allowlist — same set as the prior runners.
NMOS_WWH=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

FLAGGED=""
nmos_scan() {
    scan_elf=$1
    "$OD" -d --no-show-raw-insn "$scan_elf" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$scan_elf.mnemonics"
    FLAGGED=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WWH" in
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

# First COUNT instructions of a symbol (disassembly proof helper).
wrk() {   # wrk ELF SYMBOL COUNT
    "$OD" -d --no-show-raw-insn "$1" 2>/dev/null |
        awk -v sym="<$2>:" -v want="$3" '$0 ~ sym {f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{n++;print $2,$3; if(n>=want)exit}'
}

# DFS ROM hash — header + every run line + per-run meta.txt.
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

# beebjit version per run (D3 fix — git metadata; pins.md: v0.9.8 =
# 0921edac44e45a35b04324c7c00d83bf26864da3).
if [ -d "$BJJ/.git" ]; then
    BJJSHORT=$(git -C "$BJJ" rev-parse --short HEAD 2>/dev/null || echo unknown)
    BJJTAG=$(git -C "$BJJ" describe --tags 2>/dev/null || echo none)
else
    BJJSHORT="nogit"
    BJJTAG="nogit"
fi

{
    echo "# M2 close-out summary (D1 fix + clean armed re-measurement + runner conventions + D5-delete/D8-depth) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries (uncommitted close-out work; launcher trees excluded from this runner's paths)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP — m0-inventory general/dfs09.rom)"
    echo "# beebjit: $BJJ — git short HEAD $BJJSHORT, describe: $BJJTAG (pins.md v0.9.8 = 0921eda)"
    echo "# seed: N/A (deterministic fixtures — no RNG inputs; runs replay identically given the same disc+image)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/syn2dp.c" "$ROOT/tests/m2/osfile6.c" \
        "$ROOT/tests/m2/files-probes.S" "$ROOT/tests/m2/run-m2-closeout.sh" \
        2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE / VERDICT. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- shared build helper -------------------------------------------------------
build_fix() {   # build_fix PROG CFILE
    bprog=$1; bcfile=$2
    bd="$OUT/$bprog-O0"
    mkdir -p "$bd"
    if ! "$CC" "-O0" -fno-lto -S "$bcfile" -o "$bd/$bprog.s" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog asm listing"; fail=1; IMG=""; return
    fi
    if ! "$CC" "-O0" -fno-lto -c "$bcfile" -o "$bd/$bprog.o" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog compile"; fail=1; IMG=""; return
    fi
    if ! "$CC" -fno-lto -c "$ROOT/tests/m2/files-probes.S" -o "$bd/files-probes.o" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog files-probes assemble"; fail=1; IMG=""; return
    fi
    if ! "$CC" "-O0" "$bd/$bprog.o" "$bd/files-probes.o" -o "$bd/$bprog.img" \
            -Wl,-Map="$bd/$bprog.map" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog link"; fail=1; IMG=""; return
    fi
    IMG="$bd/$bprog.img"
    ELF="$bd/$bprog.img.elf"
    {
        echo "-- $bprog O0: image_bytes=$(stat -c %s "$bd/$bprog.img") disc_sha256=$(sha256sum "$bd/$bprog.img" | cut -d' ' -f1)"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$ELF" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$ELF" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
    } >> "$SUM"
}

scan_fix() {   # scan_fix PROG — NMOS + nop scans; notes PASS/FAIL.
    sprog=$1
    nmos_scan "$OUT/$sprog-O0/$sprog.img.elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL: $sprog NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS: $sprog NMOS-clean"
    fi
    nops=$(nop_check "$OUT/$sprog-O0/$sprog.img.elf")
    if [ -n "$nops" ]; then
        note "FAIL: $sprog NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
}

# ---- G1. beebjit runs + assertions ---------------------------------------------------
echo >> "$SUM"
echo "== G1. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention; beebjit version + DFS ROM hash per run + per-run meta.txt) ==" >> "$SUM"

if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE G1: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# one recorded attempt; sets RUN_RC, RUN_FINAL. Appends the P2 convention
# lines to the per-run meta.txt (beebjit version, ROM hash, seed).
run_bjj() {   # run_bjj RID DISK TMO CYCLES FLAGS
    rid=$1; disc=$2; tmo=$3; cyc=$4; flags=$5
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot $flags -disc0 "$disc" -cycles "$cyc"
    RUN_RC=$?
    {
        echo "# beebjit_version: $BJJSHORT ($BJJTAG)"
        echo "# rom_sha256: $DFSSH ($DFSROM)"
        echo "# seed: N/A (deterministic fixtures)"
    } >> "$EV/$rid/meta.txt"
    note "   $rid: beebjit exit $RUN_RC (beebjit $BJJSHORT $BJJTAG; DFS ROM sha256 $DFSSH)"
}

run_case() {   # run_case BASE DISK EXPECTED TMO CYCLES FLAGS — fresh dir + bail-retry
    base=$1; disc=$2; RUN_EXPECTED=$3; tmo=$4; cyc=$5; flags=$6
    rid=$(fresh_rid "$base")
    RUN_FINAL="$EV/$rid"
    run_bjj "$rid" "$disc" "$tmo" "$cyc" "$flags"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$retry_rid"
        run_bjj "$retry_rid" "$disc" "$tmo" "$cyc" "$flags"
    fi
    # Assertion basis (IMPL#5b run-2 finding): beebjit HOST log lines interleave
    # into the RAW stdout capture and can SPLIT guest tokens mid-stream. The raw
    # capture remains the recorded evidence (§9); token assertions run against a
    # copy with each host-log run INCLUDING its trailing newline removed.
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
    mcap="$rund/stdout-assert.txt"
    [ -f "$mcap" ] || mcap="$rund/stdout.txt"
    python3 "$ROOT/tools/m1check.py" "$mcap" "$@" > "$cf" 2>&1
    crc=$?
    {
        echo "-- $label assertions ($rund):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$crc" -eq 0 ]; then
        note "PASS G1: $label stream assertions"
    else
        note "FAIL G1: $label stream assertions (exit $crc)"; fail=1
    fi
}

msg_grep() {   # msg_grep RUNDIR — record which DFS/MOS/BASIC error messages appear
    mg_rund=$1
    mg_f=$(mg_rund)/stdout-assert.txt
    [ -f "$mg_f" ] || mg_f="$mg_rund/stdout.txt"
    mg_fnd=$(grep -aoE 'File not found' "$mg_f" | head -1)
    mg_syn=$(grep -aoE 'Not found error' "$mg_f" | head -1)
    mg_open=$(grep -aoE 'File open' "$mg_f" | head -1)
    mg_lock=$(grep -aoE '[Ll]ock[a-z]*' "$mg_f" | head -1)
    mg_prog=$(grep -aoE 'Bad program' "$mg_f" | head -1)
    note "   messages: 'File not found'=${mg_fnd:-ABSENT} 'Not found error'=${mg_syn:-ABSENT} 'File open'=${mg_open:-ABSENT} 'lock*'=${mg_lock:-ABSENT} 'Bad program'=${mg_prog:-ABSENT}"
}

hv() { grep -aoE "$1" "$SOA" | head -1 | cut -d= -f2; }

# ============================ S. syn2dp (P1) ============================
echo >> "$SUM"
echo "== S. syn2dp x {-O0} (tests/m2/syn2dp.c + files-probes.S) — D1-fix proof + clean ARMED DP (pristine state, FIRST phase) + SYN2 digit rate ==" >> "$SUM"
build_fix syn2dp "$ROOT/tests/m2/syn2dp.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- D1 FIX PROOF (machine-code level):"
        echo "-- wrapper osfind [$(echo $(wrk "$ELF" osfind 3) | tr '\n' ';')] (unchanged platform: ldx __rc2=\$72/ldy __rc3=\$73/jmp \$FFCE — the clobber mechanism)"
        echo "-- probe brk_osfind_name (linked image; used by syn2dp) [$(echo $(wrk "$ELF" brk_osfind_name 10) | tr '\n' ';')]"
        echo "-- note: brk_osfind_syntax is ABSENT from the syn2dp image (gc-sections drops unused probe sections — nm below); the object-file disassembly carries the binary-level proof"
        echo "-- nm brk_* in syn2dp image: $($NM "$ELF" 2>/dev/null | awk '$3 ~ /^brk_osfind/ {printf "%s=%s ", $3, $1}')"
        echo "-- probe brk_osfind_syntax (OBJECT-level disassembly of files-probes.o):"
        "$OD" -d --no-show-raw-insn "$OUT/syn2dp-O0/files-probes.o" 2>/dev/null |
            awk '/<brk_osfind_syntax>:/{f=1} f{print} f&&/<brk_syn_resume>:/{exit}' | sed 's/^/   /'
    } >> "$SUM"
    # D1 fix assertion at OBJECT level: brk_osfind_syntax's machine code must
    # be the raw entry (tsx + jsr $FFCE) with no wrapper reference. (ELF-level
    # wrk would be vacuous here — gc-sections drops the unused probe.)
    objb="$OUT/syn2dp-O0/files-probes.o"
    ob=$( "$OD" -d --no-show-raw-insn "$objb" 2>/dev/null |
           awk '/<brk_osfind_syntax>:/{f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{print $2,$3; n++; if(n>=10)exit}' )
    if [ -z "$ob" ]; then
        note "FAIL S: brk_osfind_syntax ABSENT from files-probes.o — D1 fix proof impossible"; fail=1
    else
        echo "$ob" | grep -q "tsx" && echo "$ob" | grep -q "jsr" && echo "$ob" | grep -q "ffce" || {
            note "FAIL S: brk_osfind_syntax object code missing tsx/jsr/\$FFCE — D1 fix NOT present"; fail=1; }
        echo "$ob" | grep -q "osfind" && {
            note "FAIL S: brk_osfind_syntax still references the osfind wrapper — D1 fix NOT present"; fail=1; } ||
            note "PASS S: brk_osfind_syntax is RAW-entry (jsr \$FFCE) at machine-code level, no wrapper reference (D1 fix verified; object-level — gc-sections drops it from unused images)"
    fi
    # Source-listing level: assemble files-probes.S to a listing, strip
    # comments, and inspect the brk_osfind_syntax block (comment-strip is
    # required: the fix's own comment mentions the old `jsr osfind` form).
    bd="$OUT/syn2dp-O0"
    if "$CC" -fno-lto -c -S "$ROOT/tests/m2/files-probes.S" -o "$bd/files-probes.s" >> "$bd/build.txt" 2>&1; then
        awk '/brk_osfind_syntax:/{f=1} f{print} f&&/rts/{exit}' "$bd/files-probes.s" | sed 's/;.*$//' > "$bd/syn-block.txt"
        if grep -q 'jsr[[:space:]]*\$FFCE' "$bd/syn-block.txt" && ! grep -q 'jsr[[:space:]]*osfind' "$bd/syn-block.txt"; then
            note "PASS S: files-probes.S listing (comments stripped) — brk_osfind_syntax block uses jsr \$FFCE, no jsr osfind (D1 fix verified at source-listing level)"
            sed 's/^/   /' "$bd/syn-block.txt" >> "$SUM"
        else
            note "FAIL S: files-probes.S listing check failed (see $bd/syn-block.txt)"; fail=1
        fi
    else
        note "UNAVAILABLE S: files-probes.S listing generation failed (object-level proof above still applies)"
    fi
    w=$(wrk "$ELF" brk_osfind_name 10)
    if [ -z "$w" ]; then
        note "FAIL S: brk_osfind_name ABSENT from the linked image (listing suspect)"; fail=1
    elif ! echo "$w" | grep -q "tsx" || ! echo "$w" | grep -q "jsr" || ! echo "$w" | grep -q "ffce"; then
        note "FAIL S: brk_osfind_name proof missing tsx/jsr/\$FFCE (the corrected raw-entry probe)"; fail=1
    fi
    n=$(grep -c 'jsr[[:space:]]*brk_osfind_name' "$OUT/syn2dp-O0/syn2dp.s")
    [ "$n" -ge 1 ] || { note "FAIL S: brk_osfind_name call-site count $n (listing suspect)"; fail=1; }
    scan_fix syn2dp
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "SYN2DP")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/SYN2DP.ssd" -t "BEEBCC M2" \
            --boot "$boot" "SYN2DP:0x1900:0x1900:$OUT/syn2dp-O0/syn2dp.img" \
            >> "$OUT/syn2dp-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/SYN2DP.ssd" >> "$OUT/syn2dp-O0/mkssd.txt" 2>&1; then
        note "PASS S: scratch/SYN2DP.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/SYN2DP.ssd" | cut -d' ' -f1))"
    else
        note "FAIL S: mkssd SYN2DP (scratch)"; fail=1
    fi
fi

disc="$EV/scratch/SYN2DP.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G1: scratch/SYN2DP.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-syn2dp-O0" "$disc" \
        "SDP-BEGIN + DP1/DP2/DP (double-open ARMED, CLEAN name, PRISTINE state, FIRST phase); DP-BRK vs DP-RET vs absent = the armed double-open verdict; then D01..D03 (digit-initial ARMED rate); SDP-DONE may be absent if DP died (absence is the verdict); exit 0 expected" \
        60 20000000 "-writeable"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- syn2dp measured values:"
            grep -aoE 'IFLAG=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'D0[0-9] h=[0-9A-F]+( BRK)?' "$SOA" | sed 's/^/   /'
            grep -aoE '(DP1|DP2) h=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'DP h=[0-9A-F]+( DP-BRK| DP-RET)?' "$SOA" | sed 's/^/   /'
            grep -aoE 'SDP-DONE' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        set --
        for t in 'SDP-BEGIN' 'DP1 h=' 'DP2 h=' 'DP h=' 'D01 h=' 'D02 h=' 'D03 h='; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        if grep -aq 'SDP-DONE' "$SOA"; then set -- "$@" 'SDP-DONE:1'; else set -- "$@" 'SDP-DONE:0'; fi
        check_run "$RUN_FINAL" "syn2dp-O0" "$@"
        sd_dead=""
        for t in 'SDP-BEGIN' 'DP1 h=' 'DP2 h=' 'DP h=' 'D01 h=' 'D02 h=' 'D03 h=' 'SDP-DONE'; do
            if ! grep -aq -- "$t" "$SOA"; then sd_dead="$t"; break; fi
        done
        # P1b verdict: the ARMED double-open on PRISTINE state — the
        # attribution 5b got wrong (clean measurement; run 1 of THIS
        # runner measured it on dirty state — superseded, recorded).
        if grep -aq 'DP-BRK' "$SOA"; then
            note "VERDICT P1b (double-open ARMED, CLEAN name, pristine state): the double-open error path FIRED A TRAPABLE BRK — the handler RESCUED control (program resumed past the call). This SUPERSEDES 5b's 'VERDICT O-DP' line: 5b's DP call used the wrapper-clobbered probe (stale __rc2/__rc3 name pointer), so its BRK could not be attributed to the double-open condition; the CLEAN measurement attributes it correctly."
        elif grep -aq 'DP-RET' "$SOA"; then
            note "VERDICT P1b (double-open ARMED, CLEAN name, pristine state): the second open RETURNED PLAINLY with the candidate handler installed (h=$(hv 'DP h=[0-9A-F]+')) — NO error, NO BRK on the double-open input that 5b run 1 measured FATAL ('File open' + 'Bad program' + termination, default BRKV, same input shape). Recorded as measured: armed-vs-default behaviour differs OR state-dependence — analysis noted, not weakened."
        elif grep -aq 'DP2 h=' "$SOA"; then
            note "VERDICT P1b (double-open ARMED, CLEAN name, pristine state): FATAL EVEN ARMED — the armed second open DID NOT RETURN and fired no rescue token (stream died at 'DP h='; death point: $sd_dead); the double-open error path is NOT BRK-rescuable — 5b's UNARMED FATAL verdict ('File open' + 'Bad program' + termination) STANDS and now has its armed counterpart: the error path owns the machine even with a handler installed."
        else
            note "VERDICT P1b (double-open ARMED): stream died before the DP phase (death point: ${sd_dead:-?}) — the armed double-open is UNMEASURED this run (5b run 1's UNARMED FATAL verdict stands)."
        fi
        # P1a verdict: SYN2 digit-initial armed rate (over the COMPLETED
        # iterations — a mid-phase death banks only what completed).
        sd_iter=0
        for t in 'D01 h=' 'D02 h=' 'D03 h='; do
            grep -aq -- "$t" "$SOA" && sd_iter=$((sd_iter + 1))
        done
        if [ "$sd_iter" -eq 0 ]; then
            note "VERDICT P1a (SYN2 digit-initial, CLEAN raw-entry probe): UNMEASURED — the stream died before the digit-name phase (death point: $sd_dead); the DP-phase evidence above is banked"
        else
            sd_brk=$(grep -aoE 'D0[0-9] h=[0-9A-F]+ BRK' "$SOA" | wc -l)
            note "VERDICT P1a (SYN2 digit-initial, CLEAN raw-entry probe): $sd_brk/$sd_iter completed iterations fired BRK+rescue; plain-return = $((sd_iter - sd_brk)); h values after a rescue are UNRELIABLE (documented rescue semantics — only the BRK flag counts); supersedes 5b's contaminated SYN2 (bjj-osfind-O0-2/-O0-3 — defect D1 name-pointer clobber)"
        fi
        if ! grep -aq 'SDP-DONE' "$SOA"; then
            note "NOTE S: stream terminated at death point '${sd_dead:-?}' — §9: the absence is the verdict; all evidence before the death point is banked above"
        fi
    else
        note "FAIL G1: syn2dp run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"; fail=1
    fi
fi

# ============================ V. osfile6 (P3) ============================
echo >> "$SUM"
echo "== V. osfile6 x {-O0} (tests/m2/osfile6.c + files-probes.S) — D5-delete (second locked file) + D8-depth (op-7 A value + catalogue check) ==" >> "$SUM"
build_fix osfile6 "$ROOT/tests/m2/osfile6.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- probe brk_osfile_op [$(echo $(wrk "$ELF" brk_osfile_op 11) | tr '\n' ';')]"
    } >> "$SUM"
    w=$(wrk "$ELF" brk_osfile_op 11)
    echo "$w" | grep -q "tsx" && echo "$w" | grep -q "jsr" && echo "$w" | grep -q "ffdd" || {
        note "FAIL V: brk_osfile_op proof missing tsx/jsr/\$FFDD (RAW OSFILE entry — no wrapper clobber)"; fail=1; }
    scan_fix osfile6
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "OSF6")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/OSF6.ssd" -t "BEEBCC M2" \
            --boot "$boot" "OSF6:0x1900:0x1900:$OUT/osfile6-O0/osfile6.img" \
            >> "$OUT/osfile6-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/OSF6.ssd" >> "$OUT/osfile6-O0/mkssd.txt" 2>&1; then
        note "PASS V: scratch/OSF6.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/OSF6.ssd" | cut -d' ' -f1))"
    else
        note "FAIL V: mkssd OSF6 (scratch)"; fail=1
    fi
fi

disc="$EV/scratch/OSF6.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G1: scratch/OSF6.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-osf6-O0" "$disc" \
        "OSF6-BEGIN..DONE stream; CR7 armed op-7 A value + dump; C8 catalogue check; AT0/AT4/C5A lock prep + echo; DL1/DL2/DLC locked-delete (may legitimately die — absence is the verdict); exit 0 expected" \
        60 20000000 "-writeable"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- osfile6 measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE ' CR7 a=[0-9A-F]+( CR7-BRK)? B=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE ' C8 a=[0-9A-F]+ B=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE ' AT0 h=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE ' C5A a=[0-9A-F]+ B=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(DL1|DL2|DLC|OSF6-DONE)' "$SOA" | sort | uniq -c | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        set --
        for t in 'OSF6-BEGIN' ' CR7 a=' ' C8 a=' ' AT0 h=' ' AT4' ' C5A a=' ' DL1' ' DL2' ' DLC a='; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        if grep -aq 'OSF6-DONE' "$SOA"; then set -- "$@" 'OSF6-DONE:1'; else set -- "$@" 'OSF6-DONE:0'; fi
        check_run "$RUN_FINAL" "osfile6-O0" "$@"
        of6_dead=""
        for t in 'OSF6-BEGIN' ' CR7 a=' ' C8 a=' ' AT0 h=' ' AT4' ' C5A a=' ' DL1' ' DL2' ' DLC a=' ' OSF6-DONE'; do
            if ! grep -aq -- "$t" "$SOA"; then of6_dead="$t"; break; fi
        done
        # D8-depth verdicts.
        cr7a=$(hv ' CR7 a=[0-9A-F]+')
        cr7brk=$(grep -aoE ' CR7 a=[0-9A-F]+ CR7-BRK' "$SOA" | head -1)
        if [ -n "$cr7brk" ]; then
            note "VERDICT V-D8: op 7 (create-defined-size 512) FIRED A BRK that the handler RESCUED (CR7-BRK) — the returned A is UNRELIABLE after rescue (documented semantics); the catalogue check (C8) is the creation evidence"
        elif [ -n "$cr7a" ]; then
            note "VERDICT V-D8: op 7 RETURNED PLAINLY with a=$cr7a (NAUG: A undefined for op 7 — this is the MEASURED value on model-b DFS-0.9; block setup identical to 5c's CRA, which also measured RETURNED)"
        else
            note "VERDICT V-D8: op 7 did NOT return and no rescue token (death point: ${of6_dead:-?}) — stream died at/before CR7"
        fi
        c8a=$(hv ' C8 a=[0-9A-F]+')
        c8dump=$(grep -aoE ' C8 a=[0-9A-F]+ B=[0-9A-F]+' "$SOA" | head -1 | sed 's/^.*B=//')
        c8fld=$(printf '%s' "$c8dump" | cut -c21-28)
        if [ -z "$c8a" ]; then
            note "VERDICT V-D8-depth: C8 catalogue token ABSENT (death point: ${of6_dead:-?}) — creation status unmeasured"
        elif [ "$c8a" = "00" ]; then
            note "VERDICT V-D8-depth: op 5 on OSFTST8 returned a=00 — the file is NOT in the catalogue after op 7 (op 7 did not create a catalogue entry; C5M precedent: missing name returns plain 00)"
        else
            note "VERDICT V-D8-depth: op 5 on OSFTST8 returned a=$c8a — the file IS in the catalogue; +10..+13 field=$c8fld (defined size 512 = 00 02 ... if echoed; the full dump is recorded above — catalogue-report verdict from the dump)"
        fi
        # D5-delete verdicts.
        c5adump=$(grep -aoE ' C5A a=[0-9A-F]+ B=[0-9A-F]+' "$SOA" | head -1 | sed 's/^.*B=//')
        c5aattr=$(printf '%s' "$c5adump" | cut -c29-30)
        if [ -n "$c5adump" ]; then
            c5aval=$((16#$c5aattr))
            if [ $((c5aval & 8)) -ne 0 ]; then
                note "PASS V-D5-prep: attribute echo +14=$c5aattr — bit 3 (the NAUG-table lock bit) IS SET (extra bits recorded as measured — DFS may set more than the written bit); the lock IS applied before the delete attempt (5c's C5A convention re-confirmed)"
            else
                note "NOTE V-D5-prep: attribute echo +14=$c5aattr — bit 3 NOT set; the lock did NOT take; the delete verdict below is AMBIGUOUS"
            fi
        else
            note "FAIL V-D5-prep: C5A token ABSENT (death point: ${of6_dead:-?}) — lock application unconfirmed; delete verdict ambiguous"
        fi
        if grep -aq ' DL2' "$SOA"; then
            dlca=$(hv ' DLC a=[0-9A-F]+')
            note "VERDICT V-D5-delete: the delete (op 6) of the attribute-written (bit 3) file RETURNED (DL1+DL2) — delete did NOT die; DLC a=$dlca $( [ "$dlca" = "00" ] && echo '-> the file is GONE (delete succeeded despite the lock)' || echo '-> file catalogue state per the recorded a value')"
        elif grep -aq ' DL1' "$SOA"; then
            note "VERDICT V-D5-delete: the delete attempt DID NOT RETURN (DL1 present, DL2 absent) — D5 'cannot-delete' semantics enforced by death/termination on DFS-0.9 (contrast 5c's measured D5-write death 'File locked'; messages recorded above for attribution)"
        else
            note "VERDICT V-D5-delete: stream died before the delete attempt (death point: ${of6_dead:-?}) — D5 delete semantics UNMEASURED this run"
        fi
        if ! grep -aq 'OSF6-DONE' "$SOA"; then
            note "NOTE V: stream terminated at death point '${of6_dead:-?}' — §9: the absence is the verdict; all evidence before the death point is banked above"
        fi
    else
        note "FAIL G1: osfile6 run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

fi

# ---- P. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 close-out built (NMOS-clean, zp-clean); D1 fix verified at binary level; SYN2/DP armed re-measured; D5-delete/D8-depth recorded; conventions (beebjit version, ROM hash, seed) landed." >> "$SUM"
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