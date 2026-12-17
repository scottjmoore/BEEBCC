#!/bin/sh
# BeebCC M2 — exit/BRK dispatch runner (PLAN §7:189-191; acceptance-map
# row 7). Companion runner — evidence-preservation policy: this runner
# touches ONLY NEW paths: build/m2/{exitnorm,exitfail,exitfini,brkctl,
# brkmos,brkconsq,discfill,esc,reentr}-O0, artifacts/m2/{bjj-exn,bjj-efc,
# bjj-efi,bjj-bctl,bjj-bmos,bjj-bcsq,bjj-dfl,bjj-esc,bjj-rent}-*,
# artifacts/m2/scratch/{EXN,EFC,EFI,BCTL,BMOS,BCSQ,DFL1,ESC1,RENT}.ssd
# (NEW disc names — every existing scratch disc is NEVER touched), and
# the fresh-named summary artifacts/m2/m2-exitbrk-summary[-N].txt.
# Existing evidence (OSWORD bjj-osword-*/m2-osword-summary*, CLOSE
# bjj-syn2dp-*/bjj-osf6-*/m2-closeout-summary*, 5b/5c/QA dirs, launcher
# trees) is NEVER modified or overwritten.
#
# RUNNER CONVENTIONS (CLOSE D3, landed): beebjit version per run (git
# metadata) + DFS ROM sha256 + seed in the header, EVERY run line, and
# the per-run meta.txt. DFS ROM prefix check ea8230cf (mos-bindings §5.3).
# Bail-retry (toolchain/pins.md): bailed run = FAILED (§9), KEPT, retried
# into a FRESH RUNDIR — fresh_rid covers the primary run AND every retry.
#
# Design authority: docs/exit-brk-design.md (FINALIZED). Sections:
#   S1. exitnorm (P1-1 normal exit + P4-9 repeated execution: the SAME
#       image+disc run TWICE in sequence; round-trip evidence = RS423-fed
#       "XYZ" answered "Mistake"+"Bad program" AFTER EXN-DONE — the
#       interpreter processed a new command after the payload returned;
#       'Bad program' BEFORE EXN-DONE would be a BRK storm = FAIL).
#   S2. exitfail (P1-2 failed init: forced via OSFILE op-5 on the
#       absent-by-construction required file — the measured plain path;
#       oswrch diagnostic + return 2 (class convention) + clean exit).
#   S3. exitfini (P1-3 cleanup convention: claim BRKV+I -> armed phase ->
#       RESTORE BEFORE RTS -> verify -> exit; FINI-OK is the verdict).
#   S4. brkctl (P2-5 UNARMED clean-name double-open CONTROL — CLOSE open
#       question 1, the flip attribution: current binary, no handler,
#       clean name via the plain wrapper, faithful 5b run-1 shape.
#       PLAIN-UNARMED vs FATAL-UNARMED — either verdict banked).
#   S5. brkmos (P2-4 MOS BRK unarmed: bare BRK, default &B402 handler ->
#       "Bad program" termination; post-token absence is the evidence.
#       &B402 attribution SKIPPED per design decision 3 — skip-sanctioned).
#   S6. brkconsq (P2-6 restore-obligation consequence: armed double-open
#       -> DELIBERATELY UNRESTORED bare BRK (pass-through -> SURVIVES) ->
#       RESTORED bare BRK (MOS handler -> "Bad program" death). Same
#       input, different outcome = the obligation is real).
#   S7. discfill (P3 D7 disc-full: op-0 saves of 4096 B (16 sectors)
#       distinct names until DFS reports full; error path = message +
#       return/BRK/fatal? — measured).
#   S8. esc (P4-8 escape via the keyboard-free &7D route — OSWORD2 A6
#       cross-reference: &00 exits C=1, buffer untouched; escape handled
#       on the EXIT path -> clean exit; &7C anomaly window measured).
#   S9. reentr (P5-c stack budgets: HWSP vs stack.hw + SWSP recursion
#       depths vs the map's stack region. P5-(a) BRK/IRQ-inside-wrapper:
#       UNAVAILABLE — beebjit 0.9.8 has no IRQ/BRK injection control,
#       --help verified; recorded honestly, not a pass).
#   M. BRK-trapable map bank (cited — the missing-files item; no re-runs).
#   C. Contract text (report text — director integrates into SPEC §7).
#
# RUN-2 REVISION (fixture fixes after run-1; run-1 evidence PRESERVED —
# m2-exitbrk-summary.txt + bjj-* dirs untouched; this run writes
# summary-2 + fresh run dirs via fresh_rid):
#   - exitfini.c/brkconsq.c: ABSOLUTE I restore (the armed handler's SEI
#     is a claim; run-1 FINI-BAD caught the conditional-gate defect).
#   - discfill.c: catalogue-grounded attribution (op 5 per save; the
#     run-1 A-based break was attribution-invalid — op-0 A convention
#     undocumented; a=0D at ~90 sectors vs ~387 catalogue-free sectors).
#   - runner: msg_grep ${mg_rund} typo fix (the landed closeout/files5c
#     runners carry the same $(...) form — benign via the raw-capture
#     fallback there; this runner now reads the stripped capture).
# RUN-3 REVISION (after run-2; run-1/run-2 evidence PRESERVED —
# m2-exitbrk-summary.txt + m2-exitbrk-summary-2.txt + their bjj-* dirs
# untouched; this run writes summary-3 + fresh run dirs via fresh_rid):
#   - runner S7: assertion format fixed — the fixture emits 2-hex C
#     tokens (C=01/C=00); run-2 asserted 'C=1' (runner-side mismatch,
#     NOT a fixture defect; run-2's FAIL line preserved in summary-2).
#     DFL-DONE de-asserted: the fatal branch ends the stream inside
#     save4k (op-0 does not return) — absence is a VALID measured
#     outcome per design decision 5. Verdict gained the message-based
#     fatal branch ('Disk full' + death, confirmed-save count from C=01
#     tokens) and the C=00 graceful-regex fix ('C=0' matched 'C=01'
#     as a prefix — attribution hazard).
#   - contract text: D7 disc-full section added (measured fatal path,
#     A-not-a-success-indicator, catalogue ground truth); stack line
#     updated with the S9 HWSP=&F1 tension (page 0, below the &0100
#     floor — open question for the ABI-freeze gate).
# RUN-4 REVISION (after run-3; run-1/2/3 evidence PRESERVED — summaries
# + their bjj-* dirs untouched; this run writes summary-4 + fresh run
# dirs via fresh_rid):
#   - runner S7 verdict template: run-3's verdict line carried a FALSE
#     interpretive claim ("SECTOR-COUNT ANOMALY ... NOT the naive
#     400-sector capacity ... disassembly needed") written before the
#     confirmed-save count was known. The measurement itself was sound
#     and complete (24 catalogue-confirmed saves: control + F00..F16 =
#     23 fills; 24x16 + 13 build-time = 397/400 sectors at 'Disk
#     full'; 3 free < 16 needed -> full condition matches the ACTUAL
#     free space; NO capacity anomaly). Template corrected to state
#     the sector arithmetic; run-3's mislabelled line is preserved in
#     summary-3, not deleted. Contract text: data-area arithmetic line
#     added to the D7 section.
# RUN-5 REVISION (after run-4; run-1/2/3/4 evidence PRESERVED —
# summaries + their bjj-* dirs untouched; this run writes summary-5 +
# fresh run dirs via fresh_rid; scratch discs regenerated by design per
# the runs 2-4 precedent, per-run hashes recorded in the summary):
#   - runner S9 formula fix (docs/hwsp-adjudication.md §5.3 queued
#     action): the old 'hw-headroom-below-SP = HWSP-&0100' formula
#     treated the SP as an ABSOLUTE ADDRESS and reported negative
#     headroom (&F1-&0100 = -15) — the source of the run-1..4
#     "page 0, below the &0100 floor" MEASURED TENSION. SP is an 8-bit
#     INDEX: the runner now reports hw-stack-top = &0100+SP (&01F1,
#     IN RANGE) and hw-headroom = SP index (241 bytes from the stack
#     top down to the &0100 floor). Contract text updated: the tension
#     is RESOLVED as a runner-formula artifact — the manifest claim
#     (hardware stack &0100-&01FF, MOS/interrupt-owned) STANDS; the
#     *RUN entry chain consumed the difference from the reset default
#     (beebjit reset SP default UNVERIFIED). reentr.c:8 comment fixed
#     to match. Companion freeze-prep P2 probe (run-m2-stack.sh)
#     measures the same semantics independently (HENTRY=&F0 here;
#     stack direction DESCENDING + &0100+SP addressing CONFIRMED).
#   - Expected verdict: PARTIAL (P5-(a) IRQ/BRK injection remains
#     UNAVAILABLE in beebjit 0.9.8 — consistent with run-4, NOT a
#     regression).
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

