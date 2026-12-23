#!/bin/sh
# tests/m8/test-release-gate.sh — BEEBCC-Audit-1.0.4 finding 4 (release-gate
# verdict propagation + exit codes) + audit WP2 follow-up (MEDIUM: harness
# defect — an already-absent emulator directory is a VALID initial
# condition, the harness must not require a placeholder, and it must never
# touch the live tree). Three levels:
#
#   A. UNIT — tools/mkgate.sh gate_leg three-state aggregation with all
#      five audit paths simulated (success / unavailable / failed /
#      missing / timeout) plus precedence ordering. Verdict + rc asserted.
#   B. MECHANISM — the hide/restore contract (audit WP2 reqs 1-6; matrix
#      cases 6 and 8): absent-dir = already unavailable (no placeholder),
#      move tracking, restore-only-own-moves, never clobber an existing
#      backup, cleanup on normal exit / failure / interruption
#      (EXIT/INT/TERM traps), verified restoration. tests/m8/lib-hide-restore.sh
#      is the mechanism; M6/M7 interrupt it via this script's own
#      --interrupt-probe mode (the real trap wiring under test).
#   C. FIXTURE E2E — the real gate in controlled emulator states inside a
#      per-invocation ISOLATED fixture root (matrix cases 1-5, 7, 9-11).
#      The fixture COPIES the source surface from $ROOT and controls
#      build/upstream/beebjit itself; the live tree is never written and
#      the live emulator installation is never moved. That makes the
#      harness safe (WP3, req 7) both (a) inside a per-slot git-archive
#      snapshot — beebjit may be absent there, slots may run in parallel,
#      and a snapshot's build/upstream may be a symlink into the live
#      tree — and (b) standalone against a live tree (the audit repro).
#      build/toolchain is symlinked ONLY behind a pre-check mirroring
#      bootstrap.sh's skip conditions, so the bootstrap leg provably
#      writes nothing outside the fixture.
#
# Two exit-code surfaces are asserted (audit: "distinct exit code such
# as 3"; GNU make masks any failing recipe as rc 2 and prints "Error N" —
# N = the inner code; documented here and tested in section C):
#   - direct script invocation (tools/release-gate.sh / tools/smoke.sh)
#     -> true rc 0 PASS / 3 PARTIAL / 1 FAIL;
#   - make wrapper -> rc 0 on PASS; rc 2 + "Error N" + VERDICT line
#     otherwise.
#
# Verdict semantics (audit WP2): gate scripts PASS=0 / PARTIAL=3 /
# FAIL=1; unavailable is an explicit result, never a pass. This harness:
# exit 0 = all EXECUTED cases passed; 1 = at least one failure. SKIPs
# (no pinned toolchain for the build legs; no fully-configured emulator
# for matrix 5) are explicitly recorded and NEVER counted as passes (§9).
#
# Usage: sh tests/m8/test-release-gate.sh [--unit-only]
#        (--interrupt-probe SRC BAK is internal — matrix case 8 self-test)
set -u

SELF=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 1
cd "$ROOT" || exit 1
UNIT_ONLY=0
[ "${1:-}" = "--unit-only" ] && UNIT_ONLY=1

TMP=$(mktemp -d) || exit 1
# Determinism: doctor's B-Em cfg guard reads $BEEBCC_BEM_HOME (host state);
# point it at per-invocation scratch so the gate legs see an explicit
# UNAVAILABLE cfg (exit-neutral) instead of host-dependent OK/FAIL.
BEEBCC_BEM_HOME="$TMP/bem-home"
export BEEBCC_BEM_HOME
. "$ROOT/tests/m8/lib-hide-restore.sh"
# Cleanup on normal exit, failure AND interruption (req 5): EXIT runs the
# restore+scratch removal; INT/TERM exit through it.
harness_cleanup() {
	hr_restore
	rm -rf "$TMP"
}
hr_install_traps harness_cleanup

