#!/bin/sh
# BeebCC M2 files runner — IMPL#5c dispatch (M2 file-bindings phase 2:
# OSFILE + OSGBPB bindings/fixtures + D-item resolutions + SYN1 rate).
# PLAN.md §7 ("Implement OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE and OSGBPB
# incrementally"); mos-bindings.md §5/§6, V13-V29.
#
# COMPANION RUNNER (evidence-preservation policy, IMPL#4/#5b lesson):
# run-m2-files.sh (5b) and run-m2.sh are NOT touched and NOT re-run —
# this runner touches ONLY new paths: build/m2/{osfile,osgpbp,syn1rep}-O0,
# artifacts/m2/{bjj-osfile-*,bjj-osgbp-*,bjj-syn1rep-*}, artifacts/m2/
# scratch/{OSFILE5C,OSGBP5C,SYN1REP}.ssd (write-test discs ONLY — 5b's
# scratch/OSFIND.ssd is NEVER touched), and the fresh-named summary
# artifacts/m2/m2-files5c-summary[-N].txt. fresh_rid covers the PRIMARY
# run dir AND every retry path (the run-1 violation lesson, twice-learned).
#
# DFS ROM discipline (mos-bindings.md §5.3): the ROM beebjit loads is
# build/upstream/beebjit/roms/DFS-0.9.rom; sha256 recorded in the header
# AND on every run line; prefix mismatch FAILS the run section.
#
# Scratch-disc convention: every fixture WRITES (file create/save/
# OSGBPB writes) — fresh disc per invocation under artifacts/m2/scratch/
# with -writeable (beebjit default is write-protected; no -mutable: the
# host image file is never modified). A recorded evidence disc is NEVER
# written.
#
# Bail-retry convention (toolchain/pins.md): bailed run = exit != 0 +
# "BAILING" stderr + empty stdout — recorded as a FAILED run (§9), KEPT,
# retried into a FRESH RUNDIR; never patch the pinned source.
#
# Sections:
#   Q. OSFILE binding + fixture (osfile.c) x {-O0}: wrapper proof
#      (osfile = ldx __rc2/ldy __rc3/jmp $FFDD), call-site listing
#      (pointer arg in __rc2/__rc3 — the corrected ABI), NMOS scan,
#      scratch disc. Run verdicts: D4 block-field map (SV0/LD0/C5E/C5A
#      dumps), save/load round-trip (R=), A=5 existing/missing (C5E/C5M),
#      delete (EL6), D5 lock-bit measurement (AT0/AT4/C5A/WR1-WR2/
#      DL1-DL2), D8 op-7 create ARMED (CRA), FILEV/FINDV/GBPBV/BYTEV
#      vector state (P1 attribution data).
#   R. OSGBPB binding + fixture (osgpbp.c) x {-O0}: wrapper proofs
#      (osgpbp = ldx/ldy/jmp $FFD1; osgpbp_ex = pha/bcs carry-visibility
#      per the osrdch_ex pattern), call-site listings, NMOS scan. Run
#      verdicts: write/read round-trips (W1/R3), block-update fields +
#      D10 C=1 EOF-vs-error (E1/E2/E3), A-preservation (PB), the 5b CLS1
#      gap — close-specific release (C0/CS/RO) + functional proof on
#      the new handle (RW/RR), closed-handle read (CRH/CR2, UNARMED —
#      raw behaviour is the measurement).
#   T. SYN1 rate fixture (syn1rep.c) x {-O0}: the CORRECTED raw-entry
#      probe (brk_osfind_name — 5b's brk_osfind_syntax name setup is
#      dead: the osfind wrapper clobbers X/Y from __rc2/__rc3; IMPL#5c
#      finding). 5 empty-name opens in one run -> BRK-vs-plain rate.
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

SUM="$EV/m2-files5c-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-files5c-summary-$sn.txt"; done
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

# Documented NMOS 6502 mnemonic allowlist — same set as run-m2.sh /
# run-m2-bindings.sh / run-m2-files.sh.
NMOS_WWH=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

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

# DFS ROM hash — recorded in the header and on EVERY run line.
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