SUM="$EV/m2-exitbrk-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-exitbrk-summary-$sn.txt"; done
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

# beebjit version per run (CLOSE D3 — git metadata; pins.md: v0.9.8 =
# 0921edac44e45a35b04324c7c00d83bf26864da3).
if [ -d "$BJJ/.git" ]; then
    BJJSHORT=$(git -C "$BJJ" rev-parse --short HEAD 2>/dev/null || echo unknown)
    BJJTAG=$(git -C "$BJJ" describe --tags 2>/dev/null || echo none)
else
    BJJSHORT="nogit"
    BJJTAG="nogit"
fi

{
    echo "# M2 exit/BRK summary (PLAN §7:189-191; acceptance-map row 7) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP — m0-inventory general/dfs09.rom)"
    echo "# beebjit: $BJJ — git short HEAD $BJJSHORT, describe: $BJJTAG (pins.md v0.9.8 = 0921eda)"
    echo "# seed: N/A (deterministic fixtures — runs replay identically given the same disc+image)"
    echo "# design authority: docs/exit-brk-design.md (FINALIZED, 7 decisions resolved)"
    echo "# platform files (sha256) — UNTOUCHED by this dispatch (fixture-level implementation):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/exitnorm.c" "$ROOT/tests/m2/exitfail.c" \
        "$ROOT/tests/m2/exitfini.c" "$ROOT/tests/m2/brkctl.c" \
        "$ROOT/tests/m2/brkmos.c" "$ROOT/tests/m2/brkconsq.c" \
        "$ROOT/tests/m2/discfill.c" "$ROOT/tests/m2/esc.c" \
        "$ROOT/tests/m2/reentr.c" "$ROOT/tests/m2/exitbrk-probes.S" \
        "$ROOT/tests/m2/files-probes.S" "$ROOT/tests/m2/run-m2-exitbrk.sh" \
        2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE / VERDICT. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- shared build helper -------------------------------------------------------
# Links: fixture.o + files-probes.o (established probes — file UNCHANGED,
# linked in, not modified) + xbrk-probes.o (this dispatch's additions).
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
    if ! "$CC" -fno-lto -c "$ROOT/tests/m2/exitbrk-probes.S" -o "$bd/xbrk-probes.o" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog exitbrk-probes assemble"; fail=1; IMG=""; return
    fi
    if ! "$CC" "-O0" "$bd/$bprog.o" "$bd/files-probes.o" "$bd/xbrk-probes.o" -o "$bd/$bprog.img" \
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

mk_disc() {   # mk_disc PROG NAME — disc NAME.ssd, boot *RUN NAME, section NAME
    bd="$OUT/$1-O0"
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$2")
    if python3 "$ROOT/tools/mkssd.py" build -o "$EV/scratch/$2.ssd" -t "BEEBCC M2" \
            --boot "$boot" "$2:0x1900:0x1900:$bd/$1.img" \
            >> "$bd/mkssd.txt" 2>&1 \
       && python3 "$ROOT/tools/mkssd.py" read "$EV/scratch/$2.ssd" >> "$bd/mkssd.txt" 2>&1; then
        note "PASS mk_disc: scratch/$2.ssd built + mkssd read-back (sha256=$(sha256sum "$EV/scratch/$2.ssd" | cut -d' ' -f1))"
    else
        note "FAIL mk_disc: $2"; fail=1
    fi
}

# ---- beebjit runs + assertions ---------------------------------------------------
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# One recorded attempt; sets RUN_RC. feed: empty = plain run; otherwise a
# sh -c brace-group piped into beebjit (paced RS423 stdin — IMPL#4 D3/V6
# precedent; bem-headless item 7 is the B-Em -paste route, NOT this one).
run_bjj() {   # run_bjj RID DISK TMO CYCLES FLAGS FEED
    rid=$1; disc=$2; tmo=$3; cyc=$4; flags=$5; feed=$6
    if [ -n "$feed" ]; then
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            sh -c "$feed | ./beebjit $BJJFAST -headless -terminal -autoboot $flags -disc0 $disc -cycles $cyc"
    else
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot $flags -disc0 "$disc" -cycles "$cyc"
    fi
    RUN_RC=$?
    {
        echo "# beebjit_version: $BJJSHORT ($BJJTAG)"
        echo "# rom_sha256: $DFSSH ($DFSROM)"
        echo "# seed: N/A (deterministic fixtures)"
    } >> "$EV/$rid/meta.txt"
    note "   $rid: beebjit exit $RUN_RC (beebjit $BJJSHORT $BJJTAG; DFS ROM sha256 $DFSSH)"
}

run_case() {   # run_case BASE DISK EXPECTED TMO CYCLES FLAGS FEED — fresh dir + bail-retry
    base=$1; disc=$2; RUN_EXPECTED=$3; tmo=$4; cyc=$5; flags=$6; feed=$7
    rid=$(fresh_rid "$base")
    RUN_FINAL="$EV/$rid"
    run_bjj "$rid" "$disc" "$tmo" "$cyc" "$flags" "$feed"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$retry_rid"
        run_bjj "$retry_rid" "$disc" "$tmo" "$cyc" "$flags" "$feed"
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
        note "PASS: $label stream assertions"
    else
        note "FAIL: $label stream assertions (exit $crc)"; fail=1
    fi
}

msg_grep() {   # msg_grep RUNDIR — record which DFS/MOS/BASIC messages appear
    mg_rund=$1
    mg_f="${mg_rund}/stdout-assert.txt"
    [ -f "$mg_f" ] || mg_f="$mg_rund/stdout.txt"
    mg_fnd=$(grep -aoE 'File not found' "$mg_f" | head -1)
    mg_syn=$(grep -aoE 'Not found error' "$mg_f" | head -1)
    mg_open=$(grep -aoE 'File open' "$mg_f" | head -1)
    mg_lock=$(grep -aoE '[Ll]ock[a-z]*' "$mg_f" | head -1)
    mg_prog=$(grep -aoE 'Bad program' "$mg_f" | head -1)
    mg_mist=$(grep -aoE 'Mistake' "$mg_f" | head -1)
    mg_disc=$(grep -aoE 'Disc[a-z]*' "$mg_f" | head -1)
    note "   messages: 'File not found'=${mg_fnd:-ABSENT} 'Not found error'=${mg_syn:-ABSENT} 'File open'=${mg_open:-ABSENT} 'lock*'=${mg_lock:-ABSENT} 'Bad program'=${mg_prog:-ABSENT} 'Mistake'=${mg_mist:-ABSENT} 'Disc*'=${mg_disc:-ABSENT}"
}

hv() { grep -aoE "$1" "$SOA" | head -1 | cut -d= -f2; }

# ============================ S1. exitnorm (P1-1 + P4-9) ============================
echo >> "$SUM"
echo "== S1. exitnorm {-O0} (tests/m2/exitnorm.c) — P1-1 normal exit + P4-9 repeated execution (SAME image+disc, two sequential runs) ==" >> "$SUM"
build_fix exitnorm "$ROOT/tests/m2/exitnorm.c"
if [ -n "${IMG:-}" ]; then
    scan_fix exitnorm
    mk_disc exitnorm EXN
fi
disc="$EV/scratch/EXN.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S1: scratch/EXN.ssd missing — runs skipped (not a pass)"; fail=1
else
    FEED_EXN='{ sleep 8; printf "XYZ\015"; }'
    run_case "bjj-exn-O0" "$disc" \
        "EXN-BEGIN + EXN-RET=00 + EXN-DONE (normal exit via crt0 __exit_return); RS423-fed XYZ at t=8s answered Mistake/Bad program AFTER EXN-DONE = the round-trip (interpreter alive after the payload returned); Bad program BEFORE EXN-DONE = BRK storm = FAIL; run 1 of 2 (repeat target)" \
        60 20000000 "" "$FEED_EXN"
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- exitnorm measured values:"
            grep -aoE 'IFLAG=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'EXN-RET=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "exitnorm-O0" 'EXN-BEGIN:1' 'EXN-RET=00:1' 'EXN-DONE:1' 'Mistake:1' 'Bad program:1'
        EXN1="$RUN_FINAL"
        # Positional check: 'Bad program'/'Mistake' MUST be AFTER EXN-DONE
        # (round-trip response, not a BRK storm before it).
        pout=$(python3 - "$SOA" <<'PYEOF'
import sys
data = open(sys.argv[1], 'rb').read()
i = data.find(b'EXN-DONE')
bp = data.find(b'Bad program')
mk = data.find(b'Mistake')
ok = True
if i < 0:
    print('EXN-DONE: ABSENT'); ok = False
if bp >= 0 and i >= 0 and bp < i:
    print('BRK-STORM: Bad program BEFORE EXN-DONE'); ok = False
if mk < 0:
    print('RT-RESPONSE: Mistake ABSENT (round trip unproven)'); ok = False
elif i >= 0 and mk < i:
    print('RT-RESPONSE: Mistake BEFORE EXN-DONE (contamination?)'); ok = False
print('EXITNORM-POS: ' + ('PASS' if ok else 'FAIL'))
PYEOF
)
        printf '%s\n' "$pout" | sed 's/^/   /' >> "$SUM"
        case "$pout" in
            *FAIL*) note "FAIL S1: exitnorm positional check (round trip / BRK storm)"; fail=1 ;;
            *)      note "PASS S1: exitnorm positional check — Bad program/Mistake only AFTER EXN-DONE (round trip proven; no BRK storm)" ;;
        esac
    else
        note "FAIL S1: exitnorm run failed (exit $RUN_RC — §9)"; fail=1
    fi

    # P4-9 — REPEATED EXECUTION: same image + SAME disc, second run.
    run_case "bjj-exn-O0" "$disc" \
        "REPEATED EXECUTION (P4-9): same image + same disc, run 2 in sequence; both runs must be clean (state-contamination check; handle-reuse precedent 5c2 cited)" \
        60 20000000 "" "$FEED_EXN"
    if [ "$RUN_RC" -eq 0 ]; then
        msg_grep "$RUN_FINAL"
        EXN2="$RUN_FINAL"
        check_run "$RUN_FINAL" "exitnorm-O0-run2" 'EXN-BEGIN:1' 'EXN-RET=00:1' 'EXN-DONE:1' 'Mistake:1' 'Bad program:1'
        if [ -n "${EXN1:-}" ] && cmp -s "$EXN1/stdout-assert.txt" "$RUN_FINAL/stdout-assert.txt"; then
            note "PASS P4-9: repeated execution — run-2 stream BYTE-IDENTICAL to run-1 (same image+disc; both runs clean; no state contamination)"
        else
            note "FAIL P4-9: repeated execution — run-2 stream differs from run-1 (state contamination OR non-determinism)"; fail=1
        fi
    else
        note "FAIL P4-9: repeated-execution run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S2. exitfail (P1-2) ============================
