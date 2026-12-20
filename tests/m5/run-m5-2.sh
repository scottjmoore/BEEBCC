#!/bin/sh
# BeebCC M5-2 leg runner — sideways RAM API (docs/m5-plan.md D4; PLAN.md §8
# M5 notes 3-5; recon §3 documentation-gap closure BY MEASUREMENT).
#
# STANDALONE development evidence: /tmp/opencode/beebcc-check/ ONLY — no
# legs.conf edit, no suite wiring (that is M5-5, D7), no artifacts/ writes.
# Conventions: tests/m5/run-m5-1.sh + suite v4 (--jobs-compatible: no
# shared state, fresh evidence names, stdin isolation < /dev/null,
# parse guard, rc>=128 = FAIL, exit 0/1/3).
#
# LEGS:
#   A. builds + lib compile (sdprobe, sd-bound+lib, sd-abs)
#   B. beebjit -master boundary suite (sd-bound): FAILURES=0 + END tokens
#   C. bank-config notes (note 3): -swram only ADDs banks under -master
#      (config.c presets 4-7) — missing/non-contiguous NOT exercisable;
#      EPRESENT path = single &44 bit test (code inspection); occupied
#      config covered by the R2 EALLOC guard inside sd-bound.
#   D. dual-emulator RUN:
#      D1 beebjit -master sd-abs: absolute write aw=42 + read REJECTED
#         (fatal "Illegal address") — measured mapping confirmation.
#      D2 B-Em -m10: sd-abs breakpoint probe (sd_abs_done reached only if
#         the absolute read survives) + sd-bound breakpoint run (screen
#         dump at sd_bound_done). B-Em mos320.rom slot 9 == beebjit
#         dfs.rom byte-identical (dea28edb) — a difference isolates
#         emulator window/paging hardware, not ROM version.
#
# Usage: sh tests/m5/run-m5-2.sh   (override run dir: M52_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos"
NM="$TC/bin/llvm-nm"
BJJ="$ROOT/build/upstream/beebjit"
BEM="${BEEBCC_BEM:-}"  # user-supplied B-Em tree (BEEBCC_BEM); empty => explicit UNAVAILABLE
# Absolute-path normalization (2026-12-20 suite fix): runners pass $BEM as the
# m0run CWD tree AND reference $BEM/b-em inside the command string — a relative
# BEEBCC_BEM becomes unresolvable after cd (exit 127 = §9 FAIL).
if [ -n "$BEM" ]; then BEM=$(cd "$BEM" 2>/dev/null && pwd || printf '%s' "$BEM"); fi
# (g) suite-speedup knob: per-slot B-Em HOME isolation; default = documented
# local prerequisite (launcher pattern).
BEMHOME="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
if [ -n "$BEMHOME" ] && [ -d "$BEMHOME" ]; then BEMHOME=$(cd "$BEMHOME" && pwd); fi
BEMCFG="$BEMHOME/.config/b-em/b-em.cfg"
BEMROM="$BEM/roms/os/mos320.rom"
# (f) suite-speedup knob: measured-safe beebjit fast trio (launcher pattern;
# guest-observable gate — M5-1 adoption is an M5-5 decision).
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
SD="$ROOT/tests/m5/sideways"
SDLIB="$ROOT/lib/src/bbc-sideways.c"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M52_RUN:-/tmp/opencode/beebcc-check/m52-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$PWD/$RUN";; esac
# M6-E00: payload base from the manifest (owner directive 2026-12-18: &E00)
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' \
    "$ROOT/targets/master128/manifest.txt" | head -1)
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }
# REVIEW FIX 2026-12-19: B-Em tree is user-supplied (BEEBCC_BEM env;
# hard rule 5 — no hardcoded home). Unset -> the borrowed ROM source
# and B-Em sections are unavailable: explicit UNAVAILABLE + PARTIAL
# (§3:78/§9), never a confusing "ROM missing: /roms/..." FAIL.
if [ -z "$BEM" ]; then
    unav "BEEBCC_BEM unset — B-Em tree + borrowed ROM source unavailable (user-supplied prerequisite); export BEEBCC_BEM=<b-em tree> to enable"
    note "RUNNER VERDICT: PARTIAL (B-Em/ROM coverage unavailable — recorded, not a pass, §9)"
    exit 3
fi

bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }

