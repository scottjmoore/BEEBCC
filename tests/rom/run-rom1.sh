#!/bin/sh
# tests/rom/run-rom1.sh — §13.3 Phase 1 paged-ROM image runner (decision 0012).
#
# Verifies the bank-agnostic 16KB paged-ROM image path end-to-end:
#   (a) svc-hello fixture: assemble -> mkrom build -> independent read-back.
#   (b) 4 negative gates fail loudly (oversize / bad-copyright / corrupt /
#       entry-outside-window) — a malformed ROM never passes silently.
#   (c) NMOS allowlist scan over the svc payload (run-m1.sh --no-show-raw-insn
#       method, NMOS_WHL set).
#   (d) beebjit socket-8: scratch disc (*FX2,1 *FX3,5 *ROMS *BCC) -> the ROM
#       is parsed by *ROMS (title) AND the service entry emits via OSWRCH.
#   (e) driver -o FILE.rom: a C program builds to a valid 16K image;
#       e2 -mrom-workspace (decision 0016): EPROM-safe split (stack in the
#       main-RAM workspace, .text in the window); e3 default build warns
#       sideways-RAM-only; e4 negatives (disc output, window overlap).
#   (f) B-Em = UNAVAILABLE (recorded, never chased — beebjit socket-8 is the
#       proof; the B-Em service-call gap is root-caused, see progress records).
#
# Type-flag note (progress 2026-12-19): mkrom DEFAULT_TYPE=0x82 — bit 7 =
# "has a service entry, all ROMs should have this bit set" (NAUG §17.1.3:
# 12745-46). MEASURED (beebjit MOS 3.20): MOS never offers *<cmd> to a ROM
# with bit 7 clear ("Bad command"); bit 7 set -> the service entry runs.
#
# Verdict (§9): FAIL -> rc 1; beebjit PASS + B-Em UNAVAILABLE -> PARTIAL rc 1
# (recorded, never a pass); all pass -> PASS rc 0. Suite standard-mode reads
# the RUNNER VERDICT line.
# Usage: sh tests/rom/run-rom1.sh < /dev/null   (override: ROM1_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
MKROM="$ROOT/tools/mkrom.py"
MKSSD="$ROOT/tools/mkssd.py"
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos/bin"
BJJDIR="$ROOT/build/upstream/beebjit"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${ROM1_RUN:-/tmp/opencode/beebcc-check/rom1-dev-$STAMP}"
# beebjit runs with cwd = $BJJDIR; normalise RUN to absolute so the -rom/-disc0
# paths resolve regardless of cwd (a relative ROM1_RUN would otherwise break).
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

note "# rom1 §13.3 P1 runner — $STAMP"
note "# run: $RUN"

# ---- prerequisites -----------------------------------------------------------
TC_OK=1; BJJ_OK=1
if [ ! -x "$TC/mos-bbc-clang" ] || [ ! -x "$TC/llvm-objcopy" ] || [ ! -x "$TC/llvm-objdump" ]; then
    unav "toolchain not bootstrapped ($TC) — fixture/driver build impossible"; TC_OK=0
fi
if [ ! -x "$BJJDIR/beebjit" ]; then
    unav "beebjit not built ($BJJDIR) — socket-8 proof impossible"; BJJ_OK=0
fi

# ---- (a) svc-hello fixture: assemble + mkrom build + read-back ---------------
SVC_BIN="$RUN/svc.bin"
ROMTEST="$RUN/romtest.rom"
if [ "$TC_OK" = 1 ]; then
    if "$TC/mos-bbc-clang" -c -fno-lto "$ROOT/tests/rom/svc-hello.S" -o "$RUN/svc.o" 2>"$RUN/svc.err" && \
       "$TC/llvm-objcopy" -O binary "$RUN/svc.o" "$SVC_BIN" 2>>"$RUN/svc.err"; then
        sz=$(wc -c < "$SVC_BIN" | tr -d ' ')
        if [ "$sz" -eq 111 ]; then pass "a1 svc-hello assemble: $sz B payload"; else badl "a1 svc-hello payload $sz B (expect 111)"; fi
        if python3 "$MKROM" build -o "$ROMTEST" -t ROMTEST --service-entry payload "$SVC_BIN" >"$RUN/mkrom.log" 2>&1; then
            if python3 "$MKROM" read "$ROMTEST" 2>&1 | grep -q "READ VERDICT: OK"; then
                pass "a2 mkrom build + read-back: READ VERDICT OK"
            else
                badl "a2 mkrom read-back not OK"
            fi
        else
            badl "a2 mkrom build failed (log: $RUN/mkrom.log)"
        fi
    else
        badl "a1 svc-hello assembly failed (log: $RUN/svc.err)"
    fi
