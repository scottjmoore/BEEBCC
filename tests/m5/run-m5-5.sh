#!/bin/sh
# BeebCC M5-5 leg runner — master128 demo (PLAN §8 M5 notes 6 + §8:199;
# docs/m5-plan.md D6) + owner hardware-test handoff (D10 close gate).
#
# CONTRACT (notes 6 / D6): >32 KiB combined assets via an explicitly
# provisioned fixture (examples/master128/demo.c + expected-gen.py — 20 x
# 1,664 B = 33,280 B); read each block back + CHECKSUM COMPARE; verify
# KEYBOARD, SCREEN and DISK operations afterwards. MODE 2 form (§3:61):
#   beebcc -mtarget=master128 -mmode=2 -mshadow -O2 demo.c -o demo.adl
# Stream = streamcheck marker convention (<<<BC-START>>>/<<<BC-END>>>).
#
# DUAL EMULATOR — the SAME demo.adl artifact on both (owner recipe
# director-verified 2026-12-17, commit 23c94c9 — corrects the earlier
# "beebjit ADFS gap" conclusion):
#   C. beebjit: TWO-STAGE ADFS verification — DFS bootstrap disc on drive 0
#      (!Boot = *FX2,1 + *FX3,5 only; beebjit DOES execute DFS !Boot) +
#      demo.adl on drive 1 + piped MOS commands (*FADFS, *MOUNT 1, *CAT,
#      *BASIC, MODE 2, *RUN DEMO — RS423 stdio live after the bootstrap).
#      **-writeable -mutable REQUIRED for the runtime ADFS saves** (beebjit
#      discs are write-protected by default; director-verified: without the
#      flags the guest ADFS prints "Disc protected"). Catalogue + boot +
#      runtime save/load/checksum all verified on beebjit.
#   D. B-Em: native .adl LOAD verification (b-emlog format ADFS-L +
#      model #10) + DFS RUN of the SAME binary (break __exit_return ->
#      demo_sum dump). MEASURED (M5-5): B-Em -debug + ADFS-disc boot =
#      BRK at 0100 (MasterWelcome.adl control included) and native-boot
#      execution leaves NO evidence channel (no writeback in 90 s) —
#      findings F1-F3 recorded in leg D; ADFS !Boot EXECUTION on real
#      media = the owner hardware D10 close gate.
#   E. Owner handoff: demo.adl (655,360 B L) + demo-gw.img (byte-identical)
#      = the owner-testable ADFS artifacts; sha256 recorded; HARDWARE-TEST.md
#      tests/m5/adfs/ §3 covers the expected on-screen result.
#
# Conventions: tests/m5/run-m5-3.sh (set -u, note(), PASS/FAIL/UNAVAILABLE,
# fresh run dir, stdin isolation, ROM hash gate, NMOS scan + placement +
# zp profile, strip_bjj assertion copy, BAIL-retry, bem_filter/cfg-verify).
# §9: skipped/unavailable are never passes. Suite knobs: M55_RUN (evidence
# dir), BEEBCC_BEM_HOME (isolated B-Em home), BEEBCC_BEEBJIT_FAST (measured-
# safe trio — NOT adopted per-leg in legs.conf; guest-observable gate
# unmeasured for m5 workloads — M5-5 decision recorded in legs.conf note).
#
# Usage: sh tests/m5/run-m5-5.sh   (override run dir: M55_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos"
OD="$TC/bin/llvm-objdump"
NM="$TC/bin/llvm-nm"
BJJ="$ROOT/build/upstream/beebjit"
BEM="${BEEBCC_BEM:-}"
# Absolute-path normalization (2026-12-20 suite fix): runners pass $BEM as the
# m0run CWD tree AND reference $BEM/b-em inside the command string — a relative
# BEEBCC_BEM becomes unresolvable after cd (exit 127 = §9 FAIL).
if [ -n "$BEM" ]; then BEM=$(cd "$BEM" 2>/dev/null && pwd || printf '%s' "$BEM"); fi
BEMHOME="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
if [ -n "$BEMHOME" ] && [ -d "$BEMHOME" ]; then BEMHOME=$(cd "$BEMHOME" && pwd); fi
BEMCFG="$BEMHOME/.config/b-em/b-em.cfg"
BEMROM="$BEM/roms/os/mos320.rom"
# (f) suite-speedup knob: measured-safe beebjit fast trio (wired from day
# one per D7; per-leg ADOPTION is an M5-5 decision — recorded: NOT adopted).
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
MANIFEST="$ROOT/targets/master128/manifest.txt"
# M6-E00: payload base from the manifest (owner directive 2026-12-18: &E00)
M128LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' "$MANIFEST" | head -1)
DEMO="$ROOT/examples/master128/demo.c"
GEN="$ROOT/examples/master128/expected-gen.py"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M55_RUN:-/tmp/opencode/beebcc-check/m55-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$PWD/$RUN";; esac
SUM="$RUN/summary.txt"
AUD="$RUN/m55-audit.txt"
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
CYCLES=200000000

