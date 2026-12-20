#!/bin/sh
# BeebCC M5-3 leg runner — shadow screen (LYNNE &3000-&7FFF): distinct
# main/shadow patterns, CRTC-display vs CPU/MOS-VDU-access separation
# (independent), switching-constraint placement proof, restoration +
# MOS-health-after (§8:199), dual-emulator agreement check.
# Design authority: docs/m5-plan.md D5 + PLAN.md §8 M5 note 2 + §8:199 +
# docs/hardware/master128-sideways-shadow-recon.md §4/§6/§7-4/§7-5 +
# MRM Part 1 (owner-supplied: F.2-2 ACCCON bits, C.5 *SHADOW, D.2-30/31
# OSBYTE &6C/&70/&71/&72, D.2-78 &EF, E.4-8 switching skeleton).
#
# STANDALONE development evidence: /tmp/opencode/beebcc-check/ ONLY — no
# legs.conf edit, no suite wiring (M5-5, D7), no artifacts/ writes.
# Conventions: tests/m5/run-m5-1.sh (set -u, note(), PASS/FAIL/
# UNAVAILABLE, fresh run dir, stdin isolation) + tools/m0run.sh run
# discipline (§9: timeout/crash/missing = FAILED; skipped is never a
# pass). Exit: 0=PASS, 1=FAIL, 3=PARTIAL (UNAVAILABLE present, no FAIL)
# — 0/1/3 per M5-3 brief suite invariants; NOTE deviation from M5-1,
# which folded PARTIAL into rc=1 (recorded in the M5-3 report).
#
# Legs:
#   0. ROM-hash gate (manifest records; prefix mismatch FAILS the run)
#   A. builds: sh-main (separation+restoration) + sh-asmref (independent
#      NMOS assembly reference, MRM E.4-8 skeleton) — master128 -mshadow
#      -Os (PLACEMENT CONTRACT: the whole image + the 2 KiB software-stack
#      reservation must sit below &3000 — the switching constraint; -O0
#      pulled __umodsi3/__memset/stack above &3000 in the first build, a
#      recorded M5-3 defect fixed by dropping the lib formatting dep)
#   B. static: NMOS-subset scan (manifest cpu.list; TRB/TSB explicitly
#      absent — CMOS-only, the MRM skeleton's instructions are rewritten
#      NMOS-legal), symbol placement < &3000 (ALL symbols incl. __stack,
#      fail_idx, sh_asm_save), __rc31=&8F + empty zp region (no extra
#      allocations)
#   C. beebjit -master RUN: RS423 capture via *FX2,1/*FX3,5 boot chain
#      (M5-1 E1 route — main.c patches only "OS 1.2" ROMs, so MOS 3.20
#      needs the *FX route); tokens: EF/PG/DP/XR/VD/RS verdicts + SHADOW
#      OK/ASM OK + "PRINT 6*7 -> 42" (MOS healthy after exit/restoration)
#   D. B-Em model_10/-m10 RUNS (TWO discs — D1 SHMAIN, D2 SHASM; both
#      fixtures load at &1900 and a combined disc desynchronises the
#      breakpoint pipeline: measured SHMAIN __zero_bss passing PC=&1954 =
#      SHASM's marker address): debugger break at the per-fixture marker;
#      &3000 CPU-view dumps prove restored main patterns (A5^i / 5A^i);
#      MODE 7 screen dumps carry the telemetry (first dump row rides the
#      break-disassembly line — embedded-match filter)
#   E. agreement diff (recon §7-4): guest-observable telemetry compared
#      across emulators; divergences RECORDED, never masked (ACCCON reset
#      state &18 beebjit vs &00 B-Em is a recorded emulator-internal
#      difference; source-level: beebjit copy-not-paging swap +
#      is_shadow_display=D^X + mos_access_shadow quirk (bbc.c:821-900)
#      vs B-Em vidbank/memlook paging (6502.c:649-706))
#
# Usage: sh tests/m5/run-m5-3.sh   (override run dir: M53_RUN=...)
# --jobs-compatible (D7): fresh STAMPed run dir per invocation, no shared
# writes beyond the documented B-Em HOME prerequisite (isolated via
# BEEBCC_BEM_HOME), exact-PID kills via m0run timeout.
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
# guest-observable gate — M5-3 adoption is an M5-5 decision, the knob is
# wired from day one per D7).
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
MANIFEST="$ROOT/targets/master128/manifest.txt"
# M6-E00: payload base from the manifest (owner directive 2026-12-18: &E00)
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST" | head -1)
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M53_RUN:-/tmp/opencode/beebcc-check/m53-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$PWD/$RUN";; esac
SUM="$RUN/summary.txt"
AUD="$RUN/m53-audit.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
aud()  { printf '%s\n' "$@" >> "$AUD"; }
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
    echo "# M5-3 leg summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; fixtures: tests/m5/shadow/"
    echo "# Manifest: targets/master128/manifest.txt"
    echo "# Run dir: $RUN (dev evidence — /tmp only, no suite wiring)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
    echo "# Exit: 0=PASS 1=FAIL 3=PARTIAL (UNAVAILABLE present)"
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l)"
note "   compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
aud "head=$(git -C "$ROOT" rev-parse HEAD)"
aud "compiler=$("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
aud "run=$RUN stamp=$STAMP"

