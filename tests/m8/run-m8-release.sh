#!/bin/sh
# tests/m8/run-m8-release.sh — M8 WP3 release-tooling fast checks
# (docs/m8-plan.md WP3; PLAN §12 "versioned tools, headers, libraries,
# checksums, source revisions").
#
# Conventions: tests/m4/run-m4-1.sh pattern (set -u, note()/PASS/FAIL/
# UNAVAILABLE verdicts, fresh run dir, stdin isolation). Offline, no
# emulator, no suite legs. Verdict convention (run-m4-1): any FAIL =>
# FAIL rc 1; any UNAVAILABLE => PARTIAL rc 1; else PASS rc 0. §9:
# skipped/unavailable are never passes.
#
# Legs:
#   A. driver --version: exact string vs a pins.md-derived expectation
#      (drift guard — pins.md is the pin single source; the driver's
#      embedded mirror must not diverge) + exit 0 + the degraded path
#      (no pins.md alongside => explicit mirror note, never silent)
#   B. version home: Makefile VERSION mirror == driver BEEBCC_VERSION
#   C. mkrelease.py emit: header shape (version/commit/pins/date/files),
#      listed set == git ls-files set EXACTLY, no build//artifacts//
#      references/ paths
#   D. determinism: two emits — checksum lines byte-identical (the only
#      volatile header field is the date)
#   E. --check: fresh manifest PASS rc 0; NEGATIVE controls — tampered
#      hash and dropped line both FAIL rc 1 with the offender named
#   F. Makefile wiring: make -n bench / make -n release-check (rc 0 +
#      expected commands present)
#
# Usage: sh tests/m8/run-m8-release.sh < /dev/null   (override: M8_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
MKREL="$ROOT/tools/mkrelease.py"
PINS="$ROOT/toolchain/pins.md"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M8_RUN:-/tmp/opencode/beebcc-check/m8-dev-$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

# ---- A. driver --version ----------------------------------------------------
# pins.md-derived expectation (independent extraction — the drift guard).
if [ -f "$PINS" ]; then
    SDK_TAG=$(sed -n 's/.*tag \*\*\(v[0-9.]*\)\*\* = commit.*/\1/p' "$PINS" | head -1)
    CC_COMMIT=$(sed -n '/Compiler inside the asset/ s/.*commit `\([0-9a-f]*\)`.*/\1/p' "$PINS" | head -1)
    CC_SHORT=$(printf '%s' "$CC_COMMIT" | cut -c1-8)
else
    SDK_TAG=""; CC_COMMIT=""; CC_SHORT=""
fi
DRV_VER=$(sed -n 's/.*BEEBCC_VERSION = "\([^"]*\)".*/\1/p' "$DRIVER" | head -1)

if [ -n "$SDK_TAG" ] && [ -n "$CC_SHORT" ] && [ -n "$DRV_VER" ]; then
    want="beebcc $DRV_VER (llvm-mos $CC_SHORT + SDK $SDK_TAG, platform bbc)"
    got=$(python3 "$DRIVER" --version < /dev/null 2>"$RUN/version.err"); rc=$?
    if [ "$rc" -eq 0 ] && [ "$got" = "$want" ]; then
        pass "A1 --version exact: $got"
    else
        badl "A1 --version: rc=$rc got='$got' want='$want'"
    fi
else
    unav "A1 pins.md/driver extraction failed (pins.md absent or shape changed)"
fi

# A2 degraded path: driver copy without toolchain/pins.md alongside =>
# explicit mirror note (never silent, §3:78 doctrine).
mkdir -p "$RUN/degraded/driver"
cp "$DRIVER" "$RUN/degraded/driver/beebcc.py"
got2=$(cd "$RUN/degraded" && python3 driver/beebcc.py --version < /dev/null 2>/dev/null)
case "$got2" in
    *"embedded mirror"*)
        pass "A2 degraded path: explicit mirror note when pins.md absent" ;;
    *)
        badl "A2 degraded --version missing mirror note: '$got2'" ;;
esac

