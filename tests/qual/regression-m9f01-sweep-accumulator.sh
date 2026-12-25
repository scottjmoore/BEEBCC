#!/bin/sh
# REG-M9F01-SWEEP-LOSS — M9-F01 regression (CRITICAL, M9 corrective
# Phase 1; EXTENDED by the Fix-A package, v1.0.27): the exhaustive
# sweep verification must verify EVERY result.
#
# Finding (audit M9-F01): fixtures/sweep-pairs.c folded the per-row
# result stream into 32-bit shift-1 registers (b = (b << 1) + r mod
# 2^32). A result r at position y contributes r * 2^(255-y) mod 2^32 —
# EXACTLY ZERO whenever 255-y >= 32 (y <= 223): a 224-position dead
# window per row. Audit repro: adding `if (y < 224u) r_add += 1u;`
# corrupts 57,344 of 65,536 additions and the pipeline still reported
# SWEEP-DIAG: MATCH / SWEEPS VERDICT: PASS. sweep-oracle.py MIRRORED
# the same lossy spec — the "independent" oracle was not independent.
#
# FIX (Fix-A, v1.0.27): checksum accumulation REMOVED from the pairs
# path; PRIMARY verification is now EXACT TUPLE-BY-TUPLE — every one
# of the 65,536 results per op is emitted (4 hex) and compared
# individually against the independent oracle (expected values from
# C/target semantics: u8 promotes to int, * widened u16*u16 since
# 255*255=65025 is int16 UB, & exact, + exact in int). EVERY result
# contributes to verification by construction: any single-pair change
# alters the compared stream (no aggregation, no dead window — the
# y<224 dead window no longer exists as a concept).
#
# First-principles expectation (plan §5 M9.3: "Retain enough data to
# reveal swapped rows or compensating errors" — every result must
# contribute to verification):
#   L1  the exact y<224 audit reproduction (full run-sweeps matrix,
#       O0+O2) MUST be DETECTED (runner verdict FAIL)          [preserved]
#   L2  the correct program MUST pass (verdict PASS)           [preserved]
#
# Owner-specified negative controls (Fix-A extension): incorrect
# arithmetic results injected INTO THE ACTUAL TARGET PROGRAM
# (source-level, DISPOSABLE copies — committed fixtures never
# modified), before output generation and aggregation — not merely
# modified generated observation frames. Each source-level leg runs
# BOTH O0 and O2 (targeted: affected op only); every injected defect
# MUST produce an explicit FAIL (rc=1 + the intended SWEEP-DIAG
# class: MISMATCH@ for value corruption, OBSERVED-LENGTH for stream
# length corruption — never a crash/infra rc). Legitimate UNMODIFIED
# controls must PASS (N0 targeted control + L2 full control).
#
#   N0   clean targeted control (op '+', O2)                 PASS rc=0
#   N2   first pair (0,0)                                    FAIL
#   N3   last pair (255,255)                                 FAIL
#   N4/N5/N6 row x=7 first/middle/last position (y=0/128/255) FAIL
#   N7..N16 y positions 0,1,31,32,127,128,223,224,254,255
#         (QA closure: 223 = dead-window boundary, 224 = visible
#         window start — both classes detected by the exact design) FAIL
#   N17  entire corrupted row (x=5)                          FAIL
#   N18  multiple corrupted rows (x=5, x=200)                FAIL
#   N19  swapped result positions ((10,10)<->(10,11), op '+';
#         note: for '&' the pair values are EQUAL (10&10==10&11) —
#         swapping equal values is semantically invisible, so the
#         swap NC uses '+' where 20 != 21)                    FAIL
#   N20  compensating arithmetic errors ((5,100)+1, (5,200)-1 —
#         row sum preserved, tuple stream diverges)          FAIL
#   N21/N22/N23 wrong +, *, & results (op-specific, (12,12))  FAIL
#   N24  missing result (emit skipped at (40,40))            FAIL
#   N25  duplicated result (emitted twice at (41,41))        FAIL
#   N26  wrong iteration count (x loop 255 -> 'F' frame)     FAIL
#   N27/N28 truncated / malformed observation stream
#         (frame-level NCs on DISPOSABLE hex copies — owner-
#         permitted class)                                   FAIL
#
# Fails against c6a0dcf by design (L1: the corrupted program PASSES
# there — preserved evidence artifacts/qual-m9-phase1/
# regression-f01-run-c6a0dcf.txt). Do NOT wire into the routine M3
# suite yet; intended Phase-3 wiring: harness-integrity leg.
# Runtime ~35 min (25 source-level legs x O0+O2 targeted tuple runs
# ~60 s each + two full run-sweeps matrix runs ~3 min each).
# Usage: regression-m9f01-sweep-accumulator.sh [ALL|L1|L2|<leg-name>]
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage,
#       3 = environment unavailable.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
VENV="$ROOT/build/qual-venv/bin/python"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
ONLY="${1:-ALL}"