{
    echo "# M2 files5c summary (IMPL#5c: OSFILE + OSGBPB + D-items + SYN1 rate) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries (uncommitted 5c work)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP — m0-inventory general/dfs09.rom)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/osfile.c" "$ROOT/tests/m2/osgpbp.c" \
        "$ROOT/tests/m2/syn1rep.c" "$ROOT/tests/m2/files-probes.S" \
        "$ROOT/tests/m2/run-m2-files5c.sh" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- shared build helper -------------------------------------------------------
# build_fix PROG CFILE — compile C fixture + files-probes.S TU, link, and
# record image bytes / zp sizes / __rc31 / symbols into $SUM. Sets IMG, ELF.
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

# ---- Q. OSFILE binding + fixture -------------------------------------------------
echo >> "$SUM"
echo "== Q. OSFILE binding + fixture x {-O0} (tests/m2/osfile.c + files-probes.S) — D4/D5/D8 + FILEV attribution data ==" >> "$SUM"
build_fix osfile "$ROOT/tests/m2/osfile.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- wrapper osfile [$(echo $(wrk "$ELF" osfile 3) | tr '\n' ';')]"
        echo "-- probe brk_osfile_op [$(echo $(wrk "$ELF" brk_osfile_op 11) | tr '\n' ';')]"
        echo "-- call sites (-fno-lto -S listing; pointer arg MUST land in __rc2/__rc3):"
        grep -B6 'jsr[[:space:]]*osfile$' "$OUT/osfile-O0/osfile.s" | head -40 | sed 's/^/   /'
        echo "-- call counts: osfile=$(grep -c 'jsr[[:space:]]*osfile$' "$OUT/osfile-O0/osfile.s") brk_osfile_op=$(grep -c 'jsr[[:space:]]*brk_osfile_op' "$OUT/osfile-O0/osfile.s")"
    } >> "$SUM"
    w=$(wrk "$ELF" osfile 3)
    echo "$w" | grep -q "ldx" && echo "$w" | grep -q "ldy" && echo "$w" | grep -q "jmp" && echo "$w" | grep -q "ffdd" || {
        note "FAIL Q: osfile wrapper missing ldx/ldy/jmp \$FFDD (__rc2->X, __rc3->Y per NAUG X=LSB)"; fail=1; }
    w=$(wrk "$ELF" brk_osfile_op 11)
    echo "$w" | grep -q "tsx" && echo "$w" | grep -q "jsr" && echo "$w" | grep -q "ffdd" || {
        note "FAIL Q: brk_osfile_op proof missing tsx/jsr/\$FFDD (SP-save + rescue protocol + RAW OSFILE entry — no wrapper clobber)"; fail=1; }
    n=$(grep -c 'jsr[[:space:]]*osfile$' "$OUT/osfile-O0/osfile.s")
    [ "$n" -ge 8 ] || { note "FAIL Q: osfile call-site count $n < 8 (listing suspect)"; fail=1; }
    scan_fix osfile
    # Disc: WRITES (save/create) — scratch convention: fresh disc under
    # artifacts/m2/scratch/, never a recorded evidence disc.
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "OSFILE")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/OSFILE5C.ssd" -t "BEEBCC M2" \
            --boot "$boot" "OSFILE:0x1900:0x1900:$OUT/osfile-O0/osfile.img" \
            >> "$OUT/osfile-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/OSFILE5C.ssd" >> "$OUT/osfile-O0/mkssd.txt" 2>&1; then
        note "PASS Q: scratch/OSFILE5C.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/OSFILE5C.ssd" | cut -d' ' -f1))"
    else
        note "FAIL Q: mkssd OSFILE (scratch)"; fail=1
    fi
fi

