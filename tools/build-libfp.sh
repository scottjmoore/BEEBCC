#!/bin/sh
# Build libfp.a — BeebCC FP §13.1 soft-float runtime (P1 float-core +
# P2 double/conversions). One archive member per lib/src/fp/*.S (P1 + P2
# libcalls + shared helpers); the driver appends build/fp/libfp.a at the user link position
# when present (archive precedence over libcrt/libc — 0013 §1, verified
# Phase 0 under -flto and -fno-lto). No FP symbols referenced -> nothing
# extracted -> non-FP images stay byte-identical.
# Usage: sh tools/build-libfp.sh   (repo root; pinned toolchain required)
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
AR="$TC/bin/llvm-ar"
OUT="$ROOT/build/fp"
OBJ="$OUT/obj"
if [ ! -x "$CC" ]; then
    echo "build-libfp: pinned clang not found at $CC — run bootstrap" >&2
    exit 1
fi
mkdir -p "$OBJ"
rm -f "$OBJ"/*.o "$OUT/libfp.a"
n=0
for src in "$ROOT"/lib/src/fp/*.S; do
    name=$(basename "$src" .S)
    "$CC" -c -fno-lto "$src" -o "$OBJ/$name.o"
    n=$((n + 1))
done
"$AR" rcs "$OUT/libfp.a" "$OBJ"/*.o
echo "build-libfp: $OUT/libfp.a ($n members, $(wc -c < "$OUT/libfp.a") bytes)"