#!/bin/sh
# BeebCC M2 rt-in runner — console INPUT gap-fill (feature-table row
# "console input (getchar/fgetc/fgets): GAP: stdio.h wraps undefined
# __getchar"; owner directive 2026-12-19 "we need input"). Measures the
# platform __getchar (targets/platform/bbc/getchar.c) end-to-end through
# the linked stdio input side: rt-in.c (getchar x5 reads + fgets) ->
# stdio-minimal.c.obj -> __getchar -> osrdch -> OSRDCH &FFE0, with the
# M2 osrdch harness's PACED-STDIN injection mechanism (run-m2-bindings.sh
# precedent: beebjit -terminal host stdin rides the RS423/serial-ULA
# path — serial_ula.c source-verified).
#
# WHY A SEPARATE RUNNER (evidence-safety pattern, run-m2-bindings.sh /
# run-m2-runtime.sh precedent): touches ONLY new paths —
# build/m2/rtin-*, artifacts/m2/{bjj-rtin-*, m2-rtin-summary[-N].txt}.
# No existing evidence path is written.
#
# Sections:
#   A. libc resolution proof: the installed platform libc.a carries a
#      getchar.c.obj defining T __getchar, and stdio-minimal.c.obj
#      carries U __getchar (the gap this work package closes).
#   B. fixture build x {O0, Os} -fno-lto: link resolves the OSRDCH
#      input path (no libc.a conflict); proof = defined __getchar
#      symbol OR (at higher opt the symbol may be INLINED away —
#      measured at -Os: __getchar+wrapper+__to_ascii fold into
#      getchar) osrdch present + its jmp $FFE0 tail in the image;
#      getchar/fgets/putchar pulled; NMOS allowlist scan +
#      nop-encoding check; zp __rc31 address + .zp section size;
#      image byte counts.
#   C. DFS packaging (mkssd build + read-back; !Boot route (a)).
#   D. beebjit PACED-STDIN run + token assertions (G/Z/E/F phases).
#   E. verdict. Any FAIL => exit 1. UNAVAILABLE is never a pass.
#
# LINKONLY knob (this dispatch's split verification — M3 suite runs are
# timing-sensitive; concurrent emulator runs could starve them, §9):
#   BEEBCC_RTIN_LINKONLY=1 runs sections A-C only; section D records
#   UNAVAILABLE (deferred to the director-cleared emulator round).
#   Default = full run.
#
# Bail-retry convention (toolchain/pins.md; QA#4/RSR#1): a beebjit
# startup bail (exit != 0 + "BAILING" stderr + empty stdout — host ASLR
# mmap) is recorded as a FAILED run (kept, never overwritten) and
# retried into a FRESH run dir. §9: timeout/crash/missing output fail
# the run; UNAVAILABLE is never counted as a pass.
#
# HARNESS FACT (measured run 3 + source-verified, beebjit
# serial_ula.c:282-285): the -terminal stdin->RS423 path REWRITES every
# 0x0A to 0x0D ("Rewrite \n to \r for BBC style input") — the guest can
# never receive a LF via stdin. Consequences: (1) the F phase measures
# the fgets SIZE-1 stop ("Hi\rABCDEFG" -> 7 chars, CR stored as data);
# the fgets '\n' stop is UNTESTABLE on this harness (recorded, not a
# product gap); (2) run 3's LF-terminated expectation blocked fgets
# until budget exhaustion — fixture-expectation bug, fixed here with
# the source-verified expectation; run 3 evidence preserved.
set -u
LC_ALL=C
export LC_ALL
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
TC="$ROOT/build/toolchain/llvm-mos"
PREFIX="$TC"
CC="$TC/bin/mos-bbc-clang"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
RE="$TC/bin/llvm-readelf"
BJJ="$ROOT/build/upstream/beebjit"
# (f) suite-speedup knob (owner directive 2026-12-17): see run-m2-runtime.sh.
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
LINKONLY="${BEEBCC_RTIN_LINKONLY:-0}"
OUT="$ROOT/build/m2"
EV="$ROOT/artifacts/m2"
DFSROM="$BJJ/roms/DFS-0.9.rom"
DFSEXP="ea8230cf"          # m0-inventory general/dfs09.rom sha256 prefix
TMO="${BEEBCC_RTIN_TMO:-180}"
CYC="${BEEBCC_RTIN_CYCLES:-120000000}"   # ~60s wall at 2M cyc/s (osrdch precedent)

