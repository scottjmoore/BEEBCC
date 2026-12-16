#!/bin/sh
# BeebCC M2 OSWORD runner — IMPL#OSWORD dispatch (PLAN.md §7: "Implement
# OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE and OSGBPB incrementally"; the
# SIXTH and FINAL §7 binding — closes the binding set).
#
# WHY A SEPARATE RUNNER (recorded decision, run-m2-bindings.sh precedent):
# every existing m2 runner writes into FIXED RUNID dirs and rewrites its
# summary; the dispatch brief forbids overwriting existing evidence
# (CLOSE's bjj-syn2dp-*/bjj-osf6-*/m2-closeout-summary* dirs are
# committed/protected). This runner touches ONLY new paths:
#   build/m2/osword-{O0,Os}-*   artifacts/m2/bjj-osword-{O0,Os}[-N][-retry]
#   artifacts/m2/m2-osword-summary[-N].txt
# fresh_rid picks a NEW dir for EVERY path including the bail-retry
# (IMPL#4 run-3 lesson: primary dirs fresh too — m0run.sh mkdir -p
# silently overwrites).
#
# Sections:
#   I. Build + wrapper proofs x {-O0,-Os}: -S listings (call sites),
#      wrapper disassembly (osword = ldx __rc2/ldy __rc3/jmp $FFF1;
#      osword_ex = ldx/ldy/jsr $FFF1/pha/bcs carry-capture), zp-clean,
#      __rc31=8f, NMOS scan, NOP-encoding check.
#   II. DFS packaging (mkssd build + read-back; !BOOT route (a)).
#   III. beebjit runs x {-O0,-Os}: PACED-STDIN beebjit run (stdin rides
#       the RS423/ULA path — IMPL#4 D3/V6, serial_ula.c source-verified;
#       the ONLY verified input route in this harness — bem-headless.md
#       item 7: one-CLI-arg queueing, octal printf escapes for CR/DEL/
#       CTRL-U/ESC, trimnl pitfall avoided by the beebjit serial path),
#       count-based assertions (m1check.py), runner-side verdict
#       derivation (A1-A6 round-trip/edit/overlong/escape routes;
#       P1-P3 register-preservation table — the ABI §1 feed).
#   IV. verdict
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
OUT="$ROOT/build/m2"
EV="$ROOT/artifacts/m2"
DFSROM="$BJJ/roms/DFS-0.9.rom"
DFSEXP="ea8230cf"          # m0-inventory general/dfs09.rom sha256 prefix

SUM="$EV/m2-osword-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-osword-summary-$sn.txt"; done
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

# First COUNT instructions of a symbol (disassembly proof helper).
wrk() {   # wrk ELF SYMBOL COUNT
    "$OD" -d --no-show-raw-insn "$1" 2>/dev/null |
        awk -v sym="<$2>:" -v want="$3" '$0 ~ sym {f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{n++;print $2,$3; if(n>=want)exit}'
}

# value extraction from a capture: gval FILE 'TOKEN=[0-9A-F]+'
gval() { grep -aoE "$2" "$1" 2>/dev/null | head -1 | cut -d= -f2; }

# DFS ROM hash — header + every run line + per-run meta.txt (P2/D3
# convention landed by IMPL#CLOSE).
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
    echo "# M2 OSWORD summary (IMPL#OSWORD — 6th/6th §7 binding: osword/osword_ex + &00 round-trip + escape routes + preservation table) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries (uncommitted dispatch work)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP — m0-inventory general/dfs09.rom)"
    echo "# beebjit: $BJJ — git short HEAD $BJJSHORT, describe: $BJJTAG (pins.md v0.9.8 = 0921eda)"
    echo "# seed: N/A (deterministic fixtures — paced input lines are fixed strings; runs replay given the same disc+image+pacing)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/osword.c" "$ROOT/tests/m2/osword-probes.S" \
        "$ROOT/tests/m2/run-m2-osword.sh" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / RECORDED / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- I. Build + wrapper proofs x {-O0,-Os} ------------------------------------
echo >> "$SUM"
echo "== I. Build + wrapper proofs x {-O0,-Os} (tests/m2/osword.c + osword-probes.S) ==" >> "$SUM"