# ---- B. version home mirror ---------------------------------------------------
MK_VER=$(sed -n 's/^VERSION = \([^ ]*\).*/\1/p' "$ROOT/Makefile" | head -1)
if [ -n "$MK_VER" ] && [ "$MK_VER" = "$DRV_VER" ]; then
    pass "B Makefile VERSION mirror == driver constant ($DRV_VER)"
else
    badl "B mirror mismatch: Makefile '$MK_VER' vs driver '$DRV_VER'"
fi

# ---- C. manifest emit shape ---------------------------------------------------
if [ ! -d "$ROOT/.git" ]; then
    unav "C not a git checkout — tracked-set basis unavailable"
elif python3 "$MKREL" --out "$RUN/manifest.txt" < /dev/null \
        > "$RUN/mkrel-emit.log" 2>&1; then
    man="$RUN/manifest.txt"
    c_ok=1
    grep -q "^# version: $DRV_VER\$" "$man" || { note "  C: version header mismatch"; c_ok=0; }
    grep -q '^# commit: [0-9a-f]\{40\} (\(clean\|dirty: [0-9]*\))$' "$man" \
        || { note "  C: commit header malformed"; c_ok=0; }
    if [ -n "$SDK_TAG" ]; then
        grep -q "^# pins: llvm-mos [0-9a-f]\{40\}; SDK $SDK_TAG [0-9a-f]\{40\}\$" "$man" \
            || { note "  C: pins header malformed"; c_ok=0; }
    fi
    grep -q '^# date: [0-9]\{4\}-[0-9][0-9]-[0-9][0-9]T[0-9:]*Z$' "$man" \
        || { note "  C: date header malformed"; c_ok=0; }
    n_listed=$(grep -cv '^#' "$man")
    n_files=$(sed -n 's/^# files: \([0-9]*\).*/\1/p' "$man" | head -1)
    [ "$n_listed" = "$n_files" ] && [ "$n_listed" -gt 0 ] \
        || { note "  C: files count $n_files != listed lines $n_listed"; c_ok=0; }
    # listed set == tracked set EXACTLY (both directions)
    git -C "$ROOT" ls-files | sort > "$RUN/tracked.txt"
    grep -v '^#' "$man" | cut -c67- | sort > "$RUN/listed.txt"
    if cmp -s "$RUN/tracked.txt" "$RUN/listed.txt"; then
        pass "C1 manifest listed set == git ls-files set ($n_listed files)"
    else
        badl "C1 manifest/tracked set drift (diff: $(diff "$RUN/tracked.txt" "$RUN/listed.txt" | head -4 | tr '\n' ';'))"
        c_ok=0
    fi
    # forbidden prefixes (untracked/ignored trees never listed)
    if grep -qE '^(build|artifacts|references)/' "$RUN/listed.txt"; then
        badl "C2 manifest lists build//artifacts//references/ paths"
        c_ok=0
    else
        pass "C2 no build//artifacts//references/ paths in manifest"
    fi
    [ "$c_ok" = 1 ] || fail=$((fail + 1))
else
    badl "C mkrelease.py --out failed: $(cat "$RUN/mkrel-emit.log")"
fi

# ---- D. determinism (checksum lines; date is the only volatile field) --------
if [ -f "$RUN/manifest.txt" ] && \
        python3 "$MKREL" --out "$RUN/manifest2.txt" < /dev/null \
        > "$RUN/mkrel-emit2.log" 2>&1; then
    grep -v '^#' "$RUN/manifest.txt" > "$RUN/d1.txt"
    grep -v '^#' "$RUN/manifest2.txt" > "$RUN/d2.txt"
    if cmp -s "$RUN/d1.txt" "$RUN/d2.txt"; then
        pass "D two emits: checksum lines byte-identical"
    else
        badl "D nondeterministic checksum lines between emits"
    fi
else
    unav "D second emit unavailable (manifest missing or emit failed)"
fi

