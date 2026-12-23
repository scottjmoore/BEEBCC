#!/bin/sh
# tools/release-gate.sh — the release-gate body (make release-check /
# make release-check-build). Three-state leg aggregation via tools/mkgate.sh
# (audit 1.0.4 finding 4): leg rc 0 OK / rc 3 PARTIAL / other FAIL;
# aggregate FAIL > PARTIAL > PASS.
#
# Usage: sh tools/release-gate.sh [--build-only] [--target T] [--mode M]
#                                 [--opt O] [--version V]
#   --build-only   BUILD-ONLY subset (version+bootstrap+manifest; NO
#                  execution legs) — unmistakably NOT the full gate.
# Exit (authoritative contract): 0 PASS / 3 PARTIAL / 1 FAIL.
# Note: `make` masks a failing recipe as rc 2 (make convention, prints
# "Error N" with the inner N); run this script directly for the true rc.
set -u

BUILD_ONLY=0
TARGET=model-b; MODE=7; OPT=-Os
V=''
while [ $# -gt 0 ]; do
	case $1 in
	--build-only) BUILD_ONLY=1; shift ;;
	--target)   [ $# -ge 2 ] || { echo "release-gate: $1 needs a value" >&2; exit 2; }; TARGET=$2; shift 2 ;;
	--mode)     [ $# -ge 2 ] || { echo "release-gate: $1 needs a value" >&2; exit 2; }; MODE=$2; shift 2 ;;
	--opt)      [ $# -ge 2 ] || { echo "release-gate: $1 needs a value" >&2; exit 2; }; OPT=$2; shift 2 ;;
	--version)  [ $# -ge 2 ] || { echo "release-gate: $1 needs a value" >&2; exit 2; }; V=$2; shift 2 ;;
	*) echo "release-gate: unknown argument $1" >&2; exit 2 ;;
	esac
done
# default V = the build-side VERSION mirror in the Makefile (the leg
# cross-checks it against driver/beebcc.py --version).
V=${V:-$(sed -n 's/^VERSION *= *//p' Makefile | head -1)}

. ./tools/mkgate.sh

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
if [ "$BUILD_ONLY" = 1 ]; then
	RC=build/release-check-build-$STAMP
	echo "release-check-build: BUILD-ONLY (version+bootstrap+manifest; NO execution legs — NOT the release gate) -> $RC"
else
	RC=build/release-check-$STAMP
	echo "release-check: $RC — offline gate (PLAN §12; §3:78 explicit-unavailable doctrine)"
fi
mkdir -p "$RC" || exit 1

gate_leg "$RC" version sh -c "python3 driver/beebcc.py --version | grep -q \"beebcc $V \""
if [ "$BUILD_ONLY" = 0 ]; then
	gate_leg "$RC" doctor sh tools/doctor.sh
fi
gate_leg "$RC" bootstrap sh toolchain/bootstrap.sh
if [ "$BUILD_ONLY" = 0 ]; then
	gate_leg "$RC" smoke env T="$TARGET" M="$MODE" O="$OPT" sh tools/smoke.sh
fi
gate_leg "$RC" manifest sh -c "python3 tools/mkrelease.py --out build/release-manifest.txt && python3 tools/mkrelease.py --check build/release-manifest.txt"

if [ "$BUILD_ONLY" = 1 ]; then
	echo "BUILD-CHECK VERDICT: $GATE_VERDICT (build-only; the full gate is make release-check)"
else
	echo "RELEASE-CHECK VERDICT: $GATE_VERDICT"
fi
case $GATE_VERDICT in
PASS) exit 0 ;;
PARTIAL) exit 3 ;;
*) exit 1 ;;
esac