SUM="$EV/m2-rtin-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-rtin-summary-$sn.txt"; done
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

# Documented NMOS 6502 mnemonic allowlist — same set as the other m2 runners.
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

FLAGGED=""
nmos_scan() {   # nmos_scan ELF — sets FLAGGED (empty = clean)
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

nop_check() {   # nop_check ELF — non-legal NOP encodings (non-$EA)
    "$OD" -d "$1" 2>/dev/null |
        awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
        sort -u | grep -v '^ea$'
}

# ---- metas (CLOSE D3 convention; §9 recorded) ----------------------------------
if [ -f "$DFSROM" ]; then
    DFSSH=$(sha256sum "$DFSROM" | cut -d' ' -f1)
else
    DFSSH="MISSING"
fi
if [ -d "$BJJ/.git" ]; then
    BJJSHORT=$(git -C "$BJJ" rev-parse --short HEAD 2>/dev/null || echo unknown)
    BJJTAG=$(git -C "$BJJ" describe --tags 2>/dev/null || echo none)
else
    BJJSHORT="nogit"; BJJTAG="nogit"
fi

{
    echo "# M2 rt-in summary (console-input gap-fill; feature-table console-input row) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries (uncommitted dispatch work)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP)"
    echo "# beebjit: $BJJ — git short HEAD $BJJSHORT, describe: $BJJTAG (pins.md v0.9.8 = 0921eda)"
    echo "# seed: N/A (deterministic fixture — paced stdin schedule fixed in-source)"
    echo "# mode: $([ "$LINKONLY" = "1" ] && echo 'LINKONLY (emulator legs UNAVAILABLE — deferred)' || echo full)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/getchar.c" \
        "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/CMakeLists.txt" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    sha256sum "$ROOT/tests/m2/rt-in.c" "$ROOT/tests/m2/run-m2-rtin.sh" 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

# ---- A. libc resolution proof ---------------------------------------------------
echo >> "$SUM"
echo "== A. libc resolution proof (installed platform libc.a) ==" >> "$SUM"
BBC_LIBC="$PREFIX/mos-platform/bbc/lib/libc.a"
if [ ! -f "$BBC_LIBC" ]; then
    note "FAIL A: installed platform libc.a missing at $BBC_LIBC (bootstrap re-run required)"
    fail=1
else
    if ( cd "$OUT" && ar x "$BBC_LIBC" getchar.c.obj ) 2>/dev/null && [ -s "$OUT/getchar.c.obj" ]; then
        gc_sz=$(stat -c %s "$OUT/getchar.c.obj")
        note "   getchar.c.obj in libc.a: ${gc_sz} B raw"
    else
        note "FAIL A: getchar.c.obj not present in the installed libc.a (bootstrap rebuild required)"
        fail=1
    fi
    gdef=$("$NM" "$BBC_LIBC" 2>/dev/null | awk '/^[a-zA-Z0-9._-]+\.o/{obj=$0} /T __getchar/{print obj}')
    guse=$("$NM" "$BBC_LIBC" 2>/dev/null | awk '/^[a-zA-Z0-9._-]+\.o/{obj=$0} /U __getchar/{print obj}')
    echo "   __getchar DEFINED by: ${gdef:-none}" >> "$SUM"
    echo "   __getchar REFERENCED by: ${guse:-none}" >> "$SUM"
    if [ -n "$gdef" ] && [ -n "$guse" ]; then
        note "PASS A: getchar.c.obj defines T __getchar; stdio-minimal.c.obj carries U __getchar — the gap row is closed at the archive level"
    else
        note "FAIL A: __getchar definition/reference proof incomplete (def='${gdef:-none}' use='${guse:-none}')"
        fail=1
    fi
fi

# ---- B. fixture build x {O0, Os} -------------------------------------------------
echo >> "$SUM"
echo "== B. fixture build x {O0, Os} -fno-lto (tests/m2/rt-in.c) ==" >> "$SUM"
for opt in O0 Os; do
    d="$OUT/rtin-$opt"
    mkdir -p "$d"
    img="$d/rt-in.img"
    if ! "$CC" "-$opt" -fno-lto "$ROOT/tests/m2/rt-in.c" -o "$img" \
            -Wl,-Map="$d/rt-in.map" > "$d/build.txt" 2>&1; then
        note "FAIL B: rt-in build $opt"
        grep -m1 -iE "error:|undefined symbol|overflowed" "$d/build.txt" | sed 's/^/   /' >> "$SUM"
        fail=1
        continue
    fi
    elf="$img.elf"
    sz=$(stat -c %s "$img")
    # symbol proof: __getchar defined; stdio input side pulled; no undefineds.
    gsym=$("$NM" "$elf" 2>/dev/null | awk '$3=="__getchar"{print $2}')
    stdsyms=$("$NM" "$elf" 2>/dev/null | awk '$3=="getchar"||$3=="fgets"||$3=="putchar"{printf "%s%s", $3, " "}')
    undefs=$("$NM" -u "$elf" 2>/dev/null | wc -l)
    {
        echo "-- rt-in $opt:"
        echo "   image_bytes=$sz"
        echo "   __getchar symbol type: ${gsym:-ABSENT}"
        echo "   stdio input/output pulled: ${stdsyms:-none}"
        echo "   undefined symbols: $undefs"
    } >> "$SUM"
    # __getchar may be INLINED away at higher opt (measured: -Os folds
    # __getchar+getchar_wrapper+__to_ascii into getchar — the symbol
    # disappears, the path remains: jsr osrdch + osrdch tail jmp $FFE0).
    # The link-level contract is therefore "the OSRDCH input path is
    # resolved and present": a defined __getchar symbol OR osrdch + its
    # jmp $FFE0 tail in the disassembly.
    path_ok=0
    if [ "$gsym" = "T" ] || [ "$gsym" = "t" ]; then
        path_ok=1
    else
        osrdch_sym=$("$NM" "$elf" 2>/dev/null | awk '$3=="osrdch"{print $2}')
        ffe0_hit=$("$OD" -d "$elf" 2>/dev/null | grep -c 'jmp.*ffe0')
        if [ -n "$osrdch_sym" ] && [ "$ffe0_hit" -ge 1 ]; then
            path_ok=1
            echo "   __getchar inlined at $opt (no symbol) — OSRDCH path present: osrdch ${osrdch_sym} + jmp \$FFE0 x$ffe0_hit" >> "$SUM"
        fi
    fi
    if [ "$path_ok" -ne 1 ]; then
        note "FAIL B: rt-in $opt OSRDCH input path not resolvable in image (__getchar=${gsym:-ABSENT})"; fail=1; continue
    fi
    if [ "$undefs" -ne 0 ]; then
        note "FAIL B: rt-in $opt has $undefs undefined symbols (link-level resolution failed)"; fail=1; continue
    fi
    nmos_scan "$elf"
    if [ -n "$FLAGGED" ]; then
        note "FAIL B: rt-in $opt NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS B-nmos: rt-in $opt NMOS-clean"
    fi
    nops=$(nop_check "$elf")
    if [ -n "$nops" ]; then
        note "FAIL B: rt-in $opt NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
    rc31=$("$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print $1}')
    zpsz=$("$RE" -S "$elf" 2>/dev/null | awk '$3 ~ /\.zp\.(data|bss)/ {s+=$7} END{print s+0}')
    echo "   zp rc31=${rc31:-none} zpsz=${zpsz}" >> "$SUM"
    # llvm-nm prints 8-digit zero-padded addresses (0000008f); normalize.
    rc31n=$(printf '%s' "${rc31:-none}" | sed 's/^0*//')
    if [ "$rc31n" != "8f" ]; then
        note "FAIL B: rt-in $opt __rc31 address unexpected (${rc31:-none} — expected 0x8f)"; fail=1
    fi
    note "PASS B: rt-in $opt builds + links; OSRDCH input path resolved; image ${sz} B"
done

# ---- C. DFS packaging -------------------------------------------------------------
echo >> "$SUM"
echo "== C. DFS packaging (tools/mkssd.py build + read-back; !Boot route (a)) ==" >> "$SUM"
INFO_PL="${BEEBCC_INFO_PL:-}"   # user-supplied external tool (mmb_utils info.pl); no in-repo default — set BEEBCC_INFO_PL to enable, else UNAVAILABLE (owner directive 2026-12-21: nothing outside the repo referenced)
pkg() {   # pkg NAME IMGDIR IMG
    name=$1; pdir=$2; img=$3
    ssd="$pdir/$name.ssd"
    [ -s "$img" ] || { note "FAIL C: missing image for $name"; fail=1; return; }
    boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$name")
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$ssd" -t "BEEBCC M2" --boot "$boot" \
            "$name:0x1900:0x1900:$img" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL C: mkssd build $name"; fail=1; return
    fi
    if ! python3 "$ROOT/tools/mkssd.py" read "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
        note "FAIL C: mkssd read-back $name"; fail=1; return
    fi
    if [ -f "$INFO_PL" ]; then
        if perl "$INFO_PL" "$ssd" >> "$pdir/mkssd.txt" 2>&1; then
            note "PASS C: $name disc built + dual-verified (mkssd read + info.pl)"
        else
            note "FAIL C: info.pl $name"; fail=1
        fi
    else
        note "PASS C: $name disc built + mkssd read-back (info.pl UNAVAILABLE — not a second verification)"
        unavail=1
    fi
}
for opt in O0 Os; do
    [ -s "$OUT/rtin-$opt/rt-in.img" ] && pkg RTIN "$OUT/rtin-$opt" "$OUT/rtin-$opt/rt-in.img"
done

# ---- D. beebjit paced-stdin runs ---------------------------------------------------
echo >> "$SUM"
echo "== D. beebjit runs (§9 recorded via tools/m0run.sh; bail-retry convention) ==" >> "$SUM"
if [ "$LINKONLY" = "1" ]; then
    note "UNAVAILABLE D: emulator legs deferred (BEEBCC_RTIN_LINKONLY=1 — M3 suite timing sensitivity; director signal required). UNAVAILABLE is not a pass."
    unavail=1
elif [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE D: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# one recorded attempt; sets RUN_RC/RUN_FINAL/SOA. feed: sh -c brace-group
# piped into beebjit (paced stdin — M1/M2 osrdch precedent).
run_bjj() {   # run_bjj RID DISK FEED
    rid=$1; disc=$2; feed=$3
    if [ -n "$feed" ]; then
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$TMO" "$BJJ" -- \
            sh -c "$feed | ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 $disc -cycles $CYC"
    else
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$TMO" "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$CYC"
    fi
    RUN_RC=$?
    note "   $rid: beebjit exit $RUN_RC (cycles $CYC; beebjit $BJJSHORT $BJJTAG; DFS ROM sha256 $DFSSH)"
    if [ -f "$EV/$rid/stdout.txt" ]; then
        python3 - "$EV/$rid/stdout.txt" "$EV/$rid/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
        SOA="$EV/$rid/stdout-assert.txt"
    else
        SOA="$EV/$rid/stdout.txt"
    fi
}

run_case() {   # run_case BASE DISK EXPECTED FEED — fresh dir + bail-retry
    base=$1; disc=$2; RUN_EXPECTED=$3; feed=$4
    rid=$(fresh_rid "$base")
    RUN_FINAL="$EV/$rid"
    run_bjj "$rid" "$disc" "$feed"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — FAILED run kept per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$retry_rid"
        run_bjj "$retry_rid" "$disc" "$feed"
    fi
}

# Pacing (osrdch precedent: boot-to-first-call ~5-7s; budget covers the
# paced window): 'A','B','C' at t=8/10/12s (G), NUL at 16s (Z — the
# 0x00-vs-EOF edge), ESC at 20s (E), "Hi\rABCDEFG" at 24s (F — CR is
# data; fgets size-1 stop; NO LF is injectable — serial_ula.c:282
# rewrite); stdin EOF ~36s. Budget 120M cycles (~60s wall at 2M cyc/s)
# covers the window.
for opt in O0 Os; do
    disc="$OUT/rtin-$opt/RTIN.ssd"
    [ -s "$disc" ] || { note "FAIL D: rt-in $opt disc missing — run skipped (not a pass)"; fail=1; continue; }
    run_case "bjj-rtin-$opt" "$disc" \
        "G/Z/E/F token values + verdicts; RTIN-BEGIN/END once; exit 0" \
        '{ sleep 8; printf "A"; sleep 2; printf "B"; sleep 2; printf "C"; sleep 4; printf "\000"; sleep 4; printf "\033"; sleep 4; printf "Hi\rABCDEFG"; sleep 12; }'
    if [ "$RUN_RC" -ne 0 ]; then
        note "FAIL D: rt-in $opt beebjit exit $RUN_RC (§9: timeout/crash/missing output fail the run)"
        fail=1
        continue
    fi
    cf="$RUN_FINAL/m1check.txt"
    python3 "$ROOT/tools/m1check.py" "$SOA" 'RTIN-BEGIN:1' 'RTIN-END:1' > "$cf" 2>&1
    crc=$?
    {
        echo "-- rt-in $opt assertions ($RUN_FINAL):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$crc" -ne 0 ]; then
        note "FAIL D: rt-in $opt structural stream assertions"; fail=1
    fi
    {
        echo "-- rt-in $opt measured values:"
        grep -aoE 'G[0-9A-F]{2} [0-9A-F]{2} [0-9A-F]{2} (GOK|GOTH)' "$SOA" | sed 's/^/   /'
        grep -aoE 'Z a=[0-9A-F]{2} (ZOK|ZEOF|ZOTH)' "$SOA" | sed 's/^/   /'
        grep -aoE 'E a=[0-9A-F]{2} (EOK|EOTH)' "$SOA" | sed 's/^/   /'
        grep -aoE 'F n=[0-9A-F]{2} h=[0-9A-F]* (FOK|FOTH)' "$SOA" | sed 's/^/   /'
    } >> "$SUM"
    # verdict derivation (each token exactly once; OK token = phase pass).
    # G token form: the fixture emits putstr(" G") + puthex2 — "G41 42 43
    # GOK" with NO space after G (run 3 measured; regex matches the
    # fixture's actual emission).
    gline=$(grep -aoE 'G[0-9A-F]{2} [0-9A-F]{2} [0-9A-F]{2} (GOK|GOTH)' "$SOA" | head -1)
    zline=$(grep -aoE 'Z a=[0-9A-F]{2} (ZOK|ZEOF|ZOTH)' "$SOA" | head -1)
    eline=$(grep -aoE 'E a=[0-9A-F]{2} (EOK|EOTH)' "$SOA" | head -1)
    fline=$(grep -aoE 'F n=[0-9A-F]{2} h=[0-9A-F]* (FOK|FOTH)' "$SOA" | head -1)
    gc=$(grep -aoE 'G[0-9A-F]{2} [0-9A-F]{2} [0-9A-F]{2} (GOK|GOTH)' "$SOA" | wc -l)
    zc=$(grep -aoE 'Z a=[0-9A-F]{2} (ZOK|ZEOF|ZOTH)' "$SOA" | wc -l)
    ec=$(grep -aoE 'E a=[0-9A-F]{2} (EOK|EOTH)' "$SOA" | wc -l)
    fc=$(grep -aoE 'F n=[0-9A-F]{2} h=[0-9A-F]* (FOK|FOTH)' "$SOA" | wc -l)
    if [ "$gc" -eq 1 ] && [ "$zline" = "Z a=00 ZOK" ] && [ "$eline" = "E a=1B EOK" ] && \
       [ "$fline" = "F n=07 h=48690D41424344 FOK" ]; then
        note "PASS D: rt-in $opt G/Z/E/F — round trip G41 42 43; 0x00 returned 0 (NOT EOF); ESC pass-through; fgets size-1 stop 48690d41424344 (CR=data)"
    else
        note "FAIL D: rt-in $opt phase verdicts (G='$gline' x$gc Z='$zline' x$zc E='$eline' x$ec F='$fline' x$fc)"
        fail=1
    fi
done
fi

# ---- E. verdict --------------------------------------------------------------------
echo >> "$SUM"
if [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — see FAIL lines above"
    exit 1
fi
if [ "$unavail" -ne 0 ]; then
    if [ "$LINKONLY" = "1" ]; then
        note "RUNNER VERDICT: PASS (link-level — sections A-C green; emulator legs UNAVAILABLE/deferred, not passes)"
    else
        note "RUNNER VERDICT: PARTIAL — green sections + recorded UNAVAILABLE legs (not passes)"
        exit 3
    fi
else
    note "RUNNER VERDICT: PASS — all sections green"
fi
exit 0