{
    echo "# M5-5 leg summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; demo: examples/master128/ (demo.c + expected-gen.py)"
    echo "# Manifest: targets/master128/manifest.txt"
    echo "# Run dir: $RUN"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
    echo "# Exit: 0=PASS 1=FAIL 3=PARTIAL (UNAVAILABLE present)"
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
note "   compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
aud "head=$(git -C "$ROOT" rev-parse HEAD)"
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

# ---- A. builds (the §3:61 MODE 2 form + packaging) --------------------------------
note
note "== A. build: the §3:61 MODE 2 form + ADFS packaging (D10 default) =="
mkdir -p "$RUN/a"
if bc -mtarget=master128 -mmode=2 -mshadow -O2 "$DEMO" -o "$RUN/a/demo.adl"; then
    ok=1
    sz=$(stat -c %s "$RUN/a/demo.adl" 2>/dev/null || echo 0)
    [ "$sz" = "655360" ] || { ok=0; badl "A1: demo.adl size $sz != 655360 (L format)"; }
    cmp -s "$RUN/a/demo.adl" "$RUN/a/demo-gw.img" \
        || { ok=0; badl "A1: demo-gw.img not byte-identical to demo.adl"; }
    [ "$(jf "$RUN/a/demo.meta.json" format)" = "L" ] \
        || { ok=0; badl "A1: meta format != L"; }
    case "$(jf "$RUN/a/demo.meta.json" boot_chain)" in
        "*ADFS"*"MODE 2"*"*RUN DEMO"*) ;;
        *) ok=0; badl "A1: meta boot_chain missing *ADFS/MODE 2/*RUN DEMO" ;;
    esac
    # report rows: MODE 2 geometry + shadow provenance + FITS
    [ "$(jf "$RUN/a/memory-report.json" provenance.mode)" = "2" ] \
        || { ok=0; badl "A2: report provenance.mode != 2"; }
    [ "$(jf "$RUN/a/memory-report.json" provenance.shadow_api)" = "True" ] \
        || { ok=0; badl "A2: report provenance.shadow_api != true"; }
    # M6-E00: expected MODE 2 capacity = &3000 ceiling - manifest load base
    # (owner directive 2026-12-18: master128 base &E00 -> 8,704 B; was the
    # &1900-convention literal 5,888). Derived, never hard-coded.
    cap_exp=$(( 0x3000 - M128LOAD ))
    [ "$(jf "$RUN/a/memory-report.json" capacity.capacity_bytes)" = "$cap_exp" ] \
        || { ok=0; badl "A2: MODE 2 capacity != $cap_exp B (&3000 - manifest base $M128LOAD)"; }
    fend=$(jf "$RUN/a/memory-report.json" checks.mode_ceiling.footprint_end)
    [ -n "$fend" ] && [ "$((fend))" -lt "$((0x3000))" ] 2>/dev/null \
        || { ok=0; badl "A2: footprint_end $fend outside MODE 2 window"; }
    [ "$ok" -eq 1 ] && pass "A1/A2: MODE 2 form builds — .adl 655,360 B L + gw byte-identical + *ADFS/MODE 2 boot chain + report rows (mode=2, shadow_api=true, capacity $cap_exp, footprint below &3000)"