{
    echo "# M5-2 leg summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; lib: lib/src/bbc-sideways.c (pseudo-first)"
    echo "# Run dir: $RUN (dev evidence — /tmp only, no suite wiring)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
note "   compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"

# parse guard (suite v4): required tools present
guard_ok=1
command -v python3 >/dev/null 2>&1 || { guard_ok=0; badl "guard: python3 not on PATH"; }
for t in "$ROOT/tools/mkssd.py" "$ROOT/tools/m0run.sh" "$ROOT/tools/m1check.py"; do
    [ -e "$t" ] || { guard_ok=0; badl "guard: missing $t"; }
done
[ "$guard_ok" -eq 1 ] && pass "guard: required tools present"

# ROM hash prefixes (M5-1 pattern — prefix mismatch FAILS the run)
BJJ_MOS_EXP=3ddd234b
BJJ_DFS_EXP=dea28edb
BEM_MOS_EXP=8336c2e3
bjj_mos="$BJJ/roms/mos3.20/mos.rom"
bjj_dfs="$BJJ/roms/mos3.20/dfs.rom"
romok=1
for pair in "$bjj_mos:$BJJ_MOS_EXP" "$bjj_dfs:$BJJ_DFS_EXP" "$BEMROM:$BEM_MOS_EXP"; do
    f=${pair%%:*}; exp=${pair##*:}
    if [ -f "$f" ]; then
        h=$(sha256sum "$f" | cut -d' ' -f1)
        case "$h" in "$exp"*) ;; *) romok=0; badl "ROM hash $f: $h (want prefix $exp)" ;; esac
        note "   ROM $(basename "$f"): $h"
    else
        romok=0; badl "ROM missing: $f"
    fi
done
[ "$romok" -eq 1 ] && pass "ROM hashes match M5-1 records (mos.rom/dfs.rom/mos320.rom)"

# ---- A. builds -----------------------------------------------------------------
note
note "== A. builds: sdprobe + sd-bound(+lib) + sd-abs for master128 =="
mkdir -p "$RUN/a"
if bc -mtarget=master128 -mmode=7 -O0 "$SD/sdprobe.c" -o "$RUN/a/sdprobe.bin"; then
    pass "A1: sdprobe.c builds"
else
    badl "A1: sdprobe.c build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bc -mtarget=master128 -mmode=7 -O0 "$SD/sd-bound.c" "$SDLIB" -o "$RUN/a/sdbound.bin"; then
    [ -s "$RUN/a/sdbound.bin" ] && [ -f "$RUN/a/sdbound.elf" ] \
        && pass "A2: sd-bound + lib/src/bbc-sideways.c build (.bin + .elf)" \
        || { badl "A2: sd-bound build artifacts missing"; }
else
    badl "A2: sd-bound build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bc -mtarget=master128 -mmode=7 -O0 "$SD/sd-abs.c" -o "$RUN/a/sdabs.bin"; then
    pass "A3: sd-abs (absolute-mode probe) builds"
else
    badl "A3: sd-abs build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- B. boundary suite on beebjit ------------------------------------------------
note
note "== B. beebjit -master boundary suite (sd-bound): FAILURES=0 + END =="
strip_bjj() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
}
DISC_B="$RUN/m52-bound.ssd"
BOOT_B=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN SDB')
if [ ! -x "$BJJ/beebjit" ]; then
    unav "B: beebjit not found at build/upstream/beebjit — run not performed (not a pass)"
elif ! python3 "$ROOT/tools/mkssd.py" build -o "$DISC_B" -t "SDB" --boot "$BOOT_B" \
        "SDB:$M128LOAD:$M128LOAD:$RUN/a/sdbound.bin" > "$RUN/mkssd-b.txt" 2>&1 \
        || [ ! -s "$DISC_B" ]; then   # §9 pre-launch path validation: build succeeded but empty => skip
    badl "B: disc build failed/empty"; sed 's/^/   /' "$RUN/mkssd-b.txt" >> "$SUM"
