#!/bin/sh
# BeebCC M2 files runner — IMPL#5b dispatch (M2 file-bindings phase 1:
# BRK error-path probe + OSFIND binding; OSFILE/OSGBPB deferred to
# IMPL#5c). PLAN.md §7 ("Implement OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE
# and OSGBPB incrementally"); mos-bindings.md §5/§6.3, V30.
#
# WHY A SEPARATE RUNNER (evidence-preservation policy, IMPL#4 lesson):
# run-m2.sh writes FIXED RUNID dirs and TRUNCATES artifacts/m2/
# m2-summary.txt on every invocation — re-running it would overwrite
# recorded QA#5 evidence. run-m2.sh now carries a DEPRECATION GUARD
# (BEEBCC_M2_LEGACY_RUN escape hatch). This runner touches ONLY new
# paths: build/m2/{brkprobe,brkprobe2,osfind}-*, artifacts/m2/
# {bjj-brkprob-*,bjj-brkpro2-*,bjj-osfind-*}, artifacts/m2/scratch/
# (write-test discs ONLY), and the fresh-named summary
# artifacts/m2/m2-files-summary[-N].txt. fresh_rid covers the PRIMARY
# run dir AND the bail-retry path (the run-1 violation lesson).
#
# DFS ROM discipline (mos-bindings.md §5.3: "record the DFS ROM hash
# with every run"): the ROM beebjit actually loads is
# build/upstream/beebjit/roms/DFS-0.9.rom (beebjit's default rom dir,
# CWD-relative; m0-inventory general/dfs09.rom, expected sha256
# prefix ea8230cf). Its sha256 is recorded in the header AND on every
# run line; a prefix mismatch FAILS the run section (evidence integrity).
#
# Scratch-disc convention (IMPL#5b brief): anything that WRITES runs
# from artifacts/m2/scratch/ — a disc built FRESH per invocation
# (OSFIND.ssd; guest file-creation writes land in beebjit's in-memory
# image, -writeable clears beebjit's default write protection; no
# -mutable: the host image file is never modified). A recorded
# evidence disc is NEVER written. The BRK probes are read-only
# (catalogue-read of a missing file) and run from build/m2 discs.
#
# Bail-retry convention (toolchain/pins.md; QA#4/RSR#1): a beebjit
# startup bail (exit != 0 + "BAILING" stderr) is recorded as a FAILED
# run (kept, never overwritten) and retried into a FRESH run dir. §9:
# timeout/crash/missing output fail the run; UNAVAILABLE is never a
# pass. NOTE for the BRK probes: a guest RESET is not a crash — the
# machine keeps emulating to the cycle budget and beebjit exits 0; the
# probe verdicts are derived from token presence/absence.
#
# Sections:
#   M. BRK error-path probe P1 (brkprobe.c + files-probes.S) x {-O0}:
#      NO handler — the headline measurement: does a DFS file error
#      (OSFILE A=5, missing name) return, reset, or hang? Tokens +
#      message grep + runner-side verdict.
#   N. BRK error-path probe P2 (brkprobe2.c + files-probes.S) x {-O0}:
#      candidate-handler variant — is the error path a trapable BRK,
#      and can a longjmp handler rescue control? (IMPL#5c design
#      input.)
#   N3. BRK error-path probe P3 (brkprobe3.c + files-probes.S) x
#      {-O0}: the LOAD variant (OSFILE A=255 on a missing name — the
#      brief's literal "load op"; the "open" half is covered by the
#      osfind MISS phase).
#   O. OSFIND binding + fixture (osfind.c + files-probes.S) x {-O0}:
#      wrapper proofs (osfind = ldx __rc2/ldy __rc3/jmp $FFCE;
#      osfind_close = tay/lda #0/jmp $FFCE), call-site listing
#      (pointer arg in __rc2/__rc3 — measured), NMOS scan, scratch
#      disc, -writeable run, V30-partial verdicts (open variants,
#      create evidence, missing A=0, bad-syntax BRK candidates, the
#      run-1 fatal double-open input reproduced ARMED as the DP probe,
#      close-state evidence).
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
INFO_PL="${BEEBCC_INFO_PL:-}"   # user-supplied external tool (mmb_utils info.pl); no in-repo default — set BEEBCC_INFO_PL to enable, else UNAVAILABLE (owner directive 2026-12-21: nothing outside the repo referenced)