else
    unav "a svc-hello fixture build (toolchain unavailable)"
fi

# ---- (b) negative gates fail loudly ------------------------------------------
if [ "$TC_OK" = 1 ] && [ -f "$SVC_BIN" ]; then
    head -c 17000 /dev/zero > "$RUN/big.bin"
    if python3 "$MKROM" build -o "$RUN/big.rom" -t BIG --service-entry none "$RUN/big.bin" >"$RUN/neg1.log" 2>&1; then
        badl "b1 oversize payload did NOT fail"
    else
        pass "b1 oversize payload fails loudly"
    fi
    if python3 "$MKROM" build -o "$RUN/badc.rom" -t X --copyright "XX bad" --service-entry none "$SVC_BIN" >"$RUN/neg2.log" 2>&1; then
        badl "b2 bad copyright did NOT fail"
    else
        pass "b2 bad copyright (not '(C') fails loudly"
    fi
    # b3 corrupt a built image: the offset-7 field must point at NUL; force 0xFF
    if [ -f "$ROMTEST" ]; then
        python3 -c "
b=bytearray(open('$ROMTEST','rb').read()); b[b[7]]=0xFF; open('$RUN/corrupt.rom','wb').write(bytes(b))" 2>/dev/null
        if python3 "$MKROM" read "$RUN/corrupt.rom" >"$RUN/neg3.log" 2>&1; then
            badl "b3 corrupt image read did NOT fail"
        else
            pass "b3 corrupt image read fails loudly"
        fi
    fi
    if python3 "$MKROM" build -o "$RUN/ent.rom" -t X --service-entry 0x1234 "$SVC_BIN" >"$RUN/neg4.log" 2>&1; then
        badl "b4 entry-outside-window did NOT fail"
    else
        pass "b4 entry-outside-window fails loudly"
    fi
    # b5 REVIEW FIX 2026-12-19: trailing option with no value — clean die,
    # never an IndexError traceback.
    if python3 "$MKROM" build -o "$RUN/b5.rom" -t >"$RUN/neg5.log" 2>&1; then
        badl "b5 trailing -t (no value) did NOT fail"
    elif grep -qE "Traceback|IndexError" "$RUN/neg5.log"; then
        badl "b5 trailing -t crashed with a traceback (want clean die)"
    elif ! grep -q "requires a value" "$RUN/neg5.log"; then
        badl "b5 trailing -t failed without 'requires a value'"
    else
        pass "b5 trailing option fails cleanly (no traceback)"
    fi
    # b6 REVIEW FIX 2026-12-19: type-flag entry bits derived from the
    # entries unless --type is explicit (NAUG §17.1.3 bit7/bit6).
    t6=1
    python3 "$MKROM" build -o "$RUN/b6a.rom" -t X --service-entry payload "$SVC_BIN" 2>&1 | grep -q "type=0x82" || t6=0
    python3 "$MKROM" build -o "$RUN/b6b.rom" -t X --service-entry none "$SVC_BIN" 2>&1 | grep -q "type=0x02" || t6=0
    python3 "$MKROM" build -o "$RUN/b6c.rom" -t X --service-entry payload --lang-entry 0x8000 "$SVC_BIN" 2>&1 | grep -q "type=0xc2" || t6=0
    python3 "$MKROM" build -o "$RUN/b6d.rom" -t X --service-entry payload --type 0x99 "$SVC_BIN" 2>&1 | grep -q "type=0x99" || t6=0
    if [ "$t6" = 1 ]; then
        pass "b6 type derivation: 0x82 default / 0x02 svc-none / 0xC2 lang / 0x99 explicit"
    else
        badl "b6 type derivation wrong (want 0x82/0x02/0xC2/0x99)"
    fi
    # b7 WP2 finding 2026-12-19: MOS gates recognition on ALL THREE bytes
    # of "(C)" (NAUG §17.1.8; MEASURED: a "(C " copyright passed the old
    # 2-byte check and MOS then showed "ROM 8 ?" / refused entry) — a
    # 2-byte prefix must fail.
    if python3 "$MKROM" build -o "$RUN/b7.rom" -t X --copyright "(C 2026 BeebCC" --service-entry none "$SVC_BIN" >"$RUN/neg7.log" 2>&1; then
        badl "b7 '(C ' 2-byte copyright did NOT fail"
    elif ! grep -q "(C)" "$RUN/neg7.log"; then
        badl "b7 wrong failure message (want the 3-byte gate citation)"
    else
        pass "b7 '(C ' 2-byte copyright fails (MOS 3-byte gate, WP2)"
    fi
