#!/bin/sh
# tests/m8/test-release-gate.sh — BEEBCC-Audit-1.0.4 finding 4: release-gate
# verdict propagation + exit codes. Two levels:
#
#   A. UNIT — tools/mkgate.sh gate_leg three-state aggregation with all
#      five audit paths simulated (success / unavailable / failed /
#      missing / timeout) plus precedence ordering. Verdict + rc asserted.
#   B. E2E — the real gate in the states this machine can produce. Two
#      exit-code surfaces are asserted (audit: "distinct exit code such
#      as 3"; make masks any failing recipe as rc 2 and prints "Error N"):
#        - direct script invocation (tools/release-gate.sh / tools/smoke.sh)
#          -> true rc 0 PASS / 3 PARTIAL / 1 FAIL;
#        - make wrapper -> rc 0 on PASS; rc 2 + "Error N" + VERDICT line
#          otherwise (N = inner code).
#
# Usage: sh tests/m8/test-release-gate.sh [--unit-only]
# Exit: 0 = all executed cases passed; 1 = at least one failure.
# Skips (e.g. no beebjit for an E2E case) are reported, never counted
# as passes (§9).
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$ROOT" || exit 1
UNIT_ONLY=0
[ "${1:-}" = "--unit-only" ] && UNIT_ONLY=1

TMP=$(mktemp -d) || exit 1
BJJ=build/upstream/beebjit
BJJ_HIDDEN=build/upstream/.beebjit-hidden-audit4
hide_bjj() {
	if [ -d "$BJJ_HIDDEN" ]; then
		echo "test-release-gate: $BJJ_HIDDEN already exists — refusing to hide $BJJ" >&2
		exit 1
	fi
	if [ ! -d "$BJJ" ]; then
		echo "test-release-gate: $BJJ not present — nothing to hide" >&2
		exit 1
	fi
	mv -- "$BJJ" "$BJJ_HIDDEN"
}
restore_bjj() {
	if [ -d "$BJJ_HIDDEN" ]; then mv -- "$BJJ_HIDDEN" "$BJJ"; fi
}
trap 'restore_bjj; rm -rf "$TMP"' EXIT

FAILS=0
note() { echo "$@"; }

# ---------------------------------------------------------------- A. unit
. ./tools/mkgate.sh

unit() { # unit DESC EXPECTED_VERDICT CMD [ARGS...]
	desc=$1; want=$2; shift 2
	GATE_VERDICT=PASS
	gate_leg "$TMP" unit "$@" > "$TMP/unit.out" 2>&1
	got=$GATE_VERDICT
	line=$(sed -n 's/^  leg unit //p' "$TMP/unit.out")
	if [ "$got" = "$want" ] && [ -f "$TMP/unit.log" ]; then
		note "UNIT PASS: $desc -> $got | $line"
	else
		note "UNIT FAIL: $desc -> got '$got' want '$want' | $line"
		FAILS=$((FAILS + 1))
	fi
}

note "== A. unit: tools/mkgate.sh gate_leg (simulated legs)"
unit "success (rc=0)"     PASS    true
unit "unavailable (rc=3)" PARTIAL sh -c "exit 3"
unit "failed (rc=1)"      FAIL    sh -c "exit 1"
unit "missing (rc=127)"   FAIL    beebcc-no-such-cmd-audit4
unit "timeout (rc=124)"   FAIL    timeout 1 sleep 5

# precedence: FAIL beats PARTIAL in both orders; two PARTIALs stay PARTIAL
GATE_VERDICT=PASS
gate_leg "$TMP" unit sh -c "exit 1" >/dev/null 2>&1
gate_leg "$TMP" unit sh -c "exit 3" >/dev/null 2>&1
if [ "$GATE_VERDICT" = FAIL ]; then
	note "UNIT PASS: precedence fail-then-partial -> FAIL"
else
	note "UNIT FAIL: precedence fail-then-partial -> '$GATE_VERDICT' want FAIL"
	FAILS=$((FAILS + 1))
fi
GATE_VERDICT=PASS
gate_leg "$TMP" unit sh -c "exit 3" >/dev/null 2>&1
gate_leg "$TMP" unit sh -c "exit 2" >/dev/null 2>&1
if [ "$GATE_VERDICT" = FAIL ]; then
	note "UNIT PASS: precedence partial-then-fail -> FAIL"
