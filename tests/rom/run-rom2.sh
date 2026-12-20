#!/bin/sh
# tests/rom/run-rom2.sh — §13.3 WP3 LANGUAGE-ROM fixture runner (decision
# 0014 §WP3.3): minimal language ROM built from C END-TO-END:
#   (a) driver -mrom-lang (bbc-rom hook contract) -> mkrom -> 16KB image;
#       header type 0xC2, language entry JMP, read-back gate OK; the
#       sideways-RAM-only warning is present (0016, no workspace flag).
#   (b) mkrom WP3 language-vector gate negatives: bit-6/offset-0
#       consistency both ways + out-of-window target + the 0x42 positive
#       control (WP2-measured MOS 3.20: 0x42/0xC2 both enumerate/enter —
#       bit 7 does NOT discriminate language entry; contract §10
#       erratum-1, do not re-litigate).
#   (c) driver negatives: no hook contract -> clear failure; -mrom-lang
#       with a disc output -> clear rejection.
#   (d) NMOS allowlist scan over the fixture object (run-rom1 method).
#   (e) beebjit socket-8 proof: *ROMS enumeration ("ROM 8 LANG 00") +
#       &8E entry evidence (MOS title print + the fixture's "BCC LANG OK"
#       marker; WP2 rules: *FX3,5 gate, bare CR, BRK-terminate via an
#       initialised BRKV — never a self-loop, output would be lost).
#   (f) B-Em cross-leg (BEST EFFORT, optional per the WP3 brief): the
#       proven WP2 cross-check recipe (HOME isolation, DISPLAY=:1, -debug
#       screen dump, break at the fixture's quiet BRK handler — map
#       address). Capture caveat (WP2-recorded): screen dump loses
#       control chars vs beebjit's byte-exact stream. Any environmental
#       failure -> UNAVAILABLE (recorded, never a pass, §9).
#
# Verdict (§9): FAIL -> rc 1; beebjit PASS + B-Em UNAVAILABLE -> PARTIAL
# rc 1 (recorded, never a pass); all pass -> PASS rc 0.
# Usage: sh tests/rom/run-rom2.sh < /dev/null   (override: ROM2_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
MKROM="$ROOT/tools/mkrom.py"
MKSSD="$ROOT/tools/mkssd.py"
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos/bin"
BJJDIR="$ROOT/build/upstream/beebjit"
BEMDIR="$ROOT/build/upstream/b-em"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${ROM2_RUN:-/tmp/opencode/beebcc-check/rom2-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

note "# rom2 §13.3 WP3 runner — $STAMP"
note "# run: $RUN"

# ---- prerequisites -----------------------------------------------------------
TC_OK=1; BJJ_OK=1; BEM_OK=1
if [ ! -x "$TC/mos-bbc-clang" ] || [ ! -x "$TC/llvm-objcopy" ] || [ ! -x "$TC/llvm-objdump" ] || [ ! -x "$TC/llvm-nm" ]; then
    unav "toolchain not bootstrapped ($TC) — fixture/driver build impossible"; TC_OK=0
fi
if [ ! -x "$BJJDIR/beebjit" ]; then
    unav "beebjit not built ($BJJDIR) — socket-8 proof impossible"; BJJ_OK=0
fi
if [ ! -x "$BEMDIR/b-em" ]; then
    unav "b-em not built ($BEMDIR) — cross-leg impossible"; BEM_OK=0
fi

# ---- (a) driver build: -mrom-lang end-to-end ---------------------------------
LANG_ROM="$RUN/lang.rom"
if [ "$TC_OK" = 1 ]; then
    if python3 "$DRIVER" -mtarget=master128 -Os -mrom-lang \
        "$ROOT/tests/rom/lang-hello.c" -o "$LANG_ROM" >"$RUN/drv.log" 2>&1; then
        csz=$(wc -c < "$LANG_ROM" 2>/dev/null | tr -d ' ')
        typeb=$(python3 -c "print(open('$LANG_ROM','rb').read()[6])" 2>/dev/null)
        rd=$(python3 "$MKROM" read "$LANG_ROM" 2>&1)
        ok=1
        [ "$csz" -eq 16384 ] || ok=0
        [ "$typeb" = 194 ] || ok=0          # 0xC2 = bit7 (svc) | bit6 (lang) | 2
        echo "$rd" | grep -q "READ VERDICT: OK" || ok=0
        echo "$rd" | grep -q "language entry: JMP &" || ok=0
        grep -q "bbc-rom hooks resolved" "$RUN/drv.log" || ok=0
        grep -q "WARNING" "$RUN/drv.log" && grep -q "SIDEWAYS RAM only" "$RUN/drv.log" || ok=0
        if [ "$ok" = 1 ]; then
            pass "a driver -mrom-lang: 16384 B, type 0xC2, lang JMP, read OK, hooks-resolved note, sideways-only warning"
        else
            badl "a driver -mrom-lang: build/read/header check failed (log: $RUN/drv.log)"
        fi
    else
        badl "a driver -mrom-lang build failed (log: $RUN/drv.log)"
    fi
    # hook-resolution evidence (the driver's own note): lang resolved, svc absent
    if grep -q "bbc_rom_lang @ &" "$RUN/drv.log" && \
       grep -q "bbc_rom_svc absent" "$RUN/drv.log"; then
        pass "a2 hook resolution note: bbc_rom_lang resolved, bbc_rom_svc absent -> program entry"
    else
        badl "a2 hook resolution note missing/wrong (log: $RUN/drv.log)"
    fi
else
    unav "a driver fixture build (toolchain unavailable)"
fi

# ---- (b) mkrom language-vector gate (WP3) ------------------------------------
if [ -f "$LANG_ROM" ]; then
    # b1: bit 6 set but the language entry zeroed (surgery) -> read FAIL.
    python3 -c "
b=bytearray(open('$LANG_ROM','rb').read()); b[0]=b[1]=b[2]=0
open('$RUN/b1.rom','wb').write(bytes(b))" 2>/dev/null
    if python3 "$MKROM" read "$RUN/b1.rom" >"$RUN/b1.log" 2>&1; then
        badl "b1 bit6-set + zeroed language entry did NOT fail"
    elif ! grep -q "type bit 6 set" "$RUN/b1.log"; then
        badl "b1 wrong failure message (want 'type bit 6 set')"
    else
        pass "b1 bit-6 set + zeroed language entry fails loudly"
    fi
    # b2: language JMP present but bit 6 cleared (surgery) -> read FAIL
    # (the &0000 rule for non-language ROMs).
    python3 -c "
b=bytearray(open('$LANG_ROM','rb').read()); b[6] &= ~0x40
open('$RUN/b2.rom','wb').write(bytes(b))" 2>/dev/null
    if python3 "$MKROM" read "$RUN/b2.rom" >"$RUN/b2.log" 2>&1; then
        badl "b2 lang JMP + bit6-clear did NOT fail"
    elif ! grep -q "&0000 rule" "$RUN/b2.log"; then
        badl "b2 wrong failure message (want '&0000 rule')"
    else
        pass "b2 lang JMP + bit-6 clear fails loudly (&0000 rule)"
    fi
    # b3: build-side rejection — --type 0xC2 (bit 6) with NO language entry.
    printf 'x' > "$RUN/tiny.bin"
    if python3 "$MKROM" build -o "$RUN/b3.rom" -t B3 --type 0xC2 \
        --service-entry payload "$RUN/tiny.bin" >"$RUN/b3.log" 2>&1; then
        badl "b3 build with bit6 + no language entry did NOT fail"
    elif ! grep -q "type bit 6 set" "$RUN/b3.log"; then
        badl "b3 wrong build failure message"
    else
        pass "b3 build rejects bit-6-without-JMP (read-back gate at build)"
    fi
    # b4 positive control: 0x42 (bit 7 CLEAR) language ROM — WP2-measured
    # MOS 3.20 enumerates/enters it (erratum-1: bit 7 does not
    # discriminate); the gate is bit-6 consistency ONLY.
    if python3 "$MKROM" build -o "$RUN/b4.rom" -t B4 --service-entry none \
        --lang-entry 0x8020 "$RUN/tiny.bin" >"$RUN/b4.log" 2>&1 && \
       grep -q "type=0x42" "$RUN/b4.log" && \
       python3 "$MKROM" read "$RUN/b4.rom" 2>&1 | grep -q "READ VERDICT: OK"; then
        pass "b4 0x42 (bit-7 clear) language ROM builds + reads OK (WP2-measured)"
    else
        badl "b4 0x42 language ROM positive control failed"
    fi
    # b5: language entry target outside the window (surgery) -> read FAIL.
    python3 -c "
b=bytearray(open('$LANG_ROM','rb').read()); b[1]=0x34; b[2]=0x12
open('$RUN/b5.rom','wb').write(bytes(b))" 2>/dev/null
    if python3 "$MKROM" read "$RUN/b5.rom" >"$RUN/b5.log" 2>&1; then
        badl "b5 out-of-window language target did NOT fail"
    elif ! grep -q "outside the ROM window" "$RUN/b5.log"; then
        badl "b5 wrong failure message (want 'outside the ROM window')"
    else
        pass "b5 out-of-window language target fails loudly"
    fi
fi

# ---- (c) driver negatives (no hook contract -> clear failure) ------------------
if [ "$TC_OK" = 1 ]; then
    printf 'int main(void) { return 0; }\n' > "$RUN/nohook.c"
    if python3 "$DRIVER" -mtarget=master128 -Os -mrom-lang "$RUN/nohook.c" \
        -o "$RUN/nohook.rom" >"$RUN/negc1.log" 2>&1; then
        badl "c1 -mrom-lang without bbc_rom_lang did NOT fail"
    elif ! grep -q "bbc_rom_lang" "$RUN/negc1.log"; then
        badl "c1 wrong failure message (want the bbc-rom hook citation)"
    else
        pass "c1 -mrom-lang without the hook contract fails loudly (cites bbc_rom_lang)"
    fi
    if python3 "$DRIVER" -mtarget=model-b -mmode=7 -mrom-lang \
        "$ROOT/tests/rom/lang-hello.c" -o "$RUN/lang.ssd" >"$RUN/negc2.log" 2>&1; then
        badl "c2 -mrom-lang with a disc output did NOT fail"
    elif ! grep -q "requires -o FILE.rom" "$RUN/negc2.log"; then
        badl "c2 wrong failure message (want 'requires -o FILE.rom')"
    else
        pass "c2 -mrom-lang with disc output rejected (requires -o FILE.rom)"
    fi
fi

# ---- (d) NMOS allowlist scan over the fixture object --------------------------
if [ "$TC_OK" = 1 ]; then
    if "$TC/mos-bbc-clang" -c -fno-lto "$ROOT/tests/rom/lang-hello.c" \
        -o "$RUN/lang.o" 2>"$RUN/langc.err"; then
        "$TC/llvm-objdump" -d --no-show-raw-insn "$RUN/lang.o" 2>/dev/null | \
            awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$RUN/mnemonics.txt"
        viol=0; nmn=0
        while read -r m; do
            [ -z "$m" ] && continue
            nmn=$((nmn + 1))
            case "$NMOS_WHL" in *" $m "*) ;; *) viol=$((viol + 1)); note "  NMOS violation: $m";; esac
        done < "$RUN/mnemonics.txt"
        if [ "$viol" -eq 0 ]; then
            pass "d NMOS allowlist scan: clean ($nmn mnemonics)"
        else
            badl "d NMOS scan: $viol violation(s)"
        fi
    else
        badl "d fixture assembly failed (log: $RUN/langc.err)"
    fi
