#!/bin/sh
# BeebCC FP §13.1 Phase 1 — P2 double-runtime evidence runner.
#
#   I.   per-member size table (llvm-size text): P2 double members
#        (fp-adddf3/fp-subdf3/fp-muldf3/fp-divdf3/fp-comparedf2/fp-dconv/
#        fp-drt) + P1 float members; float+double TOTAL vs the 5,120 B
#        initial target (declared-delta note when over; libcrt same-set
#        baseline 31,641 B per 0013: arith 20,447 / cmp 2,177 / conv 6,769
#        / xconv 2,248)
#   II.  probe image delta vs the bare skeleton baseline (cost-bare.c
#        pattern; -O0 -fno-lto, libfp.a on both sides — bare extracts none)
#        using the cost-p2-{arith,cmp,conv,xconv}.c probes
#   III. dead-strip: double-only add probe map shows fp-adddf3.o + shared
#        helpers (fp-drt.o, fp-rt.o scratch) ONLY — no sub/mul/div/cmp/conv
#        double members and no P1 float members extracted
#   IV.  override precedence vA (-fno-lto) / vB (-flto): provider = libfp.a
#        (0013 §1; run-phase0.sh provider() pattern)
#   V.   check-scratch-layout.py re-run (frozen 48 B layout, exit 0)
#   VI.  NMOS 6502 allowlist scan of the FP image (m2 NMOS_WHL set)
#
# Sources: lib/src/fp/*.S, tools/build-libfp.sh, tests/fp/cost-bare.c,
#          tests/fp/cost-p2-*.c.
# Evidence output: build/fp-p2/p2run/ (gitignored scratch).
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
PREFIX="$ROOT/build/toolchain/llvm-mos"
CC="$PREFIX/bin/mos-bbc-clang"
OD="$PREFIX/bin/llvm-objdump"
SZ="$PREFIX/bin/llvm-size"
OUT="$ROOT/build/fp-p2/p2run"
LIBFP="$ROOT/build/fp/libfp.a"
SUM="$OUT/summary.txt"
mkdir -p "$OUT"
: > "$SUM"
FAIL=0

log() { echo "$@" | tee -a "$SUM"; }
chk() { # chk STATUS DESCRIPTION — STATUS 0/1
    if [ "$1" = 0 ]; then log "PASS: $2"; else log "FAIL: $2"; FAIL=1; fi
}

log "# FP Phase 1 (P2 double runtime) summary — $(date -u +%FT%TZ)"

# ---- build libfp.a ----
if ! sh "$ROOT/tools/build-libfp.sh" >> "$SUM" 2>&1; then
    log "FAIL: tools/build-libfp.sh"; exit 1
fi
[ -f "$LIBFP" ] && chk 0 "libfp.a built" || { log "FAIL: libfp.a missing"; exit 1; }

