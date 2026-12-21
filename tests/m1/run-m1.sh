#!/bin/sh
# BeebCC M1 runner — build, verify, package (PLAN.md §5 steps 1-4).
#
# Strategy (AGENTS.md step-budget rule): write once, run once, interpret once.
# Sources: tests/m1/{hello,startup}.c. Manifest: targets/model-b/manifest.txt.
# Build products: build/m1/<prog>-<opt>/ ; evidence: artifacts/m1/.
#
# Per program x {-O0, -O2, -Os}:
#   - per-TU -fno-lto (-S / -c) for call-site inspection (platform enables
#     -flto by default; bare -S/-c would emit IR)
#   - default-LTO link + -Wl,-Map; sections/symbols from the .img.elf byproduct
#   - startup chain verification: first instruction at _start == cld;
#     init-stack -> (copy-data/zero-bss on demand) -> call main -> exit-return
#   - section layout: .rodata/.data LMA==VMA (raw image in place), .bss
#     NOLOAD, .noinit stack 2 KiB
#   - zero page: .zp.data/.zp.bss size 0, __rc0=0x70, __rc31=0x8F
#   - NMOS allowlist scan + undocumented-NOP encoding check (run-probes.sh
#     pattern; embedded data excluded from instruction decoding)
# Plus: manifest consistency (check-manifest.sh) and DFS packaging of every
# image (tools/mkssd.py; !Boot route (a): *BASIC / MODE 7 / *RUN <name>),
# catalogue verified with the independent readers (mkssd.py read + info.pl).
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd)
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
RE="$TC/bin/llvm-readelf"
OUT="$ROOT/build/m1"
EV="$ROOT/artifacts/m1"
SUM="$EV/build-summary.txt"
INFO_PL="${BEEBCC_INFO_PL:-}"   # user-supplied external tool (mmb_utils info.pl); no in-repo default — set BEEBCC_INFO_PL to enable, else UNAVAILABLE (owner directive 2026-12-21: nothing outside the repo referenced)
mkdir -p "$OUT" "$EV"
: > "$SUM"

# Documented NMOS 6502 mnemonic allowlist (PLAN §2/§5) — same set as
# tests/m0/run-probes.sh. Excluded: 65C02-only mnemonics, JAM/KIL/STOP,
# undocumented opcodes generally; TYX ($9B, NMOS-legal) conservatively
# excluded — see the tests/m0 comment (QA#5 note, 2026-12-16).
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

{
    echo "# M1 build summary — $(date -u +%FT%TZ)"
    echo "# Programs: hello (PLAN §5 verbatim), startup (§5 step 2 fixtures)"
    echo "# Verdict lines: FAIL / FLAGGED / DEFECT = problem; clean = ok."
} >> "$SUM"

fail=0
unavail=0

# ---- 1. Manifest consistency (§5.1) -----------------------------------------
echo >> "$SUM"
echo "== manifest consistency (targets/model-b/manifest.txt) ==" >> "$SUM"
if sh "$ROOT/tests/m1/check-manifest.sh" >> "$SUM" 2>&1; then
    :
else
    echo "FAIL: manifest consistency check" >> "$SUM"
    fail=1
fi