fi

# ---- (e) beebjit socket-8 proof ------------------------------------------------
if [ "$BJJ_OK" = 1 ] && [ -f "$LANG_ROM" ]; then
    printf '*FX2,1\r*FX3,5\r*ROMS\r*FX142,8\r' > "$RUN/boot.txt"
    if python3 "$MKSSD" build -o "$RUN/scratch.ssd" -t ROMTEST --boot-file "$RUN/boot.txt" >"$RUN/mkssd.log" 2>&1; then
        (cd "$BJJDIR" && timeout 100 ./beebjit -master -rom 8 "$LANG_ROM" -headless -terminal -autoboot \
            -disc0 "$RUN/scratch.ssd" -cycles 40000000) >"$RUN/bjj.txt" 2>&1
        if grep -q "ROM 8 LANG 00" "$RUN/bjj.txt" && grep -q "BCC LANG OK" "$RUN/bjj.txt"; then
            pass "e beebjit socket-8: *ROMS enumerates 'ROM 8 LANG 00' + &8E entry emits 'BCC LANG OK'"
        else
            badl "e beebjit socket-8: proof absent (log: $RUN/bjj.txt)"
        fi
    else
        badl "e mkssd scratch-disc build failed (log: $RUN/mkssd.log)"
    fi
elif [ "$BJJ_OK" = 0 ]; then
    unav "e beebjit socket-8 proof (beebjit not built)"
