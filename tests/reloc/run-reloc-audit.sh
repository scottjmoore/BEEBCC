#!/bin/sh
# BeebCC audit-regression runner — BEEBCC-Audit-1.0.4 findings 1 + 2
# (both Critical). Builder-only: NO emulator launch, NO disc boot, NO ROM
# dependency. The oversized fixture (oversize.c, ~26.4 KB load image) is
# used ONLY in rejection cases — the audit instruction "do not run the
# oversized demonstration image" is honoured: nothing here packages or
# boots it (a rejected build promotes no bootable artefact by design).
#
# Finding 1 — stale-output cleaner: preflight the COMPLETE destination
#   list before changing anything (refuse directories / symlinks / input
#   aliases / conflicting outputs); unique private staging dir; recursive
#   cleanup limited to this invocation's own directory; sentinels survive
#   BOTH successful and failing attempts; collision errors precede ANY
#   deletion; compile-only paths included; shared memory-report.json
#   ambiguity resolved by serialising builds per output directory.
# Finding 2 — self-relocation bounds: the SOURCE interval [L, L+file_size)
#   and the stub/entry (L + stub_offset) are bounded independently of the
#   destination footprint (incl. BSS + stack) against the active mode
#   ceiling before packaging; exact fit passes, one-byte excess rejects;
#   default and overridden L (-mload-base); modes 7 and 2; model-b and
#   master128; the report emits BOTH intervals; safe small relocation
#   cases stay green.
#
# Usage: sh tests/reloc/run-reloc-audit.sh [all|f1|f2]
# Exit:  0 = every selected leg PASS; 1 = any leg FAIL;
#        3 = UNAVAILABLE (prereq failure — never a pass).
set -u

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
BJJ="$ROOT/build/upstream/beebjit/beebjit"   # prereq probe only; never launched
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
EV="$ROOT/artifacts/self-relocation-impl/reloc-audit"
SUM="$EV/summary.txt"
WHICH=${1:-all}

mkdir -p "$EV" || exit 1
: > "$SUM"

note() { echo "$1" | tee -a "$SUM"; }
pass() { note "PASS $1"; }
fail() { note "FAIL $1"; FAILN=$((FAILN + 1)); }
unav() { note "UNAVAILABLE $1"; UNAVN=$((UNAVN + 1)); }
FAILN=0
UNAVN=0

{
    echo "# BeebCC audit-regression wave (BEEBCC-Audit-1.0.4 findings 1+2)"
    echo "# builder-only — no emulator launch, oversized fixture never booted"
    echo "# tree: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# dirty paths: $(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
} | tee -a "$SUM"

# ---- 0. prerequisites (rule 7: validate paths BEFORE use) ------------------
prereq_ok=1
for t in "$ROOT/driver/beebcc.py" "$ROOT/tools/memory-report.py" \
         "$ROOT/tests/reloc/oversize.c" "$ROOT/tests/m1/hello.c" \
         "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"; do
    [ -f "$t" ] || { fail "prereq missing: $t"; prereq_ok=0; }
done
[ "$prereq_ok" -eq 1 ] && pass "prereqs present (driver, report tool, fixtures, clang)"
if [ "$prereq_ok" -ne 1 ]; then
    note "PREREQUISITES FAILED — no leg launched (UNAVAILABLE, never a pass)"
    echo "RUNNER VERDICT: UNAVAILABLE (exit 3)" | tee -a "$SUM"
    exit 3
fi

# beebcc <args...> — run the driver, capture stdout+stderr into $OUTLOG.
OUTLOG=""
beebcc() {
    OUTLOG="$EV/last-driver.txt"
    python3 "$ROOT/driver/beebcc.py" "$@" < /dev/null > "$OUTLOG" 2>&1
}

# expect_reject <label> <message-fragment> — the last beebcc call must have
# failed nonzero with the fragment in its output.
expect_reject() {
    lbl=$1; frag=$2
    if [ "$RC" -eq 0 ]; then
        fail "$lbl: build SUCCEEDED — rejection missing"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
        return 1
    fi
    if grep -qi -- "$frag" "$OUTLOG"; then
        pass "$lbl: rejected rc=$RC, message matches '$frag'"
        return 0
    fi
    fail "$lbl: rc=$RC but message lacks '$frag': $(head -1 "$OUTLOG")"
    sed 's/^/   /' "$OUTLOG" >> "$SUM"
    return 1
}