[ -x "$VENV" ] && [ -x "$NM" ] || {
    echo "REG-M9F01: UNAVAILABLE (need build/qual-venv + build/toolchain)" >&2
    exit 3; }
"$VENV" -c 'import py65' 2>/dev/null || {
    echo "REG-M9F01: UNAVAILABLE (py65 not importable)" >&2; exit 3; }

W="$ROOT/build/qual-regression/$(date -u +%Y%m%dT%H%M%SZ)-$$-f01"
mkdir -p "$W/tree/build" "$W/nc" || exit 2
# disposable tree = working-tree contents of TRACKED files (never the
# committed tree itself; committed fixtures are never modified)
git -C "$ROOT" ls-files -z | tar --null -T - -cf - | tar -x -C "$W/tree" || exit 2
ln -s "$ROOT/build/qual-venv" "$W/tree/build/qual-venv"
ln -s "$ROOT/build/toolchain" "$W/tree/build/toolchain"
T="$W/tree"
PAIRS="$T/tests/qual/fixtures/sweep-pairs.c"
ORACLE="$T/tests/qual/sweep-oracle.py"
ADAPTER="$T/tests/qual/adapter-py65.py"
DRIVER="$T/driver/beebcc.py"
[ -f "$PAIRS" ] || { echo "REG-M9F01: fixture missing in archive" >&2; exit 2; }
cp "$PAIRS" "$W/sweep-pairs.clean.c" || exit 2

restore() { cp "$W/sweep-pairs.clean.c" "$PAIRS"; }

# inject_after_r <ton 1|2|3> <C code> — insert AFTER the result
# computation of op ton (source-level, before output generation).
inject_after_r() {
    python3 - "$PAIRS" "$1" "$2" <<'PYEOF'
import sys
p, ton, code = sys.argv[1], sys.argv[2], sys.argv[3]
anchors = {
    "1": "            r = (uint32_t)(int)((uint8_t)x + (uint8_t)y);\n",
    "2": "            r = (uint32_t)((uint16_t)x * (uint16_t)y);\n",
    "3": "            r = (uint32_t)(int)((uint8_t)x & (uint8_t)y);\n",
}
src = open(p).read()
a = anchors[ton]
assert src.count(a) == 1, "anchor not found for op " + ton
open(p, "w").write(src.replace(a, a + code + "\n"))
PYEOF
}

# inject_swap — swap the results of (10,10) and (10,11) (op-agnostic;
# used with op '+' where the values differ)
inject_swap() {
    python3 - "$PAIRS" <<'PYEOF'
import sys
p = sys.argv[1]
src = open(p).read()
decl = "static void emit_hex(uint32_t v, int nbytes)\n"
assert src.count(decl) == 1
src = src.replace(decl,
    "static uint32_t sw_hold;\nstatic int sw_armed;\n\n" + decl)
anchor = "            r = (uint32_t)(int)((uint8_t)x + (uint8_t)y);\n"
assert src.count(anchor) == 1
code = ("            if (x == 10u && y == 10u) { sw_hold = r; sw_armed = 1; }\n"
        "            else if (x == 10u && y == 11u && sw_armed) {"
        " uint32_t sw_t = r; r = sw_hold; sw_hold = sw_t; sw_armed = 0; }\n")
open(p, "w").write(src.replace(anchor, anchor + code))
PYEOF
}