# ---- E. --check + negative controls -------------------------------------------
if [ -f "$RUN/manifest.txt" ]; then
    if python3 "$MKREL" --check "$RUN/manifest.txt" < /dev/null \
            > "$RUN/check.log" 2>&1; then
        grep -q 'MANIFEST VERDICT: PASS' "$RUN/check.log" \
            && pass "E1 --check on fresh manifest: PASS" \
            || badl "E1 --check rc 0 but verdict line not PASS"
    else
        badl "E1 --check on fresh manifest FAILED rc=$?: $(tail -2 "$RUN/check.log")"
    fi
    # E2 negative: tamper one hash character
    python3 - "$RUN/manifest.txt" "$RUN/manifest-bad.txt" <<'PYEOF'
import sys
src, dst = sys.argv[1], sys.argv[2]
done = False
with open(src) as fi, open(dst, "w") as fo:
    for line in fi:
        if not done and line and not line.startswith("#"):
            line = ("0" if line[0] != "0" else "1") + line[1:]
            done = True
        fo.write(line)
PYEOF
    if python3 "$MKREL" --check "$RUN/manifest-bad.txt" < /dev/null \
            > "$RUN/check-bad.log" 2>&1; then
        badl "E2 tampered manifest PASSED (check is not detecting mismatches)"
    elif grep -q 'MISMATCH' "$RUN/check-bad.log"; then
        pass "E2 negative: tampered hash -> FAIL rc 1 + MISMATCH named"
    else
        badl "E2 tampered manifest failed rc but no MISMATCH line: $(tail -2 "$RUN/check-bad.log")"
    fi
    # E3 negative: drop the last checksum line (tracked file becomes unlisted)
    sed '$d' "$RUN/manifest.txt" > "$RUN/manifest-drop.txt"
    if python3 "$MKREL" --check "$RUN/manifest-drop.txt" < /dev/null \
            > "$RUN/check-drop.log" 2>&1; then
        badl "E3 dropped-line manifest PASSED (set drift not detected)"
    elif grep -q 'ADDED' "$RUN/check-drop.log"; then
        pass "E3 negative: dropped line -> FAIL rc 1 + ADDED named"
    else
        badl "E3 dropped manifest failed rc but no ADDED line: $(tail -2 "$RUN/check-drop.log")"
    fi
else
    unav "E --check legs unavailable (emit failed in C)"
fi

# ---- F. Makefile wiring --------------------------------------------------------
if make -n bench < /dev/null > "$RUN/make-n-bench.txt" 2>&1 && \
        grep -q 'bench/run-bench.sh' "$RUN/make-n-bench.txt"; then
    pass "F1 make -n bench: rc 0 + run-bench.sh delegation present"
else
    badl "F1 make -n bench wiring missing (rc/log: $RUN/make-n-bench.txt)"
fi
# Audit 1.0.4 finding 4 moved the gate body into tools/release-gate.sh
# (make masks a failing recipe rc, so the true 0/3/1 contract lives in the
# script) — F2 keeps its intent: the wiring delegates to the gate script,
# the doctor+manifest legs are present in it, the suite stays deliberately
# absent.
if make -n release-check < /dev/null > "$RUN/make-n-rc.txt" 2>&1 && \
        grep -q 'tools/release-gate.sh' "$RUN/make-n-rc.txt" && \
        grep -q 'RELEASE-CHECK VERDICT' tools/release-gate.sh && \
        grep -q 'tools/doctor.sh' tools/release-gate.sh && \
        grep -q 'mkrelease.py' tools/release-gate.sh && \
        ! grep -q 'run-m3-suite.sh' tools/release-gate.sh; then
    pass "F2 make -n release-check: rc 0 + gate wired via tools/release-gate.sh (doctor+manifest legs; suite deliberately absent)"
else
    badl "F2 make -n release-check wiring missing (log: $RUN/make-n-rc.txt)"
fi

# ---- verdict --------------------------------------------------------------------
if [ "$fail" -gt 0 ]; then
    note "RUNNER VERDICT: FAIL ($fail failed, $unavail unavailable)"
    exit 1
elif [ "$unavail" -gt 0 ]; then
    note "RUNNER VERDICT: PARTIAL ($fail failed, $unavail unavailable — never a pass, §9)"
    exit 1
else
    note "RUNNER VERDICT: PASS (0 failed, 0 unavailable)"
    exit 0
fi