echo >> "$SUM"
echo "== S2. exitfail {-O0} (tests/m2/exitfail.c) — P1-2 failed init (forced via the measured plain op-5 path; diagnostic + class 2 + clean exit) ==" >> "$SUM"
build_fix exitfail "$ROOT/tests/m2/exitfail.c"
if [ -n "${IMG:-}" ]; then
    scan_fix exitfail
    mk_disc exitfail EFC
fi
disc="$EV/scratch/EFC.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S2: scratch/EFC.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-efc-O0" "$disc" \
        "EFC-BEGIN + EFC-CHK a=XX (op 5 on the absent required file — measured plain path) + EFC-INITFAIL diagnostic + EFC-CLASS=02 + EFC-DONE; clean exit (return 2); NO 'Bad program' (no BRK storm); no disc writes (refusal precedes side effects — launcher refusal shape)" \
        60 20000000 "" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- exitfail measured values:"
            grep -aoE 'EFC-CHK a=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "exitfail-O0" 'EFC-BEGIN:1' 'EFC-CHK a=' 'EFC-INITFAIL:1' 'EFC-CLASS=02:1' 'EFC-DONE:1' 'Bad program:0' 'File open:0'
        efc_a=$(hv 'EFC-CHK a=[0-9A-F]+')
        if grep -aq 'EFC-INITFAIL' "$SOA" && grep -aq 'EFC-DONE' "$SOA" && ! grep -aq 'Bad program' "$SOA"; then
            note "PASS P1-2: failed-init path — forced failure (EFCNEED absent, op-5 a=$efc_a) -> oswrch diagnostic + class 2 + CLEAN exit (no BRK storm, no death); exit convention 0=success/1=refusal/2=failed-init demonstrated (1 = launcher refusal shape, LAUNCH2 cited)"
        else
            note "FAIL P1-2: failed-init path not clean (see assertions above)"; fail=1
        fi
    else
        note "FAIL S2: exitfail run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S3. exitfini (P1-3) ============================
