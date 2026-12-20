#!/bin/sh
# BeebCC shadow-mode work package — -mmode=128..135 validation matrix
# (owner directive 2026-12-18: "Mode numbers +128 are shadow enabled modes
# which set HIMEM to &8000 and allow larger programs on the Master 128").
#
# Evidence basis (cite, don't re-derive):
#   MRM 'Shadow Screen' (references/Master_Reference_Manual.txt:7236):
#     "Use of MODE 128 to 135 instead of MODE 0 to 7 results in the use of
#     a section of memory for the screen separate from the main area of
#     RAM. This allows more room for user programs."
#   MRM:1179: "the BASIC variable HIMEM will always have the value &8000
#     when LYNNE is used" — exclusive ceiling 0x8000 for ALL of 128..135.
#   MRM CMOS 'MODE <0-7,128-135>' (~:7250); *SHADOW / OSBYTE &72 (:7024-45)
#     — the machine-mode flag is orthogonal to driver -mshadow (API
#     selection, M5-1 D2); the COMBINATION -mmode=128 -mshadow is valid.
#   master128 load base &E00 (manifest) -> shadow capacity
#     0x8000 - 0xE00 = 29,184 B (+1,024 over MODE 7's 28,160).
#   PLAN §6 shadow-mode row pending director amendment (owner directive
#   2026-12-18).
#
# Legs:
#   A. acceptance: master128 -mmode=128/135/0/7 build OK; shadow report
#      rows (ceiling 0x8000, capacity 29,184, provenance.shadow_mode)
#   B. negatives: model-b + shadow mode dies; 136/8/99/-1 die; duplicate
#      -mmode= still dies
#   C. combination: -mmode=128 -mshadow accepted (orthogonality)
#   D. report rows: shadow provenance + governed_by cite; MODE 7 unchanged
#   E. regression: examples/filedemo.c model-b (untouched tree)
#   F. optional beebjit -master: boot chain MODE 128 + *RUN (UNAVAILABLE
#      honestly if the emulator path is missing)
#
# Conventions: tests/m5/run-m5-1.sh (set -u, note(), PASS/FAIL/UNAVAILABLE,
# fresh run dir, stdin isolation). §9: timeout/crash/missing = FAILED;
# first failing run kept — never weakened to pass.
#
# Usage: sh tests/m5/run-m5-6-shadowmodes.sh
#   (override run dir: SHADOWMODES_RUN=...; default artifacts/m5-shadowmodes/<stamp>)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos"
BJJ="$ROOT/build/upstream/beebjit"
MANIFEST="$ROOT/targets/master128/manifest.txt"
# M6-E00 owner directive: master128 load base &E00 — scratch-disc specs track it.
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST" | head -1)
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${SHADOWMODES_RUN:-$ROOT/artifacts/m5-shadowmodes/$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }
jf() { python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."):
    r = r[int(k)] if isinstance(r, list) else r[k]
print(r)' "$1" "$2" 2>/dev/null; }
ccheck() { # <label> <expect-substring> <args...> — nonzero + explained
    lab=$1; exp=$2; shift 2
    if bc "$@"; then
        badl "B $lab: expected nonzero exit, got 0"
    elif grep -q "$exp" "$RUN/.last-stderr.txt"; then
        pass "B $lab: nonzero + explained"
    else
        badl "B $lab: nonzero but no '$exp' explanation"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
}

{
    echo "# Shadow-modes summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; report: tools/memory-report.py"
    echo "# Run dir: $RUN (evidence — artifacts/m5-shadowmodes/)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
note "   compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"

# ---- A. acceptance builds (master128) -----------------------------------------
note
note "== A. acceptance: -mmode=128/135/0/7 build OK (master128) =="
mkdir -p "$RUN/a"
for m in 128 135 0 7; do
    if bc -mtarget=master128 "-mmode=$m" -O0 "$ROOT/tests/m1/hello.c" \
            -o "$RUN/a/m$m.bin"; then
        # Per-mode report copy (the -o dir's memory-report.json is
        # overwritten by the next build; the copies are the evidence).
        cp "$RUN/a/memory-report.json" "$RUN/a/m$m.report.json" 2>/dev/null \
            || badl "A: m$m report missing after build"
        pass "A: master128 -mmode=$m build OK"
    else
        badl "A: master128 -mmode=$m build failed"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
done
# A-report rows: shadow ceiling/capacity/provenance (m128 copy)
rep="$RUN/a/m128.report.json"
if [ "$(jf "$rep" provenance.mode)" = "128" ] \
    && [ "$(jf "$rep" provenance.shadow_mode)" = "True" ] \
    && [ "$(jf "$rep" capacity.mode_ceiling)" = "0x8000" ] \
    && [ "$(jf "$rep" capacity.capacity_bytes)" = "29184" ]; then
    pass "A: -mmode=128 report — mode=128 shadow_mode=true ceiling=0x8000 capacity=29184 (0x8000-0xE00)"
else
    badl "A: shadow report fields wrong (mode=$(jf "$rep" provenance.mode) shadow=$(jf "$rep" provenance.shadow_mode) ceil=$(jf "$rep" capacity.mode_ceiling) cap=$(jf "$rep" capacity.capacity_bytes))"
fi

# ---- B. negative matrix ----------------------------------------------------------
note
note "== B. negatives: model-b shadow mode, out-of-range, duplicate =="
ccheck "model-b -mmode=128" "requires -mtarget=master128" \
    -mtarget=model-b -mmode=128 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"
ccheck "model-b -mmode=135" "requires -mtarget=master128" \
    -mtarget=model-b -mmode=135 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"
ccheck "-mmode=136" "invalid" \
    -mtarget=master128 -mmode=136 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"
ccheck "-mmode=8" "invalid" \
    -mtarget=master128 -mmode=8 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"
ccheck "-mmode=99" "invalid" \
    -mtarget=master128 -mmode=99 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"
ccheck "-mmode=-1" "invalid" \
    -mtarget=master128 -mmode=-1 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"
ccheck "duplicate -mmode=" "duplicate" \
    -mtarget=master128 -mmode=7 -mmode=2 "$ROOT/tests/m1/hello.c" -o "$RUN/x.bin"

# ---- C. combination (orthogonality) ------------------------------------------------
note
note "== C. combination: -mmode=128 -mshadow accepted (machine mode + API flag) =="
mkdir -p "$RUN/c"
if bc -mtarget=master128 -mmode=128 -mshadow -O0 "$ROOT/tests/m1/hello.c" \
        -o "$RUN/c/comb.bin"; then
    if [ "$(jf "$RUN/c/memory-report.json" provenance.shadow_api)" = "True" ] \
        && [ "$(jf "$RUN/c/memory-report.json" provenance.shadow_mode)" = "True" ]; then
        pass "C: -mmode=128 -mshadow combination OK — shadow_api + shadow_mode both recorded"
    else
        badl "C: combination build OK but shadow provenance incomplete"
    fi
else
    badl "C: -mmode=128 -mshadow combination rejected (must be valid)"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- D. report rows: MODE 7 unchanged; governed_by cite ------------------------------
note
note "== D. report rows: MODE 7 unchanged; shadow governed_by cite =="
rep7="$RUN/a/m7.report.json"
if [ "$(jf "$rep7" provenance.mode)" = "7" ] \
    && [ "$(jf "$rep7" capacity.mode_ceiling)" = "0x7c00" ] \
    && [ "$(jf "$rep7" capacity.capacity_bytes)" = "28160" ] \
    && ! python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); sys.exit(0 if "shadow_mode" in r["provenance"] else 1)' "$rep7" 2>/dev/null; then
    pass "D: MODE 7 unchanged — ceiling 0x7c00 capacity 28160, no shadow_mode field"
else
    badl "D: MODE 7 report regressed (mode=$(jf "$rep7" provenance.mode) ceil=$(jf "$rep7" capacity.mode_ceiling) cap=$(jf "$rep7" capacity.capacity_bytes))"
fi
# Rebuild m128 into its own dir for the governed_by check (A copies kept too).
mkdir -p "$RUN/d"
if bc -mtarget=master128 -mmode=128 -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/d/m128.bin" \
    && grep -q "MRM 'Shadow Screen'" "$RUN/d/memory-report.json"; then
    pass "D: shadow report governed_by cites MRM 'Shadow Screen' + pending PLAN §6 row"
else
    badl "D: shadow governed_by cite missing"
fi

# ---- E. regression: model-b example (untouched tree) -----------------------------------
note
note "== E. regression: examples/filedemo.c model-b =="
mkdir -p "$RUN/e"
if bc -mtarget=model-b -O0 "$ROOT/examples/filedemo.c" -o "$RUN/e/filedemo.ssd"; then
    boot=$(jf "$RUN/e/filedemo.meta.json" boot_chain)
    case "$boot" in
        *"MODE 7"*) pass "E: model-b filedemo build OK (boot chain MODE 7 — M4 surface unchanged)" ;;
        *) badl "E: filedemo boot chain unexpected: $boot" ;;
    esac
