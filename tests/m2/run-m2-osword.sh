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
#
# FREEZE-PREP REVISION (2026-12-17; runs 1-6 evidence PRESERVED — this
# run writes a FRESH summary-N + fresh bjj-osword dirs via fresh_rid):
#   - A4 true-overlong fix (OSWORD2 open question 4): the old FEED
#     supplied "ABCDEFGH" = exactly max=8 — a BOUNDARY case; the
#     overlong ignore+BEL path was never exercised (the run-6 verdict
#     recorded MAX-8-BOUNDARY with the true-overlong case open). The
#     FEED now supplies "ABCDEFGHI" (9 data chars, TRULY overlong) at
#     the same t=40s slot; "XYZ"@44 + "SIM"@48 + EOF@64 unchanged
#     (pacing preserved). The A4 verdict branches adapt to the
#     MEASURED handling (ADR 0003 — truncate-to-max +/- BEL /
#     reject-and-reprompt / full reject); BEL is detected as 0x07
#     bytes in the P3-block..A4-block window (only A4 can emit BEL
#     there; total is a sanity cross-check).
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

# ---- phase-block extraction (run-3 verdict-pipeline repair; 5c2 precedent:
# the fixture emission is the evidence — the runner adapts to it) ----------
# The fixture (tests/m2/osword.c) emits each phase as ONE contiguous
# token block (no newlines between fields; oswrch only):
#   A-phases:  " TAG c=HH y=HH B=<32hex>"          (readline())
#   P1/P2:    " Pn a=HH x=HH y=HH c=HH XPRES|XCLOB YPRES|YCLOB PnB=<32hex>"
#   P3:       " P3 a=HH x=HH y=HH c=HH YPRES|YCLOB P3B=<32hex>"   (no X token)
# RUN-3 BREAKAGE (two classes, both fixed here):
#   1. gval 'A1 y=' greps the LITERAL "A1 y=" — the fixture emits
#      "A1 c=00 y=05", so only the first field ("A1 c=") ever matched;
#      y=/B= (and P1 x=/y=/c=) were ALWAYS empty -> empty B=/y= on every
#      FAIL line, and the m1check literal specs 'A1 y=:1' counted 0.
#   2. greedy [0-9A-F]+ picked up echoed input characters ("A5FFPRE=00E"
#      — 'E' is A5's first input char, echoed between the token and the
#      block) -> exact hex widths ({2}/{4}/{32}) are mandatory.
# Echo interleaving: the paced input lines are echoed BETWEEN blocks (the
# blocks emit synchronously in ~us; the next paced line is >=4s later) —
# whole-block regexes are immune to that interleaving.
gblock() { grep -aoE "$1" "$2" 2>/dev/null | head -1; }   # gblock REGEX FILE
aregex() { printf '%s c=[0-9A-F]{2} y=[0-9A-F]{2} B=[0-9A-F]{32}' "$1"; }
p12regex() { printf '%s a=[0-9A-F]{2} x=[0-9A-F]{2} y=[0-9A-F]{2} c=[0-9A-F]{2} (XPRES|XCLOB) (YPRES|YCLOB) %sB=[0-9A-F]{32}' "$1" "$1"; }
p3regex() { printf '%s a=[0-9A-F]{2} x=[0-9A-F]{2} y=[0-9A-F]{2} c=[0-9A-F]{2} (YPRES|YCLOB) %sB=[0-9A-F]{32}' "$1" "$1"; }