echo >> "$SUM"
echo "== S3. exitfini {-O0} (tests/m2/exitfini.c) — P1-3 cleanup convention (claim BRKV+I -> armed phase -> RESTORE BEFORE RTS -> verify) ==" >> "$SUM"
build_fix exitfini "$ROOT/tests/m2/exitfini.c"
if [ -n "${IMG:-}" ]; then
    scan_fix exitfini
    mk_disc exitfini EFI
fi
disc="$EV/scratch/EFI.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S3: scratch/EFI.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-efi-O0" "$disc" \
        "FINI-BEGIN IFLAG/BRKV + armed empty-name probe (FINI-HIT recorded; 5c rate 4/5 cited) + RESTORE (BRKV+I) BEFORE RTS + verify (FINI-REST/FINI-OK) + FINI-DONE; platform claims NOTHING (fixture-level convention — no platform edit)" \
        60 20000000 "" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- exitfini measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'FINI-HIT=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "exitfini-O0" 'FINI-BEGIN:1' 'FINI-HIT=' 'FINI-REST BRKV=' 'FINI-OK:1' 'FINI-DONE:1' 'Bad program:0'
        if grep -aq 'FINI-OK' "$SOA" && grep -aq 'FINI-DONE' "$SOA" && ! grep -aq 'Bad program' "$SOA"; then
            note "PASS P1-3: cleanup convention — claimed BRKV+I restored BEFORE the exit RTS and VERIFIED (FINI-OK); the restore is fixture-observable (the platform claims nothing; callers that claimed must restore)"
        else
            note "FAIL P1-3: cleanup convention not verified (see assertions above)"; fail=1
        fi
    else
        note "FAIL S3: exitfini run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S4. brkctl (P2-5) ============================
echo >> "$SUM"
echo "== S4. brkctl {-O0} (tests/m2/brkctl.c) — P2-5 UNARMED clean-name double-open CONTROL (CLOSE open question 1 — the flip attribution) ==" >> "$SUM"
build_fix brkctl "$ROOT/tests/m2/brkctl.c"
if [ -n "${IMG:-}" ]; then
    scan_fix brkctl
    mk_disc brkctl BCTL
fi
disc="$EV/scratch/BCTL.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S4: scratch/BCTL.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-bctl-O0" "$disc" \
        "CTL-BEGIN IFLAG/BRKV (no handler at entry) + create OSCTST1 (128) + close-all + input-open (64) + SECOND open (192) via the PLAIN wrapper — UNARMED, clean name, CURRENT binary; VERDICT: PLAIN-UNARMED (DP a= + CTL-DONE) vs FATAL-UNARMED (death at DP + File open/Bad program)" \
        60 20000000 "-writeable" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- brkctl measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(DP1|DP2) h=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'DP a=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'CTL-DONE' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "brkctl-O0" 'CTL-BEGIN:1' 'DP1 h=' 'DP2 h='
        bctl_dead=""
        for t in 'CTL-BEGIN' 'DP1 h=' 'DP2 h=' 'DP a=' 'CTL-DONE'; do
            if ! grep -aq -- "$t" "$SOA"; then bctl_dead="$t"; break; fi
        done
        if grep -aq 'DP a=' "$SOA" && grep -aq 'CTL-DONE' "$SOA"; then
            note "VERDICT P2-5 (UNARMED clean-name double-open, current binary): PLAIN RETURN — the second open (op 192, live handle, clean name, NO handler) RETURNED PLAINLY with a=$(hv 'DP a=[0-9A-F]+') and the fixture completed. 5b run-1's FATAL ('File open' + 'Bad program' + termination, default BRKV, same input shape) is NOT reproduced on the current binary -> the armed-vs-default flip is NOT handler-state; the binary/workspace variable (5b run-1's never-committed pre-fix binary/workspace) is the remaining candidate. Banked per ADR 0003 (both sides recorded)."
        elif grep -aq 'DP2 h=' "$SOA" && (grep -aq 'File open' "$SOA" || grep -aq 'Bad program' "$SOA"); then
            note "VERDICT P2-5 (UNARMED clean-name double-open, current binary): FATAL reproduced — the second open DID NOT RETURN and the stream died at '${bctl_dead:-?}' with 'File open'/'Bad program' (messages above). 5b run-1's verdict STANDS on the current binary -> the flip IS handler-state: armed (CLOSE DP-RET, raw probe, handler installed) vs unarmed FATAL (this run, plain wrapper, default BRKV). The handler's presence changes the outcome — bindings/fixtures must assume NEITHER (mos.h HANDLER-DEPENDENCE)."
        else
            note "VERDICT P2-5 (UNARMED clean-name double-open): UNMEASURED — stream died before the DP phase (death point: ${bctl_dead:-?}); neither verdict banks this run"
        fi
    else
        note "FAIL S4: brkctl run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S5. brkmos (P2-4) ============================
