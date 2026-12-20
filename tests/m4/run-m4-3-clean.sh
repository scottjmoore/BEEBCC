#!/bin/sh
# BeebCC M4-3 leg runner — clean-install verification (§8:198/204 M4 subset;
# D1 acceptance: DISPOSABLE prefix, no root; toolchain = local prerequisite).
#
# Conventions: tests/m4/run-m4-1.sh pattern (set -u, note(), PASS/FAIL/
# UNAVAILABLE verdicts, fresh run dir, stdin isolation, m0run.sh recorder,
# beebjit ASLR bail-retry). Suite evidence-dir knob: M43C_RUN (suite sets
# it to a snapshot-relative path so the summary glob stays stable —
# legs.conf). §9: timeout/crash/missing = FAILED; skipped/unavailable are
# never passes. Verdict convention: any FAIL => FAIL rc 1; any
# UNAVAILABLE => PARTIAL rc 1 (run-m4-1 convention); else PASS rc 0.
#
# Legs:
#   A. install to a FRESH disposable prefix (rc 0; tree spot-check)
#   B. BOTH examples build through the INSTALLED tree (installed driver +
#      installed examples; BEEBCC_TOOLCHAIN = local prerequisite):
#      fileutil .ssd mode 7 (6-artifact set + FITS), sprite-demo .bin
#      mode 2 (4-artifact set + FITS, footprint <= capacity MEASURED)
#   C. BOTH run OFFLINE through the installed tree on beebjit (fresh disc
#      per emulator leg; m1check expected + negatives). Emulator
#      prerequisites missing => explicit UNAVAILABLE (not passes).
#   D. neg-oversize through the INSTALLED driver: exit 1 + OVERFLOW +
#      report-only dir (stale discipline) — §8:198 "fails clearly"
#      through the installed surface.
#   E. offline record: zero network access by construction (D1 installer +
#      offline build/run). BOUNDARY: the FULL two-clean-build binary-diff
#      clean-install criterion is M8 (§12:286) — recorded here, NOT
#      pre-empted.
#
# Usage: sh tests/m4/run-m4-3-clean.sh < /dev/null   (override: M43C_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
INSTALL="$ROOT/tools/install.sh"
TC="$ROOT/build/toolchain/llvm-mos"
BJJDIR="$ROOT/build/upstream/beebjit"
BJJ="$BJJDIR/beebjit"
# (f) suite-speedup knob (owner directive 2026-12-17): BEEBCC_BEEBJIT_FAST=1
# adds the beebjit fast trio (host-speed CPU; the -cycles budget is unchanged):
#   -fast                         run CPU at host speed (beebjit 0.9.8)
#   -accurate                     keep peripherals cycle-driven: bare -fast
#                                 drops accurate mode -> wall-clocked VIAs
#                                 (smoke-measured: guest output diverges)
#   -opt bbc:cycles-per-run=4000  housekeeping at the normal-mode rate
#                                 (2MHz/500Hz); bare -fast uses 1M/pass ->
#                                 RS423 tick starvation (smoke: banner lost)
# Default OFF: BJJFAST empty -> invocation byte-for-byte as before.
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
DFSROM="$BJJDIR/roms/DFS-0.9.rom"
CYC=40000000               # M4-2a proven cycle budget
TMO=90                     # M4-2a proven timeout (emulator runs)
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M43C_RUN:-/tmp/opencode/beebcc-check/m43-clean-dev-$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

# installed-tree invocations (stdin isolation — suite invariant)
PREFIX="$RUN/prefix"
IBC() { BEEBCC_TOOLCHAIN="$TC" python3 "$PREFIX/driver/beebcc.py" "$@" \
        < /dev/null > "$RUN/.last-stdout.txt" 2> "$RUN/.last-stderr.txt"; }