# phase_fields FILE TAG -> "C Y B" (empty when the block is absent)
phase_fields() {
    grep -aoE "$(aregex "$2")" "$1" 2>/dev/null | head -1 |
        awk '{c=$2; y=$3; b=$4; sub(/^c=/,"",c); sub(/^y=/,"",y); sub(/^B=/,"",b); print c, y, b}'
}
# p12_fields FILE TAG -> "A X Y C XTOK YTOK B"
# B-prefix fix (run-5): the fixture emits "P1B=" (tag+B, no space) as the
# last field, so strip EVERYTHING up to the first '=' (was sub(/^B=/) —
# never matched "P1B=", leaving the prefix in the value -> the run-5 P1/P2/P3
# FAILs were THIS bug, not the pointer path: the blocks carried the correct
# 505245530D content).
p12_fields() {
    grep -aoE "$(p12regex "$2")" "$1" 2>/dev/null | head -1 |
        awk '{a=$2;x=$3;y=$4;c=$5;xt=$6;yt=$7;b=$8; sub(/^a=/,"",a); sub(/^x=/,"",x); sub(/^y=/,"",y); sub(/^c=/,"",c); sub(/^[^=]*=/,"",b); print a, x, y, c, xt, yt, b}'
}
# p3_fields FILE TAG -> "A X Y C YTOK B" — same B-prefix fix as p12_fields.
p3_fields() {
    grep -aoE "$(p3regex "$2")" "$1" 2>/dev/null | head -1 |
        awk '{a=$2;x=$3;y=$4;c=$5;yt=$6;b=$7; sub(/^a=/,"",a); sub(/^x=/,"",x); sub(/^y=/,"",y); sub(/^c=/,"",c); sub(/^[^=]*=/,"",b); print a, x, y, c, yt, b}'
}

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
# PRES@28, PRES@32, PRES@36, ABCDEFGHI@40 (TRUE-OVERLONG — 9 data chars at
# max=8; freeze-prep revision), XYZ@44, SIM@48; EOF at 64.
# Boot-to-call1 ~5-7s (M1/M2 precedent) — every line arrives AFTER its
# call starts. Budget 200M cycles (~100s wall at 2M cycles/s — covers the
# 64s paced window even at 2M/s; IMPL#4 measured ~2M/s on this host).
#
# A2 ESCAPE FIX (run-3 root cause, byte-proven): printf reads AT MOST 3
# octal digits — "\0177" parsed as "\017" (0x0F) + literal '7', so run-3
# supplied "AB"+0F+"7CDE" (buffer 41420F374344450D — matches EXACTLY).
# The 4-digit form is the bug; the 3-digit "\177" (0x7F, DELETE) is the
# fix. Verified in the run-3 stream echo (AB<0F>7CDE) and against the
# &00 editor trace (m2-diag-osword-p-trace-excerpt.txt window b: the
# editor tests CMP #$7F per character on the RS423 path).
FEED='{ sleep 12; printf "HELLO\015"; sleep 4; printf "AB\177CDE\015"; sleep 4; printf "\025XY\015"; sleep 4; printf "E\033X\015"; sleep 4; printf "PRES\015"; sleep 4; printf "PRES\015"; sleep 4; printf "PRES\015"; sleep 4; printf "ABCDEFGHI\015"; sleep 4; printf "XYZ\015"; sleep 4; printf "SIM\015"; sleep 16; }'

