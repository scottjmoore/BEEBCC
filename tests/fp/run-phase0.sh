#!/bin/sh
# BeebCC FP §13.1 Phase 0 — evidence runner (THROWAWAY measurement infra).
#
# Runs the Phase 0 evidence items that are compilable offline:
#   P1-1 libcall enumeration (probe-libcalls.c, -O0/-O2/-Os, volatile)
#   P1-2 override precedence (stub-addsf3.S -> libfp.a; -flto/-fno-lto)
#   P1-3 per-phase cost baseline (cost-*.c, feature-table delta method)
# P2-4 (ABI) and P2-5 (Mode ZP probe) are measured separately and reported
# by the implementer; P2-6 is a layout freeze (arithmetic check).
#
# Sources: tests/fp/*.c, tests/fp/stub-addsf3.S.
# Evidence output: build/fp-phase0/ (gitignored scratch).
# Precedent: tests/m0/run-probes.sh (write once, run once, interpret once).
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
PREFIX="$ROOT/build/toolchain/llvm-mos"
CC="$PREFIX/bin/mos-bbc-clang"
NM="$PREFIX/bin/llvm-nm"
RE="$PREFIX/bin/llvm-readelf"
AR="$PREFIX/bin/llvm-ar"
OD="$PREFIX/bin/llvm-objdump"
OUT="$ROOT/build/fp-phase0"
SUM="$OUT/phase0-summary.txt"
mkdir -p "$OUT"
: > "$SUM"

log() { echo "$@" | tee -a "$SUM"; }

log "# FP Phase 0 summary — $(date -u +%FT%TZ)"
log "# toolchain: $($CC --version 2>/dev/null | head -1)"

# ---------------------------------------------------------------- P1-1
log ""
log "== P1-1 libcall enumeration (volatile inputs; per-TU -fno-lto) =="
for opt in O0 O2 Os; do
    "$CC" "-$opt" -fno-lto -S "$ROOT/tests/fp/probe-libcalls.c" \
        -o "$OUT/probe-$opt.s" || { log "FAIL asm $opt"; continue; }
    "$CC" "-$opt" -fno-lto -c "$ROOT/tests/fp/probe-libcalls.c" \
        -o "$OUT/probe-$opt.o" || { log "FAIL obj $opt"; continue; }
    "$NM" --undefined-only "$OUT/probe-$opt.o" |
        awk '{print $2}' | grep -vE '^__rc|^__do_' | sort \
        > "$OUT/libcalls-$opt.txt"
    log "-- $opt: $(wc -l < "$OUT/libcalls-$opt.txt") libcalls"
    sed 's/^/   /' "$OUT/libcalls-$opt.txt" >> "$SUM"
done
if diff -q "$OUT/libcalls-O0.txt" "$OUT/libcalls-O2.txt" >/dev/null &&
   diff -q "$OUT/libcalls-O0.txt" "$OUT/libcalls-Os.txt" >/dev/null; then
    log "-- SET IDENTICAL across -O0/-O2/-Os"
else
    log "-- WARNING: libcall sets differ across -O levels:"
    diff "$OUT/libcalls-O0.txt" "$OUT/libcalls-O2.txt" >> "$SUM"
    diff "$OUT/libcalls-O0.txt" "$OUT/libcalls-Os.txt" >> "$SUM"
fi
log "-- per-function attribution (-O0):"
awk '/^p_/{fn=$0; sub(/:.*/,"",fn)}
     /jsr\t__/{match($0,/__[A-Za-z0-9]+/);
     printf "   %-10s %s\n", fn, substr($0,RSTART,RLENGTH)}' \
    "$OUT/probe-O0.s" | tee -a "$SUM"

# ---------------------------------------------------------------- P1-2
log ""
log "== P1-2 override precedence (stub libfp.a vs libcrt.a) =="
"$CC" -c "$ROOT/tests/fp/stub-addsf3.S" -o "$OUT/stub-addsf3.o" &&
    "$AR" rcs "$OUT/libfp.a" "$OUT/stub-addsf3.o" &&
    log "stub archive built: $($AR t "$OUT/libfp.a" | tr '\n' ' ')"
cat > "$OUT/probe-addsf3.c" <<'EOF'
volatile float a, b, r;
void t(void) { r = a + b; }
int main(void) { t(); return 0; }
EOF
"$CC" -O0 -fno-lto -c "$OUT/probe-addsf3.c" -o "$OUT/addsf3-noLTO.o"
"$CC" -O0 -flto   -c "$OUT/probe-addsf3.c" -o "$OUT/addsf3-LTO.o"

provider() { # $1=map -> "libfp.a" | "libcrt.a(addsf3.S.obj)" | "none"
    if grep -q "libfp\.a(stub-addsf3\.o)" "$1"; then echo "libfp.a(stub)";
    elif grep -q "libcrt\.a(addsf3\.S\.obj)" "$1"; then echo "libcrt.a(addsf3.S.obj)";
    else echo "none"; fi
}
marker() { # $1=elf $2=addr -> instruction bytes in a 6-byte window
    "$OD" -d --start-address="0x$2" --stop-address=$((0x$2 + 6)) "$1" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/{print $2, $3}' | tr '\n' ' '
}

"$CC" -O0 -fno-lto "$OUT/probe-addsf3.c" "$OUT/libfp.a" -o "$OUT/vA.img" \
    -Wl,-Map="$OUT/vA.map" >/dev/null 2>&1