jf() { python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."):
    r = r[int(k)] if isinstance(r, list) else r[k]
print(r)' "$1" "$2" 2>/dev/null; }
# strip beebjit HOST log lines from the assertion basis — run-m4-2's exact
# python pattern (MID-LINE interleaving: "…FILEUTIinfo:instruction:…\n" —
# the match removes the host substring AND its trailing newline, stitching
# the interrupted program-output line back together; line-based filtering
# fails on mid-line hits — found by dev testing, §9 honest). Raw
# stdout.txt kept.
strip_host_logs() {
    python3 - "$1/stdout.txt" "$1/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
}
# beebjit run: FRESH RUNDIR + ASLR bail-retry (launcher 5c / run-m4-2 pattern).
run_bjj_case() {   # run_bjj_case BASE EXPECTED DISK [extra flags...]
    base=$1; RUN_EXPECTED=$2; disc=$3; shift 3
    rid="$base-1"
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$RUN/$rid" \
        "$TMO" "$BJJDIR" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$CYC" "$@" \
        > "$RUN/$rid.wrap.log" 2>&1
    RUN_RC=$?
    RUN_FINAL="$RUN/$rid"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$RUN/$rid/stderr.txt" ] \
            && grep -aq "BAILING" "$RUN/$rid/stderr.txt"; then
        rid="$base-2"
        note "BAIL $base-1: host-side startup bail (ASLR mmap) — retrying into FRESH RUNDIR $base-2"
        sed 's/^/   /' "$RUN/$base-1/stderr.txt" >> "$SUM"
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$RUN/$rid" \
            "$TMO" "$BJJDIR" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$CYC" "$@" \
            > "$RUN/$rid.wrap.log" 2>&1
        RUN_RC=$?
        RUN_FINAL="$RUN/$rid"
    fi
    note "   $rid: beebjit exit $RUN_RC"
    strip_host_logs "$RUN_FINAL"
}

{
    echo "# M4-3 clean-install leg summary — $(date -u +%FT%TZ)"
    echo "# Clean-install criterion: §8:198/204 M4 subset (D1: disposable prefix,"
    echo "# toolchain = local prerequisite). FULL two-clean-build binary-diff"
    echo "# criterion = M8 (§12:286) — boundary recorded, NOT pre-empted."
    echo "# Run dir: $RUN (dev evidence: /tmp; suite: M43C_RUN snapshot-relative)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
note "   toolchain prerequisite: $TC (local — NOT installed by the installer, D1)"

# ---- A. fresh disposable install -------------------------------------------
note
note "== A. install to a fresh disposable prefix =="
if sh "$INSTALL" --prefix "$PREFIX" < /dev/null > "$RUN/install.log" 2>&1; then
    pass "A1: install.sh --prefix $PREFIX exit 0 ($(grep -c '^component:' "$RUN/install.log") components)"
else
    badl "A1: install.sh failed"
    sed 's/^/   /' "$RUN/install.log" >> "$SUM"
fi
[ -s "$PREFIX/driver/beebcc.py" ] && [ -s "$PREFIX/QUICKSTART" ] \
    && pass "A2: installed tree spot-check (driver + quickstart)" \
    || badl "A2: installed tree incomplete (driver/QUICKSTART missing)"

if [ ! -x "$TC/bin/mos-bbc-clang" ]; then
    unav "B/C/D: pinned toolchain prerequisite missing ($TC) — builds/runs not performed (not passes)"
else
    # ---- B. both examples build through the INSTALLED tree -----------------
    note
    note "== B. examples build through the INSTALLED tree (§8:198) =="
    mkdir -p "$RUN/build/fu" "$RUN/build/sp"
    FU_EXP=$(cat "$PREFIX/examples/fileutil.expected")
    SP_EXP=$(cat "$PREFIX/examples/sprite-demo.expected")
    if IBC -mtarget=model-b -mmode=7 -O0 "$PREFIX/examples/fileutil.c" \
            -o "$RUN/build/fu/fileutil.ssd"; then
        pass "B1: installed driver builds fileutil .ssd mode 7 exit 0"
    else
        badl "B1: installed driver fileutil build failed"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
    ok=1
    for f in fileutil.ssd fileutil.img fileutil.elf fileutil.map \
             fileutil.meta.json memory-report.json; do
        [ -s "$RUN/build/fu/$f" ] || { ok=0; badl "B2: missing $RUN/build/fu/$f"; }
    done
    st=$(jf "$RUN/build/fu/memory-report.json" checks.status)
    [ "$st" = "FITS" ] || { ok=0; badl "B2: report status=$st (expected FITS)"; }
    [ "$(jf "$RUN/build/fu/fileutil.meta.json" files.0.name)" = "FILEUTI" ] \
        || { ok=0; badl "B2: meta name unexpected (7-char truncation)"; }
    [ "$ok" -eq 1 ] && pass "B2: fileutil 6-artifact set exact; FITS; meta FILEUTI"

    if IBC -mtarget=model-b -mmode=2 -O0 "$PREFIX/examples/sprite-demo.c" \
            -o "$RUN/build/sp/sprite-demo.bin"; then
        pass "B3: installed driver builds sprite-demo .bin mode 2 exit 0"
    else
        badl "B3: installed driver sprite-demo build failed"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
    ok=1
    for f in sprite-demo.bin sprite-demo.elf sprite-demo.map memory-report.json; do
        [ -s "$RUN/build/sp/$f" ] || { ok=0; badl "B4: missing $RUN/build/sp/$f"; }
    done
    st=$(jf "$RUN/build/sp/memory-report.json" checks.status)
    cap=$(jf "$RUN/build/sp/memory-report.json" capacity.capacity_bytes)
    fp=$(jf "$RUN/build/sp/memory-report.json" sizes.runtime_footprint_bytes)
    [ "$st" = "FITS" ] || { ok=0; badl "B4: report status=$st (expected FITS)"; }
    if [ -n "$fp" ] && [ -n "$cap" ] && [ "$fp" -le "$cap" ] 2>/dev/null; then
        :
    else
        ok=0; badl "B4: footprint $fp > ceiling $cap"
    fi
    [ "$ok" -eq 1 ] && pass "B4: sprite-demo 4-artifact set exact; FITS; footprint $fp <= ceiling $cap MEASURED"

    # ---- C. both run offline through the installed tree -------------------
    note
    note "== C. examples run OFFLINE through the installed tree (beebjit) =="
    if [ -x "$BJJ" ] && [ -s "$DFSROM" ]; then
        # fileutil: FRESH disc copy (save creates PATTERN; -writeable)
        mkdir -p "$RUN/c1/disc"
        cp "$RUN/build/fu/fileutil.ssd" "$RUN/c1/disc/FILEUTI.ssd"
        # Pre-launch path validation (§9): never consume emulator time on a missing/empty disc.
        if [ ! -s "$RUN/c1/disc/FILEUTI.ssd" ]; then
            badl "C1: FILEUTI.ssd missing/empty after cp — beebjit run skipped (not a pass)"
        else
            run_bjj_case bjj-fileutil \
                "PASSING case: FILEUTI round trip — expected line once; negatives R=00 / CAT-MISS a=01 absent; exit 0" \
                "$RUN/c1/disc/FILEUTI.ssd" -writeable
            if [ "$RUN_RC" -eq 0 ]; then
                if python3 "$ROOT/tools/m1check.py" "$RUN_FINAL/stdout-assert.txt" \
                        "$FU_EXP:1" 'R=00:0' 'CAT-MISS a=01:0' \
                        > "$RUN_FINAL/m1check.txt" 2>&1; then
                    pass "C1: fileutil beebjit m1check — expected line x1 + negatives absent"
                    sed 's/^/   /' "$RUN_FINAL/m1check.txt" | tail -4 >> "$SUM"
                else
                    badl "C1: fileutil beebjit m1check FAIL"
                    sed 's/^/   /' "$RUN_FINAL/m1check.txt" >> "$SUM"
                fi
            else
                badl "C1: fileutil beebjit exit $RUN_RC (§9: timeout/crash = FAILED run)"
            fi
        fi

        # sprite: disc wrap via the INSTALLED mkssd; boot route (a) MODE 7
        # (M4-2a/2b precedent; read-only program — no -writeable)
        mkdir -p "$RUN/c2/disc"
        SPRITE_BOOT=$(printf '*BASIC\rMODE 7\r*RUN SPRITE')
        if python3 "$PREFIX/tools/mkssd.py" build -o "$RUN/c2/disc/SPRITE.ssd" \
                -t "BEEBCC" --boot "$SPRITE_BOOT" \
                "SPRITE:0x1900:0x1900:$RUN/build/sp/sprite-demo.bin" \
                > "$RUN/c2/mkssd-build.txt" 2>&1; then
            pass "C2: SPRITE disc built via the INSTALLED mkssd (boot route (a) MODE 7)"
        else
            badl "C2: SPRITE disc build failed (installed mkssd)"
            sed 's/^/   /' "$RUN/c2/mkssd-build.txt" >> "$SUM"
        fi
        if [ -s "$RUN/c2/disc/SPRITE.ssd" ]; then
            run_bjj_case bjj-sprite \
                "PASSING case: SPRITE MODE 2 VDU render — expected line once; negatives PX=143 / PX=145 absent; exit 0" \
                "$RUN/c2/disc/SPRITE.ssd"
            if [ "$RUN_RC" -eq 0 ]; then
                if python3 "$ROOT/tools/m1check.py" "$RUN_FINAL/stdout-assert.txt" \
                        "$SP_EXP:1" 'PX=143:0' 'PX=145:0' \
                        > "$RUN_FINAL/m1check.txt" 2>&1; then
                    pass "C3: sprite-demo beebjit m1check — expected line x1 + PX negatives absent"
                    sed 's/^/   /' "$RUN_FINAL/m1check.txt" | tail -4 >> "$SUM"
                else
                    badl "C3: sprite-demo beebjit m1check FAIL"
                    sed 's/^/   /' "$RUN_FINAL/m1check.txt" >> "$SUM"
                fi
            else
                badl "C3: sprite-demo beebjit exit $RUN_RC (§9: timeout/crash = FAILED run)"
            fi
        else
            badl "C3: sprite-demo disc missing — run not performed"
        fi
    else
        unav "C1/C3: beebjit prerequisites missing ($BJJ / $DFSROM) — example runs not performed (not passes)"
    fi

    # ---- D. neg-oversize through the INSTALLED driver ------------------------
    note
    note "== D. neg-oversize through the installed driver (§8:198 fails clearly) =="
    mkdir -p "$RUN/build/neg"
    if IBC -mtarget=model-b -mmode=2 -O0 "$PREFIX/examples/neg-oversize/oversize.c" \
            -o "$RUN/build/neg/oversize.bin"; then
        badl "D1: overflow build unexpectedly succeeded"
    else
        pass "D1: installed driver exit 1 (overflow verdict)"
        listing=$(ls -A "$RUN/build/neg" | tr '\n' ' ')
        if [ "$listing" = "memory-report.json " ]; then
            pass "D2: dir contains ONLY memory-report.json (stale discipline)"
        else
            badl "D2: dir contents unexpected: $listing"
        fi
        st=$(jf "$RUN/build/neg/memory-report.json" checks.status)
        [ "$st" = "OVERFLOW" ] \
            && pass "D3: report status=OVERFLOW (diagnostics per §6:153)" \
            || badl "D3: report status=$st (expected OVERFLOW)"
    fi
fi

# ---- E. offline record -----------------------------------------------------------
note
note "== E. offline record =="
note "   zero network access by construction: D1 installer (zero fetches, static check in the install leg) + offline builds/runs (§3:78 after-bootstrap offline story)."
note "   BOUNDARY: the FULL clean-install criterion incl. two-clean-build binary-diff comparison = M8 (§12:286) — recorded, NOT pre-empted (M4 subset per §8:204)."

# ---- verdict ------------------------------------------------------------------------
note
if [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — $fail FAIL(s), $unavail UNAVAILABLE; see FAIL lines above."
    rc=1
elif [ "$unavail" -ne 0 ]; then
    note "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)."
    rc=1
else
    note "RUNNER VERDICT: PASS — clean-install verified: disposable-prefix install + both examples build AND run offline through the installed tree + oversized build fails clearly through the installed driver (M8 binary-diff boundary recorded)."
    rc=0
fi
exit "$rc"