for opt in O0 Os; do
    d="$OUT/osword-$opt"
    mkdir -p "$d"
    if ! "$CC" "-$opt" -fno-lto -S "$ROOT/tests/m2/osword.c" -o "$d/osword.s" >> "$d/build.txt" 2>&1; then
        note "FAIL I: osword asm $opt"; fail=1; continue
    fi
    if ! "$CC" "-$opt" -fno-lto -c "$ROOT/tests/m2/osword.c"       -o "$d/osword.o"       >> "$d/build.txt" 2>&1; then
        note "FAIL I: osword compile $opt"; fail=1; continue
    fi
    if ! "$CC" -fno-lto -c "$ROOT/tests/m2/osword-probes.S"        -o "$d/osword-probes.o" >> "$d/build.txt" 2>&1; then
        note "FAIL I: osword-probes assemble $opt"; fail=1; continue
    fi
    if ! "$CC" "-$opt" "$d/osword.o" "$d/osword-probes.o" -o "$d/osword.img" -Wl,-Map="$d/osword.map" >> "$d/build.txt" 2>&1; then
        note "FAIL I: osword link $opt"; fail=1; continue
    fi
    elf="$d/osword.img.elf"
    {
        echo "-- osword $opt: image_bytes=$(stat -c %s "$d/osword.img") disc_sha256=$(sha256sum "$d/osword.img" | cut -d' ' -f1)"
        echo "-- zp region sizes (must be 0):"
        "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
        echo "-- __rc31 (must be 8f):"
        "$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print "   __rc31=" $1}'
        echo "-- new symbols:"
        "$NM" "$elf" 2>/dev/null | grep -E " (osword|osword_ex|wrd_cnpv|wrd_osword_cy|wrd_osword_raw|wrd_osword_wrk|wrd_osword_exw)$" | awk '{printf "   %s %s\n", $1, $3}'
    } >> "$SUM"
    # Wrapper proofs (NAUG §6.3.2 entry conventions; bbc.S comments).
    w_ow=$(wrk "$elf" osword 3)
    w_owex=$(wrk "$elf" osword_ex 7)
    {
        echo "-- wrapper osword    [$(echo $w_ow | tr '\n' ';')]"
        echo "-- wrapper osword_ex [$(echo $w_owex | tr '\n' ';')]"
    } >> "$SUM"
    echo "$w_ow" | grep -q "ldx" && echo "$w_ow" | grep -q "ldy" \
        && echo "$w_ow" | grep -q "jmp" && echo "$w_ow" | grep -q "fff1" || {
        note "FAIL I: osword wrapper $opt not ldx/ldy/jmp \$FFF1 (X=LSB block pointer per NAUG)"; fail=1; }
    echo "$w_owex" | grep -q "ldx" && echo "$w_owex" | grep -q "ldy" \
        && echo "$w_owex" | grep -q "jsr" && echo "$w_owex" | grep -q "fff1" \
        && echo "$w_owex" | grep -q "pha" && echo "$w_owex" | grep -q "bcs" || {
        note "FAIL I: osword_ex wrapper $opt missing ldx/ldy/jsr/fff1/pha/bcs carry-capture"; fail=1; }
    # Call-site inspection: the probe calls must appear in the C listing.
    {
        echo "-- call sites (-fno-lto -S listing):"
        grep -E 'jsr[[:space:]]+(wrd_cnpv|wrd_osword_cy|wrd_osword_raw|wrd_osword_wrk|wrd_osword_exw)' "$d/osword.s" | sed 's/^/   /'
    } >> "$SUM"
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL I: osword $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS I-nmos: osword $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL I: osword $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
done