# inject_replace <line-substr> <replacement> — replace one emitted line
inject_replace() {
    python3 - "$PAIRS" "$1" "$2" <<'PYEOF'
import sys
p, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
src = open(p).read()
assert src.count(old) == 1, "replace-target not found"
open(p, "w").write(src.replace(old, new))
PYEOF
}

PASSN=0; FAILN=0
res() { # res <name> <ok yes|no> <detail>
    if [ "$2" = yes ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s%s\n' "$1" "$3"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s%s\n' "$1" "$3"
    fi
}

# tuple_leg <name> <ton> <cfgs> <expect-rc> <diag-grep>
#   targeted tuple run: build op ton at each cfg, adapter (fail-closed:
#   rc must be 0 — an injected defect must be caught by the COMPARISON,
#   an adapter crash would mask it and fails the leg loudly), oracle
#   tuple-by-tuple compare; expect rc + diagnostic class.
tuple_leg() {
    name=$1; ton=$2; cfgs=$3; exprc=$4; diag=$5
    case $ton in 1) opsym="+" ;; 2) opsym="*" ;; 3) opsym="&" ;; esac
    ok=yes; detail=""
    for cfg in $cfgs; do
        case $cfg in
            O0) opt=-O0; lim=90000000 ;;
            O2) opt=-O2; lim=40000000 ;;
        esac
        d="$W/nc/$name-$cfg"; mkdir -p "$d" || { ok=no; detail="$detail $cfg:mkdir"; continue; }
        ( cd "$T" && python3 driver/beebcc.py -mtarget=model-b -mmode=7 "$opt" \
            -fno-lto "-DPAIRS_TUPLE_OP=$ton" tests/qual/fixtures/sweep-pairs.c \
            -o "$d/t.bin" ) > "$d/build.log" 2>&1
        if [ $? -ne 0 ] || [ ! -s "$d/t.bin" ]; then
            ok=no; detail="$detail $cfg:BUILD-FAIL"; continue
        fi
        am=$("$NM" "$d/t.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
        if [ "$(echo "$am" | grep -c .)" != 1 ]; then
            ok=no; detail="$detail $cfg:SYMBOL-AMBIGUITY"; continue
        fi
        "$VENV" "$ADAPTER" --bin "$d/t.bin" --load 0x1900 \
            --after-main "$am" --limit "$lim" > "$d/ad.json" 2> "$d/ad.err"
        arc=$?
        if [ $arc -ne 0 ]; then
            ok=no; detail="$detail $cfg:ADAPTER-rc=$arc (injection must be caught by the comparison, not the adapter)"
            continue
        fi
        python3 -c "import json;open('$d/hex.txt','w').write(json.load(open('$d/ad.json'))['captured_hex'])"
        python3 "$ORACLE" tuples --op "$opsym" \
            --observed-file "$d/hex.txt" > "$d/cmp.txt" 2>&1
        trc=$?
        detail="$detail $cfg:rc=$trc"
        if [ "$trc" != "$exprc" ] || ! grep -q "$diag" "$d/cmp.txt"; then
            ok=no
        fi
    done
    res "$name" "$ok" "$detail"
}

run_sweeps() { # run_sweeps <tag>
    ( cd "$T" && sh tests/qual/run-sweeps.sh \
        --ev "$W/ev-$1" --build "$W/build-$1" ) > "$W/sweeps-$1.log" 2>&1
    echo $?
}

leg() { # leg <name> — run only if ALL or name matches ONLY
    [ "$ONLY" = "ALL" ] || [ "$ONLY" = "$1" ]
}

if leg L1; then
    restore
    inject_after_r 1 "            if (y < 224u) r += 1u; /* REGRESSION M9-F01: exact audit dead-window reproduction (57,344 of 65,536 additions corrupted) */"
    rc=$(run_sweeps l1-corrupt)
    ok=$([ "$rc" = 1 ] && grep -q "SWEEPS VERDICT: FAIL" "$W/sweeps-l1-corrupt.log" && echo yes || echo no)
    res "L1 corrupted sweep (exact y<224 reproduction) must be DETECTED" "$ok" " (rc=$rc)"
    restore