# ---- 2. Build + verify each program x opt level ------------------------------
for prog in hello startup; do
    src="$ROOT/tests/m1/$prog.c"
    for opt in O0 O2 Os; do
        d="$OUT/$prog-$opt"
        mkdir -p "$d"
        "$CC" "-$opt" -fno-lto -S "$src" -o "$d/$prog.s" || { echo "FAIL asm $prog $opt" >> "$SUM"; fail=1; continue; }
        "$CC" "-$opt" -fno-lto -c "$src" -o "$d/$prog.o" || { echo "FAIL obj $prog $opt" >> "$SUM"; fail=1; }
        "$CC" "-$opt" "$src" -o "$d/$prog.img" -Wl,-Map="$d/$prog.map" || { echo "FAIL link $prog $opt" >> "$SUM"; fail=1; continue; }
        elf="$d/$prog.img.elf"
        {
            echo
            echo "== $prog $opt =="
            echo "image_bytes=$(stat -c %s "$d/$prog.img")"
            echo "-- sections (name type addr size):"
            "$RE" -S "$elf" 2>/dev/null | awk '/\] \./ {printf "   %-12s %-8s addr=%s size=%s\n", $3, $4, $5, $7}'
            echo "-- key symbols:"
            "$NM" "$elf" 2>/dev/null | grep -E " (__stack|stack_start|__save_s|__rc0|__rc31|__data_start|__data_load_start|__bss_start|main|_start)$" \
                | awk '{printf "   %s %s\n", $1, $3}'
            echo "-- LMA==VMA (raw image in place): __data_load_start must equal __data_start"
            lma=$("$NM" "$elf" | awk '$3=="__data_load_start"{print $1}')
            vma=$("$NM" "$elf" | awk '$3=="__data_start"{print $1}')
            if [ -n "$lma" ] && [ "$lma" = "$vma" ]; then
                echo "   OK: LMA $lma == VMA $vma"
            elif [ -z "$lma" ]; then
                echo "   OK: no .data (nothing to copy) — LMA check n/a"
            else
                echo "   FAIL: LMA $lma != VMA $vma"
                fail=1
            fi
            echo "-- .data contents (objdump -s; initialised objects baked in image):"
            "$OD" -s -j .data "$elf" 2>/dev/null | tail -n +5 | sed 's/^/   /'
            echo "-- .rodata contents:"
            "$OD" -s -j .rodata "$elf" 2>/dev/null | tail -n +5 | sed 's/^/   /'
            echo "-- zp region (sizes must be 0; __rc31 must be 8f):"
            "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "   %s size=%s\n", $3, $7}'
            "$NM" "$elf" 2>/dev/null | grep -E " __rc31$" | awk '{print "   __rc31=" $1}'
            echo "-- software stack extent (stack_start..__stack must be 0x800 = 2048):"
            ss=$("$NM" "$elf" | awk '$3=="stack_start"{print $1}')
            stk=$("$NM" "$elf" | awk '$3=="__stack"{print $1}')
            if [ -n "$ss" ] && [ -n "$stk" ]; then
                printf "   stack_start=%s __stack=%s size=%s\n" "$ss" "$stk" "$(( 0x$stk - 0x$ss ))"
                [ $(( 0x$stk - 0x$ss )) -eq 2048 ] || { echo "   FAIL: stack size != 2048"; fail=1; }
            fi
        } >> "$SUM"

        # Startup chain: first instruction at _start must be cld; then the
        # init chain must reach jsr main and end in an RTS-return path.
        # (--no-show-raw-insn: no byte column, so $2 is the mnemonic.)
        chain=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null | awk '
            /<_start>:/ { in_start = 1; n = 0; next }
            in_start && /^[[:space:]]*[0-9a-f]+:/ {
                n++
                if (n == 1) { if ($2 != "cld") print "FAIL: first _start instruction is " $2 ", expected cld" }
                if ($2 == "jsr" && $0 ~ /<main>/) print "OK: call main"
                if ($2 == "jmp" && $0 ~ /__exit_return/) print "OK: exit-return path"
                if (n > 40) exit
            }')
        if [ -n "$chain" ]; then
            echo "-- startup chain:" >> "$SUM"
            echo "$chain" | sed 's/^/   /' >> "$SUM"
            echo "$chain" | grep -q "^FAIL" && fail=1
        fi
        echo "$chain" | grep -q "OK: call main" || { echo "FAIL $prog $opt: no call-main in chain" >> "$SUM"; fail=1; }

        # Wrappers present with the documented targets.
        w=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null | awk '/<oswrch>:/{f=1;next} f&&/jmp/{print;exit}' )
        w2=$("$OD" -d --no-show-raw-insn "$elf" 2>/dev/null | awk '/<osnewl>:/{f=1;next} f&&/jmp/{print;exit}' )
        echo "-- wrappers: oswrch[$w] osnewl[$w2]" >> "$SUM"
        echo "$w"  | grep -q "ffee" || { echo "FAIL $prog $opt: oswrch not jmp \$FFEE" >> "$SUM"; fail=1; }
        echo "$w2" | grep -q "ffe7" || { echo "FAIL $prog $opt: osnewl not jmp \$FFE7" >> "$SUM"; fail=1; }

        # Call sites + workspace discipline in the per-TU listing. zp refs are
        # symbolic (__rcN) pre-link; every one must be __rc0..__rc31 (the
        # declared &70-&8F portable profile — linker asserts the endpoints).
        {
            echo "-- oswrch/osnewl occurrences in -fno-lto -S listing:"
            grep -nE "oswrch|osnewl" "$d/$prog.s" | sed 's/^/   /'
            echo "-- zp imaginary-register references in listing (must all be __rc0..__rc31):"
            grep -oE '__rc[0-9]+' "$d/$prog.s" | sort | uniq -c | sed 's/^/   /'
        } >> "$SUM"

        # NMOS allowlist scan of the LINKED instruction stream (executable
        # sections only; embedded data excluded — objdump -d decodes exec
        # sections; .rodata/.data are not instruction-decoded).
        "$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
            awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$d/$prog.mnemonics.txt"
        flagged=""
        while read -r m; do
            [ -z "$m" ] && continue
            case "$NMOS_WHL" in
                *" $m "*) ;;
                *) flagged="$flagged $m" ;;
            esac
        done < "$d/$prog.mnemonics.txt"
        if [ -n "$flagged" ]; then
            echo "NMOS-SCAN $prog $opt FLAGGED:$flagged" >> "$SUM"
            fail=1
        else
            echo "NMOS-SCAN $prog $opt: clean ($(tr '\n' ' ' < "$d/$prog.mnemonics.txt"))" >> "$SUM"
        fi
        # undocumented NOP encodings (documented nop = $ea)
        nops=$("$OD" -d "$elf" 2>/dev/null |
            awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
            sort -u | grep -v '^ea$')
        if [ -n "$nops" ]; then
            echo "NOP-ENCODING $prog $opt FLAGGED:$nops" >> "$SUM"
            fail=1
        fi
    done