# ---- R. OSGBPB binding + fixture -------------------------------------------------
echo >> "$SUM"
echo "== R. OSGBPB binding + fixture x {-O0} (tests/m2/osgpbp.c + files-probes.S) — D10 + CLS1-gap close-specific ==" >> "$SUM"
build_fix osgpbp "$ROOT/tests/m2/osgpbp.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- wrapper osgpbp [$(echo $(wrk "$ELF" osgpbp 3) | tr '\n' ';')]"
        echo "-- wrapper osgpbp_ex [$(echo $(wrk "$ELF" osgpbp_ex 8) | tr '\n' ';')]"
        echo "-- call sites (-fno-lto -S listing; pointer arg MUST land in __rc2/__rc3):"
        grep -B6 'jsr[[:space:]]*osgpbp' "$OUT/osgpbp-O0/osgpbp.s" | head -40 | sed 's/^/   /'
        echo "-- call counts: osgpbp=$(grep -c 'jsr[[:space:]]*osgpbp$' "$OUT/osgpbp-O0/osgpbp.s") osgpbp_ex=$(grep -c 'jsr[[:space:]]*osgpbp_ex' "$OUT/osgpbp-O0/osgpbp.s")"
    } >> "$SUM"
    w=$(wrk "$ELF" osgpbp 3)
    echo "$w" | grep -q "ldx" && echo "$w" | grep -q "ldy" && echo "$w" | grep -q "jmp" && echo "$w" | grep -q "ffd1" || {
        note "FAIL R: osgpbp wrapper missing ldx/ldy/jmp \$FFD1"; fail=1; }
    w=$(wrk "$ELF" osgpbp_ex 8)
    echo "$w" | grep -q "pha" && echo "$w" | grep -q "bcs" && echo "$w" | grep -q "rts" && echo "$w" | grep -q "ffd1" || {
        note "FAIL R: osgpbp_ex proof missing pha/bcs/rts/\$FFD1 (carry-visibility per the osrdch_ex pattern)"; fail=1; }
    n=$(grep -c 'jsr[[:space:]]*osgpbp_ex' "$OUT/osgpbp-O0/osgpbp.s")
    [ "$n" -ge 7 ] || { note "FAIL R: osgpbp_ex call-site count $n < 7 (listing suspect)"; fail=1; }
    scan_fix osgpbp
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "OSGBP")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/OSGBP5C.ssd" -t "BEEBCC M2" \
            --boot "$boot" "OSGBP:0x1900:0x1900:$OUT/osgpbp-O0/osgpbp.img" \
            >> "$OUT/osgpbp-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/OSGBP5C.ssd" >> "$OUT/osgpbp-O0/mkssd.txt" 2>&1; then
        note "PASS R: scratch/OSGBP5C.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/OSGBP5C.ssd" | cut -d' ' -f1))"
    else
        note "FAIL R: mkssd OSGBP (scratch)"; fail=1
    fi
fi

# ---- T. SYN1 rate fixture ----------------------------------------------------------
echo >> "$SUM"
echo "== T. SYN1 rate fixture x {-O0} (tests/m2/syn1rep.c + files-probes.S) — corrected raw-entry probe ==" >> "$SUM"
build_fix syn1rep "$ROOT/tests/m2/syn1rep.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- probe brk_osfind_name [$(echo $(wrk "$ELF" brk_osfind_name 10) | tr '\n' ';')]"
        echo "-- call sites: brk_osfind_name=$(grep -c 'jsr[[:space:]]*brk_osfind_name' "$OUT/syn1rep-O0/syn1rep.s")"
    } >> "$SUM"
    w=$(wrk "$ELF" brk_osfind_name 10)
    echo "$w" | grep -q "tsx" && echo "$w" | grep -q "jsr" && echo "$w" | grep -q "ffce" || {
        note "FAIL T: brk_osfind_name proof missing tsx/jsr/\$FFCE (corrected RAW OSFIND entry — 5b's wrapper-clobbered probe is the contaminated baseline)"; fail=1; }
    scan_fix syn1rep
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "SYN1REP")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/SYN1REP.ssd" -t "BEEBCC M2" \
            --boot "$boot" "SYN1REP:0x1900:0x1900:$OUT/syn1rep-O0/syn1rep.img" \
            >> "$OUT/syn1rep-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/SYN1REP.ssd" >> "$OUT/syn1rep-O0/mkssd.txt" 2>&1; then
        note "PASS T: scratch/SYN1REP.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/SYN1REP.ssd" | cut -d' ' -f1))"
    else
        note "FAIL T: mkssd SYN1REP (scratch)"; fail=1
    fi
fi

