#!/bin/sh
# tests/host/harness.sh — BeebCC host-oracle harness LIBRARY (sourced, not run).
#
# Permanent home of the runtime-core host-harness pattern (M3 design
# decision 5): compile target fixtures with HOST gcc, run them on the
# host, compare against independent expected values — catching fixture
# bugs BEFORE the target run. This discipline caught 6 fixture bugs in
# runtime-core (M2 log, 2026-12-16/17) before any beebjit run.
#
# Two case kinds:
#   ho_case_text  NAME SRC EXPECTED [CCFLAGS...]
#       Compile a standalone fixture, run it, diff stdout against the
#       expected KEY=VALUE table. For host-independent arithmetic.
#   ho_case_bytes NAME STUB FIXTURE EXPECTED [CCFLAGS...]
#       Compile STUB (console stubbed via fputc, fixture #included —
#       the runtime-core pattern), run it, cmp stdout BYTES against the
#       expected byte file. For fixtures that emit via oswrch.
#       Optional CCFLAGS (M3-2): extra include paths etc. (e.g.
#       -I targets/platform/bbc/include for <bbc/mos.h>). Backward
#       compatible: 4-arg calls behave exactly as before.
#
# VALID oracle subset (host-independent; from tests/m2/host-oracle.c):
#   fixed-width arithmetic, C99 div/rem rules, shift values, conversion
#   round-trips, hand-computed sums/offsets, enum sizes under
#   -fshort-enums (host gcc calibrated to the mos target — see
#   fixtures/enum-ladder.c), gcc __attribute__((packed)) as an
#   independent implementation of the align-1 rule.
# INVALID on host (recorded, never asserted here):
#   sizeof(int/long/size_t/void*) — host is LP64, target is 16-bit int/
#   ptr/size_t; plain-char signedness — host signed, target unsigned;
#   NATIVE struct/union/bitfield alignment — host aligns, target is
#   packed (align 1, ABI §5 [M]).
#
# Env: HOST_CC (default gcc), HOST_CCFLAGS (default "-O0 -Wall -Wextra"),
#      HO_LOG (log file; runner sets), HO_PASS/HO_FAIL (counters).
set -u

HO_CC=${HOST_CC:-gcc}
HO_CCFLAGS=${HOST_CCFLAGS:--O0 -Wall -Wextra}
HO_LOG=${HO_LOG:-/dev/stdout}
HO_WORK=${HO_WORK:-.}
HO_PASS=0
HO_FAIL=0

ho_note() { printf '%s\n' "$*" >> "$HO_LOG"; }

# ho_case_text NAME SRC EXPECTED [CCFLAGS...]
ho_case_text() {
    hc_name=$1; hc_src=$2; hc_expected=$3; shift 3
    hc_bin="$HO_WORK/$hc_name.bin"
    hc_out="$HO_WORK/$hc_name.out"
    if ! "$HO_CC" $HO_CCFLAGS "$@" -o "$hc_bin" "$hc_src" >> "$HO_LOG" 2>&1; then
        ho_note "HOST-CASE $hc_name: FAIL (host compile)"
        HO_FAIL=$((HO_FAIL + 1))
        return 1
    fi
    if ! "$hc_bin" > "$hc_out" 2>&1; then
        ho_note "HOST-CASE $hc_name: FAIL (fixture exit nonzero)"
        HO_FAIL=$((HO_FAIL + 1))
        return 1
    fi
    if diff -u "$hc_expected" "$hc_out" >> "$HO_LOG" 2>&1; then
        ho_note "HOST-CASE $hc_name: PASS"
        HO_PASS=$((HO_PASS + 1))
        return 0
    fi
    ho_note "HOST-CASE $hc_name: FAIL (output differs from expected — diff above)"
    HO_FAIL=$((HO_FAIL + 1))
    return 1
}

# ho_case_bytes NAME STUB FIXTURE EXPECTED
ho_case_bytes() {
    hb_name=$1; hb_stub=$2; hb_fixture=$3; hb_expected=$4; shift 4
    hb_dir=$(CDPATH= cd -- "$(dirname -- "$hb_fixture")" && pwd) || return 1
    hb_bin="$HO_WORK/$hb_name.bin"
    hb_out="$HO_WORK/$hb_name.out"
    if ! "$HO_CC" $HO_CCFLAGS -I "$hb_dir" "$@" -o "$hb_bin" "$hb_stub" >> "$HO_LOG" 2>&1; then
        ho_note "HOST-CASE $hb_name: FAIL (host compile of stub+fixture)"
        HO_FAIL=$((HO_FAIL + 1))
        return 1
    fi
    if ! "$hb_bin" > "$hb_out" 2>&1; then
        ho_note "HOST-CASE $hb_name: FAIL (fixture exit nonzero)"
        HO_FAIL=$((HO_FAIL + 1))
        return 1
    fi
    if cmp -s "$hb_expected" "$hb_out"; then
        ho_note "HOST-CASE $hb_name: PASS (byte-exact)"
        HO_PASS=$((HO_PASS + 1))
        return 0
    fi
    ho_note "HOST-CASE $hb_name: FAIL (bytes differ from expected)"
    HO_FAIL=$((HO_FAIL + 1))
    return 1
}