SUM="$EV/m2-files-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-files-summary-$sn.txt"; done
mkdir -p "$OUT" "$EV" "$EV/scratch"
: > "$SUM"

# First unused run-dir name under $EV for BASE (never overwrites evidence;
# used for the PRIMARY run AND every retry — IMPL#4 run-2 lesson).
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
# run-m2-bindings.sh.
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
    echo "# M2 files summary (IMPL#5b: BRK probes + OSFIND) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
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
    sha256sum "$ROOT/tests/m2/brkprobe.c" "$ROOT/tests/m2/brkprobe2.c" \
        "$ROOT/tests/m2/brkprobe3.c" "$ROOT/tests/m2/osfind.c" \
        "$ROOT/tests/m2/files-probes.S" \
        "$ROOT/tests/m2/run-m2-files.sh" 2>/dev/null | sed 's/^/   /'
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

# ---- M. BRK error-path probe P1 (no handler) ------------------------------------
echo >> "$SUM"
echo "== M. BRK error-path probe P1 x {-O0} (tests/m2/brkprobe.c + files-probes.S) — NO handler ==" >> "$SUM"
build_fix brkprobe "$ROOT/tests/m2/brkprobe.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- new symbols (P1):"
        "$NM" "$ELF" 2>/dev/null | grep -E " (brk_iflag|brk_osfile5|brk_handler|brk_armed|brk_hit)$" | awk '{printf "   %s %s\n", $1, $3}'
        echo "-- probe brk_osfile5 [$(echo $(wrk "$ELF" brk_osfile5 11) | tr '\n' ';')]"
        echo "-- call sites (-fno-lto -S listing):"
        grep -E 'jsr[[:space:]]+(brk_iflag|brk_osfile5)' "$OUT/brkprobe-O0/brkprobe.s" | sed 's/^/   /'
    } >> "$SUM"
    w=$(wrk "$ELF" brk_osfile5 11)
    echo "$w" | grep -q "tsx" && echo "$w" | grep -q "jsr" && echo "$w" | grep -q "ffdd" || {
        note "FAIL M: brk_osfile5 proof missing tsx/jsr/\$FFDD (SP-save + rescue protocol + OSFILE entry)"; fail=1; }
    scan_fix brkprobe
    # Disc: read-only fixture (catalogue-read of a missing file) — build/m2,
    # NOT the scratch convention (nothing writes).
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "BRKPROB")
    if python3 "$ROOT/tools/mkssd.py" build -o "$OUT/brkprobe-O0/BRKPROB.ssd" -t "BEEBCC M2" \
            --boot "$boot" "BRKPROB:0x1900:0x1900:$OUT/brkprobe-O0/brkprobe.img" \
            >> "$OUT/brkprobe-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$OUT/brkprobe-O0/BRKPROB.ssd" >> "$OUT/brkprobe-O0/mkssd.txt" 2>&1; then
        note "PASS M: BRKPROB.ssd built + mkssd read-back"
    else
        note "FAIL M: mkssd BRKPROB"; fail=1
    fi
fi

# ---- N. BRK error-path probe P2 (candidate handler) ------------------------------
echo >> "$SUM"
echo "== N. BRK error-path probe P2 x {-O0} (tests/m2/brkprobe2.c + files-probes.S) — candidate handler ==" >> "$SUM"
build_fix brkprobe2 "$ROOT/tests/m2/brkprobe2.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- handler brk_handler [$(echo $(wrk "$ELF" brk_handler 14) | tr '\n' ';')]"
        echo "-- call sites (-fno-lto -S listing):"
        grep -E 'jsr[[:space:]]+(brk_iflag|brk_osfile5|brk_cli|brk_sei)' "$OUT/brkprobe2-O0/brkprobe2.s" | sed 's/^/   /'
    } >> "$SUM"
    w=$(wrk "$ELF" brk_handler 14)
    echo "$w" | grep -q "sei" && echo "$w" | grep -q "inc" && echo "$w" | grep -q "txs" \
        && echo "$w" | grep -q "jmp" && echo "$w" | grep -q "rti" || {
        note "FAIL N: brk_handler proof missing sei/inc/txs/jmp/rti (armed longjmp + pass-through RTI)"; fail=1; }
    scan_fix brkprobe2
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "BRKPRO2")
    if python3 "$ROOT/tools/mkssd.py" build -o "$OUT/brkprobe2-O0/BRKPRO2.ssd" -t "BEEBCC M2" \
            --boot "$boot" "BRKPRO2:0x1900:0x1900:$OUT/brkprobe2-O0/brkprobe2.img" \
            >> "$OUT/brkprobe2-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$OUT/brkprobe2-O0/BRKPRO2.ssd" >> "$OUT/brkprobe2-O0/mkssd.txt" 2>&1; then
        note "PASS N: BRKPRO2.ssd built + mkssd read-back"
    else
        note "FAIL N: mkssd BRKPRO2"; fail=1
    fi