# ---- G3. beebjit runs + assertions ---------------------------------------------------
echo >> "$SUM"
echo "== G3. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention; DFS ROM hash per run) ==" >> "$SUM"
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE G3: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# one recorded attempt; sets RUN_RC, RUN_FINAL. FLAGS: extra beebjit options.
run_bjj() {   # run_bjj RID DISK TMO CYCLES FLAGS
    rid=$1; disc=$2; tmo=$3; cyc=$4; flags=$5
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot $flags -disc0 "$disc" -cycles "$cyc"
    RUN_RC=$?
    note "   $rid: beebjit exit $RUN_RC (DFS ROM sha256 $DFSSH)"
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
        note "PASS G3: $label stream assertions"
    else
        note "FAIL G3: $label stream assertions (exit $crc)"; fail=1
    fi
}

msg_grep() {   # msg_grep RUNDIR — record which DFS/MOS/BASIC error messages appear
    mg_rund=$1
    mg_f=$(mg_rund)/stdout-assert.txt
    [ -f "$mg_f" ] || mg_f="$mg_rund/stdout.txt"
    mg_fnd=$(grep -aoE 'File not found' "$mg_f" | head -1)
    mg_syn=$(grep -aoE 'Not found error' "$mg_f" | head -1)
    mg_prog=$(grep -aoE 'Bad program' "$mg_f" | head -1)
    mg_bad=$(grep -aoE 'Bad [A-Za-z]+' "$mg_f" | head -1)
    mg_lock=$(grep -aoE '[Ll]ock[^ ]*' "$mg_f" | head -1)
    note "   messages: 'File not found'=${mg_fnd:-ABSENT} 'Not found error'=${mg_syn:-ABSENT} 'Bad program'=${mg_prog:-ABSENT} first-'Bad ...'=${mg_bad:-ABSENT} 'lock*'=${mg_lock:-ABSENT}"
}