FAILS=0
SKIPS=0
note() { echo "$@"; }
skip() { note "SKIP: $*"; SKIPS=$((SKIPS + 1)); }
m_assert() { # m_assert CASENAME DESC OK(0/1)
	if [ "$3" = 1 ]; then
		note "MECH PASS: $1 — $2"
	else
		note "MECH FAIL: $1 — $2"
		FAILS=$((FAILS + 1))
	fi
}

# --internal: matrix case 8 self-probe — hide, announce, idle until
# signalled; the installed traps restore. Run by m_interrupt as a child.
if [ "${1:-}" = "--interrupt-probe" ]; then
	hr_hide "$2" "$3" || exit 1
	echo READY
	while :; do
		sleep 0.2
	done
fi

# Live-tree integrity basis for matrix 12 / req 6 (compared at the end).
snap_root() {
	{ git -C "$ROOT" status --porcelain 2>/dev/null
	  ls -A "$ROOT" 2>/dev/null
	  ls -A "$ROOT/build" 2>/dev/null
	  ls -A "$ROOT/build/upstream" 2>/dev/null
	} | sha256sum | awk '{print $1}'
}
ROOT_BEFORE=$(snap_root)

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

# ---------------------------------------------------------- B. mechanism
note "== B. hide/restore mechanism (audit WP2 reqs 1-6; matrix 6, 8)"
HR="$TMP/hr"
mkdir -p "$HR"

# M1 (req 1): an initially absent SRC is already unavailable — hide is a
# no-op (no placeholder), nothing recorded, restore a no-op.
hr_hide "$HR/m1-src" "$HR/m1-bak"; rc=$?
ok=1
[ "$rc" = 0 ] || ok=0
[ "$HR_MOVED" = 0 ] || ok=0
[ ! -e "$HR/m1-bak" ] || ok=0
[ ! -e "$HR/m1-src" ] || ok=0
hr_restore; rr=$?
[ "$rr" = 0 ] || ok=0
m_assert "M1 (req 1)" "absent SRC: hide is a no-op (already unavailable, no placeholder); restore no-op" "$ok"

# M2 (reqs 2/3): a present SRC is moved and recorded; restore brings it
# back with content intact and clears the record.
mkdir -p "$HR/m2-src"
echo m2-payload > "$HR/m2-src/payload"
hr_hide "$HR/m2-src" "$HR/m2-bak"; rc=$?
ok=1
[ "$rc" = 0 ] || ok=0
[ "$HR_MOVED" = 1 ] || ok=0
[ ! -e "$HR/m2-src" ] || ok=0
[ -f "$HR/m2-bak/payload" ] || ok=0
hr_restore; rr=$?
[ "$rr" = 0 ] || ok=0
[ "$HR_MOVED" = 0 ] || ok=0
[ "$(cat "$HR/m2-src/payload" 2>/dev/null)" = "m2-payload" ] || ok=0
[ ! -e "$HR/m2-bak" ] || ok=0
m_assert "M2 (reqs 2/3)" "move recorded; restore returns SRC with content; backup consumed" "$ok"

# M3 (req 3): restore-only-own — with nothing moved by this invocation,
# hr_restore is a no-op even when a FOREIGN backup directory exists.
mkdir -p "$HR/m3-foreign"
echo foreign > "$HR/m3-foreign/f"
hr_restore; rr=$?
ok=1
[ "$rr" = 0 ] || ok=0
[ -f "$HR/m3-foreign/f" ] || ok=0
m_assert "M3 (req 3)" "nothing moved by this invocation -> restore no-op; foreign dirs untouched" "$ok"