echo >> "$SUM"
echo "== S5. brkmos {-O0} (tests/m2/brkmos.c) — P2-4 MOS BRK unarmed (bare BRK, default &B402 handler; attribution SKIPPED per design decision 3) ==" >> "$SUM"
build_fix brkmos "$ROOT/tests/m2/brkmos.c"
if [ -n "${IMG:-}" ]; then
    scan_fix brkmos
    mk_disc brkmos BMOS
fi
disc="$EV/scratch/BMOS.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S5: scratch/BMOS.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-bmos-O0" "$disc" \
        "BM-BEGIN IFLAG/BRKV (no handler at entry) + bare BRK via brk_bare; expectation (measured map): 'Bad program' termination — the MOS error path never returns; BM-AFTER/BM-DONE ABSENT = the evidence; machine survives in the command loop" \
        60 20000000 "" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- brkmos measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'BM-FIRE' "$SOA" | sed 's/^/   /'
            grep -aoE 'BM-AFTER' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "brkmos-O0" 'BM-BEGIN:1' 'BM-FIRE:1' 'BM-AFTER:0'
        if grep -aq 'BM-FIRE' "$SOA" && grep -aq 'Bad program' "$SOA" && ! grep -aq 'BM-AFTER' "$SOA"; then
            note "PASS P2-4: MOS BRK unarmed — bare BRK with the default handler produced 'Bad program' and the post-BRK tokens are ABSENT (the MOS error path never returns; the absence is the evidence). &B402 attribution SKIPPED (design decision 3, skip-sanctioned) — observed behavior recorded only."
        else
            note "FAIL P2-4: MOS BRK unarmed expectation not met (see assertions above)"; fail=1
        fi
    else
        note "FAIL S5: brkmos run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S6. brkconsq (P2-6) ============================
echo >> "$SUM"
echo "== S6. brkconsq {-O0} (tests/m2/brkconsq.c) — P2-6 restore-obligation consequence (armed DP -> UNRESTORED bare BRK survives -> RESTORED bare BRK dies) ==" >> "$SUM"
build_fix brkconsq "$ROOT/tests/m2/brkconsq.c"
if [ -n "${IMG:-}" ]; then
    scan_fix brkconsq
    mk_disc brkconsq BCSQ
fi
disc="$EV/scratch/BCSQ.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S6: scratch/BCSQ.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-bcsq-O0" "$disc" \
        "CSQ-BEGIN + armed double-open (DOA-BRK/DOA-RET; CLOSE measured DP-RET) + UNRESTORED bare BRK (BRSK-SURVIVED expected — handler pass-through) + RESTORE (CSQ-REST-OK) + bare BRK again ('Bad program' death expected — BRSK2-SURVIVED ABSENT)" \
        60 20000000 "-writeable" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- brkconsq measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'DP[12] h=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'DOA h=[0-9A-F]+( DOA-BRK| DOA-RET)?' "$SOA" | sed 's/^/   /'
            grep -aoE '(BRSK-SURVIVED|CSQ-REST BRKV=[0-9A-F]+( CSQ-REST-OK| CSQ-REST-BAD)?|BRSK2-SURVIVED|CSQ-DONE)' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "brkconsq-O0" 'CSQ-BEGIN:1' 'DP1 h=' 'DP2 h=' 'DOA h=' 'CSQ-REST-OK:1'
        bcsq_dead=""
        for t in 'CSQ-BEGIN' 'DP1 h=' 'DP2 h=' 'DOA h=' 'BRSK-FIRE' 'BRSK-SURVIVED' 'CSQ-REST BRKV=' 'BRSK2-FIRE' 'BRSK2-SURVIVED' 'CSQ-DONE'; do
            if ! grep -aq -- "$t" "$SOA"; then bcsq_dead="$t"; break; fi
        done
        if grep -aq 'DOA-RET' "$SOA"; then
            note "NOTE S6: armed double-open returned PLAINLY (DOA-RET — CLOSE close-out run-2 DP-RET reproduced on a fresh disc)"
        elif grep -aq 'DOA-BRK' "$SOA"; then
            note "NOTE S6: armed double-open FIRED A TRAPABLE BRK (DOA-BRK) — divergence from CLOSE's DP-RET recorded as measured"
        else
            note "NOTE S6: armed double-open UNMEASURED this run (death point: ${bcsq_dead:-?}) — phases B/C verdicts below are what banked"
        fi
        if grep -aq 'BRSK-SURVIVED' "$SOA" && grep -aq 'Bad program' "$SOA" \
           && ! grep -aq 'BRSK2-SURVIVED' "$SOA" && grep -aq 'CSQ-REST-OK' "$SOA"; then
            note "PASS P2-6: restore obligation REAL — the SAME input (bare BRK) gives DIFFERENT outcomes depending on handler state: UNRESTORED handler (pass-through RTI) -> program SURVIVED (BRSK-SURVIVED); RESTORED (BRKV back to &B402, verified CSQ-REST-OK) -> MOS default handler -> 'Bad program' death (BRSK2-SURVIVED absent, death point: ${bcsq_dead:-?}). An unrestored handler contaminates everything after it — the obligation is demonstrated, not ceremonial."
        elif grep -aq 'BRSK-SURVIVED' "$SOA"; then
            note "NOTE P2-6: unrestored pass-through SURVIVED (BRSK-SURVIVED) but the restored-phase expectation did not fully bank (death point: ${bcsq_dead:-?}) — partial consequence evidence"
        else
            note "FAIL P2-6: consequence not demonstrated (death point: ${bcsq_dead:-?}; stream died at/before BRSK-SURVIVED)"; fail=1
        fi
    else
        note "FAIL S6: brkconsq run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S7. discfill (P3) ============================
echo >> "$SUM"
echo "== S7. discfill {-O0} (tests/m2/discfill.c) — P3 D7 disc-full fill-loop (op-0 saves of 4096 B/16 sectors, distinct names, until DFS reports full; error path measured) ==" >> "$SUM"
build_fix discfill "$ROOT/tests/m2/discfill.c"
if [ -n "${IMG:-}" ]; then
    scan_fix discfill
    mk_disc discfill DFL1