# ---- II. DFS packaging (new names only: OSWORD; <=7 uppercase) ----------------
echo >> "$SUM"
echo "== II. DFS packaging (tools/mkssd.py build + read-back; !BOOT route (a)) ==" >> "$SUM"
pkg() {   # pkg NAME OPT
    pname=$1; popt=$2
    pdir="$OUT/osword-$popt"
    img="$pdir/osword.img"
    ssd="$pdir/OSWORD.ssd"
    [ -s "$img" ] || { note "FAIL II: missing image for $pname $popt"; fail=1; return; }
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$pname")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$ssd" -t "BEEBCC M2" --boot "$boot" \
            "$pname:0x1900:0x1900:$img" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL II: mkssd build $pname $popt"; fail=1; return
    fi
    if ! python3 "$ROOT/tools/mkssd.py" read "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL II: mkssd read-back $pname $popt"; fail=1; return
    fi
    note "PASS II: $pname $popt disc built + mkssd read-back (sha256=$(sha256sum "$ssd" | cut -d' ' -f1))"
}
for opt in O0 Os; do
    [ -s "$OUT/osword-$opt/osword.img" ] && pkg OSWORD "$opt"
done

# ---- III. beebjit runs + verdict derivation -------------------------------------
echo >> "$SUM"
echo "== III. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention; beebjit version + DFS ROM hash per run + per-run meta.txt) ==" >> "$SUM"

if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE III: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# one recorded attempt; sets RUN_RC. feed: empty = plain run; otherwise a
# sh -c brace-group piped into beebjit (paced stdin — IMPL#4 precedent).
# The pipeline string is passed as ONE argument to sh -c (bem-headless
# item 7: queue all invocations in ONE CLI arg).
#
# Pacing (wall seconds): HELLO@12, AB/DEL/CDE@16, CTRL-U/XY@20, E/ESC/X@24,
# PRES@28, PRES@32, PRES@36, ABCDEFGH@40, XYZ@44, SIM@48; EOF at 64.
# Boot-to-call1 ~5-7s (M1/M2 precedent) — every line arrives AFTER its
# call starts. Budget 200M cycles (~100s wall at 2M cycles/s — covers the
# 64s paced window even at 2M/s; IMPL#4 measured ~2M/s on this host).
FEED='{ sleep 12; printf "HELLO\015"; sleep 4; printf "AB\0177CDE\015"; sleep 4; printf "\025XY\015"; sleep 4; printf "E\033X\015"; sleep 4; printf "PRES\015"; sleep 4; printf "PRES\015"; sleep 4; printf "PRES\015"; sleep 4; printf "ABCDEFGH\015"; sleep 4; printf "XYZ\015"; sleep 4; printf "SIM\015"; sleep 16; }'

run_bjj() {   # run_bjj RID DISK TMO CYCLES FEED
    rid=$1; disc=$2; tmo=$3; cyc=$4; feed=$5
    if [ -n "$feed" ]; then
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            sh -c "$feed | ./beebjit -headless -terminal -autoboot -disc0 $disc -cycles $cyc"
    else
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            ./beebjit -headless -terminal -autoboot -disc0 "$disc" -cycles "$cyc"
    fi
    RUN_RC=$?
    {
        echo "# beebjit_version: $BJJSHORT ($BJJTAG)"
        echo "# rom_sha256: $DFSSH ($DFSROM)"
        echo "# seed: N/A (deterministic fixtures)"
    } >> "$EV/$rid/meta.txt"
    note "   $rid: beebjit exit $RUN_RC (beebjit $BJJSHORT $BJJTAG; DFS ROM sha256 $DFSSH)"
}

