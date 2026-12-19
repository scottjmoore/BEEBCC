#!/bin/sh
# BeebCC FP §13.1 Phase 1 — P1 float-core evidence runner.
#
#   I.   per-member size table (llvm-size text) vs per-routine ceilings +
#        total vs the 2,048 B initial target (declared-delta note: PLAN
#        "initial target, Phase 0-calibrated"; owner-calibrated 2026-12-19)
#   II.  per-libcall image delta vs the bare skeleton baseline (cost-bare.c
#        pattern; -O0 -fno-lto, libfp.a on both sides — bare extracts none)
#   III. dead-strip: add-only probe image nm shows ONLY __addsf3 + shared
#        fp-rt helpers (no mul/div/cmp/conv members extracted)
#   IV.  override precedence vA (-fno-lto) / vB (-flto): provider = libfp.a
#        (0013 §1; run-phase0.sh provider() pattern)
#   V.   check-scratch-layout.py re-run (frozen 37 B layout, exit 0)
#   VI.  NMOS 6502 allowlist scan of the FP image (m2 NMOS_WHL set)
#
# Sources: lib/src/fp/*.S, tools/build-libfp.sh, tests/fp/cost-bare.c.
# Evidence output: build/fp-p1/ (gitignored scratch).
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
PREFIX="$ROOT/build/toolchain/llvm-mos"
CC="$PREFIX/bin/mos-bbc-clang"
NM="$PREFIX/bin/llvm-nm"
AR="$PREFIX/bin/llvm-ar"
OD="$PREFIX/bin/llvm-objdump"
SZ="$PREFIX/bin/llvm-size"
OUT="$ROOT/build/fp-p1"
LIBFP="$ROOT/build/fp/libfp.a"
SUM="$OUT/summary.txt"
mkdir -p "$OUT/probes"
: > "$SUM"
FAIL=0

log() { echo "$@" | tee -a "$SUM"; }
chk() { # chk STATUS DESCRIPTION — STATUS 0/1
    if [ "$1" = 0 ]; then log "PASS: $2"; else log "FAIL: $2"; FAIL=1; fi
}

log "# FP Phase 1 (P1 float core) summary — $(date -u +%FT%TZ)"

# ---- build libfp.a ----
if ! sh "$ROOT/tools/build-libfp.sh" >> "$SUM" 2>&1; then
    log "FAIL: tools/build-libfp.sh"; exit 1
fi
[ -f "$LIBFP" ] && chk 0 "libfp.a built" || { log "FAIL: libfp.a missing"; exit 1; }