# ============================================================================
# LEG f1 — audit finding 1: stale-output cleaner sentinel trees
# ============================================================================
leg_f1() {
    echo >> "$SUM"
    echo "== leg f1: finding 1 — destination preflight + sentinel survival ==" | tee -a "$SUM"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "f1" ] && return 0
    P="$EV/f1"
    rm -rf "$P"; mkdir -p "$P"
    H="$ROOT/tests/m1/hello.c"

    # F1.1 directory at the DERIVED map path (audit repro: dummy test.map/KEEP)
    d="$P/dirstage"; mkdir -p "$d/out/test.map"; echo KEEP > "$d/out/test.map/KEEP"
    echo OLD > "$d/out/test.bin"
    beebcc -mtarget=model-b -O0 "$H" -o "$d/out/test.bin"; RC=$?
    expect_reject "f1.1-map-dir" "director" \
        || fail "f1.1-map-dir: see above"
    [ -f "$d/out/test.map/KEEP" ] \
        && pass "f1.1: sentinel test.map/KEEP survives the failed preflight" \
        || { fail "f1.1: sentinel test.map/KEEP DELETED"; }
    [ -f "$d/out/test.bin" ] \
        && pass "f1.1: stale sibling test.bin untouched (preflight precedes deletion)" \
        || fail "f1.1: stale sibling test.bin deleted before the collision error"

    # F1.2 directory at the REPORT path
    d="$P/reportdir"; mkdir -p "$d/out/memory-report.json"; echo KEEP > "$d/out/memory-report.json/KEEP"
    beebcc -mtarget=model-b -O0 "$H" -o "$d/out/t2.bin"; RC=$?
    expect_reject "f1.2-report-dir" "director" \
        || fail "f1.2-report-dir: see above"
    [ -f "$d/out/memory-report.json/KEEP" ] \
        && pass "f1.2: sentinel memory-report.json/KEEP survives" \
        || fail "f1.2: sentinel memory-report.json/KEEP DELETED"

    # F1.3 legacy deterministic stage dir survives a SUCCESSFUL build
    d="$P/stagedir"; mkdir -p "$d/out/.beebcc-t3.stage"; echo KEEP > "$d/out/.beebcc-t3.stage/KEEP"
    beebcc -mtarget=model-b -O0 "$H" -o "$d/out/t3.bin"; RC=$?
    if [ "$RC" -ne 0 ]; then
        fail "f1.3: build with legacy stage sentinel failed (rc=$RC)"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
    elif [ -f "$d/out/.beebcc-t3.stage/KEEP" ]; then
        pass "f1.3: legacy .beebcc-t3.stage sentinel survives the successful build (private mkdtemp staging)"
    else
        fail "f1.3: legacy .beebcc-t3.stage sentinel DELETED by the successful build"
    fi

    # F1.4 symlink at the output path — refused, link + target intact
    d="$P/sym"; mkdir -p "$d/out"; echo REAL > "$d/outside.bin"
    ln -s ../outside.bin "$d/out/t4.bin"
    beebcc -mtarget=model-b -O0 "$H" -o "$d/out/t4.bin"; RC=$?
    expect_reject "f1.4-symlink" "symlink" || fail "f1.4-symlink: see above"
    [ -L "$d/out/t4.bin" ] && [ "$(cat "$d/outside.bin")" = REAL ] \
        && pass "f1.4: symlink + target intact" \
        || fail "f1.4: symlink or target damaged"

    # F1.5 input alias (compile-only accepts any -o): -o == an input
    d="$P/alias"; mkdir -p "$d"; cp "$H" "$d/probe.c"
    beebcc -mtarget=model-b -O0 -c "$d/probe.c" -o "$d/probe.c"; RC=$?
    expect_reject "f1.5-input-alias" "input" || fail "f1.5-input-alias: see above"
    cmp -s "$d/probe.c" "$H" \
        && pass "f1.5: aliased input file intact" \
        || fail "f1.5: aliased input file DAMAGED"

    # F1.6 compile-only: directory at the -o path
    d="$P/co"; mkdir -p "$d/out/probe.s"; echo KEEP > "$d/out/probe.s/KEEP"
    beebcc -mtarget=model-b -O0 -S "$H" -o "$d/out/probe.s"; RC=$?
    expect_reject "f1.6-compile-only-dir" "director" || fail "f1.6-compile-only-dir: see above"
    [ -f "$d/out/probe.s/KEEP" ] \
        && pass "f1.6: compile-only sentinel survives" \
        || fail "f1.6: compile-only sentinel DELETED"

    # F1.7 conflicting outputs: two destinations on ONE file (hardlink pair
    # inside the derived artifact set) — refused before any deletion
    d="$P/conflict"; mkdir -p "$d/out"; echo A > "$d/out/t7.bin"
    ln "$d/out/t7.bin" "$d/out/t7.elf"
    beebcc -mtarget=model-b -O0 "$H" -o "$d/out/t7.bin"; RC=$?
    expect_reject "f1.7-conflict" "same file" || fail "f1.7-conflict: see above"
    [ -f "$d/out/t7.bin" ] && [ -f "$d/out/t7.elf" ] \
        && pass "f1.7: conflicting-output pair intact" \
        || fail "f1.7: conflicting-output pair damaged"

    # F1.8 FAILING attempt (compile error) with directory sentinels: the
    # collision error precedes ANY deletion — stale file AND sentinels all survive
    d="$P/failmix"; mkdir -p "$d/out/test.map" "$d/out/memory-report.json" \
        "$d/out/.beebcc-t8.stage"
    echo KEEP > "$d/out/test.map/KEEP"
    echo KEEP > "$d/out/memory-report.json/KEEP"
    echo KEEP > "$d/out/.beebcc-t8.stage/KEEP"
    echo OLD > "$d/out/t8.bin"
    printf 'this is not C;\n' > "$d/bad.c"
    beebcc -mtarget=model-b -O0 "$d/bad.c" -o "$d/out/t8.bin"; RC=$?
    if [ "$RC" -eq 0 ]; then
        fail "f1.8: failing compile exited 0"
    elif grep -qi "director" "$OUTLOG"; then
        ok=1
        for f in test.map/KEEP memory-report.json/KEEP .beebcc-t8.stage/KEEP t8.bin; do
            [ -f "$d/out/$f" ] || { fail "f1.8: $f lost"; ok=0; }
        done
        [ "$ok" -eq 1 ] && pass "f1.8: failing attempt — collision error precedes deletion; sentinels + stale file survive"
    else
        fail "f1.8: failing attempt without a directory-refusal error: $(head -1 "$OUTLOG")"
    fi

    # F1.9 failing attempt WITHOUT directory sentinels: stale-output
    # discipline is PRESERVED (the stale regular file IS removed)
    d="$P/failplain"; mkdir -p "$d/out"; echo OLD > "$d/out/t9.bin"
    printf 'this is not C;\n' > "$d/bad.c"
    beebcc -mtarget=model-b -O0 "$d/bad.c" -o "$d/out/t9.bin"; RC=$?
    if [ "$RC" -eq 0 ]; then
        fail "f1.9: failing compile exited 0"
    elif [ ! -e "$d/out/t9.bin" ]; then
        pass "f1.9: stale-output discipline preserved (stale file removed on failure)"
    else
        fail "f1.9: stale file NOT removed on a clean failure"
    fi

    # F1.10 concurrent builds in one output dir serialise (fixed report name):
    # two background builds must not interleave — the final report belongs to
    # exactly one build (provenance.output), never a mix.
    d="$P/conc"; mkdir -p "$d/out"
    ( python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -O0 "$H" \
        -o "$d/out/ca.bin" < /dev/null > "$d/ca.log" 2>&1; echo $? > "$d/ca.rc" ) &
    PA=$!
    ( python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -O0 "$H" \
        -o "$d/out/cb.bin" < /dev/null > "$d/cb.log" 2>&1; echo $? > "$d/cb.rc" ) &
    PB=$!
    wait "$PA" "$PB" 2>/dev/null
    rca=$(cat "$d/ca.rc" 2>/dev/null); rcb=$(cat "$d/cb.rc" 2>/dev/null)
    if [ "$rca" = 0 ] && [ "$rcb" = 0 ] \
       && [ -f "$d/out/ca.bin" ] && [ -f "$d/out/cb.bin" ] \
       && [ -f "$d/out/memory-report.json" ]; then
        out=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['provenance']['output'])" "$d/out/memory-report.json" 2>/dev/null)
        case "$out" in
            *ca.bin|*cb.bin)
                pass "f1.10: concurrent builds serialised — report belongs to one build ($out)" ;;
            *)
                fail "f1.10: report provenance.output unexpected: $out" ;;
        esac
    else
        fail "f1.10: concurrent build legs rc=$rca/$rcb — artefacts missing"
        sed 's/^/   /' "$d/ca.log" "$d/cb.log" >> "$SUM" 2>/dev/null
    fi
}