fi

# ---- N3. BRK error-path probe P3 (LOAD variant, no handler) ----------------------
echo >> "$SUM"
echo "== N3. BRK error-path probe P3 x {-O0} (tests/m2/brkprobe3.c + files-probes.S) — OSFILE A=255 LOAD on missing name ==" >> "$SUM"
build_fix brkprobe3 "$ROOT/tests/m2/brkprobe3.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- probe brk_osfile255 [$(echo $(wrk "$ELF" brk_osfile255 11) | tr '\n' ';')]"
        echo "-- call sites (-fno-lto -S listing):"
        grep -E 'jsr[[:space:]]+(brk_iflag|brk_osfile255)' "$OUT/brkprobe3-O0/brkprobe3.s" | sed 's/^/   /'
    } >> "$SUM"
    w=$(wrk "$ELF" brk_osfile255 11)
    echo "$w" | grep -q "tsx" && echo "$w" | grep -q "jsr" && echo "$w" | grep -q "ffdd" || {
        note "FAIL N3: brk_osfile255 proof missing tsx/jsr/\$FFDD"; fail=1; }
    scan_fix brkprobe3
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "BRKPRO3")
    if python3 "$ROOT/tools/mkssd.py" build -o "$OUT/brkprobe3-O0/BRKPRO3.ssd" -t "BEEBCC M2" \
            --boot "$boot" "BRKPRO3:0x1900:0x1900:$OUT/brkprobe3-O0/brkprobe3.img" \
            >> "$OUT/brkprobe3-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$OUT/brkprobe3-O0/BRKPRO3.ssd" >> "$OUT/brkprobe3-O0/mkssd.txt" 2>&1; then
        note "PASS N3: BRKPRO3.ssd built + mkssd read-back"
    else
        note "FAIL N3: mkssd BRKPRO3"; fail=1
    fi
fi

# ---- O. OSFIND binding + fixture -------------------------------------------------
echo >> "$SUM"
echo "== O. OSFIND binding + fixture x {-O0} (tests/m2/osfind.c + files-probes.S) — V30 partial ==" >> "$SUM"
build_fix osfind "$ROOT/tests/m2/osfind.c"
if [ -n "${IMG:-}" ]; then
    {
        echo "-- wrapper osfind [$(echo $(wrk "$ELF" osfind 3) | tr '\n' ';')]"
        echo "-- wrapper osfind_close [$(echo $(wrk "$ELF" osfind_close 3) | tr '\n' ';')]"
        echo "-- probe brk_osfind_syntax [$(echo $(wrk "$ELF" brk_osfind_syntax 10) | tr '\n' ';')]"
        echo "-- call sites (-fno-lto -S listing; pointer arg MUST land in __rc2/__rc3):"
        grep -B6 'jsr[[:space:]]*osfind$' "$OUT/osfind-O0/osfind.s" | head -30 | sed 's/^/   /'
        echo "-- call counts: osfind=$(grep -c 'jsr[[:space:]]*osfind$' "$OUT/osfind-O0/osfind.s") osfind_close=$(grep -c 'jsr[[:space:]]*osfind_close' "$OUT/osfind-O0/osfind.s") brk_osfind_syntax=$(grep -c 'jsr[[:space:]]*brk_osfind_syntax' "$OUT/osfind-O0/osfind.s")"
    } >> "$SUM"
    w=$(wrk "$ELF" osfind 3)
    echo "$w" | grep -q "ldx" && echo "$w" | grep -q "ldy" && echo "$w" | grep -q "jmp" && echo "$w" | grep -q "ffce" || {
        note "FAIL O: osfind wrapper missing ldx/ldy/jmp \$FFCE (__rc2->X, __rc3->Y per NAUG X=LSB)"; fail=1; }
    w=$(wrk "$ELF" osfind_close 3)
    echo "$w" | grep -q "tay" && echo "$w" | grep -q "lda" && echo "$w" | grep -q "ffce" || {
        note "FAIL O: osfind_close wrapper missing tay/lda #0/jmp \$FFCE"; fail=1; }
    n=$(grep -c 'jsr[[:space:]]*osfind$' "$OUT/osfind-O0/osfind.s")
    [ "$n" -ge 4 ] || { note "FAIL O: osfind call-site count $n < 4 (listing suspect)"; fail=1; }
    scan_fix osfind
    # Disc: WRITES (file creation) — scratch convention: fresh disc under
    # artifacts/m2/scratch/, never a recorded evidence disc.
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "OSFIND")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/OSFIND.ssd" -t "BEEBCC M2" \
            --boot "$boot" "OSFIND:0x1900:0x1900:$OUT/osfind-O0/osfind.img" \
            >> "$OUT/osfind-O0/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/OSFIND.ssd" >> "$OUT/osfind-O0/mkssd.txt" 2>&1; then
        note "PASS O: scratch/OSFIND.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/OSFIND.ssd" | cut -d' ' -f1))"
    else
        note "FAIL O: mkssd OSFIND (scratch)"; fail=1
    fi
