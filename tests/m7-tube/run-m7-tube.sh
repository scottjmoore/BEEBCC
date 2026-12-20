#!/bin/sh
# BeebCC M7 WP3 runner — tube-6502 build path verification (decision 0006;
# PLAN.md §8 M7, §9 evidence discipline).
#
# Sections:
#   A  manifest consistency (check-manifest-tube.sh)
#   B  BYTE-IDENTITY regression gate: model-b + master128 fixture rebuilds
#      must match the pre-WP3 baseline sha256 (artifacts/m7-tube/wp3/
#      baseline-sha256.txt — captured 2026-12-18 with the OLD link.ld /
#      driver; the defsym parameterisation must not move a single byte).
#      A mismatch is a FAIL — investigate, never adjust the baseline.
#   C  build+fit: known-good tube-hello.c via the driver (.ssd + full
#      artifact set + report FITS + 0006 budget invariants + boot chain
#      has NO MODE line — display host-owned)
#   D  deliberate-oversize rejection (tests/m7-tube/tube-oversize.c:
#      60,000 B bss + code + stack > the 0xF000 region — lld rejects,
#      report OVERFLOW, no artifacts promoted)
#   E  identity-probe structural check (tube image: __bbc_tube_init at
#      .init.060 in the _start chain, OSBYTE &EA call, loud-failure path
#      oswrch+osnewl+rts; model-b gate: probe NOT linked there)
#   F  absent-Tube simulation (STUB osbyte answering X=0 links cleanly
#      with the probe — structural only; behavioural observation is
#      UNAVAILABLE until WP4/owner hardware, recorded honestly)
#   G  NMOS allowlist scan (run-m1.sh pattern)
#   H  mandel7 cross-build: footprint vs the owner-map 0xE800 (59,392 B)
#      code budget (0006 owner-amended 2026-12-20; was 12,288 B)
#   I  B-Em tube boot check — OPTIONAL leg; tube attached via -t<N>
#      (6502 External, index derived from the pinned b-em source; the
#      "-tx <name>" form is silently inert — measured 2026-12-20).
#      Evidence: boot-no-crash; -printstdout capture attempted (uservia
#      PDEST_STDOUT) — the guest marker upgrades this to payload-ran
#      evidence; UNAVAILABLE if absent
#   J  beebjit Tube: UNAVAILABLE (recorded, never a pass — WP1 §6)
#   K  -mload-base override (owner directive 2026-12-20): build at &C000
#      (override in effect: _start + report) + loud out-of-bounds
#      rejections (below excl.low / into the stack window / at the
#      ceiling / malformed spelling / .rom rejection)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
DRV="$ROOT/driver/beebcc.py"
OUT="$ROOT/build/m7-tube"
EV="$ROOT/artifacts/m7-tube/wp3"
SUM="$EV/run-summary.txt"
BEM="${BEEBCC_BEM:-}"  # user-supplied B-Em tree (BEEBCC_BEM); empty => explicit UNAVAILABLE
# Absolute-path normalization (2026-12-20 suite fix): runners pass $BEM as the
# m0run CWD tree AND reference $BEM/b-em inside the command string — a relative
# BEEBCC_BEM becomes unresolvable after cd (exit 127 = §9 FAIL).
if [ -n "$BEM" ]; then BEM=$(cd "$BEM" 2>/dev/null && pwd || printf '%s' "$BEM"); fi
mkdir -p "$OUT" "$EV"
: > "$SUM"

# Baseline sha256 (pre-WP3; artifacts/m7-tube/wp3/baseline-sha256.txt):
MB_HASH="827b406a9301b0479d7877b68dbe358d2595d670e6d9a4df04cde44180f79ac6"
M128_HASH="0e06a348f44da3d596b1201d420ae8d74818d7c8c7b8a83434cf5e336b0bc12c"

# Documented NMOS 6502 mnemonic allowlist (run-m1.sh pattern).
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

