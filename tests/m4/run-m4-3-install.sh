#!/bin/sh
# BeebCC M4-3 leg runner — install (D1) + make install wrapper (D7).
#
# Conventions: tests/m4/run-m4-1.sh pattern (set -u, note(), PASS/FAIL/
# UNAVAILABLE verdicts, fresh run dir, stdin isolation). Suite evidence-dir
# knob: M43_RUN (suite sets it to a snapshot-relative path so the summary
# glob stays stable — legs.conf). §9: timeout/crash/missing = FAILED;
# skipped/unavailable are never passes. Verdict convention: any FAIL =>
# FAIL rc 1; any UNAVAILABLE => PARTIAL rc 1 (run-m4-1 convention); else
# PASS rc 0.
#
# Legs:
#   A. install to a FRESH disposable prefix (no root): rc 0, tree complete
#      (required paths), QUICKSTART present, uninstall note accurate
#   B. prerequisite reporting: explicit OK/UNAVAILABLE lines (§3:78) —
#      the installer reports, never fetches; ROMs never copied
#   C. determinism: second fresh prefix -> trees byte-identical (diff -r)
#   D. offline: installer source carries no network command (static check
#      on non-comment lines) — zero fetches by construction (D1/§11.4)
#   E. make install wrapper: dry-run delegates to tools/install.sh + real
#      run to a fresh prefix works (D7)
#
# Usage: sh tests/m4/run-m4-3-install.sh < /dev/null   (override: M43_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
INSTALL="$ROOT/tools/install.sh"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M43_RUN:-/tmp/opencode/beebcc-check/m43-install-dev-$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