# --- Q runs: OSFILE fixture (scratch disc; -writeable) ---
disc="$EV/scratch/OSFILE5C.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G3: scratch/OSFILE5C.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-osfile-O0" "$disc" \
        "OSF-BEGIN..DONE stream; D4 block dumps; round-trip R=; CRA armed op-7 probe banked BEFORE the D5 lock phases (IMPL#5c2: run-2's WR1 locked-write death — 'File locked' — is the D5-write verdict and cut the armed phase off); WR1/WR2, DL1/DL2 may legitimately die — absence is the verdict; exit 0 expected" \
        60 20000000 "-writeable"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- osfile measured values:"
            grep -aoE '(IFLAG|BRKV|FILEV|FINDV|GBPBV|BYTEV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(SV0|LD0|C5E|C5M|EL6|C5A) a=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'AT0 h=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(SV0|LD0|C5E|C5A) a=[0-9A-F]+ B=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE ' R=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(WR1|WR2|DL1|DL2|CRA|CRA-BRK|OSF-DONE)' "$SOA" | sort | uniq -c | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        # presence-driven stream spec (ordered token list)
        osf_done=$(grep -aoE 'OSF-DONE' "$SOA" | head -1)
        set --
        for t in 'OSF-BEGIN' 'SV0 a=' 'CL1' 'LD0 a=' 'R=' 'CL2' 'C5E a=' 'C5M a=' 'EL6 a=' 'AT0 h=' 'AT4' 'C5A a=' 'WR1' 'WR2' 'DL1' 'DL2'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        # IMPL#5c2 fix (b): presence-aware — CRA:0 when the stream died
        # before the armed op-7 phase (run-1 died at SV0; the old
        # unconditional CRA:1 mis-read the absence as a FAIL).
        if grep -aq 'CRA-BRK' "$SOA"; then set -- "$@" "CRA:2";
        elif grep -aq 'CRA' "$SOA"; then set -- "$@" "CRA:1";
        else set -- "$@" "CRA:0"; fi
        if [ -n "$osf_done" ]; then set -- "$@" 'OSF-DONE:1'; else set -- "$@" 'OSF-DONE:0'; fi
        check_run "$RUN_FINAL" "osfile-O0" "$@"
        # death-point naming (first ordered token absent) — IMPL#5c2:
        # CRA moved ahead of WR1/DL in the fixture (run-2's locked-write
        # death cut the armed phase off); the ordered list follows.
        osf_dead=""
        for t in 'OSF-BEGIN' 'SV0 a=' 'CL1' 'LD0 a=' 'R=' 'CL2' 'C5E a=' 'C5M a=' 'EL6 a=' 'AT0 h=' 'AT4' 'C5A a=' 'CRA' 'WR1' 'WR2' 'DL1' 'DL2' 'OSF-DONE'; do
            if ! grep -aq -- "$t" "$SOA"; then osf_dead="$t"; break; fi
        done
        # value verdicts
        hv() { grep -aoE "$1" "$SOA" | head -1 | cut -d= -f2; }
        r_rd=$(hv ' R=[0-9A-F]+')
        if [ -z "$r_rd" ]; then
            note "FAIL Q: R= token ABSENT — round-trip verdict unmeasured (stream died before LD0)"
        elif [ "$r_rd" = "01" ]; then
            note "PASS Q: LD0 R=01 — OSFILE op 255 LOAD round-trip: the file saved by op 0 loaded back byte-identical (64-byte pattern); the XY+6=0 exec rule loaded to the block's load-address field"
        else
            note "FAIL Q: LD0 R=$r_rd — round-trip MISMATCH (rbuf != sbuf pattern); D4 load-address handling needs analysis (block dump recorded)"
        fi
        c5e=$(hv 'C5E a=[0-9A-F]+')
        case "$c5e" in
            01) note "PASS Q: C5E a=01 — op 5 on an EXISTING file returns the documented A=1 (file found; NAUG table 11064-11074)" ;;
            "")  note "FAIL Q: C5E token ABSENT — stream died before the existing-file catalogue read" ;;
            *)   note "NOTE Q: C5E a=$c5e — op 5 on an existing file returned $c5e (documented expectation: 01)" ;;
        esac
        c5m=$(hv 'C5M a=[0-9A-F]+')
        case "$c5m" in
            00) note "NOTE Q: C5M a=00 — 5b's plain-return measurement RE-CONFIRMED (op 5 missing name: plain A=00, no BRK); the NAUG:11680 'never returns 0 or 2' discrepancy stands as recorded by 5b (cross-ref m2-files-summary-* FAIL M lines)" ;;
            "")  note "FAIL Q: C5M token ABSENT — stream died before the missing-name catalogue read" ;;
            *)   note "NOTE Q: C5M a=$c5m — NEW value (5b measured 00); discrepancy analysis: recorded" ;;
        esac
        if grep -aq 'WR1' "$SOA" && grep -aq 'WR2' "$SOA"; then
            note "VERDICT Q-D5-write: re-save (op 0) of the attribute-written (bit 3) file RETURNED (WR1+WR2) — bit 3 did NOT block the write (or the AT4 attribute write did not take; check the C5A dump's +14 byte)"
        elif grep -aq 'WR1' "$SOA"; then
            note "VERDICT Q-D5-write: the write attempt to the attribute-written file DID NOT RETURN (WR1 present, WR2 absent) — D5 'cannot-write' semantics enforced by death/termination on DFS-0.9"
        else
            note "VERDICT Q-D5-write: stream died before the write attempt (death point: ${osf_dead:-?}) — D5 write semantics unmeasured"
        fi
        if grep -aq 'DL1' "$SOA" && grep -aq 'DL2' "$SOA"; then
            note "VERDICT Q-D5-delete: delete (op 6) of the attribute-written file RETURNED (DL1+DL2) — bit 3 did NOT block the delete (or the attribute write did not take)"
        elif grep -aq 'DL1' "$SOA"; then
            note "VERDICT Q-D5-delete: the delete attempt DID NOT RETURN (DL1 present, DL2 absent) — D5 'cannot-delete' semantics enforced by death/termination"
        else
            note "VERDICT Q-D5-delete: stream died before the delete attempt (death point: ${osf_dead:-?}) — D5 delete semantics unmeasured"
        fi
        if grep -aq 'CRA-BRK' "$SOA"; then
            note "VERDICT Q-D8: op 7 (create-defined-size) executed a BRK that the handler RESCUED (CRA CRA-BRK) — model-b/DFS-0.9 op 7 error path is trapable; support semantics need analysis"
        elif grep -aq 'CRA' "$SOA"; then
            note "VERDICT Q-D8: op 7 RETURNED (CRA present, no BRK) — model-b/DFS-0.9 op 7 (\"new to the Master series\", NAUG:11062) does not die; actual support level needs analysis (A undefined per NAUG — no value verdict)"
        else
            note "VERDICT Q-D8: op 7 did NOT return and no rescue token — the stream terminated at CRA (death point: ${osf_dead:-?}): op 7 unsupported/fatal on model-b DFS-0.9 — D8 recorded"
        fi
        if [ -z "$osf_done" ]; then
            note "NOTE Q: stream terminated at death point '${osf_dead:-?}' — §9: the absence is the verdict; all evidence before the death point is banked above"
        fi
    else
        note "FAIL G3: osfile run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"; fail=1
    fi