fi

# ---- (c) NMOS allowlist scan over the svc payload ----------------------------
if [ "$TC_OK" = 1 ] && [ -f "$RUN/svc.o" ]; then
    "$TC/llvm-objdump" -d --no-show-raw-insn "$RUN/svc.o" 2>/dev/null | \
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$RUN/mnemonics.txt"
    viol=0; nmn=0
    while read -r m; do
        [ -z "$m" ] && continue
        nmn=$((nmn + 1))
        case "$NMOS_WHL" in *" $m "*) ;; *) viol=$((viol + 1)); note "  NMOS violation: $m";; esac
    done < "$RUN/mnemonics.txt"
    if [ "$viol" -eq 0 ]; then pass "c NMOS allowlist scan: clean ($nmn mnemonics)"; else badl "c NMOS scan: $viol violation(s)"; fi
fi

# ---- (d) beebjit socket-8 proof ----------------------------------------------
if [ "$BJJ_OK" = 1 ] && [ -s "$ROMTEST" ]; then
    printf '*FX2,1\r*FX3,5\r*ROMS\r*BCC\r' > "$RUN/boot.txt"
    if python3 "$MKSSD" build -o "$RUN/scratch.ssd" -t ROMTEST --boot-file "$RUN/boot.txt" >"$RUN/mkssd.log" 2>&1; then
        (cd "$BJJDIR" && timeout 100 ./beebjit -master -rom 8 "$ROMTEST" -headless -terminal -autoboot \
            -disc0 "$RUN/scratch.ssd" -cycles 40000000) >"$RUN/bjj.txt" 2>&1
        if grep -q "ROM 8 ROMTEST" "$RUN/bjj.txt" && grep -q "BEEBCC ROM P1 OK" "$RUN/bjj.txt"; then
            pass "d beebjit socket-8: *ROMS parses title + service entry emits via OSWRCH"
        else
            badl "d beebjit socket-8: proof absent (log: $RUN/bjj.txt)"
        fi
    else
        badl "d mkssd scratch-disc build failed (log: $RUN/mkssd.log)"
    fi
elif [ "$BJJ_OK" = 0 ]; then
    unav "d beebjit socket-8 proof (beebjit not built)"
fi