log "-- A  -fno-lto + libfp.a (user position): provider=$(provider "$OUT/vA.map")"
"$CC" -O0 "$OUT/addsf3-LTO.o" "$OUT/libfp.a" -o "$OUT/vB.img" \
    -Wl,-Map="$OUT/vB.map" >/dev/null 2>&1
log "-- B  -flto + libfp.a (user position):    provider=$(provider "$OUT/vB.map")"
"$CC" -O0 -fno-lto "$OUT/probe-addsf3.c" -o "$OUT/vC.img" \
    -Wl,-Map="$OUT/vC.map" >/dev/null 2>&1
log "-- C  -fno-lto, NO stub (control):        provider=$(provider "$OUT/vC.map")"
"$CC" -O0 "$OUT/addsf3-LTO.o" "$OUT/libfp.a" -o "$OUT/vD.img" \
    -Wl,-Map="$OUT/vD.map" -Wl,-u,__addsf3 >/dev/null 2>&1
log "-- D  -flto + libfp.a + -Wl,-u:           provider=$(provider "$OUT/vD.map")"
"$CC" -O0 "$OUT/addsf3-LTO.o" -Wl,--whole-archive "$OUT/libfp.a" \
    -Wl,--no-whole-archive -o "$OUT/vE.img" -Wl,-Map="$OUT/vE.map" \
    >/dev/null 2>&1
log "-- E  -flto + --whole-archive libfp.a:    provider=$(provider "$OUT/vE.map")"
for v in A B C; do
    addr=$("$RE" -sW "$OUT/v$v.img.elf" 2>/dev/null |
           awk '$8=="__addsf3"{print $2}')
    [ -n "$addr" ] && log "   v$v __addsf3 bytes @ &${addr}: $(marker "$OUT/v$v.img.elf" "$addr")"
done
log "   (stub marker = a9 5a a2 a5 60; libcrt addsf3 = 706 B section)"

# ---------------------------------------------------------------- P1-3
log ""
log "== P1-3 per-phase cost baseline (feature-table delta method) =="
imgsize() { stat -c %s "$1"; }
for opt in O0 Os; do
    fno=""; [ "$opt" = "O0" ] && fno="-fno-lto"
    "$CC" "-$opt" $fno "$ROOT/tests/fp/cost-bare.c" -o "$OUT/cost-bare-$opt.img" \
        >/dev/null 2>&1
    bare=$(imgsize "$OUT/cost-bare-$opt.img")
    log "-- level $opt${fno:+ $fno} bare=$bare B"
    for p in p1-arith p1-cmp p1-conv p2-arith p2-cmp p2-conv p2-xconv \
             di-shared xcheck-dbl xcheck-di; do
        "$CC" "-$opt" $fno "$ROOT/tests/fp/cost-$p.c" \
            -o "$OUT/cost-$p-$opt.img" -Wl,-Map="$OUT/cost-$p-$opt.map" \
            >/dev/null 2>&1 || {
            log "   $p: LINK FAIL"; continue; }
        sz=$(imgsize "$OUT/cost-$p-$opt.img")
        log "   $p: img=$sz delta=$((sz - bare))"
    done
done
log "-- cross-checks: xcheck-dbl O0 delta vs 13423 B baseline; xcheck-di O0 delta vs 2888 B"

# per-helper in-image cost (linked-map section sizes).
# NOTE: libcrt.a C members are BITCODE (LTO IR) — extracted members go
# through the LTO pipeline even with -fno-lto and are attributed to the
# <img>.lto.o intermediate in the map; asm members (.S.obj) are plain ELF
# and attributed directly. Both forms are parsed here.
log ""
log "== per-helper in-image cost (map section sizes, per phase probe) =="
for opt in O0 Os; do
    fno=""; [ "$opt" = "O0" ] && fno="-fno-lto"
    log "-- level $opt"
    for p in p1-arith p1-cmp p1-conv p2-arith p2-cmp p2-conv p2-xconv \
             di-shared; do
        map="$OUT/cost-$p-$opt.map"
        [ -f "$map" ] || continue
        tot=0; list=""
        # Map has two attribution forms:
        #  asm members:   "<addr> <addr> <size> 1 <path>.obj):(.text)"
        #                 followed by a bare symbol line "<addr> <addr> 0 1 __sym"
        #  bitcode (C) members: "<addr> <addr> <size> 1 <img>.lto.o:(.text.__sym)"
        awk '
          /^[[:space:]]*[0-9a-f]+[[:space:]]+[0-9a-f]+[[:space:]]+[0-9a-f]+[[:space:]]+1[[:space:]]/ {
            f = $5
            if (f ~ /\.text\.__/) {
              if (match(f, /\.text\.__[A-Za-z0-9_]+/)) {
                sym = substr(f, RSTART + 7, RLENGTH - 7)
                if (sym ~ FPFP) print sym, $3
              }
              pending = 0; next
            }
            if (f ~ /\.obj\):/) { pending = $3; next }
            if (f ~ /^__[A-Za-z0-9_]+$/) {
              if (pending != 0 && f ~ FPFP) print f, pending
              pending = 0
            }
          }
          BEGIN { FPFP = "__(add|sub|mul|div)(sf|df)3|__(eq|ne|lt|le|gt|ge|unord|cmp)(sf|df)2|__float|__fix|__extendsfdf2|__truncdfsf2|__neg(sf|df)2|__fe_" }
        ' "$map" > "$OUT/.sect.txt"
        while read -r sym sz; do
            d=$((16#$sz)); tot=$((tot + d)); list="$list $sym=$d"
        done < "$OUT/.sect.txt"
        log "   $p: total=$tot$list"
    done
done

log ""
log "== DONE — evidence in $OUT =="