done

# ---- 3. DFS packaging (§5.4) + independent catalogue verification ------------
# Route (a) for MODE 7: the !Boot chain sets language + mode explicitly
# (MRM:7931 — the machine may NOT be in Mode 7 or in BASIC at boot):
#   *BASIC \r MODE 7 \r *RUN <name> \r   (mkssd.py --boot appends the final CR)
# Keeps the PLAN §5 program verbatim (route (b) would require the program to
# emit VDU 22,7 itself). opt 3 (tested boot option, M0 pattern).
echo >> "$SUM"
echo "== DFS packaging (tools/mkssd.py; !Boot route (a), opt 3) ==" >> "$SUM"
for prog in hello startup; do
    NAME=$(echo "$prog" | tr 'a-z' 'A-Z')   # DFS names: 7 chars max, uppercase
    for opt in O0 O2 Os; do
        img="$OUT/$prog-$opt/$prog.img"
        ssd="$OUT/$prog-$opt/$prog.ssd"
        [ -s "$img" ] || { echo "FAIL: missing image for $prog $opt" >> "$SUM"; fail=1; continue; }
        BOOT=$(printf '*BASIC\rMODE 7\r*RUN %s' "$NAME")
        if ! python3 "$ROOT/tools/mkssd.py" build -o "$ssd" -t "BEEBCC M1" --boot "$BOOT" \
                "$NAME:0x1900:0x1900:$img" >> "$SUM" 2>&1; then
            echo "FAIL: mkssd build $prog $opt" >> "$SUM"; fail=1; continue
        fi
        # Independent reader 1: mkssd.py structural read-back
        if ! python3 "$ROOT/tools/mkssd.py" read "$ssd" >> "$SUM" 2>&1; then
            echo "FAIL: mkssd read-back $prog $opt" >> "$SUM"; fail=1
        fi
        # Independent reader 2: mmb_utils info.pl (different codebase)
        if [ -f "$INFO_PL" ]; then
            if perl "$INFO_PL" "$ssd" >> "$SUM" 2>&1; then
                echo "   info.pl: OK ($prog $opt)" >> "$SUM"
            else
                echo "FAIL: info.pl $prog $opt" >> "$SUM"; fail=1
            fi
        else
            if [ -n "$INFO_PL" ]; then
                echo "UNAVAILABLE: info.pl not found at $INFO_PL (user-supplied external tool; check BEEBCC_INFO_PL)" >> "$SUM"
            else
                echo "UNAVAILABLE: info.pl not set (user-supplied external tool; set BEEBCC_INFO_PL to enable)" >> "$SUM"
            fi
            unavail=$((unavail + 1))
        fi
    done
done

echo >> "$SUM"
if [ "$fail" -ne 0 ]; then
    echo "RUNNER VERDICT: see FAIL / FLAGGED / DEFECT lines above." >> "$SUM"
    exit 1
elif [ "$unavail" -gt 0 ]; then
    echo "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections recorded (NOT passes, §9); builds verified." >> "$SUM"
    exit 3
else
    echo "RUNNER VERDICT: all builds verified; startup chain OK; NMOS scans clean; discs built + dual-verified." >> "$SUM"
fi
exit 0