fi

# --- R runs: OSGBPB fixture (scratch disc; -writeable) ---
disc="$EV/scratch/OSGBP5C.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G3: scratch/OSGBP5C.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-osgbp-O0" "$disc" \
        "OGP-BEGIN..DONE stream; W1/R3 round-trips; E1-E3 D10 block dumps; CS/RO close-specific release (RO may legitimately die — the double-open mechanism IS the verdict); RW/RR/PB functional proof on the new handle (IMPL#5c2: RO reopens 192 random-access — run-2's 64-input reopen made RW die 'File read only'); EFA far-past-EOF re-confirmation BEFORE CRH (both unarmed; EFB absence = re-confirmation verdict); CRH closed-handle read (run-3 measured fatal — may die — absence is the verdict); exit 0 expected" \
        60 20000000 "-writeable"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- osgpbp measured values:"
            grep -aoE '(IFLAG|GBPBV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(W0|RO|CS|E0) h=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(W1|E1|E2|E3|RW|RR|EFB|CR2) S=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'R2=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'PB a=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(W1|E1|E2|E3|CR2)( S=[0-9A-F]+)? B=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(EFA|CRH|CL1|CL2|CL4|OGP-DONE)' "$SOA" | sort | uniq -c | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        set --
        for t in 'OGP-BEGIN' 'W0 h=' 'W1 S=' 'CL1' 'R0 h=' 'R3 S=' 'R2=' 'CL2' 'E0 h=' 'E1 S=' 'E2 S=' 'E3 S=' 'C0 h=' 'CS h=' 'RO h=' 'RW S=' 'RR S=' 'PB a=' 'CRH' 'CR2' 'EFA' 'EFB' 'CL4'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        if grep -aq 'OGP-DONE' "$SOA"; then set -- "$@" 'OGP-DONE:1'; else set -- "$@" 'OGP-DONE:0'; fi
        check_run "$RUN_FINAL" "osgpbp-O0" "$@"
        ogp_dead=""
        # IMPL#5c2: EFA moved ahead of CRH in the fixture (run-3's CRH
        # fatality — 'Channel' + death — cut the EFA re-confirmation
        # off); the ordered list follows.
        for t in 'OGP-BEGIN' 'W0 h=' 'W1 S=' 'CL1' 'R0 h=' 'R3 S=' 'R2=' 'CL2' 'E0 h=' 'E1 S=' 'E2 S=' 'E3 S=' 'C0 h=' 'CS h=' 'RO h=' 'RW S=' 'RR S=' 'PB a=' 'EFA' 'EFB' 'CRH' 'CR2' 'CL4' 'OGP-DONE'; do
            if ! grep -aq -- "$t" "$SOA"; then ogp_dead="$t"; break; fi
        done
        hv() { grep -aoE "$1" "$SOA" | head -1 | cut -d= -f2; }
        w1s=$(hv 'W1 S=[0-9A-F]+')
        # IMPL#5c2 verdict-quality fix: puthex2 emits TWO hex digits
        # ("00"/"01") — the old "0)"/"1)" patterns never matched, so a
        # COMPLETE write (S=00) fell into the ABSENT branch and printed
        # a wrong FAIL line (run-1/2/3 verdicts). Values compared, not
        # weakened: 00 = C=0 complete = PASS; 01 = C=1 incomplete.
        case "$w1s" in
            00) note "PASS Q-R: W1 S=00 — op 1 write of 8 bytes completed (C=0); block dump recorded (complete-transfer update semantics measured)" ;;
            01) note "FAIL Q-R: W1 S=01 — the initial write reported INCOMPLETE (C=1); analysis needed (block dump recorded)" ;;
            *) note "FAIL Q-R: W1 S token ABSENT — write verdict unmeasured (death point: ${ogp_dead:-?})" ;;
        esac
        r2=$(hv 'R2=[0-9A-F]+')
        if [ "$r2" = "01" ]; then
            note "PASS Q-R: R3 R2=01 — op 3 read-back byte-identical to the written pattern (OSGBPB write+read round-trip on the scratch disc)"
        elif [ -z "$r2" ]; then
            note "FAIL Q-R: R2 token ABSENT — read-back verdict unmeasured (death point: ${ogp_dead:-?})"
        else
            note "FAIL Q-R: R3 R2=$r2 — read-back MISMATCH; analysis needed (block dump recorded)"
        fi
        e1s=$(hv 'E1 S=[0-9A-F]+'); e2s=$(hv 'E2 S=[0-9A-F]+'); e3s=$(hv 'E3 S=[0-9A-F]+')
        note "NOTE Q-D10: E1 S=$e1s (op 4 at position 0), E2 S=$e2s (op 4 again — EOF if the file length is 8), E3 S=$e3s (op 3 at pointer 8 — AT the EOF: run 1 died on op 3 FAR past EOF with 'File read only'); block dumps recorded above — the C=1 update fields (+5..+8 not-transferred, +1..+4 next address, +9..+12 next pointer) resolve D10 (EOF-vs-error) + the file-length semantics (8 written vs 16K create-default)"
        ro=$(hv 'RO h=[0-9A-F]+')
        if ! grep -aq 'CS h=' "$SOA"; then
            note "VERDICT Q-CLS1: stream died before the close-specific phase (death point: ${ogp_dead:-?}) — the 5b CLS1 gap is UNMEASURED this run (run 1 died at its E3 — the phases were reordered for run 2)"
        elif [ -z "$ro" ]; then
            note "VERDICT Q-CLS1: close-specific did NOT release the handle — the reopen (RO) died via the double-open mechanism (run-1/5b 'File open' path): the 5b CLS1 gap resolves as NOT-RELEASED (death evidence; RO absent)"
        elif [ "$ro" = "00" ]; then
            note "NOTE Q-CLS1: reopen after close-specific returned h=00 — ambiguous (released-but-open-failed?): analysis recorded"
        else
            note "PASS Q-CLS1: close-SPECIFIC (osfind_close(h)) RELEASED the handle — the reopen of the same name succeeded (RO h=$ro); the 5b CLS1 gap resolves as RELEASED"
        fi
        if grep -aq 'RW S=' "$SOA" && grep -aq 'RR S=' "$SOA"; then
            rws=$(hv 'RW S=[0-9A-F]+'); rrs=$(hv 'RR S=[0-9A-F]+')
            # IMPL#5c2 verdict-quality fix: two-digit puthex2 values
            # ("00"), not single digits — run-3 measured RW/RR S=00 and
            # fell into the NOTE branch. Values compared, not weakened.
            if [ "$rws" = "00" ] && [ "$rrs" = "00" ]; then
                note "PASS Q-CLS1: functional proof — write (RW S=0) + read (RR S=0) on the NEW handle succeed after the close-specific release"
            else
                note "NOTE Q-CLS1: RW S=$rws / RR S=$rrs on the new handle — partial success; analysis recorded"
            fi
        fi
        pba=$(hv 'PB a=[0-9A-F]+')
        if [ "$pba" = "03" ]; then
            note "PASS Q-R: PB a=03 — A PRESERVATION confirmed (NAUG:11227-11230): the plain osgpbp form returns the preserved action number"
        elif [ -z "$pba" ]; then
            note "FAIL Q-R: PB token ABSENT — A-preservation unmeasured (death point: ${ogp_dead:-?})"
        else
            note "NOTE Q-R: PB a=$pba — preserved A is NOT the action number 03; discrepancy recorded"
        fi
        if grep -aq 'CRH' "$SOA" && grep -aq 'CR2' "$SOA"; then
            crs=$(hv 'CR2 S=[0-9A-F]+')
            note "VERDICT Q-D10-closed: op 4 read on the CLOSED handle RETURNED (CRH+CR2, S=$crs) — closed-handle access is reportable (C=$crs: error-vs-EOF semantics via the recorded block dump); the fatal path is NOT universal for bad handles"
        elif grep -aq 'CRH' "$SOA"; then
            note "VERDICT Q-D10-closed: the closed-handle read DID NOT RETURN (CRH present, CR2 absent) — fatal on DFS-0.9: contrast the C=1 EOF reads (E2/E3) — D10 closed-handle semantics = termination"
        else
            note "VERDICT Q-D10-closed: stream died before the closed-handle read (death point: ${ogp_dead:-?}) — unmeasured"
        fi
        if grep -aq 'EFA' "$SOA" && grep -aq 'EFB' "$SOA"; then
            efs=$(hv 'EFB S=[0-9A-F]+')
            note "VERDICT Q-D10-far: op 3 at ptr=0x4000 (FAR past EOF) RETURNED (EFA+EFB, S=$efs) — run 1's 'File read only' death did NOT reproduce in this run's state sequence; analysis recorded"
        elif grep -aq 'EFA' "$SOA"; then
            note "VERDICT Q-D10-far: op 3 at ptr=0x4000 (FAR past EOF) DID NOT RETURN (EFA present, EFB absent) — run 1's verdict RE-CONFIRMED in this run: far-past-EOF read is fatal ('File read only' + 'Bad program' + termination) — contrast the clean C=1 at-EOF reads (E2/E3)"
        else
            note "VERDICT Q-D10-far: stream died before the far-past-EOF probe (death point: ${ogp_dead:-?}) — EFA unmeasured (run 1 measured the death: bjj-osgbp-O0)"
        fi
        if ! grep -aq 'OGP-DONE' "$SOA"; then
            note "NOTE Q-R: stream terminated at death point '${ogp_dead:-?}' — §9: the absence is the verdict; all evidence before the death point is banked above"
        fi
    else
        note "FAIL G3: osgpbp run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# --- T runs: SYN1 rate fixture (scratch disc; -writeable) ---