fail=0
unavail=0
say() { echo "$@" >> "$SUM"; }
# REVIEW FIX 2026-12-19: B-Em tree is user-supplied (BEEBCC_BEM env;
# hard rule 5 — no hardcoded home). Unset -> explicit UNAVAILABLE +
# PARTIAL (§3:78/§9), never a confusing "ROM missing: /roms/..." FAIL.
if [ -z "$BEM" ]; then
    say "UNAVAILABLE B-Em tree + borrowed ROM source: BEEBCC_BEM unset (user-supplied prerequisite, hard rule 5); export BEEBCC_BEM=<b-em tree> to enable"
    say "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (recorded, not a pass, §9)"
    exit 3
fi
{
    echo "# M7 WP3 run summary — tube-6502 build path (decision 0006)"
    echo "# Verdict lines: FAIL / UNAVAILABLE = recorded; clean = ok."
} >> "$SUM"

# ---- A. Manifest consistency --------------------------------------------------
say ""
say "== A. manifest consistency (targets/tube-6502/manifest.txt) =="
if sh "$ROOT/tests/m7-tube/check-manifest-tube.sh" >> "$SUM" 2>&1; then
    :
else
    say "FAIL: tube manifest consistency check"
    fail=1
fi

# ---- B. Byte-identity regression gate -----------------------------------------
say ""
say "== B. byte-identity gate (model-b + master128 rebuilds vs baseline) =="
mkdir -p "$OUT/byteid-mb" "$OUT/byteid-m128"
if python3 "$DRV" -mtarget=model-b -mmode=7 -Os "$ROOT/tests/m1/hello.c" \
        -o "$OUT/byteid-mb/hello.ssd" > "$OUT/byteid-mb/build.log" 2>&1; then
    h=$(sha256sum "$OUT/byteid-mb/hello.img" | cut -d' ' -f1)
    if [ "$h" = "$MB_HASH" ]; then
        say "OK  : model-b hello.img sha256 == baseline ($h)"
    else
        say "FAIL: model-b hello.img sha256 $h != baseline $MB_HASH"
        fail=1
    fi
else
    say "FAIL: model-b hello rebuild (driver rc!=0)"
    fail=1
fi
if python3 "$DRV" -mtarget=master128 -mmode=7 -Os "$ROOT/examples/master128/demo.c" \
        -o "$OUT/byteid-m128/demo.ssd" > "$OUT/byteid-m128/build.log" 2>&1; then
    h=$(sha256sum "$OUT/byteid-m128/demo.img" | cut -d' ' -f1)
    if [ "$h" = "$M128_HASH" ]; then
        say "OK  : master128 demo.img sha256 == baseline ($h)"
    else
        say "FAIL: master128 demo.img sha256 $h != baseline $M128_HASH"
        fail=1
    fi
else
    say "FAIL: master128 demo rebuild (driver rc!=0)"
    fail=1
fi

# ---- C. Build + fit (known-good) ------------------------------------------------
say ""
say "== C. build+fit: tube-hello.c via driver =="
mkdir -p "$OUT/tube"
if python3 "$DRV" -mtarget=tube-6502 -Os "$ROOT/tests/m7-tube/tube-hello.c" \
        -o "$OUT/tube/HELLO.ssd" > "$OUT/tube/build.log" 2>&1; then
    say "OK  : driver build rc=0"
else
    say "FAIL: driver build rc!=0"
    fail=1
fi
for f in HELLO.ssd HELLO.img HELLO.elf HELLO.map HELLO.meta.json memory-report.json; do
    if [ -s "$OUT/tube/$f" ]; then
        say "OK  : artifact $f"
    else
        say "FAIL: missing artifact $f"
        fail=1
    fi
done
# Report verdicts: FITS + 0006 capacity accounting.
if python3 - "$OUT/tube/memory-report.json" >> "$SUM" 2>&1 <<'PYEOF'
import json, sys
r = json.load(open(sys.argv[1]))
assert r["checks"]["status"] == "FITS", "status != FITS"
assert int(r["capacity"]["capacity_bytes"]) == 0xF000, "capacity != 0xF000"
bd = r["capacity"].get("breakdown")
assert bd and bd["code_data"] == "0xE800" and bd["stack"] == "0x800", \
    "breakdown != 0xE800 + 0x800"
assert r["provenance"].get("target") == "tube-6502", "target != tube-6502"
assert r["provenance"].get("display", "").startswith("host-owned"), \
    "display ownership note missing"