# ---- (e) driver -o FILE.rom --------------------------------------------------
if [ "$TC_OK" = 1 ]; then
    printf 'int main(void) { return 0; }\n' > "$RUN/romc.c"
    if python3 "$DRIVER" -mtarget=master128 -Os "$RUN/romc.c" -o "$RUN/romc.rom" >"$RUN/drv.log" 2>&1; then
        csz=$(wc -c < "$RUN/romc.rom" 2>/dev/null | tr -d ' ')
        if [ "$csz" -eq 16384 ] && python3 "$MKROM" read "$RUN/romc.rom" 2>&1 | grep -q "READ VERDICT: OK"; then
            pass "e driver -o FILE.rom: 16384 B + READ VERDICT OK"
        else
            badl "e driver .rom: size=$csz or read not OK"
        fi
    else
        badl "e driver .rom build failed (log: $RUN/drv.log)"
    fi
    # e2 REVIEW WAVE 3 (decision 0016 option (a)): EPROM-safe workspace —
    # writable-section VMAs move to main RAM below the window; the image
    # stays 16KB + read-back OK; the map proves the split (.noinit stack
    # in the workspace, .text in the window).
    if python3 "$DRIVER" -mtarget=master128 -Os -mrom-workspace=0x4000:0x1000 \
        "$RUN/romc.c" -o "$RUN/romws.rom" >"$RUN/drvws.log" 2>&1; then
        wsz=$(wc -c < "$RUN/romws.rom" 2>/dev/null | tr -d ' ')
        ok=1
        [ "$wsz" -eq 16384 ] || ok=0
        python3 "$MKROM" read "$RUN/romws.rom" 2>&1 | grep -q "READ VERDICT: OK" || ok=0
        # map: .noinit section VMA inside 0x4000-0x4FFF; .text inside window
        grep -qE "^[[:space:]]+4[0-9a-f]{3}[[:space:]].*\.noinit" "$RUN/romws.map" 2>/dev/null || ok=0
        grep -qE "^[[:space:]]+8[0-9a-f]{3}[[:space:]].*\.text" "$RUN/romws.map" 2>/dev/null || ok=0
        if [ "$ok" = 1 ]; then
            pass "e2 -mrom-workspace: 16384 B + read OK + map split (stack in workspace, .text in window)"
        else
            badl "e2 -mrom-workspace: size/read/map check failed (log: $RUN/drvws.log, $RUN/romws.map)"
        fi
    else
        badl "e2 -mrom-workspace build failed (log: $RUN/drvws.log)"
    fi
    # e3 default .rom build warns loudly (own-page = sideways-RAM only, 0014)
    if grep -q "WARNING" "$RUN/drv.log" 2>/dev/null && \
       grep -q "SIDEWAYS RAM only" "$RUN/drv.log" 2>/dev/null; then
        pass "e3 default .rom build warns sideways-RAM-only (0016 no-silent-default)"
    else
        badl "e3 default .rom build missing the sideways-only warning"
    fi
    # e4 negatives: workspace with a disc output + workspace reaching into
    # the window — both fail loudly (driver bounds checks, §3:65 clarity).
    if python3 "$DRIVER" -mtarget=model-b -mmode=7 -mrom-workspace=0x4000:0x1000 \
        "$RUN/romc.c" -o "$RUN/romc.ssd" >"$RUN/negws1.log" 2>&1 && \
       grep -q "requires -o FILE.rom" "$RUN/negws1.log"; then
        badl "e4a workspace with disc output did NOT fail"
    elif ! grep -q "requires -o FILE.rom" "$RUN/negws1.log" 2>/dev/null; then
        badl "e4a workspace+disc: wrong failure message"
    else
        pass "e4a workspace with disc output fails loudly"
    fi
    if python3 "$DRIVER" -mtarget=master128 -Os -mrom-workspace=0x7000:0x2000 \
        "$RUN/romc.c" -o "$RUN/romc2.rom" >"$RUN/negws2.log" 2>&1; then
        badl "e4b workspace overlapping the window did NOT fail"
    elif ! grep -q "reaches into" "$RUN/negws2.log" 2>/dev/null; then
        badl "e4b overlap: wrong failure message"
    else
        pass "e4b workspace overlapping the window fails loudly"
    fi
fi

# ---- (f) B-Em UNAVAILABLE (recorded, never chased) ---------------------------
unav "f B-Em: service-call gap (handler never entered; page_rom slot-mapping hypothesis unconfirmed) — beebjit socket-8 is the proof; recorded not passed (§9), not chased"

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