else
	note "UNIT FAIL: precedence partial-then-fail -> '$GATE_VERDICT' want FAIL"
	FAILS=$((FAILS + 1))
fi
GATE_VERDICT=PASS
gate_leg "$TMP" unit sh -c "exit 3" >/dev/null 2>&1
gate_leg "$TMP" unit sh -c "exit 3" >/dev/null 2>&1
if [ "$GATE_VERDICT" = PARTIAL ]; then
	note "UNIT PASS: precedence partial-then-partial -> PARTIAL"
else
	note "UNIT FAIL: precedence partial-then-partial -> '$GATE_VERDICT' want PARTIAL"
	FAILS=$((FAILS + 1))
fi

if [ "$UNIT_ONLY" = 1 ]; then
	[ "$FAILS" -eq 0 ] && note "RESULT: ALL UNIT CASES PASS" || note "RESULT: FAILURES=$FAILS"
	[ "$FAILS" -eq 0 ] && exit 0 || exit 1
fi

# ----------------------------------------------------------------- B. e2e
e2e() { # e2e DESC EXPECTED_RC EXPECTED_VERDICT_SUBSTRING CMD...
	desc=$1; want_rc=$2; want_v=$3; shift 3
	note "== E2E: $desc"
	"$@" > "$TMP/e2e.out" 2>&1; rc=$?
	v=$(grep -E "VERDICT" "$TMP/e2e.out" | tail -1)
	case "$v" in
	*"$want_v"*) ok=1 ;;
	*) ok=0 ;;
	esac
	if [ "$rc" = "$want_rc" ] && [ "$ok" = 1 ]; then
		note "E2E PASS: $desc (rc=$rc) $v"
	else
		note "E2E FAIL: $desc (rc=$rc want $want_rc; verdict line '$v' want *'$want_v'*)"
		sed 's/^/    /' "$TMP/e2e.out" | tail -15
		FAILS=$((FAILS + 1))
	fi
}

GATE_ARGS="--target model-b --mode 7 --opt -Os"

note "== B. end-to-end: real gate (direct script = true rc; make = wrapper)"

if [ -x "$BJJ/beebjit" ] && [ -f "$BJJ/roms/DFS-0.9.rom" ]; then
	# success path, direct: true rc 0
	e2e "direct release-gate with beebjit present" 0 "RELEASE-CHECK VERDICT: PASS" \
		sh tools/release-gate.sh $GATE_ARGS
	# success path, make wrapper: rc 0
	e2e "make smoke with beebjit present" 0 "SMOKE VERDICT: PASS" make smoke
else
	note "E2E SKIP: beebjit-present cases — beebjit/DFS ROM not available (not a pass)"
fi

# unavailable path, direct: true rc 3 (smoke + aggregate gate)
hide_bjj || exit 1
e2e "direct smoke with test machine hidden" 3 "SMOKE VERDICT: PARTIAL" \
	sh tools/smoke.sh
e2e "direct release-gate with test machine hidden" 3 "RELEASE-CHECK VERDICT: PARTIAL" \
	sh tools/release-gate.sh $GATE_ARGS
# make wrapper: rc 2 (make convention) + Error 3 + PARTIAL verdict line
e2e "make smoke with test machine hidden" 2 "SMOKE VERDICT: PARTIAL" make smoke

# failed path, direct: true rc 1 (bad VERSION => version leg rc 1; smoke
# PARTIAL simultaneously — FAIL must win)
e2e "direct release-gate, bad VERSION + hidden beebjit" 1 "RELEASE-CHECK VERDICT: FAIL" \
	sh tools/release-gate.sh $GATE_ARGS --version 9.9.9
# make wrapper: rc 2 + Error 1 + FAIL verdict line
e2e "make release-check, bad VERSION + hidden beebjit" 2 "RELEASE-CHECK VERDICT: FAIL" \
	make release-check VERSION=9.9.9
restore_bjj

# build-only check: build legs only, no execution, true rc 0
e2e "direct release-gate --build-only" 0 "BUILD-CHECK VERDICT: PASS" \
	sh tools/release-gate.sh --build-only
e2e "make release-check-build" 0 "BUILD-CHECK VERDICT: PASS" make release-check-build

[ "$FAILS" -eq 0 ] && note "RESULT: ALL EXECUTED CASES PASS" || note "RESULT: FAILURES=$FAILS"
[ "$FAILS" -eq 0 ] && exit 0 || exit 1