# ---- 0. ROM hash gate ------------------------------------------------------------
note
note "== 0. ROM hash gate (manifest records) =="
bjj_mos="$BJJ/roms/mos3.20/mos.rom"
bjj_dfs="$BJJ/roms/mos3.20/dfs.rom"
romok=1
for pair in "$bjj_mos:$BJJ_MOS_EXP" "$bjj_dfs:$BJJ_DFS_EXP" "$BEMROM:$BEM_MOS_EXP"; do
    f=${pair%%:*}; exp=${pair##*:}
    if [ -f "$f" ]; then
        h=$(sha256sum "$f" | cut -d' ' -f1)
        case "$h" in "$exp"*) ;; *) romok=0; badl "ROM hash $f: $h (want prefix $exp)" ;; esac
        note "   ROM $(basename "$f"): $h"
        aud "rom $f $h"
    else
        romok=0; badl "ROM missing: $f"
    fi
done
[ "$romok" -eq 1 ] && pass "0: ROM hashes match manifest records (mos.rom/dfs.rom/mos320.rom)"

# ---- A. builds --------------------------------------------------------------------
note
note "== A. builds (master128 -mshadow -Os; PLACEMENT CONTRACT) =="
mkdir -p "$RUN/b"
brc=0
if bc -mtarget=master128 -mmode=7 -mshadow -Os "$ROOT/tests/m5/shadow/sh-main.c" \
        "$ROOT/tests/m5/shadow/sh-vdu.S" "$ROOT/lib/src/bbc-shadow.c" \
        -o "$RUN/b/shmain.bin"; then
    pass "A1: sh-main builds (separation + restoration fixture)"
else
    badl "A1: sh-main build failed"; brc=1
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bc -mtarget=master128 -mmode=7 -mshadow -Os "$ROOT/tests/m5/shadow/sh-asmref.c" \
        "$ROOT/tests/m5/shadow/sh-asmref.S" "$ROOT/lib/src/bbc-shadow.c" \
        -o "$RUN/b/shasm.bin"; then
    pass "A2: sh-asmref builds (independent NMOS assembly reference)"
else
    badl "A2: sh-asmref build failed"; brc=1
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
# report row: -mshadow provenance on both images
for p in shmain shasm; do
    [ "$(jf "$RUN/b/memory-report.json" provenance.shadow_api)" = "True" ] \
        && pass "A3: $p report provenance.shadow_api=true" \
        || badl "A3: $p shadow_api provenance not recorded"
done