print("   OK: report FITS; capacity 0xF000 = 0xE800 code+data + 0x800 stack;"
      " display host-owned (owner map 2026-12-20; 0006)")
PYEOF
then
    :
else
    say "FAIL: memory-report verdicts (see lines above)"
    fail=1
fi
# Boot chain: NO MODE line (display host-owned — 0006).
boot=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["boot_chain"])' \
       "$OUT/tube/HELLO.meta.json" 2>/dev/null)
if [ "$boot" = "$(printf '*BASIC\r*RUN HELLO')" ]; then
    say "OK  : boot chain '*BASIC / *RUN HELLO' — no MODE (display host-owned)"
else
    say "FAIL: boot chain '$boot' — expected *BASIC / *RUN HELLO (no MODE)"
    fail=1
fi
# Owner-map budget invariants from the image symbols: code+data+BSS
# <= 0xE800 (stack_start <= &F000) and the fixed 0x800 stack below the
# &F800 MOS copy.
ss=$("$NM" "$OUT/tube/HELLO.elf" | awk '$3=="stack_start"{print $1}')
stk=$("$NM" "$OUT/tube/HELLO.elf" | awk '$3=="__stack"{print $1}')
if [ -n "$ss" ] && [ -n "$stk" ]; then
    printf "   stack_start=0x%s __stack=0x%s\n" "$ss" "$stk" >> "$SUM"
    if [ $(( 0x$ss )) -le $(( 0xF000 )) ] && [ $(( 0x$stk )) -le $(( 0xF800 )) ]; then
        say "OK  : 0006 budget invariants (stack_start <= &F000; __stack <= &F800)"
    else
        say "FAIL: 0006 budget invariants violated"
        fail=1
    fi
else
    say "FAIL: stack symbols missing"
    fail=1
fi

# ---- D. Deliberate-oversize rejection ------------------------------------------
say ""
say "== D. deliberate-oversize rejection (tube-oversize 60,000 B bss, external linkage) =="
mkdir -p "$OUT/neg"
rm -f "$OUT/neg/OVERSIZE.ssd" "$OUT/neg/memory-report.json"
if python3 "$DRV" -mtarget=tube-6502 -Os "$ROOT/tests/m7-tube/tube-oversize.c" \
        -o "$OUT/neg/OVERSIZE.ssd" > "$OUT/neg/build.log" 2>&1; then
    say "FAIL: oversized build SUCCEEDED (platform defect — §6:153)"
    fail=1
else
    say "OK  : driver rejected the oversized build (rc!=0)"
fi
if [ -f "$OUT/neg/OVERSIZE.ssd" ]; then
    say "FAIL: stale/promoted .ssd after rejection"
    fail=1
else
    say "OK  : no .ssd promoted"
fi
st=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["checks"]["status"])' \
     "$OUT/neg/memory-report.json" 2>/dev/null)
if [ "$st" = "OVERFLOW" ]; then
    say "OK  : memory report status OVERFLOW (§6:153 diagnostics in report)"
else
    say "FAIL: memory report status '$st' != OVERFLOW"
    fail=1
fi

# ---- E. Identity-probe structural check ----------------------------------------
say ""
say "== E. identity-probe structural check (tube image) =="
if "$NM" "$OUT/tube/HELLO.elf" | grep -q " __bbc_tube_init$"; then
    say "OK  : __bbc_tube_init linked into the tube image"
else
    say "FAIL: __bbc_tube_init missing from the tube image"
    fail=1