else
    badl "E: model-b filedemo regression failed"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- F. optional beebjit -master: MODE 128 boot chain ----------------------------------
note
note "== F. optional beebjit -master: boot chain MODE 128 + *RUN =="
if [ ! -x "$BJJ/beebjit" ]; then
    unav "F: beebjit not found at build/upstream/beebjit — run not performed (not a pass)"
else
    DISC="$RUN/sm128.ssd"
    # MOS 3.20 needs the *FX RS423 route (M5-1 pattern); MODE 128 is a
    # valid Master command — the driver passes the mode number through.
    BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 128\r*RUN HELLO\rPRINT 6*7')
    if python3 "$ROOT/tools/mkssd.py" build -o "$DISC" -t "SM128" --boot "$BOOT" \
            "HELLO:$M128LOAD:$M128LOAD:$RUN/a/m128.bin" > "$RUN/mkssd.txt" 2>&1 \
        && python3 "$ROOT/tools/mkssd.py" read "$DISC" >> "$RUN/mkssd.txt" 2>&1 \
        && [ -s "$DISC" ]; then
        pass "F0: scratch disc built + read-back (boot: *FX2,1 *FX3,5 *BASIC MODE 128 *RUN HELLO PRINT 6*7)"
    else
        badl "F0: disc build/read-back failed/empty"; sed 's/^/   /' "$RUN/mkssd.txt" >> "$SUM"
    fi
    # §9 pre-launch path validation: never consume emulator time on a missing/empty disc.
    if [ -s "$DISC" ]; then
    M0RUN_EXPECTED="master128 shadow-mode run: MODE 128 boot, Hello x1, PRINT 6*7 -> 42" \
        sh "$ROOT/tools/m0run.sh" "$RUN/bjj" 90 "$BJJ" -- \
        ./beebjit -master -headless -terminal -autoboot -disc0 "$DISC" -cycles 40000000
    brc=$?
    if [ "$brc" -eq 0 ]; then
        # strip beebjit host-log lines (M5-1 pattern) — assertion copy only
        python3 - "$RUN/bjj/stdout.txt" "$RUN/bjj/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
        python3 "$ROOT/tools/m1check.py" "$RUN/bjj/stdout-assert.txt" \
            'Hello from BeebCC!:1' '42:1' > "$RUN/bjj/m1check.txt" 2>&1
        if [ $? -eq 0 ]; then
            pass "F: beebjit -master RUN with MODE 128 — Hello x1, 42 x1"
        else
            badl "F: beebjit MODE 128 stream assertions:"
            sed 's/^/   /' "$RUN/bjj/m1check.txt" >> "$SUM"
        fi
    else
        badl "F: beebjit run failed (exit $brc — §9: timeout/crash/missing fails the run)"
    fi
    else
        badl "F: disc missing/empty ($DISC) — run skipped (not a pass; §9 pre-launch path validation)"
    fi
fi

# ---- verdict ----------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — -mmode=128..135 validation matrix + report rows verified; MODE 7 unchanged; beebjit MODE 128 boot qualified."
    rc=0
elif [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — see FAIL lines above."
    rc=1
else
    note "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)."
    rc=1
fi
cat "$SUM"
exit "$rc"