fi

# ---- G2. beebjit runs + assertions ------------------------------------------------
echo >> "$SUM"
echo "== G2. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention; DFS ROM hash per run) ==" >> "$SUM"
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE G2: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# one recorded attempt; sets RUN_RC, RUN_FINAL. FLAGS: extra beebjit options
# (e.g. -writeable for discs the guest writes).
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
    # Assertion basis (IMPL#5b run-2 finding): beebjit HOST log lines
    # ("info:instruction:BCD mode was used..." on DFS decimal arithmetic,
    # "info:misc:BBC thread exited", "unimplemented:misc:write of TUBE
    # region") interleave into the RAW stdout capture and can SPLIT guest
    # tokens mid-stream (measured: "OSFND-info:instruction:BCD...\n-BEGIN"
    # split OSFND-BEGIN — m1check found 0 of 1 while every other spec
    # passed). The raw capture remains the recorded evidence (§9); token
    # assertions run against a copy with each host-log run INCLUDING its
    # trailing newline removed (so tokens rejoin; the log text always
    # ends the line in the observed captures). Guest output never
    # contains these prefixes in this fixture set.
    if [ -f "$RUN_FINAL/stdout.txt" ]; then
        python3 - "$RUN_FINAL/stdout.txt" "$RUN_FINAL/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
# Strip beebjit HOST log runs ("info:<cat>:...", "unimplemented:<cat>:...")
# INCLUDING their trailing newline, so guest tokens split across a log
# line rejoin ("OSFND" + log + "-BEGIN" -> "OSFND-BEGIN"). Guest output
# in this fixture set never contains these prefixes; the RAW capture
# stays the recorded evidence (§9) — this copy is the assertion basis.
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
        note "PASS G2: $label stream assertions"
    else
        note "FAIL G2: $label stream assertions (exit $crc)"; fail=1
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
    note "   messages: 'File not found'=${mg_fnd:-ABSENT} 'Not found error'=${mg_syn:-ABSENT} 'Bad program'=${mg_prog:-ABSENT} first-'Bad ...'=${mg_bad:-ABSENT}"
}