fi
disc="$EV/scratch/DFL1.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S7: scratch/DFL1.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-dfl-O0" "$disc" \
        "DFL-BEGIN + DFL-CTL a=XX C=XX (control: A recorded + catalogue proof; C tokens 2-hex) + F00.. a=XX C=XX (4096-B saves; C= catalogue attribution via op 5: 01=found/00=missing) — TWO valid outcomes per design decision 5: (a) graceful stop at the first C=00 (DFL-FULL + DFL-DONE) or (b) FATAL — DFS emits 'Disk full' and the error path owns the machine (stream death inside save4k, no DFL-DONE; absence is the evidence); A values recorded, not interpreted (op-0 A convention undocumented — run-2 measured sporadic a=0D on catalogue-CONFIRMED saves)" \
        420 200000000 "-writeable" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- discfill measured values:"
            grep -aoE '(DFL-CTL|F[0-9A-F]+) a=[0-9A-F]+ C=[0-9]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(DFL-FULL|DFL-DONE n=[0-9A-F]+)' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        # Raw tail bank (the error-path context around the failure point).
        echo "-- discfill raw tail (last 240 bytes, printable):" >> "$SUM"
        tail -c 240 "$SOA" | tr -d '\000' | sed 's/^/   /' >> "$SUM"
        # Assertions cover the PRE-error stream only. DFL-DONE is NOT
        # assertable: the fatal branch (DFS 'Disk full' -> error path owns
        # the machine) ends the stream inside save4k (op-0 does not
        # return), so absence of DFL-DONE is a VALID measured outcome
        # (design decision 5: graceful OR fatal — both bank). C tokens are
        # 2-hex (puthex2): C=01 found / C=00 missing — run-2's 'C=1' assert
        # mismatched the fixture's own output format (runner-side bug;
        # run-2's FAIL line is preserved in summary-2, not deleted).
        check_run "$RUN_FINAL" "discfill-O0" 'DFL-BEGIN:1' 'DFL-CTL a=01 C=01:1' 'F00 a=01 C=01:1'
        dfl_done=$(hv 'DFL-DONE n=[0-9A-F]+')
        dfl_full=$(grep -aoE 'DFL-FULL' "$SOA" | head -1)
        dfl_first0=$(grep -aoE 'F[0-9A-F]+ a=[0-9A-F]+ C=00' "$SOA" | head -1)
        dfl_msgfull=$(grep -ao 'Disk full' "$SOA" | head -1)
        dfl_conf=$(grep -aoE 'C=01' "$SOA" | wc -l)   # control + catalogue-confirmed fills
        dfl_odd=$(grep -aoE 'a=0D' "$SOA" | wc -l)    # sporadic A=0D (recorded, not interpreted)
        if [ -n "$dfl_full" ] && [ -n "$dfl_first0" ]; then
            dfl_i=$(printf '%s' "$dfl_first0" | cut -c2-3)
            dfl_a=$(printf '%s' "$dfl_first0" | sed 's/^.* a=//; s/ C=.*//')
            note "VERDICT P3 (fill-loop, DFS 0.9): catalogue-grounded GRACEFUL stop — save $dfl_i (DFLL$dfl_i) did NOT commit (op 5 C=00, the measured plain missing-name path) after a=$dfl_a returned (no death; messages above); DFL-DONE n=$dfl_done catalogue-confirmed fill saves = $((16#$dfl_done * 4096)) B + control + boot files; the DFS-full/failed condition is RETURN-BASED on this stack (NAUG does not document the return convention — mos-bindings.md D6 context); A values recorded per save, not interpreted"
        elif [ -n "$dfl_msgfull" ]; then
            note "VERDICT P3 (disc-full, DFS 0.9): FATAL error path — after $dfl_conf catalogue-confirmed saves (control + $((dfl_conf - 1)) fill saves x 4096 B = $(((dfl_conf - 1) * 4096)) B payload), DFS emitted 'Disk full' (MESSAGE-BASED report; NAUG documents no return convention) and the error path owns the machine: 'Bad program' (MOS error path) + stream death — op-0 did NOT return (no DFL-DONE; absence is the evidence). Sporadic a=0D ($dfl_odd occurrences) on saves the catalogue still CONFIRMED (C=01) -> op-0 A is NOT a success indicator on this stack (recorded, not interpreted; NAUG undocumented). CHAIN NOTE: 'Disk full' + 'Bad program' is consistent with DFS signalling full via BRK — an armed handler MIGHT rescue (NOT measured here; open question). SECTOR ARITHMETIC: $((16 * dfl_conf + 13)) of 400 sectors used at 'Disk full' (16-sector saves + 13 build-time: 2 catalogue + DFL1 10 + !Boot 1) -> $((400 - 16 * dfl_conf - 13)) free sectors < 16 needed by the next save: the full condition matches the ACTUAL free space (contiguous upward allocation from the first free sector, consistent with the mkssd model) — NO capacity anomaly on this stack"
        elif [ -n "$dfl_done" ]; then
            note "VERDICT P3 (fill-loop, DFS 0.9): ALL 30 saves catalogue-confirmed (C=01 each) — no stop condition reached within 30x4096 B; anomaly recorded (data-area/capacity assumption vs measurement)"
        else
            note "VERDICT P3 (fill-loop, DFS 0.9): stream died with NO message before DFL-DONE (last recorded F token above); death point recorded; $dfl_conf catalogue-confirmed saves before the failure"
        fi
    else
        note "FAIL S7: discfill run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S8. esc (P4-8) ============================
echo >> "$SUM"
echo "== S8. esc {-O0} (tests/m2/esc.c) — P4-8 escape via the keyboard-free &7D route (OSWORD2 A6 cross-reference) on the EXIT path ==" >> "$SUM"
build_fix esc "$ROOT/tests/m2/esc.c"
if [ -n "${IMG:-}" ]; then
    scan_fix esc
    mk_disc esc ESC1
fi
disc="$EV/scratch/ESC1.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S8: scratch/ESC1.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-esc-O0" "$disc" \
        "ESC-BEGIN + E1 baseline clear + E2 &7D SIMULATION (FFSET=80 expected) + E3 &00 C=1 expected (buffer untouched EE-fill, no input consumed) + E4 &7C anomaly window (CLRAFTER/FF7C) + E5 &7E clear + ESC-DONE clean exit; keyboard path = documented gap (EMU#3b)" \
        60 20000000 "" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- esc measured values:"
            grep -aoE '(IFLAG|BRKV)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE '(E1 CLRX|FFPRE|E2 FFSET|E3 c|FFPOST|E4 CLRAFTER|FF7C|E5 FF7E)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            grep -aoE 'B=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        msg_grep "$RUN_FINAL"
        check_run "$RUN_FINAL" "esc-O0" 'ESC-BEGIN:1' 'E2 FFSET=80:1' 'E3 c=01:1' 'B=EEEEEEEEEEEEEEEE:1' 'ESC-DONE:1' 'Bad program:0'
        if grep -aq 'E2 FFSET=80' "$SOA" && grep -aq 'E3 c=01' "$SOA" \
           && grep -aq 'B=EEEEEEEEEEEEEEEE' "$SOA" && grep -aq 'ESC-DONE' "$SOA" \
           && ! grep -aq 'Bad program' "$SOA"; then
            note "PASS P4-8: keyboard-free escape route on the EXIT path — &7D set the visible flag (FFSET=80), &00 HONOURED it (C=1, buffer untouched, no input consumed — OSWORD2 A6 CROSS-REFERENCED, reproduced here), the fixture handled the escape and exited CLEANLY (ESC-DONE, return 0, no BRK storm). Keyboard path remains a documented gap (EMU#3b)."
        else
            note "FAIL P4-8: escape route not confirmed (see assertions above)"; fail=1
        fi
        # &7C anomaly window — record honestly (OSWORD2 open question).
        clr=$(hv 'E4 CLRAFTER=[0-9A-F]+')
        ff7c=$(hv 'FF7C=[0-9A-F]+')
        ff7e=$(hv 'E5 FF7E=[0-9A-F]+')
        note "   P4-8 anomaly window (recorded, not pass/fail): E4 CLRAFTER=$clr FF7C=$ff7c E5 FF7E=$ff7e — OSWORD2 measured CLRX=00 while the flag read 80 (unresolved); this run's readings are banked either way (ADR 0003 both sides)"
    else
        note "FAIL S8: esc run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# ============================ S9. reentr (P5-c) ============================