# ---- I. per-member size table ----
log ""
log "== I. per-member sizes (llvm-size text; ceilings: add/sub 256, mul 384,"
log "   div 512, cmp 96, conv 160; total target 2,048 — PLAN 'initial target,"
log "   Phase 0-calibrated', owner-accepted declared delta 2026-12-19) =="
total=0
printf '%-22s %8s %10s\n' MEMBER BYTES CEILING | tee -a "$SUM"
for o in "$ROOT"/build/fp/obj/*.o; do
    m=$(basename "$o" .o)
    t=$("$SZ" "$o" | awk 'NR==2{print $1}')
    case "$m" in
        fp-rt)        ceil="shared" ;;
        fp-addsf3)    ceil=256 ;;
        fp-subsf3)    ceil=256 ;;
        fp-mulsf3)    ceil=384 ;;
        fp-divsf3)    ceil=512 ;;
        fp-comparesf2) ceil="96x6 merged" ;;
        fp-conv)      ceil="160x4 merged" ;;
        *)            ceil="?" ;;
    esac
    printf '%-22s %8s %10s\n' "$m" "$t" "$ceil" | tee -a "$SUM"
    total=$((total + t))
done
printf '%-22s %8s %10s\n' TOTAL "$total" 2048 | tee -a "$SUM"
log "# delta vs 2,048: +$((total - 2048)) B (declared; libcrt same-set baseline 5,239 B"
log "#  per Phase 0 — this runtime is $(( (5239 - total) * 100 / 5239 ))% smaller)"

# ---- probes ----
mkprobe() { # mkprobe NAME BODY — sink via volatile float store (no == on
            # floats: -O0 would emit __eqsf2 and pollute the probe)
    cat > "$OUT/probes/$1.c" <<EOF
#include <stdint.h>
volatile float a, b;
volatile float rf;
volatile int i;
volatile unsigned u;
int main(void) {
    $2
    return 0;
}
EOF
}
mkprobe add  'rf = a + b;'
mkprobe sub  'rf = a - b;'
mkprobe mul  'rf = a * b;'
mkprobe div  'rf = a / b;'
mkprobe eq   'if (a == b) rf = a; else rf = b;'
mkprobe ne   'if (a != b) rf = a; else rf = b;'
mkprobe lt   'if (a < b) rf = a; else rf = b;'
mkprobe le   'if (a <= b) rf = a; else rf = b;'
mkprobe gt   'if (a > b) rf = a; else rf = b;'
mkprobe ge   'if (a >= b) rf = a; else rf = b;'
mkprobe floats 'rf = (float)i;'
mkprobe funs   'rf = (float)u;'
mkprobe fixes  'rf = (int)a;'
mkprobe funss  'rf = (unsigned)a;'

# bare baseline (same flags, libfp.a present — extracts nothing)
"$CC" -O0 -fno-lto "$ROOT/tests/fp/cost-bare.c" "$LIBFP" -o "$OUT/bare.img" \
    >/dev/null 2>&1
bare=$(stat -c %s "$OUT/bare.img")

log ""
log "== II. per-libcall image delta vs bare skeleton (O0 -fno-lto; bare=$bare B) =="
printf '%-10s %-12s %8s\n' PROBE LIBCALL DELTA | tee -a "$SUM"
for p in add sub mul div eq ne lt le gt ge floats funs fixes funss; do
    "$CC" -O0 -fno-lto "$OUT/probes/$p.c" "$LIBFP" -o "$OUT/probe-$p.img" \
        >/dev/null 2>&1 || { log "FAIL: probe $p link"; FAIL=1; continue; }
    d=$(( $(stat -c %s "$OUT/probe-$p.img") - bare ))
    case "$p" in
        add) lc=__addsf3 ;;   sub) lc=__subsf3 ;;
        mul) lc=__mulsf3 ;;   div) lc=__divsf3 ;;
        eq)  lc=__eqsf2 ;;    ne)  lc=__nesf2 ;;
        lt)  lc=__ltsf2 ;;    le)  lc=__lesf2 ;;
        gt)  lc=__gtsf2 ;;    ge)  lc=__gesf2 ;;
        floats) lc=__floatsisf ;; funs) lc=__floatunsisf ;;
        fixes)  lc=__fixsfsi ;;   funss) lc=__fixunssfsi ;;
    esac
    printf '%-10s %-12s %8s\n' "$p" "$lc" "$d" | tee -a "$SUM"
done

# ---- III. dead-strip ----
# The linked .img is a raw image (not ELF), so member extraction is read
# from the link map: the add-only probe must place ONLY fp-addsf3.o +
# fp-rt.o (shared helpers) from libfp.a — no mul/div/cmp/conv/sub members.
log ""
log "== III. dead-strip: add-only map members (fp-addsf3.o + fp-rt.o only) =="
"$CC" -O0 -fno-lto "$OUT/probes/add.c" "$LIBFP" -o "$OUT/probe-add.img" \
    -Wl,-Map="$OUT/map-add.map" >/dev/null 2>&1 || { log "FAIL: add map link"; FAIL=1; }
grep -o 'libfp\.a([a-z0-9-]*\.o)' "$OUT/map-add.map" 2>/dev/null |
    sort -u > "$OUT/members-add.txt"
log "  extracted: $(tr '\n' ' ' < "$OUT/members-add.txt")"
strip_bad=0
grep -q 'libfp\.a(fp-addsf3\.o)' "$OUT/members-add.txt" ||
    { log "  missing: fp-addsf3.o"; strip_bad=1; }
grep -q 'libfp\.a(fp-rt\.o)' "$OUT/members-add.txt" ||
    { log "  missing: fp-rt.o"; strip_bad=1; }
for m in fp-mulsf3 fp-divsf3 fp-comparesf2 fp-conv fp-subsf3; do
    grep -q "libfp\.a($m\.o)" "$OUT/members-add.txt" &&
        { log "  leaked: $m.o"; strip_bad=1; }
done
chk $strip_bad "add-only probe extracts fp-addsf3.o + fp-rt.o only"

# ---- IV. precedence vA/vB ----
log ""
log "== IV. override precedence (0013 §1: libfp.a at user position wins) =="
provider() { # $1=map -> provider string
    if grep -q "libfp\.a(fp-addsf3\.o)" "$1"; then echo "libfp.a(fp-addsf3.o)";
    elif grep -q "libcrt\.a(addsf3\.S\.obj)" "$1"; then echo "libcrt.a(addsf3.S.obj)";
    else echo "none"; fi
}
"$CC" -O0 -fno-lto "$OUT/probes/add.c" "$LIBFP" -o "$OUT/vA.img" \
    -Wl,-Map="$OUT/vA.map" >/dev/null 2>&1
pa=$(provider "$OUT/vA.map")
chk $([ "$pa" = "libfp.a(fp-addsf3.o)" ] && echo 0 || echo 1) \
    "vA -fno-lto provider = $pa"
"$CC" -O0 "$OUT/probes/add.c" "$LIBFP" -o "$OUT/vB.img" \
    -Wl,-Map="$OUT/vB.map" >/dev/null 2>&1
pb=$(provider "$OUT/vB.map")
chk $([ "$pb" = "libfp.a(fp-addsf3.o)" ] && echo 0 || echo 1) \
    "vB -flto (platform default) provider = $pb"

# ---- V. scratch layout freeze ----
log ""
log "== V. check-scratch-layout.py (frozen 37 B) =="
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