# --- M runs: BRK probe P1 (no handler) ---
disc="$OUT/brkprobe-O0/BRKPROB.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G2: BRKPROB disc missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-brkprob-O0" "$disc" \
        "BRKP-BEGIN + IFLAG/BRKV measured; verdict from ARET/DONE presence (returned vs terminated); exit 0 expected (guest reset is not a crash)" \
        60 20000000 ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- brkprobe P1 measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'OSF5 a=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        if grep -aq 'BRKP-ARET' "$SOA"; then
            check_run "$RUN_FINAL" "brkprobe-O0" \
                'BRKP-BEGIN:1' 'IFLAG=:1' 'BRKV=:1' 'BRKP-ARET:1' 'BRKP-DONE:1'
            a5=$(grep -aoE 'OSF5 a=[0-9A-F]+' "$SOA" | head -1 | cut -d= -f2)
            note "VERDICT M: P1=RESUMED-PLAIN — OSFILE A=5 on a missing file RETURNED (a=$a5); NAUG:11680 'never returns 0 or 2' check:"
            case "$a5" in
                00|02) note "FAIL M: P1 returned a=$a5 — NAUG:11680-11681 says DFS never returns 0 or 2 for OSFILE instead of a 'File not found' error. Nuance: WHO answered is unresolved (FILEV &212 hook state unmeasured — DFS vs MOS generic layer), and the LOAD path (P3/N3) DID produce the DFS-style error, so the NAUG claim holds for load but not for this A=5 input — discrepancy recorded for the director." ; fail=1 ;;
                *)     note "PASS M: P1 returned a=$a5 (not 00/02 — no direct NAUG contradiction; recorded)" ;;
            esac
        else
            check_run "$RUN_FINAL" "brkprobe-O0" \
                'BRKP-BEGIN:1' 'IFLAG=:1' 'BRKV=:1' 'BRKP-ARET:0' 'BRKP-DONE:0'
            note "VERDICT M: P1=TERMINATED — the DFS file-error path did NOT return control to the program (post-call tokens absent; see message line above). Consistent with NAUG §8.13 (DFS error helpers TXS + JMP reset, 'should not return'); the IMPL#5c OSFILE binding must NOT rely on a return from the error path."
        fi
    else
        note "FAIL G2: brkprobe run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"; fail=1
    fi
fi

# --- N runs: BRK probe P2 (candidate handler) ---
disc="$OUT/brkprobe2-O0/BRKPRO2.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G2: BRKPRO2 disc missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-brkpro2-O0" "$disc" \
        "BRKP2-BEGIN + HIT0 measured; verdict from RET/HIT (BRK confirmed+rescued vs plain return vs not rescued); exit 0 expected" \
        60 20000000 ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- brkprobe P2 measured values:"
            grep -aoE '(IFLAG|BRKV|HIT0|HIT)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        if grep -aq 'BRKP2-RET' "$SOA"; then
            check_run "$RUN_FINAL" "brkprobe2-O0" \
                'BRKP2-BEGIN:1' 'BRKV=:1' 'HIT0=:1' 'HIT=:1' 'BRKP2-RET:1' 'BRKP2-DONE:1'
            hit=$(grep -aoE ' HIT=[0-9A-F]+' "$SOA" | head -1 | cut -d= -f2)
            if [ "$hit" = "01" ]; then
                note "VERDICT N: P2=BRK-CONFIRMED-RESCUED — the DFS error path executed a BRK (trappable with I=0) and the candidate longjmp handler resumed the program. IMPL#5c design input: an OSFILE error contract CAN be built on a BRK handler."
            elif [ "$hit" = "00" ]; then
                note "VERDICT N: P2=PLAIN-RETURN — control returned WITHOUT any BRK (the error is reportable by plain return; the BRK caveat did not fire for this input)."
            else
                note "FAIL N: P2 returned with HIT=$hit (expected 00 or 01)"; fail=1
            fi
        else
            check_run "$RUN_FINAL" "brkprobe2-O0" \
                'BRKP2-BEGIN:1' 'BRKV=:1' 'HIT0=:1' 'BRKP2-RET:0' 'BRKP2-DONE:0'
            note "VERDICT N: P2=NOT-RESCUED — even with a candidate handler installed and BRK made trapable, control did NOT return: the fatal path is not a trapable BRK (or the handler failed). IMPL#5c design input: OSFILE error handling CANNOT rely on a BRK handler for this path."
        fi
    else
        note "FAIL G2: brkprobe2 run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# --- N3 runs: BRK probe P3 (LOAD variant, no handler) ---
disc="$OUT/brkprobe3-O0/BRKPRO3.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G2: BRKPRO3 disc missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-brkprob3-O0" "$disc" \
        "BRK3-BEGIN + IFLAG/BRKV measured; verdict from ARET/DONE presence (returned vs terminated on the LOAD path); exit 0 expected" \
        60 20000000 ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- brkprobe P3 measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'OSF255 a=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        if grep -aq 'BRK3-ARET' "$SOA"; then
            check_run "$RUN_FINAL" "brkprobe3-O0" \
                'BRK3-BEGIN:1' 'IFLAG=:1' 'BRKV=:1' 'BRK3-ARET:1' 'BRK3-DONE:1'
            a255=$(grep -aoE 'OSF255 a=[0-9A-F]+' "$SOA" | head -1 | cut -d= -f2)
            note "VERDICT N3: P3=RESUMED-PLAIN — OSFILE A=255 (LOAD) on a missing file RETURNED (a=$a255)"
            case "$a255" in
                00|02) note "FAIL N3: P3 returned a=$a255 — NAUG:11680-11681 says DFS never returns 0 or 2 for OSFILE (discrepancy — recorded)"; fail=1 ;;
                *)     note "PASS N3: P3 returned a=$a255 (not 00/02 — no direct NAUG contradiction; recorded)" ;;
            esac
        else
            check_run "$RUN_FINAL" "brkprobe3-O0" \
                'BRK3-BEGIN:1' 'IFLAG=:1' 'BRKV=:1' 'BRK3-ARET:0' 'BRK3-DONE:0'
            note "VERDICT N3: P3=TERMINATED — the LOAD error path did NOT return control (post-call tokens absent; message line above). The fatal DFS error path is op-dependent (A=5 returned in P1) — recorded for the 5c OSFILE design."
        fi
    else
        note "FAIL G2: brkprobe3 run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# --- O runs: OSFIND fixture (scratch disc; -writeable) ---
