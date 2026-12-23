#!/bin/sh
# tools/smoke.sh — the `make smoke` target body (extracted so the release
# gate leg and direct invocations see the TRUE exit code: make masks any
# failing recipe as rc 2, which would hide the smoke PARTIAL state).
# Env: T=target, M=mode, O=opt (defaults as the Makefile's).
# Exit: 0 PASS / 1 FAIL / 3 PARTIAL (no test machine — §3:78/§9) /
#       2 unsupported target.
set -u
T=${T:-model-b}; M=${M:-7}; O=${O:--Os}
[ "$T" = model-b ] || { echo "smoke: unsupported target $T — only model-b exists at M4 (§3:59-63)"; exit 2; }
STAMP=$(date -u +%Y%m%dT%H%M%SZ); RUN=build/smoke-$STAMP;
mkdir -p "$RUN";
echo "smoke: $RUN — TARGET=$T MODE=$M OPT=${O:-<none>} (driver build + example run)";
if ./bin/beebcc -mtarget=$T -mmode=$M ${O:+$O} examples/fileutil.c -o "$RUN/fileutil.ssd" < /dev/null > "$RUN/build.log" 2>&1; then
	echo "smoke: build OK (artifact set + memory report)";
else
	echo "smoke: BUILD FAIL (§3:65 — no stale output looks successful)";
	sed "s/^/  /" "$RUN/build.log"; exit 1;
fi;
if [ -x build/upstream/beebjit/beebjit ] && [ -f build/upstream/beebjit/roms/DFS-0.9.rom ]; then
	mkdir -p "$RUN/disc"; cp "$RUN/fileutil.ssd" "$RUN/disc/FILEUTI.ssd";
	RUNABS=$(CDPATH= cd -- "$RUN" && pwd);
	EXP=$(cat examples/fileutil.expected);
	M0RUN_EXPECTED="smoke: FILEUTI round trip expected line once; negatives absent; exit 0"
	sh tools/m0run.sh "$RUN/bjj" 90 build/upstream/beebjit -- \
	./beebjit -headless -terminal -autoboot -disc0 "$RUNABS/disc/FILEUTI.ssd" -cycles 40000000 -writeable \
	> "$RUN/bjj.wrap.log" 2>&1; RC=$?;
	if [ "$RC" -ne 0 ] && grep -aq BAILING "$RUN/bjj/stderr.txt" 2>/dev/null; then
		echo "smoke: ASLR startup bail — retrying fresh RUNDIR";
		M0RUN_EXPECTED="smoke retry"
		sh tools/m0run.sh "$RUN/bjj2" 90 build/upstream/beebjit -- \
		./beebjit -headless -terminal -autoboot -disc0 "$RUNABS/disc/FILEUTI.ssd" -cycles 40000000 -writeable \
		> "$RUN/bjj2.wrap.log" 2>&1; RC=$?;
	fi;
	RD="$RUN/bjj"; [ -d "$RUN/bjj2" ] && RD="$RUN/bjj2";
	sed -zE "s/(info|unimplemented):[a-z]+:[^\n]*\n?//g" "$RD/stdout.txt" > "$RD/stdout-assert.txt";
	if [ "$RC" -eq 0 ] && python3 tools/m1check.py "$RD/stdout-assert.txt" "$EXP:1" "R=00:0" "CAT-MISS a=01:0" > "$RUN/m1check.txt" 2>&1; then
		echo "smoke: RUN PASS (beebjit; m1check expected x1 + negatives absent)";
		echo "SMOKE VERDICT: PASS"; exit 0;
	fi;
	echo "smoke: RUN FAIL (§9: timeout/crash = FAILED)"; sed "s/^/  /" "$RUN/m1check.txt" 2>/dev/null;
	echo "SMOKE VERDICT: FAIL"; exit 1;
else
	echo "UNAVAILABLE: beebjit test machine missing — smoke RUN not performed (not a pass, §3:78/§9)";
	echo "SMOKE VERDICT: PARTIAL (build verified; run UNAVAILABLE)"; exit 3;
fi