else
    brc=0
    M0RUN_EXPECTED="M5-2 boundary suite: discovery/reserve/zero-len/round-trip/final-byte/header/overflow/bank/copy/restoration checks; FAILURES=0 + SD-BOUND END" \
        sh "$ROOT/tools/m0run.sh" "$RUN/bjj-bound" 90 "$BJJ" -- \
        ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 "$DISC_B" -cycles 60000000
    brc=$?
    if [ "$brc" -ne 0 ] && [ -f "$RUN/bjj-bound/stderr.txt" ] && grep -aq "BAILING" "$RUN/bjj-bound/stderr.txt"; then
        note "BAIL bjj-bound: host-side startup bail (ASLR) — retrying into FRESH RUNDIR"
        M0RUN_EXPECTED="M5-2 boundary suite (retry)" \
            sh "$ROOT/tools/m0run.sh" "$RUN/bjj-bound-retry" 90 "$BJJ" -- \
            ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 "$DISC_B" -cycles 60000000
        brc=$?
        RUNDIR="$RUN/bjj-bound-retry"
    else
        RUNDIR="$RUN/bjj-bound"
    fi
    if [ "$brc" -eq 0 ]; then
        strip_bjj "$RUNDIR/stdout.txt" "$RUNDIR/stdout-assert.txt"
        python3 "$ROOT/tools/m1check.py" "$RUNDIR/stdout-assert.txt" \
            'SD-BOUND END:1' 'FAILURES=0:1' 'BAD:0' > "$RUNDIR/m1check.txt" 2>&1
        if [ $? -eq 0 ]; then
            pass "B: beebjit -master boundary suite GREEN (FAILURES=0, END x1, no BAD)"
        else
            badl "B: beebjit -master boundary suite:"
            sed 's/^/   /' "$RUNDIR/m1check.txt" >> "$SUM"
            grep -a 'BAD\|FAILURES=' "$RUNDIR/stdout-assert.txt" | sed 's/^/   /' >> "$SUM"
            # Suite-driven recorded edit (M5-5 dispatch): the m5-sideways suite
            # leg records the PROVEN-INHERENT W3/X2 limitation as PARTIAL under
            # the suite's discrepancy convention (recorded, NOT a pass; exit-3).
            # GATED on the recorded inherent signature (FAILURES=2 = W3+X2 only,
            # M5-2c threshold sweep): any other failure count (new regression,
            # crash, wording change) -> signature absent -> suite leg FAILs ->
            # noticed (fail-safe, m2-files precedent). Tests/expectations and
            # the verdict line are UNTOUCHED: the runner still exits 1 with
            # "RUNNER VERDICT: FAIL"; W3/X2 still recorded as BAD above.
            if grep -aq 'FAILURES=2' "$RUNDIR/stdout-assert.txt"; then
                note "   W3/X2 discrepancy recorded for the director — PROVEN INHERENT DFS SRAM 1.04 limitation (M5-2c; docs/m5-acceptance-map.md row 5): low-memory .bss prime buffer triggers the DFS directory state machine; library unchanged; failing expectations preserved. Suite treatment: verdict-mode discrepancy -> leg PARTIAL (recorded, NOT a pass)."
            fi
        fi
    else
        badl "B: beebjit -master boundary run failed (exit $brc — §9: timeout/crash/missing fails the run)"
    fi
fi

# ---- C. bank-config notes (note 3) -------------------------------------------------
note
note "== C. bank configurations (note 3) =="
note "   beebjit -swram <bank> only ADDs sideways banks; -master presets 4-7"
note "   (config.c config_apply_master_128_mos320) — missing/non-contiguous"
note "   configs NOT exercisable under -master. EPRESENT path = single &44 bit"
note "   test (code inspection). Occupied config covered by sd-bound R2"
note "   (re-reserve => EALLOC; re-issuing *SRDATA on an allocated bank is FATAL)."
pass "C: bank-config coverage documented (limits honest)"

# ---- D. dual-emulator RUN ----------------------------------------------------------
note
note "== D. dual-emulator: D1 beebjit sd-abs + D2 B-Em -m10 probes =="

# --- D1: beebjit sd-abs (absolute read rejection confirmation) ---
DISC_A="$RUN/m52-abs.ssd"
BOOT_A=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN SDA')
if [ ! -x "$BJJ/beebjit" ]; then
    unav "D1: beebjit not found — run not performed (not a pass)"
elif ! python3 "$ROOT/tools/mkssd.py" build -o "$DISC_A" -t "SDA" --boot "$BOOT_A" \
        "SDA:$M128LOAD:$M128LOAD:$RUN/a/sdabs.bin" > "$RUN/mkssd-a.txt" 2>&1 \
        || [ ! -s "$DISC_A" ]; then   # §9 pre-launch path validation: build succeeded but empty => skip
    badl "D1: disc build failed/empty"; sed 's/^/   /' "$RUN/mkssd-a.txt" >> "$SUM"