fi
chain=$("$OD" -d --no-show-raw-insn "$OUT/tube/HELLO.elf" 2>/dev/null | awk '
    /<_start>:/ { in_start = 1; n = 0; next }
    in_start && /^[[:space:]]*[0-9a-f]+:/ {
        n++
        if (n == 1) { if ($2 != "cld") print "FAIL: first _start instruction is " $2 ", expected cld" }
        if ($2 == "jsr" && $0 ~ /<osbyte>/) print "OK: probe calls osbyte (OSBYTE &EA path)"
        if ($2 == "jsr" && $0 ~ /<oswrch>/) print "OK: failure path outputs via oswrch"
        if ($2 == "jsr" && $0 ~ /<osnewl>/) print "OK: failure path terminates with osnewl"
        if ($2 == "rts") print "OK: failure path RTS (exit via normal services)"
        if (n > 60) exit
    }')
if [ -n "$chain" ]; then
    echo "$chain" | sed 's/^/   /' >> "$SUM"
    echo "$chain" | grep -q "^FAIL" && fail=1
fi
for pat in "osbyte" "oswrch" "osnewl" "RTS"; do
    echo "$chain" | grep -qi "OK:.*$pat" || { say "FAIL: startup chain lacks $pat"; fail=1; }
done
# Gate: model-b must NOT link the probe (byte-identity depends on it).
if "$NM" "$OUT/byteid-mb/hello.elf" | grep -q "__bbc_tube_init"; then
    say "FAIL: model-b image contains __bbc_tube_init (gate broken)"
    fail=1
else
    say "OK  : model-b image has no probe (target-gated linkage)"
fi

# ---- F. Absent-Tube simulation (structural) -------------------------------------
say ""
say "== F. absent-Tube simulation (stub osbyte X=0 — structural) =="
mkdir -p "$OUT/absent"
cat > "$OUT/absent/stub-osbyte.s" <<'STUB'
; M7 WP3 test stub — simulates the host answering OSBYTE &EA with X=0
; (Tube absent). Structural linkage check only: the probe's failure path
; must link cleanly with an absent answer. BEHAVIOUR (message on the host
; display + clean exit) is UNAVAILABLE to observe until WP4/owner hardware
; (B-Em headless capture UNestablished; beebjit has no Tube) — recorded.
        .section .text,"ax",@progbits
        .globl oswrch
oswrch: rts
        .globl osnewl
osnewl: rts
        .globl osbyte
osbyte: ldx #0          ; X=0 -> Tube absent
        rts
STUB
if "$CC" -fno-lto -c "$OUT/absent/stub-osbyte.s" -o "$OUT/absent/stub.o" \
        && "$CC" -nostdlib "$OUT/absent/stub.o" "$ROOT/targets/tube-6502/tube-crt0.S" \
           -Wl,--defsym=__bbc_load_base=0x0800 \
           -Wl,--defsym=__bbc_display_ceiling=0xF800 \
           -e __bbc_tube_init -o "$OUT/absent/absent.elf" \
           > "$OUT/absent/build.log" 2>&1; then
    say "OK  : probe + absent-answer stub links cleanly (failure path sound)"
else
    say "FAIL: absent-simulation link failed"
    fail=1
fi
say "UNAVAILABLE: absent-Tube behaviour (loud message + exit) — no Tube-capable"
    unavail=$((unavail + 1))
say "             headless capture (B-Em dummy video; beebjit no Tube). WP4/owner."

# ---- G. NMOS allowlist scan ------------------------------------------------------
say ""
say "== G. NMOS allowlist scan (tube-hello image) =="
"$OD" -d --no-show-raw-insn "$OUT/tube/HELLO.elf" 2>/dev/null |
    awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$OUT/tube/mnemonics.txt"
flagged=""
while read -r m; do
    [ -z "$m" ] && continue
    case "$NMOS_WHL" in
        *" $m "*) ;;
        *) flagged="$flagged $m" ;;
    esac
done < "$OUT/tube/mnemonics.txt"
if [ -n "$flagged" ]; then
    say "NMOS-SCAN FLAGGED:$flagged"
    fail=1
else
    say "NMOS-SCAN clean ($(tr '\n' ' ' < "$OUT/tube/mnemonics.txt"))"
fi
nops=$("$OD" -d "$OUT/tube/HELLO.elf" 2>/dev/null |
    awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
    sort -u | grep -v '^ea$')
if [ -n "$nops" ]; then
    say "NOP-ENCODING FLAGGED:$nops"
    fail=1
fi

# ---- H. mandel7 cross-build (footprint vs 59,392 B) ----------------------------
say ""
say "== H. mandel7 cross-build (examples/owner-tests/mandel7.c, read-only) =="
mkdir -p "$OUT/mandel7"
if python3 "$DRV" -mtarget=tube-6502 -O2 "$ROOT/examples/owner-tests/mandel7.c" \
        -o "$OUT/mandel7/MANDEL7.ssd" > "$OUT/mandel7/build.log" 2>&1; then
    say "OK  : driver build rc=0"
