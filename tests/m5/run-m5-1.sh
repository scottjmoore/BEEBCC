#!/bin/sh
# BeebCC M5-1 leg runner — master128 manifest + CPU subset + CLI + report
# rows + dual-emulator flat-code qualification (docs/m5-plan.md D1/D2/D3/D8;
# PLAN.md §2/§8:199, M5 notes 1).
#
# STANDALONE development evidence: /tmp/opencode/beebcc-check/ ONLY — no
# legs.conf edit, no suite wiring (that is M5-5, D7), no artifacts/ writes.
# Conventions: tests/m4/run-m4-1.sh (set -u, note(), PASS/FAIL/UNAVAILABLE,
# fresh run dir, stdin isolation) + tests/launcher/run-launcher.sh (emulator
# run discipline: m0run.sh recording, bail-retry, host-log stripping, B-Em
# cfg verify/restore, fresh CMOS, BEEBCC_BEEBJIT_FAST knob). §9: timeout/
# crash/missing = FAILED; skipped/unavailable are never passes.
#
# Legs:
#   A. manifest consistency (tests/m5/check-manifest-master128.sh)
#   B. builds + static checks: NMOS-subset allowlist scan (list FROM the
#      manifest cpu.list — single source of truth), nop encoding, zp profile,
#      short-branch boundary offsets (d0 80 / d0 7f — D8), qual_done marker
#   C. CLI acceptance (D2): master128 supported (M4-1 leg-C rejection
#      flipped), -mshadow (+model-b rejection, duplicate), CPU-derived
#      (no escape hatch), mode validation inherited, model-b regression
#   D. report rows (D3): master128 declared budgets (12 KiB private
#      arithmetic, LYNNE/sideways declared), model-b additive-absence,
#      determinism golden, overflow diagnostics on master128
#   E. dual-emulator RUN (D8): NMOS-subset flat code builds + RUNS on
#      beebjit -master (RS423 capture via *FX2,1/*FX3,5 in the boot chain —
#      main.c patches only "OS 1.2" ROMs, so MOS 3.20 needs the *FX route)
#      AND B-Em model_10/-m10 (debugger display-RAM dumps at the qual_done
#      marker). Tokens: "Hello from BeebCC!" x1 (PLAN §5 verbatim program,
#      read-only reuse), "M5-1 QUAL OK" x1, "M5-1 QUAL FAIL" x0. beebjit
#      additionally proves "the next command completes" (PRINT 6*7 -> 42) =
#      MOS 3.20 health after exit = the &70-&8F + manifest-load-base
#      (&E00 since M6-E00; &1900 at M5-1 measurement) zero-page/load
#      validation on MOS 3.20 (manifest zero_page/load.base notes).
#      ASYMMETRY (recorded): B-Em breaks at qual_done BEFORE *RUN returns,
#      so the 42 check is beebjit-only.
#
# Usage: sh tests/m5/run-m5-1.sh   (override run dir: M51_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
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
# guest-observable gate — M5-1 adoption is an M5-5 decision, the knob is
# wired from day one per D7).
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
MANIFEST="$ROOT/targets/master128/manifest.txt"
# M6-E00: payload load/exec base flows from the manifest (owner directive
# 2026-12-18: &E00; was &1900) — scratch-disc specs must track it.
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST" | head -1)
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M51_RUN:-/tmp/opencode/beebcc-check/m51-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$PWD/$RUN";; esac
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
jf() { python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."):
    r = r[int(k)] if isinstance(r, list) else r[k]
print(r)' "$1" "$2" 2>/dev/null; }
# NMOS allowlist FROM the manifest (single source of truth, §2:37)
NMOS_WWH=" $(sed -n 's/^cpu\.list *= *\(.*\)/\1/p' "$MANIFEST" | head -1) "

# ROM hash prefixes (manifest records them; measured 2026-12-17 recon)
BJJ_MOS_EXP=3ddd234b
BJJ_DFS_EXP=dea28edb
BEM_MOS_EXP=8336c2e3

{
    echo "# M5-1 leg summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; report: tools/memory-report.py"
    echo "# Manifest: targets/master128/manifest.txt"
    echo "# Run dir: $RUN (dev evidence — /tmp only, no suite wiring)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
note "   compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"

# ROM hashes recorded (launcher DFSSH pattern — prefix mismatch FAILS the run)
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
[ "$romok" -eq 1 ] && pass "ROM hashes match manifest records (mos.rom/dfs.rom/mos320.rom)"

# ---- A. manifest consistency ---------------------------------------------------
note
note "== A. manifest consistency (tests/m5/check-manifest-master128.sh) =="
if sh "$ROOT/tests/m5/check-manifest-master128.sh" > "$RUN/manifest-check.txt" 2>&1; then
    pass "A: manifest check PASS ($(grep -c '^OK' "$RUN/manifest-check.txt") OK pairs)"
else
    badl "A: manifest check FAIL"
    sed 's/^/   /' "$RUN/manifest-check.txt" | grep -E '^   FAIL' >> "$SUM"
fi

# ---- B. builds + static checks ---------------------------------------------------
note
note "== B. builds + static checks (NMOS-subset allowlist from manifest cpu.list) =="
mkdir -p "$RUN/b"
brc=0
if bc -mtarget=master128 -mmode=7 -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/b/hello.bin"; then
    pass "B1: hello.c builds for master128 (driver, .bin)"
else
    badl "B1: hello.c master128 build failed"; brc=1
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bc -mtarget=master128 -mmode=7 -O0 "$ROOT/tests/m5/master128-qual.c" \
        "$ROOT/tests/m5/shortbranch-probe.S" -o "$RUN/b/qual.bin"; then
    pass "B2: qual fixture (C + .S probe) builds for master128 (multi-TU)"
else
    badl "B2: qual build failed"; brc=1
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# B3: NMOS allowlist scan + nop encoding + zp profile (both images)
scan_ok=1
for prog in hello qual; do
    elf="$RUN/b/$prog.elf"
    [ -f "$elf" ] || { badl "B3: $prog ELF missing"; scan_ok=0; continue; }
    "$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$RUN/b/$prog.mnemonics"
    flagged=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WWH" in *" $m "*) ;; *) flagged="$flagged $m" ;; esac
    done < "$RUN/b/$prog.mnemonics"
    if [ -n "$flagged" ]; then
        badl "B3: $prog NMOS-SCAN FLAGGED:$flagged (outside manifest cpu.list)"; scan_ok=0
    fi
    nops=$("$OD" -d "$elf" 2>/dev/null |
        awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
        sort -u | grep -v '^ea$')
    [ -n "$nops" ] && { badl "B3: $prog NOP-ENCODING FLAGGED:$nops"; scan_ok=0; }
    zc=$("$OD" -S -j .zp.data "$elf" 2>/dev/null | grep -c . || true)
    rc31=$("$NM" "$elf" 2>/dev/null | awk '$3=="__rc31"{print $1}')
    [ "$(printf '%x' "$((16#$rc31))" 2>/dev/null)" = "8f" ] || { badl "B3: $prog __rc31=$rc31 (want 8f)"; scan_ok=0; }
done
[ "$scan_ok" -eq 1 ] && pass "B3: NMOS-subset scans clean (manifest list); nop encodings \$EA only; __rc31=8f"

# B4: short-branch boundary offsets (D8): backward bne = -128 (d0 80),
# forward bne = +127 (d0 7f) — read from the linked image.
qelf="$RUN/b/qual.elf"
if [ -f "$qelf" ]; then
    bwd=$("$OD" -d "$qelf" 2>/dev/null | awk '/bne/ && /sb_loop_top/ {print $3; exit}')
    fwd=$("$OD" -d "$qelf" 2>/dev/null | awk '/bne/ && /sb_fwd/ {print $3; exit}')
    if [ "$bwd" = "80" ] && [ "$fwd" = "7f" ]; then
        pass "B4: short-branch boundaries in image: backward d0 $bwd (-128), forward d0 $fwd (+127)"
    else
        badl "B4: branch offsets bwd=$bwd fwd=$fwd (want 80/7f)"
    fi
    qd=$("$NM" "$qelf" 2>/dev/null | awk '$3=="qual_done"{print $1}')
    [ -n "$qd" ] && pass "B5: qual_done marker symbol present ($qd — B-Em break address)" \
        || { badl "B5: qual_done marker missing"; }
else
    badl "B4/B5: qual ELF missing — branch/marker checks not performed"
fi

# ---- C. CLI acceptance (D2) --------------------------------------------------------
note
note "== C. CLI acceptance: master128 supported, -mshadow, CPU-derived, mode inherited =="
mkdir -p "$RUN/c"
ccheck() { # <label> <expect-substring> <args...> — nonzero + explained
    lab=$1; exp=$2; shift 2
    if bc "$@"; then
        badl "C $lab: expected nonzero exit, got 0"
    elif grep -q "$exp" "$RUN/.last-stderr.txt"; then
        pass "C $lab: nonzero + explained"
    else
        badl "C $lab: nonzero but no '$exp' explanation"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
}
# C1: master128 .ssd build (the M4-1 leg-C rejection is FLIPPED)
mkdir -p "$RUN/c1"
if bc -mtarget=master128 -mmode=7 -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/c1/hello.ssd"; then
    ok=1
    for f in hello.ssd hello.img hello.elf hello.map hello.meta.json memory-report.json; do
        [ -s "$RUN/c1/$f" ] || { ok=0; badl "C1: missing $RUN/c1/$f"; }
    done
    [ "$ok" -eq 1 ] && pass "C1: -mtarget=master128 .ssd build OK (full artifact set)"
else
    badl "C1: master128 .ssd build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
# C2: -mshadow on master128 + report breadcrumb
mkdir -p "$RUN/c2"
if bc -mtarget=master128 -mmode=2 -mshadow -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/c2/m2.bin"; then
    [ "$(jf "$RUN/c2/memory-report.json" provenance.shadow_api)" = "True" ] \
        && pass "C2: -mshadow accepted (master128) + report provenance.shadow_api=true" \
        || badl "C2: -mshadow build OK but shadow_api not recorded"
else
    badl "C2: master128 -mshadow build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
ccheck "shadow on model-b" "requires -mtarget=master128" \
    -mtarget=model-b -mshadow "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.bin"
ccheck "duplicate -mshadow" "duplicate" \
    -mtarget=master128 -mshadow -mshadow "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.bin"
ccheck "target=bogus" "not a supported target" \
    -mtarget=bogus "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "cpu override -mcpu on master128" "derived from the target" \
    -mtarget=master128 -mcpu=65c02 "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "mode=8 inherited validation" "0..7" \
    -mtarget=master128 -mmode=8 "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
# C3: model-b regression (M4 surface unchanged)
mkdir -p "$RUN/c3"
if bc -mtarget=model-b -mmode=7 -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/c3/hello.ssd"; then
    pass "C3: model-b regression build OK (M4 surface unchanged)"
else
    badl "C3: model-b regression failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- D. report rows (D3) --------------------------------------------------------------
note
note "== D. report rows: master128 declared budgets, model-b additive-absence, determinism, overflow =="
# D1: master128 fields
rep="$RUN/c1/memory-report.json"
# manifest values keep their declared case (0x3000-0x7FFF) — compare lowered
if [ "$(jf "$rep" provenance.target)" = "master128" ] \
    && [ "$(jf "$rep" capacity.mode_ceiling)" = "0x7c00" ] \
    && [ "$(jf "$rep" capacity.capacity_bytes)" = "28160" ] \
    && [ "$(jf "$rep" declared_memory.private_excluded.total_bytes)" = "12288" ] \
    && [ "$(jf "$rep" declared_memory.lynne_shadow | tr 'A-Z' 'a-z')" = "0x3000-0x7fff" ] \
    && [ "$(jf "$rep" declared_memory.sideways | tr 'A-Z' 'a-z')" = "0x8000-0xbfff" ]; then
    pass "D1: master128 rows — target/ceiling identical-to-model-b (same VDU)/12 KiB private/LYNNE+sideways declared"
else
    badl "D1: master128 report fields wrong (target=$(jf "$rep" provenance.target) ceil=$(jf "$rep" capacity.mode_ceiling) priv=$(jf "$rep" declared_memory.private_excluded.total_bytes))"
fi
# D2: model-b report unchanged in the additive sense (no declared_memory; target recorded)
repb="$RUN/c3/memory-report.json"
if python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
assert r["provenance"]["target"] == "model-b"
assert "declared_memory" not in r
assert r["sizes"]["heap"] == "disabled"
' "$repb" 2>/dev/null; then
    pass "D2: model-b report — declared_memory ABSENT, target recorded, fields intact"
else
    badl "D2: model-b report additive check failed"
fi
# D3: determinism golden (rebuild -> byte-identical)
if bc -mtarget=master128 -mmode=7 -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/c1/hello.ssd" \
    && cp "$RUN/c1/memory-report.json" "$RUN/.golden.json" \
    && bc -mtarget=master128 -mmode=7 -O0 "$ROOT/tests/m1/hello.c" -o "$RUN/c1/hello.ssd"; then
    cmp -s "$RUN/.golden.json" "$RUN/c1/memory-report.json" \
        && pass "D3: master128 rebuild -> byte-identical report" \
        || badl "D3: report drifted on rebuild"
else
    badl "D3: golden rebuild failed"
fi
# D4: overflow diagnostics on master128 (lld region rejection — M4-1 F1 pattern)
mkdir -p "$RUN/d4"
if bc -mtarget=master128 -mmode=7 -O0 "$ROOT/tests/m0/overflow-ram.c" -o "$RUN/d4/over.ssd"; then
    badl "D4: overflow build unexpectedly succeeded"
else
    st=$(jf "$RUN/d4/memory-report.json" checks.status)
    ex=$(jf "$RUN/d4/memory-report.json" overflow.excess_bytes)
    [ "$st" = "OVERFLOW" ] && [ -n "$ex" ] \
        && pass "D4: master128 overflow rejected — status=$st excess=$ex" \
        || badl "D4: overflow fields incomplete (status=$st ex=$ex)"
fi

# ---- E. dual-emulator RUN (D8) ----------------------------------------------------------
note
note "== E. dual-emulator RUN: beebjit -master (RS423 via *FX boot chain) + B-Em model_10/-m10 (debugger dumps) =="
# Disc: scratch under $RUN (dev evidence; NEVER recorded-evidence dirs).
DISC="$RUN/m51.ssd"
BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN HELLO\r*RUN QUAL\rPRINT 6*7')
if python3 "$ROOT/tools/mkssd.py" build -o "$DISC" -t "M51" --boot "$BOOT" \
        "HELLO:$M128LOAD:$M128LOAD:$RUN/b/hello.bin" \
        "QUAL:$M128LOAD:$M128LOAD:$RUN/b/qual.bin" > "$RUN/mkssd.txt" 2>&1 \
    && python3 "$ROOT/tools/mkssd.py" read "$DISC" >> "$RUN/mkssd.txt" 2>&1; then
    pass "E0: scratch disc built + mkssd read-back (boot chain: *FX2,1 *FX3,5 *BASIC MODE 7 *RUN HELLO *RUN QUAL PRINT 6*7)"
else
    badl "E0: disc build/read-back failed"; sed 's/^/   /' "$RUN/mkssd.txt" >> "$SUM"
fi

# strip beebjit host-log lines (IMPL#5b pattern) — assertion copy only
strip_bjj() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
}

# --- E1: beebjit -master ---
if [ ! -x "$BJJ/beebjit" ]; then
    unav "E1: beebjit not found at build/upstream/beebjit — run not performed (not a pass)"
elif [ ! -s "$DISC" ]; then
    badl "E1: disc missing/empty ($DISC) — run skipped (not a pass; §9 pre-launch path validation)"
else
    M0RUN_EXPECTED="master128 flat NMOS-subset run: Hello x1, M5-1 QUAL OK x1, QUAL FAIL x0, PRINT 6*7 -> 42 (MOS 3.20 healthy after exit)" \
        sh "$ROOT/tools/m0run.sh" "$RUN/bjj-master" 90 "$BJJ" -- \
        ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 "$DISC" -cycles 40000000
    brc=$?
    if [ "$brc" -ne 0 ] && [ -f "$RUN/bjj-master/stderr.txt" ] && grep -aq "BAILING" "$RUN/bjj-master/stderr.txt"; then
        note "BAIL bjj-master: host-side startup bail (ASLR; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR"
        M0RUN_EXPECTED="master128 flat run (retry)" \
            sh "$ROOT/tools/m0run.sh" "$RUN/bjj-master-retry" 90 "$BJJ" -- \
            ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 "$DISC" -cycles 40000000
        brc=$?
        SOA="$RUN/bjj-master-retry/stdout-assert.txt"
        strip_bjj "$RUN/bjj-master-retry/stdout.txt" "$SOA"
        RUNDIR="$RUN/bjj-master-retry"
    else
        SOA="$RUN/bjj-master/stdout-assert.txt"
        strip_bjj "$RUN/bjj-master/stdout.txt" "$SOA"
        RUNDIR="$RUN/bjj-master"
    fi
    if [ "$brc" -eq 0 ]; then
        python3 "$ROOT/tools/m1check.py" "$SOA" \
            'Hello from BeebCC!:1' 'M5-1 QUAL OK:1' 'M5-1 QUAL FAIL:0' '42:1' \
            > "$RUNDIR/m1check.txt" 2>&1
        if [ $? -eq 0 ]; then
            pass "E1: beebjit -master RUN — Hello x1, QUAL OK x1, FAIL x0, 42 x1 (next command completes = MOS 3.20 + &70-&8F + payload base $M128LOAD validated)"
        else
            badl "E1: beebjit -master stream assertions:"
            sed 's/^/   /' "$RUNDIR/m1check.txt" >> "$SUM"
        fi
    else
        badl "E1: beebjit -master run failed (exit $brc — §9: timeout/crash/missing fails the run)"
    fi
fi

# --- E2: B-Em model_10/-m10 ---
if [ ! -x "$BEM/b-em" ]; then
    unav "E2: B-Em binary not found at $BEM/b-em — run not performed (not a pass)"
elif [ ! -d "$BEMHOME/.config/b-em" ]; then
    unav "E2: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — run not performed (not a pass)"
else
    # cfg verify GUARD (launcher pattern): model=3 + vdfsenable=false before
    # (B-Em writes cfg back on exit — -m10 is a CLI override; restore after).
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
    QD=$( "$NM" "$RUN/b/qual.elf" 2>/dev/null | awk '$3=="qual_done"{print $1}' )
    if [ -z "$QD" ]; then
        badl "E2: qual_done marker address missing — B-Em run not performed"
    elif [ ! -s "$DISC" ]; then
        badl "E2: disc missing/empty ($DISC) — B-Em run skipped (not a pass; §9 pre-launch path validation)"
    elif ! bem_cfg_verify "before"; then
        unav "E2: cfg verify FAILED — B-Em run NOT performed (not a pass)"
    else
        rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true   # fresh CMOS per run
        CMDS="$RUN/bem-cmds.txt"
        {
            printf 'b %s\n' "$(printf '%X' "$((16#$QD))")"
            printf 'c\n'
            printf 'm 7C00\nm 7D00\nm 7E00\nm 7F00\n'
            printf 'bclear 0\nq\n'
        } > "$CMDS"
        M0RUN_EXPECTED="B-Em model_10 Master 128: disc boot -> HELLO + QUAL run -> break at qual_done -> MODE 7 display dumps contain Hello x1 + QUAL OK x1" \
            sh "$ROOT/tools/m0run.sh" "$RUN/bem-m10" 90 "$BEM" -- \
            sh -c "printf 'exec $CMDS\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m10 -autoboot -disc $DISC -debug -sp9"
        emrc=$?
        cp "$BEMHOME/.config/b-em/b-emlog.txt" "$RUN/bem-m10/b-emlog.txt" 2>/dev/null || true
        bem_cfg_verify "after"
        if [ "$emrc" -eq 0 ]; then
            # strict 16-pair dump filter (LAUNCH2 run-2 pattern; streamcheck.py
            # ASCII-column bleed recorded as director-noted defect, not fixed
            # here — tools/ ownership).
            python3 - "$RUN/bem-m10/stdout.txt" "$RUN/bem-m10/bem-assert.txt" <<'PYEOF'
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
            txt=$(python3 - "$RUN/bem-m10/bem-assert.txt" <<'PYEOF'
import re, sys
txt = ''
for line in open(sys.argv[1]):
    m = re.match(r'^([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})', line)
    if m:
        txt += bytes(int(x, 16) for x in m.group(2).split()).decode('latin1')
h = txt.count('Hello from BeebCC!')
q = txt.count('M5-1 QUAL OK')
f = txt.count('M5-1 QUAL FAIL')
print(f"{h} {q} {f}")
PYEOF
)
            set -- $txt
            if [ "${1:-}" = "1" ] && [ "${2:-}" = "1" ] && [ "${3:-}" = "0" ]; then
                pass "E2: B-Em -m10 RUN — MODE 7 display at qual_done: Hello x1, QUAL OK x1, FAIL x0 (asymmetry recorded: 42-check is beebjit-only)"
            else
                badl "E2: B-Em display tokens wrong (Hello=${1:-?} QUAL_OK=${2:-?} FAIL=${3:-?})"
            fi
        else
            badl "E2: B-Em run failed (exit $emrc — §9)"
        fi
    fi
fi

# ---- verdict ---------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — manifest/CLI/report rows verified; NMOS-subset flat code builds + RUNS on BOTH emulators; short-branch + NMOS-fallback qualification fixtures in place."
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