echo >> "$SUM"
echo "== S9. reentr {-O0} (tests/m2/reentr.c) — P5-c stack budgets (HWSP vs stack.hw; SWSP recursion vs the map stack region); P5-(a) UNAVAILABLE (no injection control) ==" >> "$SUM"
build_fix reentr "$ROOT/tests/m2/reentr.c"
if [ -n "${IMG:-}" ]; then
    scan_fix reentr
    mk_disc reentr RENT
fi
disc="$EV/scratch/RENT.ssd"
if [ ! -s "$disc" ]; then
    note "FAIL S9: scratch/RENT.ssd missing — run skipped (not a pass)"; fail=1
else
    run_case "bjj-rent-O0" "$disc" \
        "REN-BEGIN HWSP (TSX at the probe call) + SWSP entry + D00..D08 recursion depths (software stack pointer per depth); per-frame bytes + headroom derived by the runner from the tokens + the link map" \
        60 20000000 "" ""
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- reentr measured values:"
            grep -aoE '(HWSP|SWSP|D0[0-8])=[0-9A-F]+' "$SOA" | sed 's/^/   /'
            echo "-- link-map stack region (stack_start/__stack):"
            grep -aE 'stack_start|__stack' "$OUT/reentr-O0/reentr.map" | sed 's/^/   /'
        } >> "$SUM"
        check_run "$RUN_FINAL" "reentr-O0" 'REN-BEGIN:1' 'HWSP=' 'SWSP=' 'D00=' 'D01=' 'D02=' 'D03=' 'D04=' 'D05=' 'D06=' 'D07=' 'D08=' 'REN-DONE:1'
        ren_out=$(python3 - "$SOA" "$OUT/reentr-O0/reentr.map" <<'PYEOF'
import re, sys
data = open(sys.argv[1], 'rb').read().decode('ascii', 'replace')
def tok(name):
    m = re.search(name + r'=([0-9A-F]{2,4})', data)
    return int(m.group(1), 16) if m else None
hw = tok('HWSP'); sw = tok('SWSP')
d = {i: tok('D%02d' % i) for i in range(9)}
print('HWSP=%04X' % hw if hw is not None else 'HWSP=ABSENT')
if hw is not None:
    print('hw-stack-top=&%04X (=&0100+SP; SP is an 8-bit INDEX, not an address — 6502 page-1-fixed stack)' % (0x100 + hw))
    print('hw-headroom=%d bytes (SP index: bytes from stack top &%04X down to the &0100 floor before wrap; docs/hwsp-adjudication.md section 5.3)' % (hw, 0x100 + hw))
if sw is not None:
    print('SWSP-entry=%04X' % sw)
vals = [d[i] for i in range(9) if d[i] is not None]
if len(vals) == 9:
    per = (vals[0] - vals[8]) / 8.0
    print('sw-per-frame=%.1f bytes (D00..D08 span %d bytes over 8 frames)' % (per, vals[0] - vals[8]))
# stack region from the map (best effort)
try:
    mtxt = open(sys.argv[2], 'r', errors='replace').read()
    for line in mtxt.splitlines():
        if 'stack_start' in line or '__stack' in line:
            print('map: ' + line.strip())
except OSError:
    print('map: UNAVAILABLE')
PYEOF
)
        printf '%s\n' "$ren_out" | sed 's/^/   /' >> "$SUM"
        note "NOTE P5-c: stack budgets recorded above (hw SP headroom vs &0100; sw per-frame bytes vs the map stack region; LAUNCH2 6-B caller-frames precedent cited)"
        note "UNAVAILABLE P5-(a): BRK/IRQ landing inside a wrapper call — beebjit 0.9.8 has NO IRQ/BRK injection control (--help verified: only -debug, no injection flag); the 100 Hz sysVIA timer cannot be aimed inside a wrapper call deterministically. Recorded as UNAVAILABLE, not a pass (§9). Context banked: MOS is NOT reentrant during its own calls (measured error paths); V3 divergence candidate (scan rides sysVIA IRQ, I=1 blocks it — EMU#3b) stays open. P5-(b/d/e): documented facts (statics non-reentrant; wrappers preserve nothing across interrupts — MOS clobbers X/Y across &00, OSWORD2 table; no bank claims — tube disabled, display bank via CRTC reg12)."
        unavail=1
    else
        note "FAIL S9: reentr run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

fi

# ============================ M. BRK-trapable map bank (cited) ============================
echo >> "$SUM"
echo "== M. BRK-trapable map bank (the missing-files exit-path item — cited from clean landed measurements; no re-runs) ==" >> "$SUM"
cat >> "$SUM" <<'MAPTXT'
   empty-name armed: 4/5 BRK+rescue, 1/5 plain-first-iteration (5c syn1rep,
     artifacts/m2/bjj-syn1rep-O0*, deterministic)
   digit-initial name armed: 2/3 BRK+rescue (CLOSE syn2dp D01-03; iteration-1
     plain carries a NON-ZERO handle — anomaly recorded)
   double-open: HANDLER-DEPENDENT FLIP (CLOSE) — ARMED clean name -> PLAIN
     RETURN (DP-RET, deterministic); UNARMED -> FATAL "File open" +
     "Bad program" + termination (5b run 1). Mechanism UNRESOLVED — this
     dispatch's S4 control isolates the variable; verdict banked above.
   file-locked write/delete: FATAL ("File locked" + termination, unarmed;
     5c write / CLOSE delete) — MOS error path, never BRK.
   OSFILE A=5 missing: plain A=00 (clean). LOAD-class/A=255 missing: FATAL
     "File not found\r\r" + "Bad program" (clean).
   'Not found error' (NAUG:11278) NEVER appears on any path.
   MOS BRK (unarmed) -> "Bad program" termination — measured (S5 re-measures
   the bare-BRK shape directly this dispatch).
   MISSING-FILES CONTRACT: death IS the contract for the fatal file-error
   paths above (documented); well-formed missing names are plain failures
   (OSFIND A=0 missing; OSFILE A=5 A=00 missing — exitfail.c uses the
   latter as the forced-failed-init trigger, S2).