# M4 (matrix 6, req 4): an existing backup directory -> refuse, loudly;
# neither SRC nor backup is touched.
mkdir -p "$HR/m4-src" "$HR/m4-bak"
echo src-payload > "$HR/m4-src/f"
echo bak-payload > "$HR/m4-bak/f"
hr_hide "$HR/m4-src" "$HR/m4-bak" 2>"$HR/m4.err"; rc=$?
ok=1
[ "$rc" != 0 ] || ok=0
[ "$(cat "$HR/m4-bak/f" 2>/dev/null)" = "bak-payload" ] || ok=0
[ "$(cat "$HR/m4-src/f" 2>/dev/null)" = "src-payload" ] || ok=0
[ "$HR_MOVED" = 0 ] || ok=0
grep -q "already exists" "$HR/m4.err" || ok=0
m_assert "M4 (matrix 6, req 4)" "existing backup: hide REFUSES to clobber; SRC + backup intact; loud" "$ok"

# M5 (reqs 4/6): restore after the SRC reappeared -> refuse and KEEP the
# backup (never delete user-owned data); the reappeared SRC is untouched.
mkdir -p "$HR/m5-src"
echo m5 > "$HR/m5-src/f"
hr_hide "$HR/m5-src" "$HR/m5-bak"; rc=$?
mkdir -p "$HR/m5-src"
echo foreign-new > "$HR/m5-src/f"
hr_restore 2>"$HR/m5.err"; rr=$?
ok=1
[ "$rc" = 0 ] || ok=0
[ "$rr" != 0 ] || ok=0
[ -f "$HR/m5-bak/f" ] || ok=0
[ "$(cat "$HR/m5-src/f" 2>/dev/null)" = "foreign-new" ] || ok=0
grep -q "reappeared" "$HR/m5.err" || ok=0
# The preserved backup is harness scratch under $TMP — dropped with it
# (not a user-owned deletion); clear the record so cleanup stays quiet.
HR_MOVED=0
m_assert "M5 (reqs 4/6)" "SRC reappeared: restore refuses; backup preserved (not deleted); foreign SRC intact" "$ok"

# M6/M7 (matrix 8, req 5): interrupted execution — this script's OWN trap
# wiring (via --interrupt-probe) restores the moved directory on TERM/INT.
m_interrupt() { # m_interrupt CASENAME SIGNAL EXPECTED_RC
	name=$1; sig=$2; wantrc=$3
	mkdir -p "$HR/$name-src"
	echo "int-$name" > "$HR/$name-src/f"
	# Launch through a disposition-reset exec wrapper: a non-interactive
	# shell without job control makes asynchronous jobs ignore SIGINT and
	# SIGQUIT (POSIX), and a signal ignored on entry cannot be trapped —
	# the probe's INT trap would be dead on arrival. python3 (a repo
	# dependency) resets both signals to default before execv, so the
	# probe runs with the dispositions a normal shell gives it. Without
	# python3 the case is recorded SKIP (never a pass).
	if command -v python3 >/dev/null 2>&1; then
		python3 -c 'import os,signal,sys
signal.signal(signal.SIGINT, signal.SIG_DFL)
signal.signal(signal.SIGTERM, signal.SIG_DFL)
os.execv("/bin/sh", ["sh"] + sys.argv[1:])' \
			"$SELF" --interrupt-probe "$HR/$name-src" "$HR/$name-bak" \
			> "$HR/$name.out" 2>&1 &
		cpid=$!
	else
		skip "$name: interrupt-$sig test — python3 absent (disposition-reset wrapper unavailable; not a pass, §9)"
		return
	fi
	i=0
	while [ "$i" -lt 50 ]; do
		grep -q READY "$HR/$name.out" 2>/dev/null && break
		sleep 0.1
		i=$((i + 1))
	done
	kill -"$sig" "$cpid" 2>/dev/null
	wait "$cpid"; rc=$?
	ok=1
	[ "$rc" = "$wantrc" ] || ok=0
	[ -f "$HR/$name-src/f" ] || ok=0
	[ "$(cat "$HR/$name-src/f" 2>/dev/null)" = "int-$name" ] || ok=0
	[ ! -e "$HR/$name-bak" ] || ok=0
	m_assert "$name (matrix 8, req 5)" "interrupt $sig: harness-probe restored moved dir (rc=$rc want $wantrc)" "$ok"
}
m_interrupt M6 TERM 143
m_interrupt M7 INT 130