fi

# ---- (f) B-Em cross-leg (best effort; optional per the WP3 brief) ---------------
if [ "$BEM_OK" = 1 ] && [ -f "$LANG_ROM" ] && [ -f "$RUN/lang.map" ]; then
    # Quiet-handler address from the link map (the B-Em break point: by
    # the time the handler runs, the marker + *ROMS output are on screen).
    BQ=$(grep -E "rom_brk_quiet" "$RUN/lang.map" | head -1 | awk '{print $1}')
    case "$BQ" in
        [0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;;
        *) BQ="" ;;
    esac
    if [ -z "$BQ" ]; then
        unav "f B-Em cross-leg: quiet-handler address not found in $RUN/lang.map"
    else
        BEMHOME="$RUN/bemhome"
        mkdir -p "$BEMHOME/.config/b-em"
        sed "s|^rom08=.*|rom08=$LANG_ROM|" "$BEMDIR/b-em.cfg" > "$RUN/bem.cfg"
        printf 'break %s\nc\nm 7C00\nm 7D00\nm 7E00\nm 7F00\nq\n' "$BQ" > "$RUN/bem-cmds.txt"
        (cd "$BEMDIR" && printf 'exec %s\n' "$RUN/bem-cmds.txt" | \
            env HOME="$BEMHOME" XDG_CONFIG_HOME="$BEMHOME/.config" DISPLAY=:1 \
            timeout 60 ./b-em -m10 -autoboot -disc "$RUN/scratch.ssd" \
            -cfg "$RUN/bem.cfg" -log "$RUN/bemlog.txt" -debug -sp9 \
            > "$RUN/bem.txt" 2>&1)
        if grep -q "ROM 8 LANG 00" "$RUN/bem.txt" && grep -q "BCC LANG OK" "$RUN/bem.txt"; then
            pass "f B-Em cross-leg: screen dump shows *ROMS enumeration + &8E entry marker (break @$BQ; control-char caveat per WP2)"
        else
            unav "f B-Em cross-leg: discriminators absent in the screen dump (log: $RUN/bem.txt; break @$BQ) — recorded, never a pass (§9)"
        fi
    fi
elif [ "$BEM_OK" = 0 ]; then
    unav "f B-Em cross-leg (b-em not built)"
fi

# ---- verdict ------------------------------------------------------------------
if [ "$fail" -gt 0 ]; then
    note "RUNNER VERDICT: FAIL ($fail failed, $unavail unavailable)"
    exit 1
elif [ "$unavail" -gt 0 ]; then
    note "RUNNER VERDICT: PARTIAL ($fail failed, $unavail unavailable — never a pass, §9)"
    exit 1
else
    note "RUNNER VERDICT: PASS (0 failed, 0 unavailable)"
    exit 0
fi