{
    echo "# M4-3 install leg summary — $(date -u +%FT%TZ)"
    echo "# Installer: tools/install.sh (D1); wrapper: make install (D7)"
    echo "# Run dir: $RUN (dev evidence: /tmp; suite: M43_RUN snapshot-relative)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"

# ---- A. fresh disposable install -------------------------------------------
note
note "== A. install to a fresh disposable prefix (no root) =="
PA="$RUN/prefix-a"
if sh "$INSTALL" --prefix "$PA" < /dev/null > "$RUN/install-a.log" 2>&1; then
    pass "A1: install.sh --prefix $PA exit 0"
else
    badl "A1: install.sh exit $?"
    sed 's/^/   /' "$RUN/install-a.log" >> "$SUM"
fi
ok=1
for f in bin/beebcc bin/beebdisc driver/beebcc.py tools/mkssd.py tools/mkadfs.py \
         tools/beebdisc.py tools/streamcheck.py \
         tools/memory-report.py tools/launcher/gen-launcher.sh \
         tools/launcher/launcher.c tools/launcher/launcher.ld \
         lib/include/bbc/lib.h lib/src/bbc-lib.c \
         targets/model-b/manifest.txt \
         targets/platform/bbc/clang.cfg targets/platform/bbc/link.ld \
         targets/platform/bbc/crt0.S targets/platform/bbc/include/bbc/mos.h \
         examples/fileutil.c examples/fileutil.expected \
         examples/sprite-demo.c examples/sprite-demo.expected \
         examples/neg-oversize/oversize.c \
         QUICKSTART .beebcc-install; do
    [ -s "$PA/$f" ] || { ok=0; badl "A2: missing/empty installed file: $f"; }
done
[ "$ok" -eq 1 ] && pass "A2: 25 required paths present (D1 component set incl. bin/ launchers + beebdisc/mkadfs; crt sources under targets/platform/bbc, include/bbc under lib/include/bbc — repo-layout mapping recorded)"
grep -q 'rm -rf' "$PA/QUICKSTART" 2>/dev/null && grep -q 'M8' "$PA/QUICKSTART" \
    && pass "A3: QUICKSTART uninstall note accurate (rm of installed entries; M8 tarball boundary)" \
    || badl "A3: QUICKSTART uninstall note missing/inaccurate"
[ -d "$PA/tools" ] && [ ! -e "$PA/tools/doctor.sh" ] \
    && note "   note: tools/ surface = D1 list only (mkssd, mkadfs, beebdisc, streamcheck, launcher gen, report gen) — doctor stays a source-checkout command"

# ---- B. prerequisite reporting ----------------------------------------------
note
note "== B. prerequisite reporting (explicit results, never fetched — §3:78) =="
np=$(grep -cE '^(OK|UNAVAILABLE|FAIL) *:' "$RUN/install-a.log" 2>/dev/null || echo 0)
if [ "$np" -ge 4 ] && grep -q 'INSTALL VERDICT:' "$RUN/install-a.log"; then
    pass "B1: $np explicit prerequisite result lines + INSTALL VERDICT present"
    sed -n 's/^\(OK\|UNAVAILABLE\|FAIL\) *: \([^:]*\):.*/   \1 \2/p' "$RUN/install-a.log" >> "$SUM"
else
    badl "B1: prerequisite reporting incomplete ($np result lines)"
    sed 's/^/   /' "$RUN/install-a.log" >> "$SUM"
fi
if grep -qE 'curl|wget|git clone|pip install|npm |ssh |scp ' "$RUN/install-a.log"; then
    badl "B2: network activity visible in installer output"
else
    pass "B2: no network activity in installer output (offline by construction)"
fi

# ---- C. determinism ----------------------------------------------------------
note
note "== C. determinism: same inputs -> same tree =="
PB="$RUN/prefix-b"
if sh "$INSTALL" --prefix "$PB" < /dev/null > "$RUN/install-b.log" 2>&1; then
    if diff -r "$PA" "$PB" > "$RUN/determinism-diff.txt" 2>&1; then
        pass "C1: two fresh installs byte-identical (diff -r clean; sorted copy, mtimes preserved, static quickstart/marker)"
    else
        badl "C1: install trees differ (see determinism-diff.txt)"
        head -20 "$RUN/determinism-diff.txt" | sed 's/^/   /' >> "$SUM"
    fi
else
    badl "C1: second install failed"
fi

# ---- D. offline static check ---------------------------------------------------
note
note "== D. offline: zero network commands in installer source =="
netcmd=$(grep -vE '^[[:space:]]*#' "$INSTALL" \
    | grep -cE '\b(curl|wget|nc|telnet|ssh|scp|rsync)\b|git[[:space:]]+clone|pip[[:space:]]+install' \
    || true)
if [ "$netcmd" = "0" ]; then
    pass "D1: no network command on any non-comment line (D1: ZERO network fetches; hard rule 5 / §11.4)"
else
    badl "D1: $netcmd network command(s) found in installer source"
fi

# ---- E. make install wrapper (D7) ------------------------------------------------
note
note "== E. make install wrapper =="
if make -n -C "$ROOT" install PREFIX="$RUN/prefix-e" 2>/dev/null | grep -q 'tools/install.sh'; then
    pass "E1: make install delegates to tools/install.sh (dry run)"
else
    badl "E1: make install does not delegate to tools/install.sh"
fi
PE="$RUN/prefix-e"
if make -C "$ROOT" install PREFIX="$PE" < /dev/null > "$RUN/install-e.log" 2>&1 \
        && [ -s "$PE/driver/beebcc.py" ] && [ -s "$PE/QUICKSTART" ]; then
    pass "E2: make install PREFIX=$PE works (driver + quickstart present)"
else
    badl "E2: make install failed"
    sed 's/^/   /' "$RUN/install-e.log" >> "$SUM"
fi

# ---- verdict ------------------------------------------------------------------------
note
if [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — $fail FAIL(s), $unavail UNAVAILABLE; see FAIL lines above."
    rc=1
elif [ "$unavail" -ne 0 ]; then
    note "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)."
    rc=1
else
    note "RUNNER VERDICT: PASS — install (D1) + make install wrapper (D7) verified: disposable-prefix tree complete, prerequisites explicit, deterministic, offline, wrapper delegates."
    rc=0
fi
exit "$rc"