else
    M0RUN_EXPECTED="M5-2 absolute probe: ABS W aw=42 (write accepted) + fatal Illegal address (read rejected) + no SD-ABS END" \
        sh "$ROOT/tools/m0run.sh" "$RUN/bjj-abs" 90 "$BJJ" -- \
        ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 "$DISC_A" -cycles 60000000
    arc=$?
    if [ "$arc" -eq 0 ]; then
        strip_bjj "$RUN/bjj-abs/stdout.txt" "$RUN/bjj-abs/stdout-assert.txt"
        python3 "$ROOT/tools/m1check.py" "$RUN/bjj-abs/stdout-assert.txt" \
            'ABS W aw=42:1' 'Illegal address:1' 'SD-ABS END:0' > "$RUN/bjj-abs/m1check.txt" 2>&1
        if [ $? -eq 0 ]; then
            pass "D1: beebjit absolute write aw=42 + read REJECTED (fatal Illegal address; no END) — mapping confirmed"
        else
            badl "D1: beebjit absolute probe tokens:"
            sed 's/^/   /' "$RUN/bjj-abs/m1check.txt" >> "$SUM"
        fi
    else
        badl "D1: beebjit absolute run failed (exit $arc — §9)"
    fi
fi

# --- D2: B-Em -m10 (sd-abs breakpoint probe + sd-bound breakpoint run) ---
if [ ! -x "$BEM/b-em" ]; then
    unav "D2: B-Em binary not found at $BEM/b-em — run not performed (not a pass)"
elif [ ! -d "$BEMHOME/.config/b-em" ]; then
    unav "D2: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — run not performed (not a pass)"
elif [ ! -s "$DISC_A" ]; then
    unav "D2: disc missing/empty ($DISC_A — D1 build leg did not produce it) — B-Em probe skipped (not a pass; §9 pre-launch path validation)"