# ---- I. per-member size table ----
log ""
log "== I. per-member sizes (llvm-size text; float+double total target"
log "   5,120 B — PLAN 'initial target', declared-delta rule when over) =="
total=0
p1total=0
printf '%-22s %8s %10s\n' MEMBER BYTES SET | tee -a "$SUM"
for o in "$ROOT"/build/fp/obj/*.o; do
    m=$(basename "$o" .o)
    t=$("$SZ" "$o" | awk 'NR==2{print $1}')
    case "$m" in
        fp-rt|fp-addsf3|fp-subsf3|fp-mulsf3|fp-divsf3|fp-comparesf2|fp-conv)
            set=P1 ;;
        fp-adddf3|fp-subdf3|fp-muldf3|fp-divdf3|fp-comparedf2|fp-dconv|fp-drt)
            set=P2 ;;
        *) set="?" ;;
    esac
    printf '%-22s %8s %10s\n' "$m" "$t" "$set" | tee -a "$SUM"
    total=$((total + t))
    case "$set" in P1) p1total=$((p1total + t)) ;; esac
done
printf '%-22s %8s %10s\n' TOTAL "$total" 5120 | tee -a "$SUM"
log "# P1 float subtotal: $p1total B (regression guard: was 3,871 at P1 close)"
if [ "$total" -gt 5120 ]; then
    log "# delta vs 5,120: +$((total - 5120)) B (DECLARED; libcrt same-set baseline"
    log "# 31,641 B per 0013 — this runtime is $(( (31641 - total) * 100 / 31641 ))% smaller)"
else
    log "# delta vs 5,120: $((total - 5120)) B (within initial target)"
fi

# ---- II. probe image deltas ----
log ""
log "== II. probe image delta vs bare skeleton (O0 -fno-lto) =="
"$CC" -O0 -fno-lto "$ROOT/tests/fp/cost-bare.c" "$LIBFP" -o "$OUT/bare.img" \
    >/dev/null 2>&1
bare=$(stat -c %s "$OUT/bare.img")
log "  bare=$bare B"
printf '%-14s %-34s %8s\n' PROBE LIBCALLS DELTA | tee -a "$SUM"
for p in arith cmp conv xconv; do
    "$CC" -O0 -fno-lto "$ROOT/tests/fp/cost-p2-$p.c" "$LIBFP" \
        -o "$OUT/probe-$p.img" >/dev/null 2>&1 ||
        { log "FAIL: probe $p link"; FAIL=1; continue; }
    d=$(( $(stat -c %s "$OUT/probe-$p.img") - bare ))
    case "$p" in
        arith) lc="__adddf3 __subdf3 __muldf3 __divdf3" ;;
        cmp)   lc="__eqdf2 __nedf2 __ltdf2 __ledf2 __gtdf2 __gedf2" ;;
        conv)  lc="__fixdfsi __fixunsdfsi __fixdfdi __fixunsdfdi" ;;
        xconv) lc="__extendsfdf2 __truncdfsf2" ;;
    esac
    printf '%-14s %-34s %8s\n' "$p" "$lc" "$d" | tee -a "$SUM"
done

# ---- III. dead-strip ----
# The linked .img is a raw image (not ELF), so member extraction is read
# from the link map: the double-only add probe must place ONLY
# fp-adddf3.o + shared helpers (fp-drt.o double runtime, fp-rt.o scratch)
# from libfp.a — no other double members, no P1 float members.
log ""
log "== III. dead-strip: double-only add map members =="
cat > "$OUT/addonly.c" <<EOF
volatile double a, b, rf;
int main(void) { rf = a + b; return 0; }
EOF
"$CC" -O0 -fno-lto "$OUT/addonly.c" "$LIBFP" -o "$OUT/probe-addonly.img" \
    -Wl,-Map="$OUT/map-addonly.map" >/dev/null 2>&1 ||
    { log "FAIL: addonly map link"; FAIL=1; }
grep -o 'libfp\.a([a-z0-9-]*\.o)' "$OUT/map-addonly.map" 2>/dev/null |
    sort -u > "$OUT/members-addonly.txt"
log "  extracted: $(tr '\n' ' ' < "$OUT/members-addonly.txt")"
strip_bad=0
for need in fp-adddf3 fp-drt fp-rt; do
    grep -q "libfp\.a($need\.o)" "$OUT/members-addonly.txt" ||
        { log "  missing: $need.o"; strip_bad=1; }
done
for leak in fp-subdf3 fp-muldf3 fp-divdf3 fp-comparedf2 fp-dconv \
            fp-addsf3 fp-subsf3 fp-mulsf3 fp-divsf3 fp-comparesf2 fp-conv; do
    grep -q "libfp\.a($leak\.o)" "$OUT/members-addonly.txt" &&
        { log "  leaked: $leak.o"; strip_bad=1; }
done
chk $strip_bad "add-only probe extracts fp-adddf3.o + shared helpers only"

# ---- IV. precedence vA/vB ----
log ""
log "== IV. override precedence (0013 §1: libfp.a at user position wins) =="
provider() { # $1=map -> provider string
    if grep -q "libfp\.a(fp-adddf3\.o)" "$1"; then echo "libfp.a(fp-adddf3.o)";
    elif grep -q "libcrt\.a(adddf3" "$1"; then echo "libcrt.a(adddf3*)";
    else echo "none"; fi
}
"$CC" -O0 -fno-lto "$OUT/addonly.c" "$LIBFP" -o "$OUT/vA.img" \
    -Wl,-Map="$OUT/vA.map" >/dev/null 2>&1
pa=$(provider "$OUT/vA.map")
chk $([ "$pa" = "libfp.a(fp-adddf3.o)" ] && echo 0 || echo 1) \
    "vA -fno-lto provider = $pa"
"$CC" -O0 "$OUT/addonly.c" "$LIBFP" -o "$OUT/vB.img" \
    -Wl,-Map="$OUT/vB.map" >/dev/null 2>&1
pb=$(provider "$OUT/vB.map")
chk $([ "$pb" = "libfp.a(fp-adddf3.o)" ] && echo 0 || echo 1) \
    "vB -flto (platform default) provider = $pb"

# ---- V. scratch layout freeze ----
log ""
log "== V. check-scratch-layout.py (frozen 48 B) =="
if python3 "$ROOT/tests/fp/check-scratch-layout.py" >> "$SUM" 2>&1; then
    chk 0 "scratch layout contract holds"
else
    chk 1 "scratch layout contract"
fi

# ---- VI. NMOS allowlist ----
# Scan the ELF members of libfp.a (stronger than one image: covers every
# routine, extracted or not). The raw .img is not disassemblable.
log ""
log "== VI. NMOS 6502 allowlist scan (all libfp.a members) =="
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "
: > "$OUT/mnemonics.txt"
for o in "$ROOT"/build/fp/obj/*.o; do
    "$OD" -d --no-show-raw-insn "$o" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' >> "$OUT/mnemonics.txt"
done
sort -u -o "$OUT/mnemonics.txt" "$OUT/mnemonics.txt"
FLAGGED=""
while read -r m; do
    [ -z "$m" ] && continue
    case "$NMOS_WHL" in
        *" $m "*) ;;
        *) FLAGGED="$FLAGGED $m" ;;
    esac
done < "$OUT/mnemonics.txt"
if [ -z "$FLAGGED" ]; then
    chk 0 "NMOS-legal only ($(wc -l < "$OUT/mnemonics.txt") distinct mnemonics)"
else
    chk 1 "NMOS-legal only (flagged:$FLAGGED)"
fi

log ""
log "== RESULT: $([ $FAIL = 0 ] && echo ALL PASS || echo FAILURES PRESENT) =="
exit $FAIL