# ---- B. static checks ----------------------------------------------------------------
note
note "== B. static: NMOS-subset scan, placement < &3000, zp profile =="
if [ "$brc" -eq 0 ]; then
    scan_ok=1
    for p in shmain shasm; do
        elf="$RUN/b/$p.elf"
        [ -f "$elf" ] || { badl "B1: $p ELF missing"; scan_ok=0; continue; }
        "$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
            awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$RUN/b/$p.mnemonics"
        flagged=""
        while read -r m; do
            [ -z "$m" ] && continue
            case "$NMOS_WWH" in *" $m "*) ;; *) flagged="$flagged $m" ;; esac
        done < "$RUN/b/$p.mnemonics"
        if [ -n "$flagged" ]; then
            badl "B1: $p NMOS-SCAN FLAGGED:$flagged (outside manifest cpu.list)"; scan_ok=0
        fi
        # TRB/TSB explicit absence (the MRM E.4-8 skeleton's instructions —
        # CMOS-only; the fixture must carry the NMOS rewrites, not these)
        if grep -qx -e trb -e tsb "$RUN/b/$p.mnemonics"; then
            badl "B1: $p carries TRB/TSB (CMOS-only, manifest-excluded)"; scan_ok=0
        fi
        # PLACEMENT CONTRACT (note 2): EVERY symbol below &3000 — code,
        # data, bss, the software-stack reservation (__stack) included.
        # Type-A ABSOLUTE symbols are linker constants (e.g. the WP3
        # __bbc_display_ceiling defsym at &7C00), NOT placements — excluded;
        # __stack is type B and still scanned (intent preserved, WP4-A fix).
        above=$("$NM" "$elf" | awk '$1 >= "00003000" && $2 != "A" {print $3"@"$1}')
        if [ -n "$above" ]; then
            badl "B2: $p symbols >= &3000 (switching constraint): $above"; scan_ok=0
        fi
        # zero-page profile: __rc31=&8F endpoint + NO extra zp allocations
        rc31=$("$NM" "$elf" | awk '$3=="__rc31"{print $1}')
        [ "$(printf '%x' "$((16#$rc31))" 2>/dev/null)" = "8f" ] \
            || { badl "B3: $p __rc31=$rc31 (want 8f)"; scan_ok=0; }
        zpd=$("$NM" "$elf" | awk '$3=="__zp_data_size"{print $1}')
        zpb=$("$NM" "$elf" | awk '$3=="__zp_bss_size"{print $1}')
        [ "$zpd" = "00000000" ] && [ "$zpb" = "00000000" ] \
            || { badl "B3: $p zp allocations non-zero (data=$zpd bss=$zpb)"; scan_ok=0; }
        aud "placement $p: max-symbol=$("$NM" "$elf" | awk '{print $1}' | sort | tail -1)"
    done
    [ "$scan_ok" -eq 1 ] && pass "B: NMOS-subset clean (no TRB/TSB), all symbols < &3000, __rc31=8f, zp empty"
else
    unav "B: static checks not performed (build leg failed)"
fi

# ---- C. beebjit -master RUN ----------------------------------------------------------
note
note "== C. beebjit -master RUN (RS423 via *FX2,1/*FX3,5 boot chain) =="
DISC="$RUN/m53.ssd"
BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN SHMAIN\r*RUN SHASM\rPRINT 6*7')
if python3 "$ROOT/tools/mkssd.py" build -o "$DISC" -t "M53" --boot "$BOOT" \
        "SHMAIN:$M128LOAD:$M128LOAD:$RUN/b/shmain.bin" \
        "SHASM:$M128LOAD:$M128LOAD:$RUN/b/shasm.bin" > "$RUN/mkssd.txt" 2>&1 \
    && python3 "$ROOT/tools/mkssd.py" read "$DISC" >> "$RUN/mkssd.txt" 2>&1; then
    pass "C0: scratch disc built + mkssd read-back"
else
    badl "C0: disc build/read-back failed"; sed 's/^/   /' "$RUN/mkssd.txt" >> "$SUM"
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

if [ ! -x "$BJJ/beebjit" ]; then
    unav "C: beebjit not found at build/upstream/beebjit — run not performed (not a pass)"
elif [ ! -s "$DISC" ]; then
    badl "C: disc missing/empty ($DISC) — run skipped (not a pass; §9 pre-launch path validation)"
else
    M0RUN_EXPECTED="master128 shadow run: SHMAIN EF/PG/DP/XR/VD/RS all pass + SHADOW OK; SHASM ASM OK; PRINT 6*7 -> 42 (MOS healthy post-restoration)" \
        sh "$ROOT/tools/m0run.sh" "$RUN/bjj-master" 90 "$BJJ" -- \
        ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 "$DISC" -cycles 40000000
    brc=$?
    if [ "$brc" -ne 0 ] && [ -f "$RUN/bjj-master/stderr.txt" ] && grep -aq "BAILING" "$RUN/bjj-master/stderr.txt"; then
        note "BAIL bjj-master: host-side startup bail (ASLR; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR"
        M0RUN_EXPECTED="master128 shadow run (retry)" \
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
    if [ "$brc" -ge 128 ]; then
        badl "C1: beebjit exit $brc (>=128: signal/timeout — §9 fails the run)"
    elif [ "$brc" -eq 0 ]; then
        python3 "$ROOT/tools/m1check.py" "$SOA" \
            'M5-3 EF=00:1' 'M5-3 PG=01:1' 'M5-3 DP=01:1' 'M5-3 XR=01:1' \
            'M5-3 VD=01:1' 'M5-3 RS=01:1' 'M5-3 SHADOW OK:1' \
            'M5-3 SHADOW FAIL:0' 'M5-3 ASM OK:1' 'M5-3 ASM FAIL:0' '42:1' \
            > "$RUNDIR/m1check.txt" 2>&1
        if [ $? -eq 0 ]; then
            pass "C1: beebjit -master RUN — EF/PG/DP/XR/VD/RS + SHADOW OK + ASM OK + 42 (MOS healthy post-restoration)"
        else
            badl "C1: beebjit -master stream assertions:"
            sed 's/^/   /' "$RUNDIR/m1check.txt" >> "$SUM"
        fi
    else
        badl "C1: beebjit -master run failed (exit $brc — §9)"
    fi
    # recorded facts (agreement-diff inputs; never asserted equal here —
    # leg E compares): ACCCON baselines + telemetry lines
    ac_bjj=$(grep -ao 'M5-3 AC=[0-9a-f]*' "$SOA" | head -1)
    acs_bjj=$(grep -ao 'M5-3 AS AC=[0-9a-f]*' "$SOA" | head -1)
    note "   recorded: beebjit ACCCON baseline ${ac_bjj:-<missing>} / ${acs_bjj:-<missing>}"
    aud "bjj ${ac_bjj:-none} ${acs_bjj:-none}"
    cp "$SOA" "$RUN/bjj-telemetry.txt" 2>/dev/null || true
fi

# ---- D. B-Em model_10 RUN -------------------------------------------------------------
# TWO separate disc runs (D1 SHMAIN, D2 SHASM): both fixtures load at the
# manifest base (&1900 at measurement time 2026-12-17; &E00 since the M6-E00
# owner directive), so a combined-disc run desynchronises — measured
# 2026-12-17:
# SHMAIN's __zero_bss startup loop passes PC=&1954 = SHASM's asm_done
# breakpoint address, firing it during SHMAIN's boot (first-run evidence:
# "Break at 1954" BEFORE "Break at 191B"). Separate discs + per-run
# marker breakpoints avoid the collision.
note
note "== D. B-Em model_10/-m10 RUNS (D1 SHMAIN, D2 SHASM; breaks + CPU-view/screen dumps) =="
if [ ! -x "$BEM/b-em" ]; then
    unav "D: B-Em binary not found at $BEM/b-em — runs not performed (not a pass)"
elif [ ! -d "$BEMHOME/.config/b-em" ]; then
    unav "D: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — runs not performed (not a pass)"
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
    # dump filter: 16-pair lines EMBEDDED anywhere in the line — the first
    # dump row rides the break-disassembly line ("191B: 60 RTS  3000 : A5..."),
    # measured first-run; re.finditer, not re.match.
    bem_filter() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
pat = re.compile(rb"([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})")
out = []
for line in open(src, 'rb').read().splitlines():
    for m in pat.finditer(line):
        out.append(m.group(1) + b" : " + m.group(2))
open(dst, 'wb').write(b"\n".join(out) + (b"\n" if out else b""))
PYEOF
    }
    # screen telemetry extraction (7C00-7FFF rows, latin1) + token counts
    bem_screen() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
txt = ''
for line in open(sys.argv[1]):
    m = re.match(r'^([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})', line)
    if m and '7C' <= m.group(1)[:2] <= '7F':
        txt += bytes(int(x, 16) for x in m.group(2).split()).decode('latin1')
open(sys.argv[2], 'w').write(txt)
PYEOF
    }
    SHDONE=$("$NM" "$RUN/b/shmain.elf" 2>/dev/null | awk '$3=="sh_done"{print $1}')
    ASMDONE=$("$NM" "$RUN/b/shasm.elf" 2>/dev/null | awk '$3=="asm_done"{print $1}')
    if [ -z "$SHDONE" ] || [ -z "$ASMDONE" ]; then
        badl "D0: marker symbols missing (sh_done=$SHDONE asm_done=$ASMDONE) — B-Em runs not performed"
    elif ! bem_cfg_verify "before"; then
        unav "D: cfg verify FAILED — B-Em runs NOT performed (not a pass)"
    else
        bem_run() { # <label> <bin> <name> <marker-hex> <expect-pat-hex> <tokens...>
            lab=$1; bin=$2; name=$3; mk=$4; pat=$5; shift 5
            rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true   # fresh CMOS per run
            D="$RUN/m53-$name.ssd"
            if ! python3 "$ROOT/tools/mkssd.py" build -o "$D" -t "M53$name" \
                    --boot "$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN %s' "$name")" \
                    "$name:$M128LOAD:$M128LOAD:$bin" > "$RUN/mkssd-$name.txt" 2>&1 \
                    || [ ! -s "$D" ]; then   # §9 pre-launch path validation: build failed OR empty disc
                badl "D-$lab: disc build failed/empty"; return
            fi
            CMDS="$RUN/bem-cmds-$name.txt"
            {
                printf 'b %s\n' "$mk"
                printf 'c\n'
                printf 'm 3000\n'
                printf 'm 7C00\nm 7D00\nm 7E00\nm 7F00\n'
                printf 'bclear 0\nq\n'
            } > "$CMDS"
            M0RUN_EXPECTED="B-Em model_10 $name: break at marker -> &3000 restored pattern + MODE 7 screen telemetry" \
                sh "$ROOT/tools/m0run.sh" "$RUN/bem-$name" 90 "$BEM" -- \
                sh -c "printf 'exec $CMDS\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m10 -autoboot -disc $D -debug -sp9"
            emrc=$?
            cp "$BEMHOME/.config/b-em/b-emlog.txt" "$RUN/bem-$name/b-emlog.txt" 2>/dev/null || true
            if [ "$emrc" -ge 128 ]; then
                badl "D-$lab: B-Em exit $emrc (>=128: signal/timeout — §9 fails the run)"
                return
            fi
            if [ "$emrc" -ne 0 ]; then
                badl "D-$lab: B-Em run failed (exit $emrc — §9)"
                return
            fi
            bem_filter "$RUN/bem-$name/stdout.txt" "$RUN/bem-$name/bem-assert.txt"
            bem_screen "$RUN/bem-$name/bem-assert.txt" "$RUN/bem-$name/screen.txt"
            # &3000 restored-pattern assertion (first 3000 row)
            first3000=$(awk -F' : ' '$1=="3000"{print $2; exit}' "$RUN/bem-$name/bem-assert.txt")
            case " $first3000 " in
                *" $pat "*) note "   D-$lab: &3000 CPU-view dump OK ($first3000)" ;;
                *) badl "D-$lab: &3000 dump missing pattern '$pat' (got: ${first3000:-<none>})" ;;
            esac
            # screen telemetry token assertions (args: token:count ...)
            tokres=$(python3 - "$RUN/bem-$name/screen.txt" "$@" <<'PYEOF'
import sys
txt = open(sys.argv[1]).read()
bad = []
for spec in sys.argv[2:]:
    tok, n = spec.rsplit(':', 1)
    c = txt.count(tok)
    if c != int(n):
        bad.append(f"{tok}:got{c},want{n}")
print("OK" if not bad else "BAD " + "; ".join(bad))
PYEOF
            )
            case "$tokres" in
                OK) pass "D-$lab: B-Em -m10 $name — &3000 restored + screen telemetry ($*)" ;;
                *)  badl "D-$lab: B-Em $name screen tokens: $tokres" ;;
            esac
        }
        bem_run main "$RUN/b/shmain.bin" SHMAIN \
            "$(printf '%X' "$((16#$SHDONE))")" "A5 A4 A7 A6 A1 A0 A3 A2" \
            'M5-3 EF=00:1' 'M5-3 PG=01:1' 'M5-3 DP=01:1' 'M5-3 XR=01:1' \
            'M5-3 VD=01:1' 'M5-3 RS=01:1' 'M5-3 SHADOW OK:1' 'M5-3 SHADOW FAIL:0'
        ac_bem=$(grep -ao 'M5-3 AC=[0-9a-f]*' "$RUN/bem-SHMAIN/screen.txt" 2>/dev/null | head -1)
        note "   recorded: B-Em ACCCON baseline ${ac_bem:-<missing>}"
        aud "bem-main ${ac_bem:-none}"
        bem_run asm "$RUN/b/shasm.bin" SHASM \
            "$(printf '%X' "$((16#$ASMDONE))")" "5A 5B 58 59 5E 5F 5C 5D" \
            'M5-3 AS AC=18:1' 'M5-3 ASM OK:1' 'M5-3 ASM FAIL:0'
        acs_bem=$(grep -ao 'M5-3 AS AC=[0-9a-f]*' "$RUN/bem-SHASM/screen.txt" 2>/dev/null | head -1)
        note "   recorded: B-Em asm baseline ${acs_bem:-<missing>}"
        aud "bem-asm ${acs_bem:-none}"
        bem_cfg_verify "after"
        # combined B-Em telemetry for the agreement diff
        cat "$RUN/bem-SHMAIN/screen.txt" "$RUN/bem-SHASM/screen.txt" \
            > "$RUN/bem-telemetry.txt" 2>/dev/null || true
    fi
fi

# ---- E. emulator agreement diff (recon §7-4) -------------------------------------------
note
note "== E. agreement diff: beebjit vs B-Em guest-observable telemetry =="
if [ ! -f "$RUN/bjj-telemetry.txt" ] || [ ! -f "$RUN/bem-telemetry.txt" ]; then
    unav "E: one or both captures missing — agreement diff not performed (not a pass)"
else
    ares=$(python3 - "$RUN/bjj-telemetry.txt" "$RUN/bem-telemetry.txt" <<'PYEOF'
import re, sys
def toks(p):
    t = open(p, 'rb').read().decode('latin1')
    out = {}
    for m in re.finditer(r'M5-3 (?:AS )?AC=[0-9a-f]+|M5-3 (?:EF|PG|DP|XR|VD|RS)=[0-9a-f]+|M5-3 SHADOW (?:OK|FAIL)|M5-3 ASM (?:OK|FAIL)', t):
        k = m.group(0)
        out[k] = out.get(k, 0) + 1
    return out
a, b = toks(sys.argv[1]), toks(sys.argv[2])
keys = sorted(set(a) | set(b))
diffs = []
for k in keys:
    if 'AC=' in k:
        continue          # emulator reset-state difference: recorded, not compared
    if a.get(k, 0) != b.get(k, 0):
        diffs.append(f"{k}: bjj={a.get(k,0)} bem={b.get(k,0)}")
print("AGREE" if not diffs else "DIFF " + "; ".join(diffs))
for k in keys:
    if 'AC=' in k:
        print(f"AC-RECORD {k}: bjj={a.get(k,0)} bem={b.get(k,0)}")
PYEOF
)
    note "   $ares"
    aud "agreement: $ares"
    case "$ares" in
        AGREE*) pass "E: guest-observable telemetry agrees across emulators (ACCCON reset-state recorded separately)" ;;
        DIFF*)  badl "E: emulator divergence (recon §7-4 — recorded, not masked): $ares" ;;
        *)      badl "E: agreement diff parse failed" ;;
    esac
fi

# ---- verdict ---------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — shadow separation + switching placement + restoration + MOS-health verified on BOTH emulators; agreement recorded."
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