else
    bem_cfg_verify() {
        if grep -q '^model=3' "$BEMCFG" 2>/dev/null && grep -q '^vdfsenable=false' "$BEMCFG" 2>/dev/null; then
            note "   cfg verify $1: model=3 + vdfsenable=false OK"
            return 0
        fi
        note "   cfg verify $1: MISMATCH — attempting restore"
        sed -i 's/^model=.*/model=3/; s/^vdfsenable=.*/vdfsenable=false/' "$BEMCFG" 2>/dev/null
        if grep -q '^model=3' "$BEMCFG" && grep -q '^vdfsenable=false' "$BEMCFG"; then
            note "   cfg restore OK"
            return 0
        fi
        note "   cfg RESTORE FAILED — B-Em runs invalid as master128 evidence"
        return 1
    }
    # B-Em dump filter + ASCII extraction (M5-1 E2 pattern)
    bem_dump_txt() { python3 - "$1" <<'PYEOF'
import re, sys
txt = ''
for line in open(sys.argv[1]):
    m = re.match(r'^([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})', line)
    if m:
        txt += bytes(int(x, 16) for x in m.group(2).split()).decode('latin1')
sys.stdout.write(txt)
PYEOF
    }
    if ! bem_cfg_verify "before"; then
        unav "D2: cfg verify FAILED — B-Em runs NOT performed (not a pass)"
    else
        # OUT-OF-SCOPE OBSERVATION (not a runner leg): sd-bound on B-Em
        # -m10 TIMED OUT (guest death mid-suite, no dump) — B-Em differs
        # from beebjit on some transfer; recorded in the report, follow-up
        # scope. The director-specified D2 leg is the sd-abs absolute-read
        # probe ONLY, two-sided: the probe establishes a fact, either
        # outcome is a recorded result.
        # D2: sd-abs breakpoint probe (sd_abs_done reached ONLY if the
        # absolute read survives; MOS-error death => no breakpoint hit =>
        # m0run timeout; dump WITHOUT "ABS R aw=" => read did not complete)
        AD=$( "$NM" "$RUN/a/sdabs.elf" 2>/dev/null | awk '$3=="sd_abs_done"{print $1}' )
        if [ -z "$AD" ]; then
            badl "D2: sd_abs_done marker missing — B-Em absolute probe not performed"
        else
            rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
            CMDS="$RUN/bem-abs-cmds.txt"
            {
                printf 'b %s\n' "$(printf '%X' "$((16#$AD))")"
                printf 'c\n'
                printf 'm 7C00\nm 7D00\nm 7E00\nm 7F00\n'
                printf 'bclear 0\nq\n'
            } > "$CMDS"
            M0RUN_EXPECTED="B-Em model_10 absolute probe: 'ABS R aw=' on screen => read survived (differs); timeout/no-ABS-R => read rejected (agrees with beebjit)" \
                sh "$ROOT/tools/m0run.sh" "$RUN/bem-abs" 45 "$BEM" -- \
                sh -c "printf 'exec $CMDS\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m10 -autoboot -disc $DISC_A -debug -sp9"
            emrc=$?
            cp "$BEMHOME/.config/b-em/b-emlog.txt" "$RUN/bem-abs/b-emlog.txt" 2>/dev/null || true
            bem_cfg_verify "after-abs"
            if [ -f "$RUN/bem-abs/stdout.txt" ]; then
                python3 - "$RUN/bem-abs/stdout.txt" "$RUN/bem-abs/bem-dump.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
pat = re.compile(rb"^([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})")
out = []
for line in open(src, 'rb').read().splitlines():
    m = pat.match(line)
    if m:
        out.append(m.group(1) + b" : " + m.group(2))
open(dst, 'wb').write(b"\n".join(out) + (b"\n" if out else b""))
PYEOF
                bem_dump_txt "$RUN/bem-abs/bem-dump.txt" > "$RUN/bem-abs/bem-ascii.txt" 2>/dev/null || true
            fi
            if [ "$emrc" -ne 0 ]; then
                # §9: a failed launch (exit != 0, incl. 127) is a FAILED run —
                # it is NOT evidence of guest behaviour and must never be
                # counted as "agrees with beebjit". (2026-12-20 fix: the
                # relative-BEEBCC_BEM bug made emrc=127 land here and the old
                # else-branch scored it a PASS — false pass, corrected.)
                badl "D2: B-Em run failed (exit $emrc — §9) — run not completed; no verdict possible (a failed launch is NOT 'agrees with beebjit')"
            elif grep -aq "unable to open exec file" "$RUN/bem-abs/stdout.txt" 2>/dev/null; then
                # Defense-in-depth (2026-12-20): emrc can be 0 with an invalid
                # run (B-Em console-EOF continue) — a missing exec file means
                # the guest never ran the probe; neither verdict is possible.
                badl "D2: B-Em could not open its exec file — run invalid (§9); probe never executed"
            elif [ -f "$RUN/bem-abs/bem-ascii.txt" ] && grep -aq 'ABS R aw=' "$RUN/bem-abs/bem-ascii.txt"; then
                note "D2 VERDICT: B-Em absolute read SURVIVED ('ABS R aw=' on screen) — DIFFERS from beebjit (rejected); emulator difference recorded"
                pass "D2: B-Em absolute probe — read survived (differs from beebjit; recorded)"
            elif grep -aq 'SD-ABS\|ABS W aw=' "$RUN/bem-abs/bem-ascii.txt" 2>/dev/null; then
                # Positive control (2026-12-20 audit B5): absence-as-agreement
                # is only valid when the dump PROVES the guest ran — SD-ABS
                # banner / ABS W aw=42 write marker must be present.
                note "D2 VERDICT: B-Em absolute read did NOT complete (no 'ABS R aw=' on screen; emrc=0; guest-run evidence SD-ABS/ABS W present) — AGREES with beebjit (fatal Illegal address); guest died at the MOS error"
                pass "D2: B-Em absolute probe — read rejected (agrees with beebjit; recorded)"
            else
                badl "D2: B-Em dump shows NO guest-run evidence (no SD-ABS/ABS W) — absence-as-agreement invalid without a positive control (§9); run inconclusive"
            fi
        fi
    fi
fi

# ---- verdict ---------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — lib builds; boundary suite GREEN on beebjit; absolute mapping confirmed on BOTH emulators; bank-config limits documented."
    rc=0
elif [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — see FAIL lines above."
    rc=1
else
    note "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)."
    rc=3
fi
cat "$SUM"
exit "$rc"