MAPTXT

# ============================ C. Contract text (report text — director integrates) ============================
echo >> "$SUM"
echo "== C. Exit/BRK + reentrancy contract text (REPORT TEXT for SPEC §7 — director integrates; NOT written to docs/ by this dispatch) ==" >> "$SUM"
cat >> "$SUM" <<'CTXT'
   EXIT CONTRACT:
   - Normal exit: main returns -> crt0 __exit_return (_fini) -> RTS to the
     *RUN caller; exit status in A (caller ignores it). CONVENTION:
     0 = success; 1 = refusal/error class (launcher refusal shape:
     diagnostic + side-effect absence + nonzero return); 2 = failed init
     (reserved for future classes). Failed-init reporting = oswrch
     diagnostic BEFORE any side effect + nonzero A + clean exit (no BRK
     storm). [S1/S2 measured]
   - Cleanup obligation: a caller that CLAIMS vectors (BRKV) or I state
     MUST restore them BEFORE the exit RTS and may verify the restore.
     The restore must be ABSOLUTE: the armed rescue protocol's own SEI
     (mos.h ERROR-PATH CONTRACT) is a claim on the I state — restore I
     to the ENTRY value unconditionally (CLI if entry I=0, SEI if entry
     I=1). Measured: run-1 (bjj-efi-O0) FINI-BAD — the conditional
     (entry-gated) restore left I=1 after a fired rescue (FINI-HIT=01);
     the absolute restore verifies FINI-OK. The platform installs
     NOTHING (no BRK handler; BRKV left at the measured default &B402).
     The obligation is NOT ceremonial: an unrestored handler changes
     subsequent outcomes (S6 demonstrated: same bare-BRK input —
     pass-through SURVIVES vs restored "Bad program" death).
     [S3/S6 measured]
   - MOS BRK: unarmed bare BRK -> "Bad program" termination; the MOS
     error path never returns (post-BRK tokens absent = the evidence).
     &B402 attribution unresolved (OPTIONAL probe skipped per design
     decision 3). [S5 measured]
   - File-error exit paths: the fatal map above IS the contract for those
     paths (death is the expected outcome); well-formed missing names are
     plain failures. [cited map + S2/S4]
   - Double-open: HANDLER-DEPENDENT — bindings must assume NEITHER
     outcome (armed plain vs unarmed fatal; mechanism unresolved; S4
     control verdict banked).
   - Disc-full (D7, measured S7): on this stack (DFS 0.9 ROM in beebjit)
     the full condition is FATAL for an unarmed caller — DFS emits
     'Disk full' (MESSAGE-BASED report; NAUG documents no return
     convention for a full disc) and the error path owns the machine
     (MOS error path 'Bad program', stream death, op-0 does NOT
     return). The chain ('Disk full' + 'Bad program') is consistent
     with DFS signalling full via BRK — an armed handler MIGHT rescue
     (NOT measured here; open question). op-0 A is NOT a success
     indicator: sporadic A=0D on catalogue-CONFIRMED saves (A=01
     otherwise; run-2/3 measurement) — ground truth = the catalogue
     (op 5: 01 found / 00 missing). Bindings must NOT branch on the
     save return value; a full-disc save is a fatal, message-emitting
     event, not a returnable error. Data-area arithmetic (measured):
     the full condition matched the ACTUAL free space — 397 of 400
     sectors used at 'Disk full' (contiguous upward allocation from
     the first free sector; 3 free < 16 needed by the next save): no
     hidden capacity limit observed on this stack. [S7 measured]
   REENTRANCY CONTRACT (scoped subset — design decision 4):
   - No C call may be in flight across an asynchronous event unless the
     window is proven. MOS is NOT reentrant during its own calls; a BRK/
     IRQ landing inside an OS call = death or undefined. The injection
     probe is UNAVAILABLE in this harness (beebjit 0.9.8: no IRQ/BRK
     injection control) — the contract is stated from the measured
     non-reentrancy facts, not from a landed-window proof.
   - Compiler statics: single-instance, non-reentrant by the C language
     model (documented fact).
   - Imaginary registers: wrappers preserve NOTHING across an interrupt;
     MOS clobbers X/Y across &00 (measured preservation table).
     Interrupt-sensitive code = assembly wrappers first (PLAN §7:191).
   - Stacks: the manifest claims hardware stack &0100-&01FF
     (MOS/interrupt-owned). ADJUDICATED (S9, run-5): the hardware SP at
     the payload probe (TSX) reads &F1 — SP is an 8-bit INDEX, not an
     absolute address; stack top = &0100+&F1 = &01F1, IN RANGE, and the
     headroom to the &0100 floor is the SP index (241 bytes). The
     run-1..4 "page 0, 15 bytes BELOW the floor" reading was a
     runner-formula artifact (HWSP-&0100) adjudicated in
     docs/hwsp-adjudication.md §5.3 — the manifest claim STANDS; the
     *RUN entry chain (reset -> BASIC -> OSCLI -> MOS *RUN -> exec ->
     crt0 -> main) consumed the difference from the reset default
     (beebjit reset SP default UNVERIFIED). Software stack .noinit
     2 KiB: per-frame local consumption measured in S9 (~3 B/frame;
     C return addresses ride the hardware stack via JSR/RTS).
     Interrupt-nesting depth budget: documented limitation (no
     injection to place an IRQ inside a wrapper).
   - Bank restoration: none claimed (tube disabled; display bank via
     CRTC reg12). If claimed, restore.
CTXT

# ---- P. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 exit/BRK dispatch: P1 exit contract (normal + failed init + cleanup convention), P2 BRK paths (MOS BRK + unarmed control verdict + restore consequence), P3 disc-full, P4 escape (keyboard-free route) + repeated execution, P5 scoped subset (stacks measured; injection probe UNAVAILABLE)." >> "$SUM"
    rc=0
elif [ "$fail" -ne 0 ]; then
    echo "RUNNER VERDICT: FAIL — see FAIL lines above." >> "$SUM"
    rc=1
else
    echo "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes): P5-(a) injection probe (beebjit 0.9.8 has no IRQ/BRK injection control). All other sections ran; see verdict lines above." >> "$SUM"
    rc=1
fi
cat "$SUM"
exit "$rc"