# ------------------------------------------------------- C. fixture e2e
note "== C. fixture e2e (isolated fixture root; live tree never written)"

FIX="$TMP/fixroot"
FIXBJJ="$FIX/build/upstream/beebjit"
GATE_ARGS="--target model-b --mode 7 --opt -Os"

# Pre-checks (all read-only against $ROOT).
GIT_OK=0
command -v git >/dev/null 2>&1 && GIT_OK=1
BOOT_OK=0
PREFIX_OK=0
SDK_OK=0
[ -d "$ROOT/build/upstream/llvm-mos-sdk" ] && SDK_OK=1
TC="$ROOT/build/toolchain/llvm-mos"
ASSET="$ROOT/build/toolchain/llvm-mos-linux.tar.xz"
if [ -x "$TC/bin/mos-bbc-clang" ] && [ -f "$ASSET" ]; then
	BOOT_OK=1
	# Prefix write-safety: mirror bootstrap.sh's skip conditions so the
	# bootstrap leg provably takes the skip path and writes nothing
	# outside the fixture (build/toolchain is a symlink; a non-skip path
	# would cmake-install into the LIVE prefix). Divergence risk: if
	# bootstrap.sh's checks change this mirror under-protects -> the
	# affected cases fail loudly (never silently pass).
	ASSET_SHA=$(sed -n 's/^ASSET_SHA256="\([0-9a-f]*\)"/\1/p' "$ROOT/toolchain/bootstrap.sh" | head -1)
	PHASH=$( (cd "$ROOT/targets/platform/bbc" && find . -type f | LC_ALL=C sort | xargs cat) \
		| sha256sum | awk '{print $1}')
	if [ -n "$ASSET_SHA" ] \
	   && [ "$(sha256sum "$ASSET" | awk '{print $1}')" = "$ASSET_SHA" ] \
	   && grep -qx "$ASSET_SHA" "$TC/.beebeecc-pin" \
	   && grep -qx "$PHASH" "$TC/.beebeecc-bbc-sdk" \
	   && [ -x "$TC/bin/mos-bbc-clang" ] \
	   && [ -f "$TC/mos-platform/bbc/lib/libc.a" ] \
	   && [ -f "$TC/mos-platform/bbc/lib/link.ld" ] \
	   && command -v cmake >/dev/null 2>&1 \
	   && command -v ninja >/dev/null 2>&1; then
		PREFIX_OK=1
	fi
fi
BJJ_LIVE="$ROOT/build/upstream/beebjit"
BJJ_LIVE_OK=0
if [ -x "$BJJ_LIVE/beebjit" ] && [ -f "$BJJ_LIVE/roms/DFS-0.9.rom" ]; then
	BJJ_LIVE_OK=1
fi
SMOKE_OK=0
[ "$GIT_OK" = 1 ] && [ "$BOOT_OK" = 1 ] && SMOKE_OK=1
FULL_OK=0
[ "$SMOKE_OK" = 1 ] && [ "$PREFIX_OK" = 1 ] && [ "$SDK_OK" = 1 ] && FULL_OK=1

fix_setup() {
	rm -rf "$FIX"
	mkdir -p "$FIX/build/upstream"
	# cp -RL: dereference — $ROOT entries may themselves be symlinks (a suite
	# snapshot symlinks tools/ and build/*). The fixture must hold CONTENTS: a
	# propagated symlink would be tracked by git as one entry (mkrelease could
	# not hash it -> manifest leg rc=2) and bootstrap step 4 would rewrite
	# through it into the LIVE SDK clone.
	for e in driver targets crt include lib examples bench toolchain bin tools Makefile; do
		[ -e "$ROOT/$e" ] && cp -RL "$ROOT/$e" "$FIX/$e"
	done
	[ -d "$ROOT/build/toolchain" ] && \
		ln -s "$ROOT/build/toolchain" "$FIX/build/toolchain"
	if [ "$SDK_OK" = 1 ]; then
		cp -RL "$ROOT/build/upstream/llvm-mos-sdk" "$FIX/build/upstream/llvm-mos-sdk"
	fi
	printf 'build/\nartifacts/\n' > "$FIX/.gitignore"
	git -C "$FIX" init -q >/dev/null 2>&1 || return 1
	git -C "$FIX" add -A >/dev/null 2>&1 || return 1
	git -C "$FIX" -c user.name=beebcc-gate-harness -c user.email=harness@invalid \
		commit -qm fixture >/dev/null 2>&1 || return 1
	return 0
}