else
    say "FAIL: mandel7 tube-6502 build rc!=0"
    fail=1
fi
if [ -f "$OUT/mandel7/memory-report.json" ]; then
    st=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["checks"]["status"])' \
         "$OUT/mandel7/memory-report.json" 2>/dev/null)
    if [ "$st" = "FITS" ]; then
        say "OK  : mandel7 memory report FITS"
    else
        say "FAIL: mandel7 memory report status '$st'"
        fail=1
    fi
else
    say "FAIL: mandel7 memory-report.json missing"
    fail=1
fi
ss=$("$NM" "$OUT/mandel7/MANDEL7.elf" 2>/dev/null | awk '$3=="stack_start"{print $1}')
if [ -n "$ss" ]; then
    code=$(( 0x$ss - 0x0800 ))
    say "   mandel7 code+data+BSS = $code B (stack_start &$(printf '%04X' $(( 0x$ss ))); owner-map code budget 59,392 B)"
    if [ "$code" -le 59392 ]; then
        say "OK  : mandel7 fits the owner-map code budget ($code <= 59392)"
    else
        say "FAIL: mandel7 exceeds the owner-map code budget ($code > 59392)"
        fail=1
    fi
else
    say "FAIL: mandel7 stack_start symbol missing"
    fail=1
fi