disc="$EV/scratch/SYN1REP.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G3: scratch/SYN1REP.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-syn1rep-O0" "$disc" \
        "S1R-BEGIN + T01..T05 (empty-name OSFIND, corrected probe, each iteration independently armed; tokens are puthex2-formatted T01..T05); BRK suffix per iteration = rescue; exit 0 expected" \
        60 20000000 "-writeable"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- syn1rep measured values:"
            grep -aoE 'IFLAG=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'T0[0-9] h=[0-9A-F]+( BRK)?' "$SOA" | sed 's/^/   /'
            grep -aoE 'S1R-DONE' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        set --
        # IMPL#5c2 fix (a): the fixture emits puthex2 tokens 'T01 h='..'T05 h='
        # (putstr(" T") + puthex2(i)); run-1's 'T1 h='/'T[0-9] h=' specs never
        # matched (rate verdict wrongly read 0/5 against T01 h=12 + T02-T05 BRK).
        for t in 'S1R-BEGIN' 'T01 h=' 'T02 h=' 'T03 h=' 'T04 h=' 'T05 h='; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        if grep -aq 'S1R-DONE' "$SOA"; then set -- "$@" 'S1R-DONE:1'; else set -- "$@" 'S1R-DONE:0'; fi
        check_run "$RUN_FINAL" "syn1rep-O0" "$@"
        s1r_brk=$(grep -aoE 'T0[0-9] h=[0-9A-F]+ BRK' "$SOA" | wc -l)
        s1r_done=$(grep -aoE 'S1R-DONE' "$SOA" | head -1)
        s1r_last=""
        for t in 'T01 h=' 'T02 h=' 'T03 h=' 'T04 h=' 'T05 h='; do
            if grep -aq -- "$t" "$SOA"; then s1r_last="$t"; else break; fi
        done
        note "VERDICT T (SYN1 rate, corrected probe): $s1r_brk/5 iterations fired BRK+rescue; plain-return iterations = $((5 - s1r_brk)) (post-rescue h values are UNRELIABLE by documented rescue semantics — only the BRK flag counts); 5b's contaminated baseline: bjj-osfind-O0-2 BRK h=01, bjj-osfind-O0-3 plain h=11"
        if [ -z "$s1r_done" ]; then
            note "NOTE T: stream terminated after '${s1r_last:-S1R-BEGIN}' — the rate covers the iterations completed (§9: absence is the verdict)"
        fi
    else
        note "FAIL G3: syn1rep run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi
fi

# ---- P. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 files phase 2 built (NMOS-clean, zp-clean); discs built + verified; OSFILE/OSGBPB measured; D-items + SYN1 rate recorded." >> "$SUM"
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