e2e_fix() { # e2e_fix DESC WANT_RC WANT_VERDICT_SUBSTRING CMD... (cwd=$FIX)
	desc=$1; want_rc=$2; want_v=$3; shift 3
	( cd "$FIX" && "$@" ) > "$TMP/e2e.out" 2>&1; rc=$?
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

if [ "$SMOKE_OK" = 0 ]; then
	skip "fixture e2e (matrix 1-5, 7, 9-11) — pinned toolchain not bootstrapped under $ROOT/build/toolchain (build legs cannot run; unavailable is recorded, never a pass, §9)"
elif ! fix_setup; then
	note "E2E FAIL: fixture setup failed (git init/add/commit in $FIX) — harness cannot run e2e"
	FAILS=$((FAILS + 1))
else
	# matrix 1: emulator directory ABSENT — the valid initial condition
	# the audit reproduced (no placeholder required).
	bjj_reset() { rm -rf "$FIXBJJ"; }
	bjj_reset
	e2e_fix "matrix-1: direct smoke, emulator dir absent" 3 "SMOKE VERDICT: PARTIAL" \
		sh tools/smoke.sh
	# make wrapper (documented masking): recipe rc 3 surfaces as rc 2 +
	# "Error 3" + the true verdict line.
	e2e_fix "make wrapper: smoke, emulator absent (rc masked to 2)" 2 "SMOKE VERDICT: PARTIAL" \
		make -C "$FIX" smoke
	if grep -q "Error 3" "$TMP/e2e.out"; then
		note "E2E PASS: make masks recipe rc (Error 3 visible, inner 3)"
	else
		note "E2E FAIL: make wrapper Error line missing (masking undocumented/untested)"
		FAILS=$((FAILS + 1))
	fi

	# matrix 2: present but EMPTY.
	mkdir -p "$FIXBJJ"
	e2e_fix "matrix-2: direct smoke, emulator dir empty" 3 "SMOKE VERDICT: PARTIAL" \
		sh tools/smoke.sh

	# matrix 3: executable absent.
	echo not-an-executable > "$FIXBJJ/README"
	e2e_fix "matrix-3: direct smoke, executable absent" 3 "SMOKE VERDICT: PARTIAL" \
		sh tools/smoke.sh

	# matrix 4: executable present, required ROMs absent (the dummy is
	# never run — the ROM check gates the run branch).
	printf '#!/bin/sh\nexit 0\n' > "$FIXBJJ/beebjit"
	chmod +x "$FIXBJJ/beebjit"
	e2e_fix "matrix-4: direct smoke, exec present ROMs absent" 3 "SMOKE VERDICT: PARTIAL" \
		sh tools/smoke.sh

	# matrix 5: fully configured emulator (where supported) — link the
	# live installation read-only (suite precedent: snapshots symlink
	# build/upstream; beebjit does not write its cwd).
	if [ "$BJJ_LIVE_OK" = 1 ]; then
		bjj_reset
		ln -s "$BJJ_LIVE" "$FIXBJJ"
		e2e_fix "matrix-5: direct smoke, emulator fully configured" 0 "SMOKE VERDICT: PASS" \
			sh tools/smoke.sh
		e2e_fix "matrix-5: direct release-gate, emulator present" 0 "RELEASE-CHECK VERDICT: PASS" \
			sh tools/release-gate.sh $GATE_ARGS
		e2e_fix "matrix-5: make wrapper smoke, emulator present (rc 0)" 0 "SMOKE VERDICT: PASS" \
			make -C "$FIX" smoke
	else
		skip "matrix-5: fully-configured-emulator PASS case — no live beebjit + roms/DFS-0.9.rom under $BJJ_LIVE (unavailable recorded, never a pass, §9)"
	fi

	# matrix 9: build-only gate — runtime-independent (emulator absent).
	if [ "$FULL_OK" = 1 ]; then
		bjj_reset
		e2e_fix "matrix-9: direct release-gate --build-only" 0 "BUILD-CHECK VERDICT: PASS" \
			sh tools/release-gate.sh --build-only
		e2e_fix "matrix-9: make release-check-build" 0 "BUILD-CHECK VERDICT: PASS" \
			make -C "$FIX" release-check-build

		# matrix 10: full gate with unavailable runtime -> PARTIAL.
		e2e_fix "matrix-10: full gate, runtime unavailable" 3 "RELEASE-CHECK VERDICT: PARTIAL" \
			sh tools/release-gate.sh $GATE_ARGS

		# matrix 7 + 11 (one execution, two assertions): bad VERSION
		# fails the version leg WHILE smoke is PARTIAL — FAIL must win
		# (precedence), and the gate as a whole exits 1 (failed run).
		( cd "$FIX" && sh tools/release-gate.sh $GATE_ARGS --version 9.9.9 ) \
			> "$TMP/e2e.out" 2>&1; rc=$?
		ok=1
		[ "$rc" = 1 ] || ok=0
		grep -q "RELEASE-CHECK VERDICT: FAIL" "$TMP/e2e.out" || ok=0
		grep -q "leg version .*rc=1 FAIL" "$TMP/e2e.out" || ok=0
		grep -q "leg smoke .*PARTIAL" "$TMP/e2e.out" || ok=0
		if [ "$ok" = 1 ]; then
			note "E2E PASS: matrix-7+11: gate rc=1 FAIL; version leg FAIL beats concurrent smoke PARTIAL"
		else
			note "E2E FAIL: matrix-7+11 (rc=$rc want 1; FAIL-beats-PARTIAL assertion)"
			sed 's/^/    /' "$TMP/e2e.out" | tail -15
			FAILS=$((FAILS + 1))
		fi
		# make wrapper FAIL surface: rc 2 + Error 1 + FAIL verdict line.
		e2e_fix "make wrapper: release-check bad VERSION (rc masked to 2)" 2 "RELEASE-CHECK VERDICT: FAIL" \
			make -C "$FIX" release-check VERSION=9.9.9
		if grep -q "Error 1" "$TMP/e2e.out"; then
			note "E2E PASS: make masks recipe rc (Error 1 visible, inner 1)"
		else
			note "E2E FAIL: make wrapper Error 1 line missing"
			FAILS=$((FAILS + 1))
		fi
	else
		skip "matrix-7/9/10/11: full-gate cases — bootstrap preconditions incomplete (toolchain/prefix-skip/SDK; never a pass, §9)"
	fi
fi

# ------------------------------------------------- D. live-tree integrity
note "== D. live-tree integrity (matrix 12, req 6)"
ROOT_AFTER=$(snap_root)
if [ "$ROOT_BEFORE" = "$ROOT_AFTER" ]; then
	note "MECH PASS: M8 (matrix 12, req 6) — live tree byte-stable across the whole run ($ROOT untouched; all state lived under $TMP)"
else
	note "MECH FAIL: M8 (matrix 12, req 6) — live tree changed during the run"
	FAILS=$((FAILS + 1))
fi

if [ "$FAILS" -eq 0 ]; then
	note "RESULT: ALL EXECUTED CASES PASS (skips recorded: $SKIPS — never passes, §9)"
	exit 0
else
	note "RESULT: FAILURES=$FAILS (skips recorded: $SKIPS)"
	exit 1
fi