# ---- I. B-Em tube boot check (optional; boot-no-crash ONLY) ----------------------
say ""
say "== I. B-Em tube boot check (boot-no-crash evidence ONLY) =="
if [ -x "$BEM/b-em" ] && [ -s "$BEM/roms/tube/6502Tube.rom" ]; then
    SSD_ABS=$(CDPATH= cd -- "$(dirname "$OUT/tube/HELLO.ssd")" && pwd)/HELLO.ssd
    # §9 pre-launch path validation: the driver-built disc must exist + be
    # non-empty before any emulator time is spent (build failure in §C
    # records FAIL but must NOT consume a launch here).
    if [ ! -s "$SSD_ABS" ]; then
        say "FAIL: HELLO.ssd missing/empty ($SSD_ABS) — tube boot run skipped (not a pass)"
        fail=1
    else
    # HOME isolation (2026-12-20 hygiene fix): B-Em writes config/CMOS/log
    # back to XDG_CONFIG_HOME on exit — an un-isolated run here appended to
    # the OWNER's ~/.config/b-em/b-emlog.txt (measured; recorded in
    # progress.md). Isolated home = the BEEBCC_BEM_HOME convention (m5-4
    # pattern); the isolated home may not exist yet — mkdir it.
    BEMHOME7="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
    mkdir -p "$BEMHOME7/.config/b-em" 2>/dev/null || true
    # Tube selection (2026-12-20 evidence-integrity fix): b-em's CLI tube
    # flag is -t<N> — an INDEX into tube_defaults (src/model.c; runtime
    # tubes[] is filled from tube_defaults[i] in order). The NAME form
    # "-tx <name>" is SILENTLY INERT: sscanf("%i") fails on "x", curtube
    # stays -1, and the name argument matches no branch — MEASURED: the
    # original §I ran with NO tube attached (config tube=-1/none, 0-byte
    # log). Derive the index from the PINNED b-em source, fail-fast on
    # drift (AGENTS.md rule 7 discipline: never launch on a bad premise).
    TUBE_IDX=$(sed -n '/tube_defaults\[\]/,/^\};/p' "$BEM/src/model.c" \
        | grep '{"' | grep -n '"6502 External"' | cut -d: -f1)
    if [ -z "$TUBE_IDX" ]; then
        say "FAIL: '6502 External' not found in b-em tube_defaults — cannot"
        say "      derive the -t index; §I launch skipped (no bad premise)"
        fail=1
        TUBE_IDX=""
    else
        TUBE_IDX=$((TUBE_IDX - 1))   # entry-list position 1-based → index 0
        # Sanity: the matched entry must carry the 6502Tube ROM.
        sed -n '/tube_defaults\[\]/,/^\};/p' "$BEM/src/model.c" \
            | grep '"6502 External"' | grep -q '"6502Tube"' || {
            say "FAIL: '6502 External' entry lacks the 6502Tube ROM — source"
            say "      drift; §I launch skipped"
            fail=1; TUBE_IDX=""
        }
    fi
    if [ -n "$TUBE_IDX" ]; then
    # -printstdout: uservia PDEST_STDOUT captures guest character output
    # into bem-boot.log — the tube payload's marker upgrades this leg from
    # boot-no-crash to payload-ran evidence when it lands (§9 honest scope).
    ( cd "$BEM" && env HOME="$BEMHOME7" XDG_CONFIG_HOME="$BEMHOME7/.config" \
        SDL_VIDEODRIVER=dummy timeout 90 ./b-em \
        -t"$TUBE_IDX" -printstdout -disc "$SSD_ABS" -autoboot \
        > "$OUT/bem-boot.log" 2>&1 )
    rc=$?
    if [ "$rc" -eq 0 ]; then
        if grep -q "Hello from the 6502 second processor" "$OUT/bem-boot.log" 2>/dev/null; then
            say "OK  : B-Em tube boot rc=0 — PAYLOAD OUTPUT CAPTURED"
            say "      (-printstdout/uservia PDEST_STDOUT): guest marker in"
            say "      bem-boot.log = tube payload ran on the emulated 6502"
            say "      External tube (-t$TUBE_IDX)"
        else
            say "OK  : B-Em tube boot rc=0 (tube attached -t$TUBE_IDX;"
            say "      boot-no-crash within window; guest output NOT captured"
            say "      — WP1 §6 scope; NOT proof the payload ran)"
        fi
    elif [ "$rc" -eq 124 ] && ! grep -qiE "segmentation|segfault|SIGSEGV|SIGABRT|assertion.*abort|panic" "$OUT/bem-boot.log" 2>/dev/null; then
        # m5-4 convention (GUI-resident B-Em): timeout kill is the EXPECTED
        # stop — rc=124 means B-Em was ALIVE at the kill (a crash would exit
        # with a signal, rc>=128). Boot-no-crash within the window = this
        # leg's stated scope; NOT proof the payload ran (§9 honest caveat).
        say "OK  : B-Em tube boot rc=124 = controlled timeout stop (tube"
        say "      attached -t$TUBE_IDX; GUI-resident per m5-4 convention;"
        say "      alive at kill, no crash markers in log — boot-no-crash"
        say "      within window; -printstdout capture EMPTY (measured"
        say "      2026-12-20): SCOPE NOT proof the payload ran)"
    elif grep -q "unable to create display" "$OUT/bem-boot.log"; then
        # Environment condition, NOT a tube/payload result: b-em fails
        # video init even for `-help` (MEASURED M7 WP3: `./b-em -help`
        # fails identically — the failure precedes any disc/tube input).
        # WP1's director record (rc=0, SDL_VIDEODRIVER=dummy,
        # 2026-12-18) does NOT reproduce in the current environment —
        # flagged for the director/emulator stage. UNAVAILABLE, never a
        # pass (§9).
        say "UNAVAILABLE: B-Em video init fails in this environment (even"
    unavail=$((unavail + 1))
        say "             -help fails — 'unable to create display'; WP1 rc=0"
        say "             record does not reproduce). Tube boot leg blocked."
    else
        say "FAIL: B-Em tube boot rc=$rc (timeout/crash = FAILED, §9)"
        fail=1
    fi
    fi  # TUBE_IDX guard (fail-fast on tube_defaults drift)
    fi  # SSD_ABS guard (§9 pre-launch path validation)
else
    say "UNAVAILABLE: B-Em tube ROMs/binary absent at $BEM (local prerequisite)"
    unavail=$((unavail + 1))
fi

# ---- J. beebjit Tube --------------------------------------------------------------
say ""
say "== J. beebjit Tube =="
say "UNAVAILABLE: beebjit does not emulate Tube (WP1 §6 verdict — recorded,"
    unavail=$((unavail + 1))
say "             never a pass, §9)."