fi
if leg L2; then
    restore
    rc=$(run_sweeps l2-clean)
    ok=$([ "$rc" = 0 ] && grep -q "SWEEPS VERDICT: PASS" "$W/sweeps-l2-clean.log" && echo yes || echo no)
    res "L2 correct sweep must PASS" "$ok" " (rc=$rc)"
fi
if leg N0-clean-control; then
    restore
    tuple_leg "N0-clean-control" 1 "O2" 0 "SWEEP-DIAG: MATCH"
fi

# ---- owner-specified source-level NC matrix (each O0 + O2) ------------------
if leg N2-first-pair; then
    restore
    inject_after_r 1 "            if (x == 0u && y == 0u) r += 1u; /* REGRESSION M9-F01 */"
    tuple_leg "N2-first-pair" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N3-last-pair; then
    restore
    inject_after_r 1 "            if (x == 255u && y == 255u) r += 1u; /* REGRESSION M9-F01 */"
    tuple_leg "N3-last-pair" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N4-row-first-pos; then
    restore
    inject_after_r 1 "            if (x == 7u && y == 0u) r += 1u; /* REGRESSION M9-F01 */"
    tuple_leg "N4-row-first-pos" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N5-row-middle-pos; then
    restore
    inject_after_r 1 "            if (x == 7u && y == 128u) r += 1u; /* REGRESSION M9-F01 */"
    tuple_leg "N5-row-middle-pos" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N6-row-last-pos; then
    restore
    inject_after_r 1 "            if (x == 7u && y == 255u) r += 1u; /* REGRESSION M9-F01 */"
    tuple_leg "N6-row-last-pos" 1 "O0 O2" 1 "MISMATCH@"
fi

# y positions 0,1,31,32,127,128,223,224,254,255 — QA closure: 223 is
# the old dead-window boundary, 224 the visible-window start (the exact
# design detects BOTH classes; the lossy accumulator detected neither).
for yp in 0 1 31 32 127 128 223 224 254 255; do
    if leg "N7-y$yp"; then
        restore
        inject_after_r 1 "            if (y == ${yp}u) r += 1u; /* REGRESSION M9-F01: y position $yp */"
        tuple_leg "N7-y$yp" 1 "O0 O2" 1 "MISMATCH@"
    fi
done

if leg N17-whole-row; then
    restore
    inject_after_r 1 "            if (x == 5u) r += 1u; /* REGRESSION M9-F01: entire row */"
    tuple_leg "N17-whole-row" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N18-multi-row; then
    restore
    inject_after_r 1 "            if (x == 5u || x == 200u) r += 1u; /* REGRESSION M9-F01: multiple rows */"
    tuple_leg "N18-multi-row" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N19-swapped-positions; then
    restore
    inject_swap
    tuple_leg "N19-swapped-positions" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N20-compensating; then
    restore
    inject_after_r 1 "            if (x == 5u && y == 100u) r += 1u; /* REGRESSION M9-F01: compensating pair */"
    inject_after_r 1 "            if (x == 5u && y == 200u) r -= 1u; /* compensating error — row sum preserved */"
    tuple_leg "N20-compensating" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N21-wrong-plus; then
    restore
    inject_after_r 1 "            if (x == 12u && y == 12u) r += 1u; /* REGRESSION M9-F01: wrong + result */"
    tuple_leg "N21-wrong-plus" 1 "O0 O2" 1 "MISMATCH@"
fi
if leg N22-wrong-mul; then
    restore
    inject_after_r 2 "            if (x == 12u && y == 12u) r += 1u; /* REGRESSION M9-F01: wrong * result */"
    tuple_leg "N22-wrong-mul" 2 "O0 O2" 1 "MISMATCH@"
fi
if leg N23-wrong-and; then
    restore
    inject_after_r 3 "            if (x == 12u && y == 12u) r += 1u; /* REGRESSION M9-F01: wrong & result */"
    tuple_leg "N23-wrong-and" 3 "O0 O2" 1 "MISMATCH@"