run_case() {   # run_case BASE DISK EXPECTED TMO CYCLES FEED — fresh dir + bail-retry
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
    # Assertion basis (IMPL#5b run-2 finding): beebjit HOST log lines
    # interleave into the RAW stdout capture and can SPLIT guest tokens
    # mid-stream. The raw capture remains the recorded evidence (§9);
    # token assertions run against a copy with each host-log run
    # INCLUDING its trailing newline removed.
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

for opt in O0 Os; do
    disc="$OUT/osword-$opt/OSWORD.ssd"
    [ -s "$disc" ] || { note "FAIL III: osword $opt disc missing — run skipped (not a pass)"; fail=1; continue; }
    run_case "bjj-osword-$opt" "$disc" \
        "S tokens; A1-A6 c/y/B verdicts; P1-P3 preservation table; OWDONE once; exit 0" \
        240 200000000 "$FEED"
    if [ "$RUN_RC" -eq 0 ]; then
        check_run "$RUN_FINAL" "osword-$opt" \
            'OSWORD-BEGIN:1' 'INFLAG0=:1' 'INFLAG_R=:1' 'QA=:1' \
            'A1 c=:1' 'A1 y=:1' 'A1 B=:1' \
            'A2 c=:1' 'A2 y=:1' 'A2 B=:1' \
            'A3 c=:1' 'A3 y=:1' 'A3 B=:1' \
            'A5FFPRE=:1' 'A5 c=:1' 'A5 y=:1' 'A5 B=:1' 'A5FFPOST=:1' \
            'BADDR=:1' \
            'P1 a=:1' 'P1 x=:1' 'P1 y=:1' 'P1 c=:1' 'P1B=:1' \
            'P2 a=:1' 'P2 x=:1' 'P2 y=:1' 'P2 c=:1' 'P2B=:1' \
            'P3 a=:1' 'P3 x=:1' 'P3 y=:1' 'P3 c=:1' 'P3B=:1' \
            'A4 c=:1' 'A4 y=:1' 'A4 B=:1' \
            'A6PRE_CLRX=:1' 'A6SIMFF=:1' 'A6 c=:1' 'A6 y=:1' 'A6 B=:1' \
            'A6FFPOST=:1' 'A6POST_CLRX=:1' \
            'OWDONE:1'
        {
            echo "-- osword $opt measured values ($RUN_FINAL):"
            for t in INFLAG0 INFLAG_R QA; do
                printf '   %s=%s\n' "$t" "$(gval "$SOA" "$t=[0-9A-F]+")"
            done
            for ph in A1 A2 A3 A5 A4 A6; do
                printf '   %s c=%s y=%s B=%s\n' "$ph" \
                    "$(gval "$SOA" "$ph c=[0-9A-F]+")" \
                    "$(gval "$SOA" "$ph y=[0-9A-F]+")" \
                    "$(gval "$SOA" "$ph B=[0-9A-F]+")"
            done
            printf '   A5FFPRE=%s A5FFPOST=%s\n' \
                "$(gval "$SOA" 'A5FFPRE=[0-9A-F]+')" \
                "$(gval "$SOA" 'A5FFPOST=[0-9A-F]+')"
            printf '   BADDR=%s\n' "$(gval "$SOA" 'BADDR=[0-9A-F]+')"
            for pr in P1 P2 P3; do
                printf '   %s a=%s x=%s y=%s c=%s\n' "$pr" \
                    "$(gval "$SOA" "$pr a=[0-9A-F]+")" \
                    "$(gval "$SOA" "$pr x=[0-9A-F]+")" \
                    "$(gval "$SOA" "$pr y=[0-9A-F]+")" \
                    "$(gval "$SOA" "$pr c=[0-9A-F]+")"
            done
            printf '   P1B=%s\n   P2B=%s\n   P3B=%s\n' \
                "$(gval "$SOA" 'P1B=[0-9A-F]+')" \
                "$(gval "$SOA" 'P2B=[0-9A-F]+')" \
                "$(gval "$SOA" 'P3B=[0-9A-F]+')"
            printf '   XPRES/XCLOB: %s\n' "$(grep -aoE 'XPRES|XCLOB' "$SOA" | tr '\n' ' ')"
            printf '   YPRES/YCLOB: %s\n' "$(grep -aoE 'YPRES|YCLOB' "$SOA" | tr '\n' ' ')"
            printf '   A6PRE_CLRX=%s A6SIMFF=%s A6FFPOST=%s A6POST_CLRX=%s\n' \
                "$(gval "$SOA" 'A6PRE_CLRX=[0-9A-F]+')" \
                "$(gval "$SOA" 'A6SIMFF=[0-9A-F]+')" \
                "$(gval "$SOA" 'A6FFPOST=[0-9A-F]+')" \
                "$(gval "$SOA" 'A6POST_CLRX=[0-9A-F]+')"
        } >> "$SUM"

        # ---- verdict derivation (§9-honest: every token above is the
        # measurement; the notes below are the derived verdicts) ----
        inflag0=$(gval "$SOA" 'INFLAG0=[0-9A-F]+')
        inflagr=$(gval "$SOA" 'INFLAG_R=[0-9A-F]+')
        qa=$(gval "$SOA" 'QA=[0-9A-F]+')
        if [ "$inflag0" = "01" ]; then
            note "PASS III S: $opt INFLAG0=01 — RS423 input default at boot (matches IMPL#4 D3; NAUG §6.2.5 'Default: X=1')"
        else
            note "RECORDED S: $opt INFLAG0=$inflag0 — boot default differs from IMPL#4's measured 01 (fixture sets &02 explicitly, so runs do not depend on the default; discrepancy recorded)"
        fi
        if [ "$inflagr" = "01" ]; then
            note "PASS III S: $opt INFLAG_R=01 after &02 X=1 — RS423 selected+enabled (V6 precedent)"
        else
            note "RECORDED S: $opt INFLAG_R=$inflagr after &02 X=1 — selection read unexpected"
        fi
        if [ "$qa" = "00" ]; then
            note "PASS III S: $opt QA=00 — input queue empty at call time (pacing valid: all lines arrive after their calls start)"
        else
            note "RECORDED S: $opt QA=$qa — queue non-empty at start (boot slower than the 12s pacing or residue); verdicts still derivable from the queued lines"
        fi

        # A1: round-trip "HELLO"+CR. Expected per NAUG §6.2.8: C=0
        # (RETURN), buffer "HELLO" (+CR if stored), Y = length incl CR.
        a1c=$(gval "$SOA" 'A1 c=[0-9A-F]+'); a1y=$(gval "$SOA" 'A1 y=[0-9A-F]+'); a1b=$(gval "$SOA" 'A1 B=[0-9A-F]+')
        case "$a1b" in
            48454C4C4F0D*)
                note "PASS III A1: $opt round-trip — buffer 'HELLO'+CR stored in place (48454C4C4F0D), Y=$a1y, C=$a1c — full NAUG §6.2.8 conformance (CR stored; Y = 5 chars + CR)" ;;
            48454C4C4F*)
                note "RECORDED A1: $opt round-trip core OK ('HELLO' in place, C=$a1c) but NO CR in buffer (Y=$a1y) — CR-storage extent differs from the Y-incl-CR reading; buffer-extent finding recorded" ;;
            *)
                note "FAIL III A1: $opt unexpected B=$a1b c=$a1c y=$a1y (expected 'HELLO' = 48454C4C4F prefix)"; fail=1 ;;
        esac

        # A2: DELETE editing "AB"+&7F+"CDE"+CR -> "ACDE".
        a2c=$(gval "$SOA" 'A2 c=[0-9A-F]+'); a2y=$(gval "$SOA" 'A2 y=[0-9A-F]+'); a2b=$(gval "$SOA" 'A2 B=[0-9A-F]+')
        case "$a2b" in
            414344450D*)
                note "PASS III A2: $opt DELETE — 'AB'+DEL+'CDE' -> 'ACDE'+CR in place (414344450D), Y=$a2y, C=$a2c" ;;
            41434445*)
                note "RECORDED A2: $opt DELETE core OK ('ACDE' in place, C=$a2c) but NO CR (Y=$a2y) — extent finding recorded" ;;
            *)
                note "FAIL III A2: $opt unexpected B=$a2b c=$a2c y=$a2y (expected 'ACDE' = 41434445 prefix — DELETE semantics diverge)"; fail=1 ;;
        esac

        # A3: CTRL-U whole-line delete, then "XY"+CR -> "XY".
        a3c=$(gval "$SOA" 'A3 c=[0-9A-F]+'); a3y=$(gval "$SOA" 'A3 y=[0-9A-F]+'); a3b=$(gval "$SOA" 'A3 B=[0-9A-F]+')
        case "$a3b" in
            58590D*)
                note "PASS III A3: $opt CTRL-U — line cleared, 'XY'+CR in place (58590D), Y=$a3y, C=$a3c" ;;
            5859*)
                note "RECORDED A3: $opt CTRL-U core OK ('XY' in place, C=$a3c) but NO CR (Y=$a3y) — extent finding recorded" ;;
            *)
                note "FAIL III A3: $opt unexpected B=$a3b c=$a3c y=$a3y (expected 'XY' = 5859 prefix — CTRL-U semantics diverge)"; fail=1 ;;
        esac

        # A5: RS423 ESC route "E"+&1B+"X"+CR. Verdict per measurement:
        # ESC-as-data (C=0, &1B in buffer) vs ESC-terminates (C=1).
        # If RS423 ESC does NOT terminate, that is the verdict:
        # keyboard-only escape path, gap recorded per EMU#3b.
        a5c=$(gval "$SOA" 'A5 c=[0-9A-F]+'); a5y=$(gval "$SOA" 'A5 y=[0-9A-F]+'); a5b=$(gval "$SOA" 'A5 B=[0-9A-F]+')
        a5pre=$(gval "$SOA" 'A5FFPRE=[0-9A-F]+'); a5post=$(gval "$SOA" 'A5FFPOST=[0-9A-F]+')
        case "$a5b" in
            451B580D*)
                if [ "$a5c" = "00" ]; then
                    note "PASS III A5: $opt ESC-AS-DATA — RS423 &1B did NOT terminate the line: stored as data (451B580D), C=$a5c, Y=$a5y; escape flag after=&FF.7 $a5post (pre $a5pre) — verdict: keyboard-only escape path, gap recorded per EMU#3b (consistent with OSRDCH D2 pass-through)"
                else
                    note "RECORDED A5: $opt buffer shows ESC-as-data (451B580D) but C=$a5c — inconsistent termination; recorded"
                fi ;;
            *)
                if [ "$a5c" = "01" ]; then
                    note "PASS III A5: $opt ESC-TERMINATES — RS423 &1B reached the escape machinery (C=1, Y=$a5y, B=$a5b, flag post=$a5post) — escape reachable from the RS423 input path; DIFFERS from OSRDCH D2 pass-through; recorded for escape design"
                else
                    note "FAIL III A5: $opt unexpected B=$a5b c=$a5c y=$a5y FFpre=$a5pre FFpost=$a5post"; fail=1
                fi ;;
        esac

        # P1-P3: register preservation across &00 (the ABI §1 feed —
        # preservation is UNDOCUMENTED (NAUG:4508-4509); the table IS
        # the measurement, no pass/fail expectation attached to the
        # preservation values themselves). Pointer-path proof: each PnB
        # dump must show "PRES"+CR (505245530D) — proves the probe /
        # wrapper passed the block pointer correctly and the block was
        # updated in place.
        p1x=$(grep -aoE 'XPRES|XCLOB' "$SOA" | sed -n '1p')
        p2x=$(grep -aoE 'XPRES|XCLOB' "$SOA" | sed -n '2p')
        py1=$(grep -aoE 'YPRES|YCLOB' "$SOA" | sed -n '1p')
        py2=$(grep -aoE 'YPRES|YCLOB' "$SOA" | sed -n '2p')
        py3=$(grep -aoE 'YPRES|YCLOB' "$SOA" | sed -n '3p')
        p1b=$(gval "$SOA" 'P1B=[0-9A-F]+'); p2b=$(gval "$SOA" 'P2B=[0-9A-F]+'); p3b=$(gval "$SOA" 'P3B=[0-9A-F]+')
        case "$p1b" in 50524553*) note "PASS III P1: $opt raw-entry pointer path — 'PRES' line stored in place (probe block pointer correct)" ;;
            *) note "FAIL III P1: $opt P1B=$p1b — raw probe block pointer path broken (expected 50524553 prefix)"; fail=1 ;; esac
        case "$p2b" in 50524553*) note "PASS III P2: $opt osword-wrapper pointer path — 'PRES' line stored in place (__rc2/__rc3 -> X/Y correct)" ;;
            *) note "FAIL III P2: $opt P2B=$p2b — osword wrapper pointer path broken (expected 50524553 prefix)"; fail=1 ;; esac
        case "$p3b" in 50524553*) note "PASS III P3: $opt osword_ex-wrapper pointer path — 'PRES' line stored in place" ;;
            *) note "FAIL III P3: $opt P3B=$p3b — osword_ex wrapper pointer path broken (expected 50524553 prefix)"; fail=1 ;; esac
        p3x=$(gval "$SOA" 'P3 x=[0-9A-F]+'); p3c=$(gval "$SOA" 'P3 c=[0-9A-F]+')
        if [ "$p3x" = "$p3c" ]; then
            note "PASS III P3: $opt conversion-consistency — osword_ex carry conversion x=$p3x == raw carry c=$p3c (the _ex hi-byte contract holds)"
        else
            note "FAIL III P3: $opt conversion mismatch x=$p3x vs c=$p3c"; fail=1
        fi
        note "RECORDED P-table: $opt preservation across &00 (UNDOCUMENTED — feeds ABI §1): P1 raw a/x/y/c measured, X:$p1x Y:$py1; P2 wrapper X:$p2x Y:$py2; P3 ex-wrapper X(conv):$p3x Y:$py3 — values in the measured-values block above; the MRM 'preserved registers all' claim (80186) was NOT transferred"

        # A4: overlong (max=8): "ABCDEFGH"+CR@40 then "XYZ"+CR@44.
        a4c=$(gval "$SOA" 'A4 c=[0-9A-F]+'); a4y=$(gval "$SOA" 'A4 y=[0-9A-F]+'); a4b=$(gval "$SOA" 'A4 B=[0-9A-F]+')
        case "$a4b" in
            4142434445464748*)
                note "PASS III A4: $opt OVERLONG-TRUNCATED-8 — first 8 chars accepted (max=8), extras ignored (+BEL output side effect), C=$a4c Y=$a4y (max counts DATA chars; CR terminates)" ;;
            41424344454647*)
                note "RECORDED A4: $opt OVERLONG-TRUNCATED-7 — line truncated at 7 data chars (B=$a4b, Y=$a4y, C=$a4c) — max appears to count the CR slot; finding recorded" ;;
            58595A*)
                note "RECORDED A4: $opt OVERLONG-REJECTED-REPROMPT — the overlong line was fully discarded and the call re-prompted (second line 'XYZ' = 58595A consumed, C=$a4c Y=$a4y); overlong handling = reject-and-reprompt, finding recorded" ;;
            *)
                note "FAIL III A4: $opt unexpected B=$a4b c=$a4c y=$a4y (expected 4142434445464748 prefix or 58595A rejection)"; fail=1 ;;
        esac

        # A6: ESCAPE simulation (OSBYTE &7D — SIMULATION, no key press).
        a6pre=$(gval "$SOA" 'A6PRE_CLRX=[0-9A-F]+'); a6simff=$(gval "$SOA" 'A6SIMFF=[0-9A-F]+')
        a6c=$(gval "$SOA" 'A6 c=[0-9A-F]+'); a6y=$(gval "$SOA" 'A6 y=[0-9A-F]+'); a6b=$(gval "$SOA" 'A6 B=[0-9A-F]+')
        a6post=$(gval "$SOA" 'A6FFPOST=[0-9A-F]+'); a6clr=$(gval "$SOA" 'A6POST_CLRX=[0-9A-F]+')
        if [ "$a6simff" = "80" ]; then
            if [ "$a6c" = "01" ]; then
                note "PASS III A6: $opt SIMULATION-C1 — escape condition set via OSBYTE &7D (SIMULATED press, no key event) terminated &00 with C=1 (Y=$a6y, B=$a6b); flag post=$a6post, clear-after=$a6clr — NAUG §6.2.8 C=1 semantics measured WITHOUT a key press"
            else
                note "RECORDED A6: $opt SIM-IGNORED — &7D set the visible flag (A6SIMFF=80) but &00 returned C=$a6c (Y=$a6y, B=$a6b) — the escape condition was NOT honoured by &00 on this path (flag post=$a6post, clear-after=$a6clr); keyboard path required; finding recorded"
            fi
        else
            note "RECORDED A6: $opt SIM-NOFLAG — OSBYTE &7D did not set the visible escape flag (A6SIMFF=$a6simff; C=$a6c Y=$a6y B=$a6b post=$a6post clr=$a6clr) — the simulation premise itself is broken on this stack; finding recorded"
        fi
    else
        note "FAIL III: osword $opt run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"
        fail=1
    fi
done

fi

# ---- IV. verdict ------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — M2 OSWORD binding built (NMOS-clean, zp-clean); discs built + verified; on-target runs + assertions hold; &00 round-trip, DELETE/CTRL-U/overlong editing, both escape routes and the preservation table measured." >> "$SUM"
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