disc="$EV/scratch/OSFIND.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL G2: scratch/OSFIND.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-osfind-O0" "$disc" \
        "OSFND-BEGIN..DONE full stream; create evidence (O128 then O64 non-zero); MISS h=00 documented path; SYN/DP armed probes (DP may legitimately end the run — its absence is the verdict); exit 0" \
        60 20000000 "-writeable"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- osfind measured values:"
            grep -aoE '(IFLAG|(O128B|O128|O64|O192|CLS1|MISS|SYN1|SYN2|DP1|DP2|DP) h?)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(SYN1-BRK|SYN2-BRK|DP-BRK|DP-RET)' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        hv() { grep -aoE "$1 h=[0-9A-F]+" "$SOA" | head -1 | cut -d= -f2; }
        h128=$(hv O128); h64=$(hv O64); h192=$(hv O192); h128b=$(hv O128B); hmiss=$(hv MISS)
        # Stream shape: the DP phase may LEGITIMATELY end the run (its
        # absence is the verdict, like P1/P2's ARET/RET branches); the
        # safe-phase tokens are always required.
        if grep -aq 'DP h=' "$SOA"; then
            check_run "$RUN_FINAL" "osfind-O0" \
                'OSFND-BEGIN:1' 'O128 h=:1' 'CLSALL1:1' 'O64 h=:1' 'CLSALL2:1' \
                'O192 h=:1' 'CLSALL3:1' 'O128B h=:1' 'CLS1 h=:1' 'CLSALL4:1' \
                'MISS h=:1' 'CLSALL5:1' 'SYN1 h=:1' 'SYN2 h=:1' \
                'DP1 h=:1' 'DP2 h=:1' 'DP h=:1' 'OSFND-DONE:1'
        else
            check_run "$RUN_FINAL" "osfind-O0" \
                'OSFND-BEGIN:1' 'O128 h=:1' 'CLSALL1:1' 'O64 h=:1' 'CLSALL2:1' \
                'O192 h=:1' 'CLSALL3:1' 'O128B h=:1' 'CLS1 h=:1' 'CLSALL4:1' \
                'MISS h=:1' 'CLSALL5:1' 'SYN1 h=:1' 'SYN2 h=:1' \
                'DP1 h=:1' 'DP2 h=:1' 'DP h=:0' 'OSFND-DONE:0'
        fi
        # Phase verdicts (empty-aware: a missing token means the stream
        # terminated at that phase — recorded as FAIL per §9, with the
        # death point named instead of mislabelled "open failed").
        if [ -z "$h128" ]; then
            note "FAIL O: O128 token ABSENT — stream terminated before the create phase"; fail=1
        elif [ "$h128" = "00" ]; then
            note "FAIL O: O128 h=00 — output-open of an ABSENT name failed (create path broken or disc write-blocked; V30 open-output unverified)"; fail=1
        else
            note "PASS O: O128 h=$h128 — create/open-output works on the scratch disc"
        fi
        if [ -z "$h64" ]; then
            note "FAIL O: O64 token ABSENT — stream terminated at the create-proof input-open"; fail=1
        elif [ "$h64" != "00" ]; then
            note "PASS O: O64 h=$h64 — input-open of the created file succeeded: CREATE CONFIRMED (state evidence without OSGBPB); re-open after close-all also confirms close-all RELEASES handles (run-1 mechanism)"
        else
            note "FAIL O: O64 h=00 — input-open of the created file failed: creation NOT confirmed (or close-all did not release; recorded)"; fail=1
        fi
        if [ -z "$h192" ]; then
            note "FAIL O: O192 token ABSENT — stream terminated at the random-access open"; fail=1
        elif [ "$h192" != "00" ]; then
            note "PASS O: O192 h=$h192 — random-access open works on the existing file (clean state; run 1's death was the DOUBLE-open, not op 192 per se)"
        else
            note "FAIL O: O192 h=00 — random-access open failed (V30 open-random unverified)"; fail=1
        fi
        if [ -z "$h128b" ]; then
            note "FAIL O: O128B token ABSENT — stream terminated at the re-open-output phase"; fail=1
        elif [ "$h128b" != "00" ]; then
            note "PASS O: O128B h=$h128b — re-open output on the existing file works"
        else
            note "FAIL O: O128B h=00 — re-open output failed"; fail=1
        fi
        if [ -z "$hmiss" ]; then
            note "FAIL O: MISS token ABSENT — stream terminated at the missing-file open"; fail=1
        elif [ "$hmiss" = "00" ]; then
            note "PASS O: MISS h=00 — input-open of a well-formed MISSING name returns A=0 as documented (NAUG:11267-11272); the missing-file path is NOT fatal and NOT a BRK (contrast the run-1 double-open death and the SYN candidates)"
        else
            note "FAIL O: MISS h=$hmiss — documented A=0 for a missing file not observed (discrepancy — recorded)"; fail=1
        fi
        # Bad-syntax BRK candidates (honest gap if neither fires).
        syn1brk=$(grep -aoE 'SYN1-BRK' "$SOA" | head -1)
        syn2brk=$(grep -aoE 'SYN2-BRK' "$SOA" | head -1)
        syn1h=$(hv SYN1); syn2h=$(hv SYN2)
        if [ -n "$syn1brk" ] || [ -n "$syn2brk" ]; then
            note "PASS O: bad-syntax BRK path CONFIRMED+RESCUED — SYN1(empty) h=$syn1h${syn1brk:+ $syn1brk}; SYN2(1ABC) h=$syn2h${syn2brk:+ $syn2brk}; handler resumed control (V30 BRK-path verdict: BRK executes and is trapable when I=0)"
        else
            note "NOTE O: bad-syntax BRK NOT triggered by either candidate (SYN1 empty h=$syn1h, SYN2 digit-initial h=$syn2h — plain returns). The NAUG:11278-11281 'Not found error' BRK remains unlocated for DFS-0.9; V30 bad-syntax verdict = NOT REPRODUCED with these candidates (honest gap for 5c)."
        fi
        # DP — the run-1 FATAL input (second open of a file with a live
        # handle) reproduced with the rescue handler armed.
        dpbrk=$(grep -aoE 'DP-BRK' "$SOA" | head -1)
        dpret=$(grep -aoE 'DP-RET' "$SOA" | head -1)
        if [ -n "$dpbrk" ]; then
            note "VERDICT O-DP: the fatal double-open input executed a BRK that the candidate handler RESCUED — the fatal DFS error path IS trapable/resumable (I=0). IMPL#5c design input: an OSFILE/OSFIND error contract CAN be built on a BRK handler."
        elif [ -n "$dpret" ]; then
            note "VERDICT O-DP: the fatal input RETURNED (DP-RET) with our handler installed — differs from run 1's death under the default BRKV (&B402, owner of 'Bad program' per basic.rom); the fatal behaviour is BRKV-dependent — recorded for 5c."
        else
            note "VERDICT O-DP: the fatal input TERMINATED the run even with the handler armed (DP token absent — the absence is the evidence; safe-phase evidence banked above). The fatal DFS error path is NOT BRK-rescuable (or not a BRK at all) — consistent with the NAUG §8.13 TXS+JMP-reset story; 5c must NOT rely on handler rescue for it."
        fi
        note "NOTE O: close-state evidence — close-all (CLSALL1-5) measured by flow survival (re-opens after it succeed; run 1 proved the same); close-specific (CLS1) ISSUED but its effect cannot be verified without OSGBPB reads (IMPL#5c). Recorded gap, not a pass."
    else
        note "FAIL G2: osfind run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi
fi

# ---- P. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 files phase 1 built (NMOS-clean, zp-clean); discs built + verified; BRK probes + OSFIND measured; verdicts recorded." >> "$SUM"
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