# ============================================================================
# LEG f2 — audit finding 2: relocation source/entry/destination bounds
# ============================================================================
leg_f2() {
    echo >> "$SUM"
    echo "== leg f2: finding 2 — source interval + stub entry + footprint bounds ==" | tee -a "$SUM"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "f2" ] && return 0
    P="$EV/f2"
    rm -rf "$P"; mkdir -p "$P"
    H="$ROOT/tests/m1/hello.c"
    O="$ROOT/tests/reloc/oversize.c"

    # F2.1 oversized fixture, model-b default L, -mrelocate=0x400, .ssd —
    # MUST reject before packaging (audit repro class; isolated output dir;
    # the image is never booted — rejection happens before any disc exists).
    d="$P/oversize"; mkdir -p "$d/out"
    beebcc -mtarget=model-b -mrelocate=0x400 "$O" -o "$d/out/big.ssd"; RC=$?
    if [ "$RC" -eq 0 ]; then
        fail "f2.1: oversized reloc build SUCCEEDED — source interval unbounded"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
        note "   image size: $(stat -c %s "$d/out/big.img" 2>/dev/null || echo n/a)"
    else
        ok=1
        for a in big.ssd big.adl big.img big.elf big.map; do
            [ -e "$d/out/$a" ] && { fail "f2.1: bootable artefact promoted: $a"; ok=0; }
        done
        [ "$ok" -eq 1 ] && pass "f2.1: oversized image REJECTED before packaging (no .ssd/.adl/.img promoted)"
        grep -qiE "source|load" "$OUTLOG" \
            && pass "f2.1: rejection message names the source interval" \
            || fail "f2.1: rejection message lacks source-interval detail: $(head -1 "$OUTLOG")"
        note "   numbers: $(grep -m1 -E 'beebcc: error' "$OUTLOG" | head -c 400)"
    fi

    # Small-program explicit-L case (audit: 151 B at L=&7BF0 -> entry &7C30):
    # hello.c at L=&7BF0 — source end + stub entry past the &7C00 ceiling.
    d="$P/highl"; mkdir -p "$d/out"
    beebcc -mtarget=model-b -mload-base=0x7BF0 -mrelocate=0x0400 "$H" \
        -o "$d/out/hl.bin"; RC=$?
    expect_reject "f2.2-high-L" "source" || fail "f2.2-high-L: see above"
    [ ! -e "$d/out/hl.bin" ] \
        && pass "f2.2: no artefact on rejection" \
        || fail "f2.2: artefact promoted on rejection"

    # Destination footprint INCLUDING BSS + stack vs the MODE ceiling:
    # -mmode=2 (ceiling &3000) with a stack that pushes the footprint past
    # &3000 — lld's region (manifest &7C00) allows it; the mode ceiling
    # must reject BEFORE packaging.
    d="$P/stackmode"; mkdir -p "$d/out"
    beebcc -mtarget=model-b -mmode=2 -mrelocate=0x0400 -mstack-size=0x2C00 \
        "$H" -o "$d/out/sm.bin"; RC=$?
    expect_reject "f2.3-footprint-mode" "ceiling" || fail "f2.3-footprint-mode: see above"
    [ ! -e "$d/out/sm.bin" ] \
        && pass "f2.3: no artefact on footprint rejection" \
        || fail "f2.3: artefact promoted on footprint rejection"

    # ---- exact fit / one-byte-excess boundary (default L, model-b) --------
    # Measure the reloc image size at the default L, then place L so the
    # source interval ends EXACTLY at the ceiling (must pass), and one byte
    # past it (must reject). Image size is L-invariant (stub immediates are
    # fixed-width; __bbc_reloc_load_base emits no bytes).
    d="$P/exact"; mkdir -p "$d/out"
    beebcc -mtarget=model-b -O0 -mrelocate=0x0400 "$H" -o "$d/out/measure.bin"; RC=$?
    if [ "$RC" -ne 0 ]; then
        fail "f2.4-exact-fit: measurement build failed"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
    else
        S=$(stat -c %s "$d/out/measure.bin")
        LEXACT=$(printf '0x%x' $((0x7C00 - S)))
        note "   image size $S B -> exact-fit L=$LEXACT (source end == &7C00)"
        beebcc -mtarget=model-b -O0 -mload-base="$LEXACT" -mrelocate=0x0400 \
            "$H" -o "$d/out/exact.bin"; RC=$?
        if [ "$RC" -eq 0 ]; then
            st=$(python3 -c "
import json,sys
r=json.load(open(sys.argv[1]))
si=(r.get('relocation') or {}).get('source_interval') or {}
print(r['checks']['status'], si.get('end','?'))" "$d/out/memory-report.json" 2>/dev/null)
            case "$st" in
                "FITS 0x7c00")
                    pass "f2.4: exact fit ACCEPTED (source end == ceiling &7C00; report FITS)" ;;
                *)
                    fail "f2.4: exact fit verdict unexpected: '$st'" ;;
            esac
            # Report emits BOTH intervals (source [L,..) + destination [E,..)
            iv=$(python3 -c "
import json,sys
r=(json.load(open(sys.argv[1])).get('relocation') or {})
si=r.get('source_interval') or {}
ei=r.get('extent_interval') or {}
print(si.get('start','?'), si.get('end','?'),
      ei.get('start','?'), ei.get('end','?'))" "$d/out/memory-report.json" 2>/dev/null)
            if [ -n "$iv" ] && [ "$iv" != "? ? ? ?" ]; then
                # shellcheck disable=SC2086
                set -- $iv
                if [ "$1" = "$LEXACT" ] && [ "$2" = "0x7c00" ] && [ "$3" = "0x400" ]; then
                    pass "f2.5: report emits BOTH intervals (source $1-$2, dest $3-$4)"
                else
                    fail "f2.5: report intervals wrong: $iv"
                fi
            else
                fail "f2.5: report emits no source/dest intervals"
            fi
        else
            fail "f2.4: exact fit REJECTED (must pass): $(head -1 "$OUTLOG")"
        fi
        # one byte past the ceiling
        L1UP=$(printf '0x%x' $((0x7C00 - S + 1)))
        beebcc -mtarget=model-b -O0 -mload-base="$L1UP" -mrelocate=0x0400 \
            "$H" -o "$d/out/over.bin"; RC=$?
        if [ "$RC" -ne 0 ] && grep -qi "exceed" "$OUTLOG"; then
            pass "f2.6: one-byte excess REJECTED with excess detail (L=$L1UP)"
            [ ! -e "$d/out/over.bin" ] \
                && pass "f2.6: no artefact on one-byte-excess rejection" \
                || fail "f2.6: artefact promoted on one-byte-excess rejection"
        else
            fail "f2.6: one-byte excess not cleanly rejected (rc=$RC): $(head -1 "$OUTLOG")"
        fi
    fi

    # ---- different mode (MODE 2, ceiling &3000) ----------------------------
    d="$P/mode2"; mkdir -p "$d/out"
    beebcc -mtarget=model-b -mmode=2 -O0 -mrelocate=0x0400 "$H" \
        -o "$d/out/measure.bin"; RC=$?
    if [ "$RC" -ne 0 ]; then
        fail "f2.7-mode2: measurement build failed"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
    else
        S2=$(stat -c %s "$d/out/measure.bin")
        # over: L near &3000 so the source crosses the MODE 2 ceiling
        L2HI=$(printf '0x%x' $((0x3000 - S2 + 0x100)))
        beebcc -mtarget=model-b -mmode=2 -O0 -mload-base="$L2HI" -mrelocate=0x0400 \
            "$H" -o "$d/out/over2.bin"; RC=$?
        if [ "$RC" -ne 0 ]; then
            pass "f2.7: MODE 2 source overrun REJECTED (L=$L2HI, ceiling &3000)"
        else
            fail "f2.7: MODE 2 source overrun ACCEPTED — mode ceiling not applied to the source"
        fi
        # exact fit under MODE 2
        L2EX=$(printf '0x%x' $((0x3000 - S2)))
        beebcc -mtarget=model-b -mmode=2 -O0 -mload-base="$L2EX" -mrelocate=0x0400 \
            "$H" -o "$d/out/exact2.bin"; RC=$?
        if [ "$RC" -eq 0 ]; then
            st=$(python3 -c "
import json,sys
r=json.load(open(sys.argv[1]))
si=(r.get('relocation') or {}).get('source_interval') or {}
print(r['checks']['status'], si.get('end','?'))" "$d/out/memory-report.json" 2>/dev/null)
            case "$st" in
                "FITS 0x3000") pass "f2.8: MODE 2 exact fit ACCEPTED (source end == &3000)" ;;
                *) fail "f2.8: MODE 2 exact fit verdict unexpected: '$st'" ;;
            esac
        else
            fail "f2.8: MODE 2 exact fit REJECTED (must pass): $(head -1 "$OUTLOG")"
        fi
    fi

    # ---- master128 (second supported machine), explicit L ------------------
    d="$P/master"; mkdir -p "$d/out"
    beebcc -mtarget=master128 -mload-base=0x7BF0 -mrelocate=0x0400 "$H" \
        -o "$d/out/m.ssd"; RC=$?
    expect_reject "f2.9-master-high-L" "source" || fail "f2.9-master-high-L: see above"
    [ ! -e "$d/out/m.ssd" ] && [ ! -e "$d/out/m.adl" ] \
        && pass "f2.9: master128 rejection promoted no disc" \
        || fail "f2.9: master128 disc promoted on rejection"

    # ---- safe small relocation stays green (default L, both machines) ------
    d="$P/safe"; mkdir -p "$d/out"
    beebcc -mtarget=model-b -O0 -mrelocate=0x0400 "$H" -o "$d/out/s.bin"; RC=$?
    if [ "$RC" -eq 0 ] && grep -q "build OK" "$OUTLOG"; then
        pass "f2.10: safe model-b reloc build still passes (E=&0400, L=&1900)"
    else
        fail "f2.10: safe model-b reloc build broke (rc=$RC)"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
    fi
    beebcc -mtarget=master128 -O0 -mrelocate=0x0400 "$H" -o "$d/out/sm.ssd"; RC=$?
    if [ "$RC" -eq 0 ] && grep -q "build OK" "$OUTLOG"; then
        pass "f2.11: safe master128 reloc build still passes (E=&0400, L=&0E00)"
    else
        fail "f2.11: safe master128 reloc build broke (rc=$RC)"
        sed 's/^/   /' "$OUTLOG" >> "$SUM"
    fi
}

case "$WHICH" in
    all) leg_f1; leg_f2 ;;
    f1)  leg_f1 ;;
    f2)  leg_f2 ;;
    *) echo "usage: run-reloc-audit.sh [all|f1|f2]" >&2; exit 2 ;;
esac

note "legs: FAIL=$FAILN UNAVAILABLE=$UNAVN"
if [ "$FAILN" -ne 0 ]; then
    echo "RUNNER VERDICT: FAIL (exit 1)" | tee -a "$SUM"
    exit 1
elif [ "$UNAVN" -ne 0 ]; then
    echo "RUNNER VERDICT: UNAVAILABLE (exit 3 — never a pass)" | tee -a "$SUM"
    exit 3
else
    echo "RUNNER VERDICT: PASS (exit 0)" | tee -a "$SUM"
    exit 0
fi