# ---- K. -mload-base override (owner directive 2026-12-20) -----------------------
say ""
say "== K. -mload-base override (owner directive 2026-12-20) =="
mkdir -p "$OUT/ovr"
if python3 "$DRV" -mtarget=tube-6502 -Os -mload-base=0xC000 "$ROOT/tests/m7-tube/tube-hello.c" \
        -o "$OUT/ovr/HELLO.ssd" > "$OUT/ovr/build.log" 2>&1; then
    say "OK  : -mload-base=0xC000 build rc=0"
else
    say "FAIL: -mload-base=0xC000 build rc!=0"
    fail=1
fi
# The override must actually reach the link: _start at &C000.
st=$("$NM" "$OUT/ovr/HELLO.elf" 2>/dev/null | awk '$3=="_start"{print $1}')
# 2026-12-20 fix: mos-nm prints bare 8-hex addresses (0000c000) —
# NUMERIC compare (§C pattern); the original string compare vs "c000"
# false-FAILed on the first §K run (override WAS applied: report
# load_base=0xc000 + _start @ 0000c000).
if [ -n "$st" ] && [ $(( 0x$st )) -eq $(( 0xc000 )) ]; then
    say "OK  : override in effect (_start @ &C000)"
else
    say "FAIL: _start @ 0x$st != c000 (override not applied to the link)"
    fail=1
fi
# The report must record the EFFECTIVE base + the override breadcrumb.
lb=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["capacity"]["load_base"])' \
     "$OUT/ovr/memory-report.json" 2>/dev/null)
if [ "$lb" = "0xc000" ]; then
    say "OK  : report load_base reflects the override (0xc000)"
else
    say "FAIL: report load_base '$lb' != 0xc000"
    fail=1
fi
gb=$(python3 -c 'import json,sys; print(any("mload-base" in g for g in json.load(open(sys.argv[1]))["capacity"]["governed_by"]))' \
     "$OUT/ovr/memory-report.json" 2>/dev/null)
if [ "$gb" = "True" ]; then
    say "OK  : report governed_by records the -mload-base override"
else
    say "FAIL: report governed_by missing the -mload-base breadcrumb"
    fail=1
fi
# Out-of-bounds: loud rejection, no artifacts (§6:172 reject-before-overwrite).
#   0x0400 <= memory.excl.low high (&07FF) | 0xF400 >= stack window (&F000)
#   0xF800 >= display.ceiling (&F800)      | zz = malformed (0x-hex only)
for bad in 0x0400 0xF400 0xF800 zz; do
    if python3 "$DRV" -mtarget=tube-6502 -Os -mload-base=$bad "$ROOT/tests/m7-tube/tube-hello.c" \
            -o "$OUT/ovr/BAD.ssd" > "$OUT/ovr/bad-$bad.log" 2>&1; then
        say "FAIL: -mload-base=$bad ACCEPTED (should be rejected)"
        fail=1
    else
        say "OK  : -mload-base=$bad rejected (rc!=0)"
    fi
done
if [ -f "$OUT/ovr/BAD.ssd" ]; then
    say "FAIL: stale/promoted .ssd after -mload-base rejections"
    fail=1
else
    say "OK  : no .ssd promoted after rejections"
fi
# .rom: ROM geometry is image-format-governed (decision 0012) — rejected.
if python3 "$DRV" -mtarget=tube-6502 -Os -mload-base=0xC000 "$ROOT/tests/m7-tube/tube-hello.c" \
        -o "$OUT/ovr/BAD.rom" > "$OUT/ovr/bad-rom.log" 2>&1; then
    say "FAIL: -mload-base with -o FILE.rom ACCEPTED (image-format-governed geometry)"
    fail=1
else
    say "OK  : -mload-base rejected with -o FILE.rom"
fi

say ""
if [ "$fail" -ne 0 ]; then
    say "RUNNER VERDICT: FAIL — see FAIL lines above."
    exit 1
elif [ "$unavail" -gt 0 ]; then
    say "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections recorded (NOT passes, §9); verified legs green."
    exit 3
else
    say "RUNNER VERDICT: PASS — manifest+byte-identity+build/fit+oversize+probe+NMOS+mandel7+load-base verified; all legs ran."
fi
exit 0