fi
if leg N24-missing-result; then
    restore
    inject_replace "            emit_hex(r, 2);" \
        "            if (!(x == 40u && y == 40u)) emit_hex(r, 2); /* REGRESSION M9-F01: missing result */"
    tuple_leg "N24-missing-result" 1 "O0 O2" 1 "OBSERVED-LENGTH"
fi
if leg N25-duplicate-result; then
    restore
    inject_replace "            emit_hex(r, 2);" \
        "            emit_hex(r, 2); if (x == 41u && y == 41u) emit_hex(r, 2); /* REGRESSION M9-F01: duplicated result */"
    tuple_leg "N25-duplicate-result" 1 "O0 O2" 1 "OBSERVED-LENGTH"
fi
if leg N26-wrong-iteration-count; then
    restore
    inject_replace "    for (x = 0; x < 256u; x++) {" \
        "    for (x = 0; x < 255u; x++) { /* REGRESSION M9-F01: wrong iteration count */"
    tuple_leg "N26-wrong-iteration-count" 1 "O0 O2" 1 "OBSERVED-LENGTH"
fi

# ---- frame-level NCs (owner-permitted class; DISPOSABLE hex copies) ----------
if leg N27-truncated-stream; then
    restore
    d="$W/nc/N27-clean-O2"; mkdir -p "$d"
    ( cd "$T" && python3 driver/beebcc.py -mtarget=model-b -mmode=7 -O2 \
        -fno-lto "-DPAIRS_TUPLE_OP=1" tests/qual/fixtures/sweep-pairs.c \
        -o "$d/t.bin" ) > "$d/build.log" 2>&1
    am=$("$NM" "$d/t.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    "$VENV" "$ADAPTER" --bin "$d/t.bin" --load 0x1900 --after-main "$am" \
        --limit 40000000 > "$d/ad.json" 2> "$d/ad.err"
    python3 -c "import json;open('$d/hex.txt','w').write(json.load(open('$d/ad.json'))['captured_hex'])"
    python3 -c "open('$d/hex-trunc.txt','w').write(open('$d/hex.txt').read()[:-2])"
    python3 "$ORACLE" tuples --op + --observed-file "$d/hex-trunc.txt" \
        > "$d/cmp.txt" 2>&1
    trc=$?
    ok=$([ "$trc" = 1 ] && grep -q "OBSERVED-LENGTH" "$d/cmp.txt" && echo yes || echo no)
    res "N27-truncated-stream" "$ok" " (rc=$trc)"
fi
if leg N28-malformed-stream; then
    restore
    d="$W/nc/N28-clean-O2"; mkdir -p "$d"
    ( cd "$T" && python3 driver/beebcc.py -mtarget=model-b -mmode=7 -O2 \
        -fno-lto "-DPAIRS_TUPLE_OP=1" tests/qual/fixtures/sweep-pairs.c \
        -o "$d/t.bin" ) > "$d/build.log" 2>&1
    am=$("$NM" "$d/t.elf" 2>/dev/null | awk '$3=="__after_main"{print $1}')
    "$VENV" "$ADAPTER" --bin "$d/t.bin" --load 0x1900 --after-main "$am" \
        --limit 40000000 > "$d/ad.json" 2> "$d/ad.err"
    python3 -c "import json;h=json.load(open('$d/ad.json'))['captured_hex'];open('$d/hex-bad.txt','w').write(h[:100] + 'Z' + h[101:])"
    python3 "$ORACLE" tuples --op + --observed-file "$d/hex-bad.txt" \
        > "$d/cmp.txt" 2>&1
    trc=$?
    ok=$([ "$trc" = 1 ] && grep -q "invalid-hex" "$d/cmp.txt" && echo yes || echo no)
    res "N28-malformed-stream" "$ok" " (rc=$trc)"
fi

restore
echo "REG-M9F01-SWEEP-LOSS: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN (workspace $W)"
[ "$FAILN" = 0 ] || exit 1
exit 0