run_bjj() {   # run_bjj RID DISK TMO CYCLES FEED
    rid=$1; disc=$2; tmo=$3; cyc=$4; feed=$5
    if [ -n "$feed" ]; then
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            sh -c "$feed | ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 $disc -cycles $cyc"
    else
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$cyc"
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

# check_blocks RUNDIR LABEL SPEC... — SPEC = 'REGEX:expected_count'.
# Structural block assertions (m1check is literal-only by design — the
# fixture's phase blocks are contiguous multi-field emissions, so the
# runner checks them with exact-width regexes; the literal specs in
# check_run keep asserting the tokens that DO exist as literals).
check_blocks() {
    rund=$1; label=$2; shift 2
    cf="$rund/blockcheck.txt"
    : > "$cf"
    bcrc=0
    for spec in "$@"; do
        re=${spec%:*}
        want=${spec##*:}
        got=$(grep -aoE "$re" "$SOA" 2>/dev/null | wc -l | tr -d ' ')
        if [ "$got" -eq "$want" ]; then
            printf 'OK  : %s expected %s, found %s\n' "$re" "$want" "$got" >> "$cf"
        else
            printf 'FAIL: %s expected %s, found %s\n' "$re" "$want" "$got" >> "$cf"
            bcrc=1
        fi
    done
    {
        echo "-- $label block assertions ($rund):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$bcrc" -eq 0 ]; then
        note "PASS III: $label stream block assertions"
    else
        note "FAIL III: $label stream block assertions"; fail=1
    fi
}

for opt in O0 Os; do
    disc="$OUT/osword-$opt/OSWORD.ssd"
    [ -s "$disc" ] || { note "FAIL III: osword $opt disc missing — run skipped (not a pass)"; fail=1; continue; }
    run_case "bjj-osword-$opt" "$disc" \
        "S tokens; A1-A6 c/y/B verdicts; P1-P3 preservation table; OWDONE once; exit 0" \
        240 200000000 "$FEED"
    if [ "$RUN_RC" -eq 0 ]; then
        # Literal specs — ONLY tokens that exist as literals in the fixture
        # emission (run-3 lesson: 'A1 y=' style literals never occur; the
        # y=/B= fields are asserted as contiguous blocks via check_blocks).
        check_run "$RUN_FINAL" "osword-$opt" \
            'OSWORD-BEGIN:1' 'INFLAG0=:1' 'INFLAG_R=:1' 'QA=:1' \
            'A1 c=:1' 'A2 c=:1' 'A3 c=:1' \
            'A5FFPRE=:1' 'A5 c=:1' 'A5FFPOST=:1' 'BADDR=:1' \
            'P1 a=:1' 'P1B=:1' 'P2 a=:1' 'P2B=:1' 'P3 a=:1' 'P3B=:1' \
            'A4 c=:1' \
            'A6PRE_CLRX=:1' 'A6SIMFF=:1' 'A6 c=:1' 'A6FFPOST=:1' 'A6POST_CLRX=:1' \
            'OWDONE:1'
        # Structural block assertions — the fixture's ACTUAL emission format
        # (exact hex widths; immune to between-block echo interleaving).
        check_blocks "$RUN_FINAL" "osword-$opt" \
            "$(aregex A1):1" "$(aregex A2):1" "$(aregex A3):1" "$(aregex A5):1" \
            "$(p12regex P1):1" "$(p12regex P2):1" "$(p3regex P3):1" \
            "$(aregex A4):1" "$(aregex A6):1"
        {
            echo "-- osword $opt measured values ($RUN_FINAL):"
            for t in INFLAG0 INFLAG_R QA; do
                printf '   %s=%s\n' "$t" "$(gval "$SOA" "$t=[0-9A-F]{2}")"
            done
            for ph in A1 A2 A3 A5 A4 A6; do
                blk=$(gblock "$(aregex "$ph")" "$SOA")
                printf '   %s %s\n' "$ph" "${blk:-<ABSENT>}"
            done
            printf '   A5FFPRE=%s A5FFPOST=%s\n' \
                "$(gval "$SOA" 'A5FFPRE=[0-9A-F]{2}')" \
                "$(gval "$SOA" 'A5FFPOST=[0-9A-F]{2}')"
            printf '   BADDR=%s\n' "$(gval "$SOA" 'BADDR=[0-9A-F]{4}')"
            for pr in P1 P2; do
                blk=$(gblock "$(p12regex "$pr")" "$SOA")
                printf '   %s %s\n' "$pr" "${blk:-<ABSENT>}"
            done
            blk=$(gblock "$(p3regex P3)" "$SOA")
            printf '   P3 %s\n' "${blk:-<ABSENT>}"
            printf '   XPRES/XCLOB: %s\n' "$(grep -aoE 'XPRES|XCLOB' "$SOA" | tr '\n' ' ')"
            printf '   YPRES/YCLOB: %s\n' "$(grep -aoE 'YPRES|YCLOB' "$SOA" | tr '\n' ' ')"
            printf '   A6PRE_CLRX=%s A6SIMFF=%s A6FFPOST=%s A6POST_CLRX=%s\n' \
                "$(gval "$SOA" 'A6PRE_CLRX=[0-9A-F]{2}')" \
                "$(gval "$SOA" 'A6SIMFF=[0-9A-F]{2}')" \
                "$(gval "$SOA" 'A6FFPOST=[0-9A-F]{2}')" \
                "$(gval "$SOA" 'A6POST_CLRX=[0-9A-F]{2}')"
        } >> "$SUM"

        # ---- verdict derivation (§9-honest: every token above is the
        # measurement; the notes below are the derived verdicts).
        # Extraction: whole-phase-block regexes with exact hex widths
        # (run-3 repair — see the gblock/phase_fields/p12_fields/p3_fields
        # helpers above; empty => block absent => the FAIL/absent branch).

        # BEL detection (freeze-prep A4 true-overlong): 0x07 bytes in three
        # windows — BOOT (before OSWORD-BEGIN; measured constant 2 per run:
        # the reset banner + the MODE 7 response), the A4 window
        # (P3-block..A4-block — the only phase that can emit BEL there is
        # A4, the &00 overlong path, NAUG §6.2.8), and TOTAL (consistency:
        # total != boot + A4-window => BEL recorded elsewhere).
        bel_out=$(python3 - "$SOA" <<'PYEOF'
import re, sys
data = open(sys.argv[1], 'rb').read()
mb = re.search(rb'OSWORD-BEGIN', data)
boot_end = mb.start() if mb else 0
m = re.search(rb'P3B=[0-9A-F]{32}', data)
start = m.end() if m else 0
m2 = re.search(rb'A4 c=', data)
end = m2.start() if m2 else len(data)
boot = data[:boot_end].count(b'\x07')
win = data[start:end].count(b'\x07')
total = data.count(b'\x07')
print('BEL-BOOT=%d BEL-A4WINDOW=%d BEL-TOTAL=%d' % (boot, win, total))
PYEOF
)
        printf '%s\n' "$bel_out" | sed 's/^/   /' >> "$SUM"
        belboot=$(printf '%s\n' "$bel_out" | sed -n 's/^BEL-BOOT=\([0-9]*\).*$/\1/p')
        belw=$(printf '%s\n' "$bel_out" | sed -n 's/.*BEL-A4WINDOW=\([0-9]*\).*$/\1/p')
        belt=$(printf '%s\n' "$bel_out" | sed -n 's/.*BEL-TOTAL=\([0-9]*\)$/\1/p')
        belboot=${belboot:-0}
        belw=${belw:-0}
        belt=${belt:-0}

        inflag0=$(gval "$SOA" 'INFLAG0=[0-9A-F]{2}')
        inflagr=$(gval "$SOA" 'INFLAG_R=[0-9A-F]{2}')
        qa=$(gval "$SOA" 'QA=[0-9A-F]{2}')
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
        set -- $(phase_fields "$SOA" A1)
        a1c=${1-}; a1y=${2-}; a1b=${3-}
        case "$a1b" in
            48454C4C4F0D*)
                note "PASS III A1: $opt round-trip — buffer 'HELLO'+CR stored in place (48454C4C4F0D, then the 0xEE filler proves the write extent), Y=$a1y, C=$a1c (RETURN-terminated). MEASURED Y semantics: Y = data-char count only — the CR IS stored (buf[5]) but NOT counted in Y; the NAUG §6.2.8 'Y incl. the CR' reading diverges (ADR 0003: measurement beats reference, both sides recorded; the pattern is consistent across the A phases — every y is a data-char count)" ;;
            48454C4C4F*)
                note "RECORDED A1: $opt round-trip core OK ('HELLO' in place, C=$a1c) but NO CR in buffer (Y=$a1y) — CR-storage extent differs from the Y-incl-CR reading; buffer-extent finding recorded" ;;
            *)
                note "FAIL III A1: $opt unexpected B=$a1b c=$a1c y=$a1y (expected 'HELLO' = 48454C4C4F prefix; empty B => block absent)"; fail=1 ;;
        esac

        # A2: DELETE editing "AB"+&7F+"CDE"+CR -> "ACDE". Input fixed
        # (\177 — run-3's "\0177" 4-digit octal supplied 0F+'7'; see the
        # FEED comment). Verdict branches keep the NAUG expectation as the
        # PASS case; &7F-arrived-as-data is a MEASURED divergence recorded
        # with both sides (ADR 0003); the 41420F pattern is the runner's
        # own escape-bug regression guard (FAIL — our bug, not a finding).
        set -- $(phase_fields "$SOA" A2)
        a2c=${1-}; a2y=${2-}; a2b=${3-}
        case "$a2b" in
            414344450D*)
                note "PASS III A2: $opt DELETE — 'AB'+&7F+'CDE' -> 'ACDE'+CR in place (414344450D), Y=$a2y, C=$a2c — NAUG §6.2.8 editing via the RS423 path confirmed (trace: the &00 editor tests DELETE per character on the RS423 path — m2-diag-osword-p-trace-excerpt.txt window b)" ;;
            41434445*)
                note "RECORDED A2: $opt DELETE core OK ('ACDE' in place, C=$a2c) but NO CR (Y=$a2y) — extent finding recorded" ;;
            41427F4344450D*)
                note "RECORDED A2: $opt &7F-AS-DATA — the genuine &7F arrived (input fixed) but the editor stored it as data: 'AB'+7F+'CDE'+CR, Y=$a2y — DIVERGES from the NAUG editing expectation; measurement beats reference (ADR 0003); both sides recorded with the trace window-b citation" ;;
            41420F*)
                note "FAIL III A2: $opt input-generation REGRESSION — buffer shows 0F+'7' (the 4-digit-octal artifact); the FEED must stay \\177" ; fail=1 ;;
            *)
                note "FAIL III A2: $opt unexpected B=$a2b c=$a2c y=$a2y (expected 'ACDE' = 41434445 prefix; empty B => block absent)"; fail=1 ;;
        esac

        # A3: CTRL-U whole-line delete, then "XY"+CR -> "XY".
        set -- $(phase_fields "$SOA" A3)
        a3c=${1-}; a3y=${2-}; a3b=${3-}
        case "$a3b" in
            58590D*)
                note "PASS III A3: $opt CTRL-U — line cleared, 'XY'+CR in place (58590D), Y=$a3y, C=$a3c" ;;
            5859*)
                note "RECORDED A3: $opt CTRL-U core OK ('XY' in place, C=$a3c) but NO CR (Y=$a3y) — extent finding recorded" ;;
            *)
                note "FAIL III A3: $opt unexpected B=$a3b c=$a3c y=$a3y (expected 'XY' = 5859 prefix; empty B => block absent)"; fail=1 ;;
        esac

        # A5: RS423 ESC route "E"+&1B+"X"+CR. Verdict per measurement:
        # ESC-as-data (C=0, &1B in buffer) vs ESC-terminates (C=1).
        # If RS423 ESC does NOT terminate, that is the verdict:
        # keyboard-only escape path, gap recorded per EMU#3b.
        set -- $(phase_fields "$SOA" A5)
        a5c=${1-}; a5y=${2-}; a5b=${3-}
        a5pre=$(gval "$SOA" 'A5FFPRE=[0-9A-F]{2}'); a5post=$(gval "$SOA" 'A5FFPOST=[0-9A-F]{2}')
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
                    note "FAIL III A5: $opt unexpected B=$a5b c=$a5c y=$a5y FFpre=$a5pre FFpost=$a5post (empty B => block absent)"; fail=1
                fi ;;
        esac

        # P1-P3: register preservation across &00 (the ABI §1 feed —
        # preservation is UNDOCUMENTED (NAUG:4508-4509); the table IS the
        # measurement, no pass/fail expectation attached to the
        # preservation values themselves). Pointer-path proof: each PnB
        # dump must show "PRES"+CR (50524553) — proves the probe /
        # wrapper passed the block pointer correctly and the block was
        # updated in place. Absent blocks are FAIL (§9: missing output
        # fails the run — run-3's empty P1B/P2B/P3B were the P1 crash,
        # not pointer-path failures; m2-diag-osword-p-trace-excerpt.txt).
        set -- $(p12_fields "$SOA" P1)
        p1a=${1-}; p1x=${2-}; p1y=${3-}; p1c=${4-}; p1xt=${5-}; p1yt=${6-}; p1b=${7-}
        set -- $(p12_fields "$SOA" P2)
        p2a=${1-}; p2x=${2-}; p2y=${3-}; p2c=${4-}; p2xt=${5-}; p2yt=${6-}; p2b=${7-}
        set -- $(p3_fields "$SOA" P3)
        p3a=${1-}; p3x=${2-}; p3y=${3-}; p3c=${4-}; p3yt=${5-}; p3b=${6-}
        case "$p1b" in
            50524553*) note "PASS III P1: $opt raw-entry pointer path — 'PRES' line stored in place (probe block pointer correct)" ;;
            "")        note "FAIL III P1: $opt P1 block ABSENT — probe did not complete (crash before/at P1; §9)"; fail=1 ;;
            *)         note "FAIL III P1: $opt P1B=$p1b — raw probe block pointer path broken (expected 50524553 prefix)"; fail=1 ;;
        esac
        case "$p2b" in
            50524553*) note "PASS III P2: $opt osword-wrapper pointer path — 'PRES' line stored in place (__rc2/__rc3 -> X/Y correct)" ;;
            "")        note "FAIL III P2: $opt P2 block ABSENT — probe did not complete (§9)"; fail=1 ;;
            *)         note "FAIL III P2: $opt P2B=$p2b — osword wrapper pointer path broken (expected 50524553 prefix)"; fail=1 ;;
        esac
        case "$p3b" in
            50524553*) note "PASS III P3: $opt osword_ex-wrapper pointer path — 'PRES' line stored in place" ;;
            "")        note "FAIL III P3: $opt P3 block ABSENT — probe did not complete (§9)"; fail=1 ;;
            *)         note "FAIL III P3: $opt P3B=$p3b — osword_ex wrapper pointer path broken (expected 50524553 prefix)"; fail=1 ;;
        esac
        # Conversion consistency — REAL values required (run-3 lesson:
        # empty==empty compared true — a FALSE PASS; now both sides must
        # be present AND equal).
        if [ -n "$p3x" ] && [ -n "$p3c" ] && [ "$p3x" = "$p3c" ]; then
            note "PASS III P3: $opt conversion-consistency — osword_ex carry conversion x=$p3x == raw carry c=$p3c (the _ex hi-byte contract holds)"
        else
            note "FAIL III P3: $opt conversion mismatch or absent (x=$p3x vs c=$p3c)"; fail=1
        fi
        note "RECORDED P-table: $opt preservation across &00 (UNDOCUMENTED — feeds ABI §1): P1 raw a=$p1a x=$p1x y=$p1y c=$p1c $p1xt $p1yt; P2 wrapper a=$p2a x=$p2x y=$p2y c=$p2c $p2xt $p2yt; P3 ex-wrapper a=$p3a X(conv)=$p3x y=$p3y c=$p3c $p3yt — the MRM 'preserved registers all' claim (80186) was NOT transferred; entry baseline X/Y = lo/hi(wrd_blk) per the fixture"

        # A4: TRUE-OVERLONG (max=8): "ABCDEFGHI" (9 data chars)+CR@40
        # then "XYZ"+CR@44. (Freeze-prep revision — OSWORD2 open question
        # 4: the old schedule fed "ABCDEFGH" = exactly max, a BOUNDARY
        # case that never exercised the overlong path. The paced schedule
        # slots are unchanged and QA=00-proven; residual-queue safety:
        # "XYZ" stays pending for A6, or is consumed by a reprompt, and
        # A6's hedged "SIM" line keeps every A6 outcome derivable.)
        # NAUG §6.2.8 reading (mos-bindings.md §7): "overlong input
        # ignored with BEL". Verdict branches adapt to the MEASURED
        # handling (ADR 0003 — both sides recorded): truncate-to-max
        # (+/- BEL), truncate-to-7 (max counts the CR slot),
        # reject-and-reprompt, full reject. Absent block = FAIL per §9.
        set -- $(phase_fields "$SOA" A4)
        a4c=${1-}; a4y=${2-}; a4b=${3-}
        case "$a4b" in
            4142434445464748*)
                if [ "$belw" -gt 0 ]; then
                    note "PASS III A4: $opt OVERLONG-TRUNCATED-8+BEL — truly-overlong line 'ABCDEFGHI' (9 data chars, max=8): first 8 stored (B=4142434445464748+CR, Y=$a4y, C=$a4c), overflow characters ignored, BEL emitted (window BEL=$belw, total $belt). NAUG §6.2.8 'overlong ignored with BEL': the IGNORE applies to the OVERFLOW characters — the line itself is accepted truncated to max (the whole-line-ignored reading was NOT observed; ADR 0003 both sides recorded)"
                else
                    note "RECORDED A4: $opt OVERLONG-TRUNCATED-8-NOBEL — first 8 of 9 chars stored (B=4142434445464748+CR, Y=$a4y, C=$a4c) but NO BEL in the A4 window (window BEL=$belw; boot baseline $belboot, total $belt) — the NAUG BEL half diverges on this stack (ADR 0003 both sides: NAUG §6.2.8 'ignored with BEL' vs measured truncation-without-BEL); finding recorded"
                fi ;;
            41424344454647*)
                note "RECORDED A4: $opt OVERLONG-TRUNCATED-7 — line truncated at 7 data chars (B=$a4b, Y=$a4y, C=$a4c, BEL window=$belw) — max appears to count the CR slot; finding recorded" ;;
            58595A*)
                note "RECORDED A4: $opt OVERLONG-REJECTED-REPROMPT — the overlong line was fully discarded and the call re-prompted (second line 'XYZ' = 58595A consumed, C=$a4c Y=$a4y, BEL window=$belw); overlong handling = reject-and-reprompt — the whole-line-ignored reading IS observed here; finding recorded" ;;
            EEEEEEEEEEEEEEEEEEEEEEEEEEEE*)
                note "RECORDED A4: $opt OVERLONG-FULL-REJECT — buffer untouched (&EE fill), C=$a4c Y=$a4y, BEL window=$belw — line fully rejected WITHOUT reprompt; finding recorded" ;;
            "")
                note "FAIL III A4: $opt A4 block ABSENT — phase did not complete (§9: missing output fails the run)"; fail=1 ;;
            *)
                note "FAIL III A4: $opt unexpected B=$a4b c=$a4c y=$a4y (expected 4142434445464748 truncation / 41424344454647 CR-slot / 58595A rejection / EEEE full-reject)"; fail=1 ;;
        esac
        if [ "$belt" -ne $((belboot + belw)) ]; then
            note "RECORDED A4: $opt BEL-elsewhere — total BEL ($belt) != boot ($belboot) + A4-window ($belw); a BEL source outside both windows recorded (attribution check)"
        fi

        # A6: ESCAPE simulation (OSBYTE &7D — SIMULATION, no key press).
        # (Run-3's SIM-NOFLAG "finding" was derived from EMPTY values —
        # A6 never ran (P1 crash) — provenance corrected here: absent
        # block is an explicit FAIL, and the SIM verdicts require real
        # measured values.)
        set -- $(phase_fields "$SOA" A6)
        a6c=${1-}; a6y=${2-}; a6b=${3-}
        a6pre=$(gval "$SOA" 'A6PRE_CLRX=[0-9A-F]{2}'); a6simff=$(gval "$SOA" 'A6SIMFF=[0-9A-F]{2}')
        a6post=$(gval "$SOA" 'A6FFPOST=[0-9A-F]{2}'); a6clr=$(gval "$SOA" 'A6POST_CLRX=[0-9A-F]{2}')
        if [ -z "$a6c$a6y$a6b" ]; then
            note "FAIL III A6: $opt A6 block ABSENT — phase did not complete (§9); run-3's SIM-NOFLAG line was derived from empty values and is withdrawn (provenance: the program crashed at P1 before A6)"
            fail=1
        elif [ "$a6simff" = "80" ]; then
            if [ "$a6c" = "01" ]; then
                note "PASS III A6: $opt SIMULATION-C1 — escape condition set via OSBYTE &7D (SIMULATED press, no key event) terminated &00 with C=1 (Y=$a6y, B=$a6b); flag post=$a6post, clear-after=$a6clr — NAUG §6.2.8 C=1 semantics measured WITHOUT a key press"
            else
                note "RECORDED A6: $opt SIM-IGNORED — &7D set the visible flag (A6SIMFF=80) but &00 returned C=$a6c (Y=$a6y, B=$a6b) — the escape condition was NOT honoured by &00 on this path (flag post=$a6post, clear-after=$a6clr); keyboard path required; finding recorded"
            fi
        else
            note "RECORDED A6: $opt SIM-NOFLAG — OSBYTE &7D did not set the visible escape flag (A6SIMFF=$a6simff; C=$a6c Y=$a6y B=$a6b pre=$a6pre post=$a6post clr=$a6clr) — the simulation premise itself is broken on this stack; finding recorded"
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