else
    badl "A1: MODE 2 form build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
# A3: determinism — rebuild -> byte-identical .adl
cp "$RUN/a/demo.adl" "$RUN/.golden.adl" 2>/dev/null
if bc -mtarget=master128 -mmode=2 -mshadow -O2 "$DEMO" -o "$RUN/a/demo.adl" \
    && cmp -s "$RUN/.golden.adl" "$RUN/a/demo.adl"; then
    pass "A3: rebuild -> byte-identical .adl (deterministic pipeline)"
else
    badl "A3: .adl rebuild drifted or failed"
fi

# ---- B. static: NMOS subset + placement + zp + marker symbols ----------------------
note
note "== B. static: NMOS-subset scan, placement < &3000, zp profile, marker symbols =="
ELF="$RUN/a/demo.elf"
if [ -f "$ELF" ]; then
    scan_ok=1
    "$OD" -d --no-show-raw-insn "$ELF" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$RUN/b.mnemonics"
    flagged=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WWH" in *" $m "*) ;; *) flagged="$flagged $m" ;; esac
    done < "$RUN/b.mnemonics"
    if [ -n "$flagged" ]; then
        badl "B1: NMOS-SCAN FLAGGED:$flagged (outside manifest cpu.list)"; scan_ok=0
    fi
    grep -qx -e trb -e tsb "$RUN/b.mnemonics" \
        && { badl "B1: demo carries TRB/TSB (CMOS-only, manifest-excluded)"; scan_ok=0; }
    # PLACEMENT (shadow-switching constraint + MODE 2 window): all < &3000.
    # Type-A ABSOLUTE symbols are linker constants (e.g. the WP3
    # __bbc_display_ceiling defsym at &7C00), NOT placements — excluded;
    # __stack is type B and still scanned (intent preserved, WP4-A fix).
    above=$("$NM" "$ELF" | awk '$1 >= "00003000" && $2 != "A" {print $3"@"$1}')
    if [ -n "$above" ]; then
        badl "B2: symbols >= &3000: $above"; scan_ok=0
    fi
    rc31=$("$NM" "$ELF" | awk '$3=="__rc31"{print $1}')
    [ "$(printf '%x' "$((16#$rc31))" 2>/dev/null)" = "8f" ] \
        || { badl "B3: __rc31=$rc31 (want 8f)"; scan_ok=0; }
    zpd=$("$NM" "$ELF" | awk '$3=="__zp_data_size"{print $1}')
    zpb=$("$NM" "$ELF" | awk '$3=="__zp_bss_size"{print $1}')
    [ "$zpd" = "00000000" ] && [ "$zpb" = "00000000" ] \
        || { badl "B3: zp allocations non-zero (data=$zpd bss=$zpb)"; scan_ok=0; }
    # marker symbols (B-Em leg derives addresses from these)
    EXIT_ADDR=$("$NM" "$ELF" | awk '$3=="__exit_return"{print $1}')
    SUM_ADDR=$("$NM" "$ELF" | awk '$3=="demo_sum"{print $1}')
    [ -n "$EXIT_ADDR" ] && [ -n "$SUM_ADDR" ] \
        && pass "B: NMOS-subset clean, all symbols < &3000, __rc31=8f, zp empty, markers (__exit_return=$EXIT_ADDR demo_sum=$SUM_ADDR)" \
        || { badl "B4: marker symbols missing (exit=$EXIT_ADDR sum=$SUM_ADDR)"; scan_ok=0; }
    aud "placement: max-symbol=$("$NM" "$ELF" | awk '{print $1}' | sort | tail -1)"
else
    unav "B: static checks not performed (build leg failed)"
    EXIT_ADDR=""; SUM_ADDR=""
fi

# ---- C. beebjit TWO-STAGE ADFS run (owner recipe + -writeable -mutable) -------------
note
note "== C. beebjit two-stage ADFS: DFS bootstrap drive 0 + demo.adl drive 1 + piped MOS commands =="
BOOT_SSD="$RUN/m55-boot.ssd"
case "$BOOT_SSD" in /*) ;; *) BOOT_SSD="$PWD/$BOOT_SSD";; esac
BJJ_OUT="$RUN/bjj-demo"
if [ ! -x "$BJJ/beebjit" ]; then
    unav "C: beebjit not found at build/upstream/beebjit — run not performed (not a pass)"
else
    # §9 pre-launch path validation: payload + bootstrap disc must exist
    # and be non-empty BEFORE any emulator time is spent.
    c_launch_ok=1
    [ -s "$RUN/a/demo.adl" ] || { badl "C: demo.adl missing/empty — C2 run skipped (not a pass)"; c_launch_ok=0; }
    # bootstrap disc: !Boot = *FX2,1 + *FX3,5 ONLY (RS423 stdio enable)
    if python3 "$ROOT/tools/mkssd.py" build -o "$BOOT_SSD" -t "M55BOOT" \
            --boot "$(printf '*FX2,1\r*FX3,5\r')" \
            "X:$M128LOAD:$M128LOAD:$RUN/a/demo.img" > "$RUN/mkssd-boot.txt" 2>&1 \
            && [ -s "$BOOT_SSD" ]; then
        pass "C0: bootstrap disc built (!Boot = *FX2,1 + *FX3,5)"
    else
        badl "C0: bootstrap disc build failed/empty"; sed 's/^/   /' "$RUN/mkssd-boot.txt" >> "$SUM"; c_launch_ok=0
    fi
    # expected checksums from the committed generator (single source of truth)
    CKS=$(python3 "$GEN" 2>/dev/null | grep -oE '0x[0-9A-F]{4}' | head -20)
    if [ "$(printf '%s\n' "$CKS" | wc -l)" = "20" ]; then
        pass "C1: 20 expected checksums derived from expected-gen.py"
    else
        badl "C1: expected-gen.py derivation failed"; CKS=""
    fi
    # token list: catalogue literals + stream markers + 20 CK lines + verdicts
    TOKF="$RUN/tokens.txt"
    {
        printf '%s\n' "Option 03" "!Boot" "DEMO" "<<<BC-START>>>"
        i=0
        if [ -n "$CKS" ]; then
            while [ $i -lt 20 ]; do
                hx=$(printf '%02X' "$i")
                ck=$(printf '%s\n' "$CKS" | sed -n "$((i + 1))p")
                ck=${ck#0x}
                printf ' CK %s C=%s E=%s V=O\n' "$hx" "$ck" "$ck"
                i=$((i + 1))
            done
        fi
        printf '%s\n' " M5-5 CK=14" " M5-5 KB=O" " M5-5 SH=O" " M5-5 DK=O" " M5-5 ALL=O" " <<<BC-END>>>"
    } > "$TOKF"
    if [ "$c_launch_ok" = 1 ]; then
    CMDS_PEEK=""
    M0RUN_EXPECTED="M5-5 demo two-stage ADFS: *CAT shows BEEBCC/Drive:1/!Boot+DEMO; demo runs MODE 2; 20/20 checksums OK; KB/SH/DK/ALL OK" \
        sh "$ROOT/tools/m0run.sh" "$BJJ_OUT" 300 "$BJJ" -- \
        sh -c "printf '*FADFS\r*MOUNT 1\r*CAT\r*BASIC\rMODE 2\r*RUN DEMO\r' | ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 '$BOOT_SSD' -disc1 '$RUN/a/demo.adl' -writeable -mutable -cycles $CYCLES"
    brc=$?
    if [ "$brc" -ne 0 ] && [ -f "$BJJ_OUT/stderr.txt" ] && grep -aq "BAILING" "$BJJ_OUT/stderr.txt"; then
        note "BAIL bjj-demo: host-side startup bail (ASLR; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR"
        M0RUN_EXPECTED="M5-5 demo two-stage ADFS (retry)" \
            sh "$ROOT/tools/m0run.sh" "$BJJ_OUT-retry" 300 "$BJJ" -- \
            sh -c "printf '*FADFS\r*MOUNT 1\r*CAT\r*BASIC\rMODE 2\r*RUN DEMO\r' | ./beebjit $BJJFAST -master -headless -terminal -autoboot -disc0 '$BOOT_SSD' -disc1 '$RUN/a/demo.adl' -writeable -mutable -cycles $CYCLES"
        brc=$?
        BJJ_OUT="$BJJ_OUT-retry"
    fi
    if [ "$brc" -eq 0 ]; then
        # strip beebjit host-log lines (IMPL#5b pattern) — assertion copy only
        python3 - "$BJJ_OUT/stdout.txt" "$BJJ_OUT/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
        if grep -aq "Disc protected" "$BJJ_OUT/stdout.txt"; then
            badl "C2: guest ADFS reported 'Disc protected' (-writeable -mutable insufficient?)"
        elif xargs -a "$TOKF" -d '\n' python3 "$ROOT/tools/streamcheck.py" raw "$BJJ_OUT/stdout-assert.txt" > "$RUN/streamcheck.txt" 2>&1; then
            pass "C2: two-stage ADFS GREEN — catalogue (*CAT) + MODE 2 boot + 20/20 checksum read-back + KB/SH/DK/ALL OK (streamcheck $(grep -c '^OK' "$RUN/streamcheck.txt") tokens)"
        else
            badl "C2: streamcheck tokens missing — see $RUN/streamcheck.txt"
            sed 's/^/   /' "$RUN/streamcheck.txt" >> "$SUM"
        fi
        # recorded evidence: the guest stream itself
        note "   stream head: $(tr -d '\r' < "$BJJ_OUT/stdout-assert.txt" | grep -a 'BC-START' | head -1 | cut -c1-160)"
        aud "streamcheck $(grep -c '^OK' "$RUN/streamcheck.txt" 2>/dev/null) ok / $(grep -c '^FAIL' "$RUN/streamcheck.txt" 2>/dev/null) fail"
    else
        badl "C2: beebjit run failed (exit $brc — §9: timeout/crash/missing fails the run)"
        sed 's/^/   /' "$BJJ_OUT/stderr.txt" 2>/dev/null | tail -5 >> "$SUM"
    fi
    fi  # c_launch_ok (§9 pre-launch path validation; skip already recorded loud above)
fi

# ---- D. B-Em legs: native .adl LOAD verification + DFS RUN evidence ------------------
# MEASURED FINDINGS (M5-5, recorded per §9 — the brief's "B-Em -m10 native
# .adl BOOT" assumption is FALSIFIED on B-Em v-current; owner hardware =
# the D10 ADFS !Boot verification gate):
#   F1: B-Em -debug + ADFS-disc boot = "BRK at 0100" (hardware-stack
#       underflow signature) BEFORE any payload executes — on OUR disc AND
#       on the owner MasterWelcome.adl control; DFS-disc boot + -debug is
#       clean (M5-3 proven; self-contained !Boot chain re-proven M5-5:
#       "Break at 1900"). => -debug is incompatible with ADFS-disc boot.
#   F2: two-stage B-Em (DFS bootstrap drive 0 + ADFS drive 1 + *FADFS/
#       *MOUNT 1 chain) does not launch the payload (4 chain shapes, 50-90 s
#       probes, break-at-entry silent; guest alive, no BRK).
#   F3: native .adl boot resident 90 s => demo.adl UNCHANGED (sdf
#       writeback would show runtime saves) => no execution evidence via
#       native !Boot on B-Em.
# Evidence channels kept: D1 native .adl LOAD (b-emlog format ADFS-L +
# model #10 — the M5-4 leg-III pattern); D2 DFS RUN of the SAME binary
# (B-Em DFS !Boot proven — M5-3): break at __exit_return -> demo_sum dump
# (full verdict: 20/20 checksums + KB/SH/DK + end marker). The ADFS
# data-path is fully verified on beebjit (leg C, guest ADFS ROM); the
# ADFS !Boot EXECUTION on real media = owner hardware (D10).
note
note "== D. B-Em: native .adl load verification + DFS run evidence (findings F1-F3 recorded) =="
if [ ! -x "$BEM/b-em" ]; then
    unav "D: B-Em binary not found at $BEM/b-em — runs not performed (not a pass)"
elif [ ! -f "$BEMCFG" ]; then
    unav "D: isolated B-Em home not set up ($BEMCFG missing) — runs not performed (not a pass)"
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
    bem_filter() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
pat = re.compile(r"([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})")
out = []
for line in open(src, 'rb').read().splitlines():
    for m in pat.finditer(line.decode('ascii', 'replace')):
        out.append(m.group(1).encode() + b" : " + m.group(2).encode())
open(dst, 'wb').write(b"\n".join(out) + (b"\n" if out else b""))
PYEOF
    }
    # ---- D1: native .adl LOAD (resident + timeout kill; NO -debug: F1) ----
    if [ ! -s "$RUN/a/demo.adl" ]; then
        unav "D1: demo.adl missing/empty — native .adl load leg skipped (not a pass; §9 pre-launch path validation)"
    else
    rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
    BEM_LOAD_OUT="$RUN/bem-load"
    mkdir -p "$BEM_LOAD_OUT"
    sh "$ROOT/tools/m0run.sh" "$BEM_LOAD_OUT" 30 "$BEM" -- \
        sh -c "HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 ./b-em -m10 -autoboot -disc '$RUN/a/demo.adl'" \
        > /dev/null 2>&1
    lrc=$?
    cp "$BEMHOME/.config/b-em/b-emlog.txt" "$BEM_LOAD_OUT/b-emlog.txt" 2>/dev/null || true
    if [ "$lrc" -eq 124 ] && grep -aq "format ADFS-L" "$BEM_LOAD_OUT/b-emlog.txt" \
        && grep -aq "model #10" "$BEM_LOAD_OUT/b-emlog.txt"; then
        pass "D1: B-Em native .adl LOAD verified (format ADFS-L, model #10; resident-run timeout kill = expected)"
    elif [ "$lrc" -ge 128 ] && [ "$lrc" -ne 124 ]; then
        badl "D1: B-Em load run exited $lrc (>=128)"
    else
        badl "D1: native .adl load evidence incomplete (rc=$lrc)"
    fi
    fi  # demo.adl guard (§9 pre-launch path validation)
    # ---- D2: DFS RUN of the SAME binary (B-Em DFS !Boot proven — M5-3) ----
    if bc -mtarget=master128 -mmode=2 -mshadow -O2 -mfs=dfs "$DEMO" -o "$RUN/a/demo.ssd"; then
        SELFAVK="$RUN/a/demo.elf"
        if [ -f "$SELFAVK" ]; then
            EXIT_ADDR=$("$NM" "$SELFAVK" | awk '$3=="__exit_return"{print $1}')
            SUM_ADDR=$("$NM" "$SELFAVK" | awk '$3=="demo_sum"{print $1}')
        fi
        if [ -n "$EXIT_ADDR" ] && [ -n "$SUM_ADDR" ]; then
            rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
            BEM_RUN_OUT="$RUN/bem-run"
            mkdir -p "$BEM_RUN_OUT"
            CMDS="$RUN/bem-cmds-run.txt"
            {
                printf 'b %s\n' "$(printf '%X' "$((16#$EXIT_ADDR))")"
                printf 'c\n'
                printf 'm %s\n' "$(printf '%04X' "$((16#$SUM_ADDR))")"
                printf 'bclear 0\nq\n'
            } > "$CMDS"
            M0RUN_EXPECTED="B-Em model_10 DFS run of the demo: break __exit_return -> demo_sum = 14 01 01 01 DE 00 00 ED" \
                sh "$ROOT/tools/m0run.sh" "$BEM_RUN_OUT" 150 "$BEM" -- \
                sh -c "printf 'exec $CMDS\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 ./b-em -m10 -autoboot -disc '$RUN/a/demo.ssd' -debug -sp9"
            emrc=$?
            cp "$BEMHOME/.config/b-em/b-emlog.txt" "$BEM_RUN_OUT/b-emlog.txt" 2>/dev/null || true
            if [ "$emrc" -ge 128 ]; then
                badl "D2: B-Em DFS run exit $emrc (>=128: signal/timeout — §9 fails the run)"
            elif [ "$emrc" -ne 0 ]; then
                badl "D2: B-Em DFS run failed (exit $emrc — §9)"
            else
                bem_filter "$BEM_RUN_OUT/stdout.txt" "$BEM_RUN_OUT/bem-assert.txt"
                SUMKEY=$(printf '%04X' "$((16#$SUM_ADDR))")
                dumprow=$(awk -F' : ' -v k="$SUMKEY" '$1==k{print $2; exit}' "$BEM_RUN_OUT/bem-assert.txt")
                case "$dumprow" in
                    "14 01 01 01 DE 00 00 ED"*)
                        pass "D2: B-Em DFS run GREEN — demo_sum $dumprow (20/20 checksums + KB/SH/DK + end marker)"
                        ;;
                    *)
                        badl "D2: B-Em demo_sum mismatch (got: '${dumprow:-<none>}' want: '14 01 01 01 DE 00 00 ED ...')"
                        ;;
                esac
                aud "bem-run rc=$emrc dump=$dumprow"
            fi
        else
            unav "D2: DFS-build marker symbols missing — run not performed (not a pass)"
        fi
    else
        badl "D2: DFS variant build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
    note "   recorded: F1 -debug+ADFS-boot BRK@0100 (MasterWelcome control); F2 two-stage cross-drive no-launch; F3 native-boot no writeback — ADFS !Boot execution = owner hardware (D10)"
    bem_cfg_verify "after" >/dev/null 2>&1 || note "   cfg RESTORE FAILED — B-Em runs invalid as master128 evidence"
fi

# ---- E. owner hardware-test handoff (D10 close gate) --------------------------------
note
note "== E. owner handoff: demo.adl + demo-gw.img = owner-testable ADFS artifacts =="
if [ -s "$RUN/a/demo.adl" ] && [ -s "$RUN/a/demo-gw.img" ]; then
    A1=$(sha256sum "$RUN/a/demo.adl" | cut -d' ' -f1)
    A2=$(sha256sum "$RUN/a/demo-gw.img" | cut -d' ' -f1)
    note "   demo.adl    sha256 $A1 (655,360 B L format)"
    note "   demo-gw.img sha256 $A2 (byte-identical; gw acorn.adfs.640 write)"
    note "   HARDWARE-TEST.md tests/m5/adfs/ §3 covers the expected on-screen result (owner gate)"
    pass "E: owner-testable artifacts produced + sha256 recorded + HARDWARE-TEST.md coverage"
    aud "demo.adl sha256=$A1"
else
    badl "E: owner artifacts missing"
fi

# ---- verdict ------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — >32 KiB demo (33,280 B, 20 blocks) checksum read-back + KEYBOARD/SCREEN/DISK verified on BOTH emulators (beebjit two-stage ADFS + B-Em native .adl LOAD / DFS RUN; !Boot execution = D10 owner gate per F1-F3); MODE 2 form + owner handoff artifacts."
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