#!/bin/sh
# BeebCC M0 step-3 probe runner — versioned test infrastructure.
#
# Strategy (AGENTS.md step-budget rule): write once, run once, interpret once.
# Sources: tests/m0/p-*.c. Evidence output: artifacts/m0/probes/step3/
# (gitignored). Rerunnable at any time; the director executed it 2026-12-15
# during the Strata engine outage.
#
# Per probe x {-O0, -O2, -Os}:
#   - per-TU -fno-lto (-S / -c) for inspection (platform enables -flto by
#     default; bare -S/-c would emit IR)
#   - default-LTO link for sizes; -Wl,-Map for the linker map
#   - sections/symbols from the automatic <output>.img.elf byproduct
#   - NMOS allowlist scan of the LINKED .text (executable sections only;
#     embedded data excluded from instruction decoding, PLAN §5)
#   - undocumented-NOP encoding check (documented nop = $ea)
# Plus the negative fixture: tests/m0/overflow-ram.c must be REJECTED.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
PREFIX="$ROOT/build/toolchain/llvm-mos"
CC="$PREFIX/bin/mos-bbc-clang"
NM="$PREFIX/bin/llvm-nm"
OD="$PREFIX/bin/llvm-objdump"
RE="$PREFIX/bin/llvm-readelf"
OUT="$ROOT/artifacts/m0/probes/step3"
SUM="$OUT/summary-tables.txt"
mkdir -p "$OUT"
: > "$SUM"

# Documented NMOS 6502 mnemonic allowlist (PLAN §2/§5). Excluded:
# 65C02-only mnemonics (STZ TRB TSB BRA BBR* RMB* SMB*), JAM/KIL/STOP,
# undocumented opcodes generally. Note (QA#5, 2026-12-16): TYX ($9B) IS
# an official NMOS 6502 mnemonic — it is conservatively EXCLUDED here
# (the allowlist can only over-flag, never miss non-NMOS); no recorded
# image emits TYX, so no verdict depends on the exclusion. The list is
# a strict subset of NMOS (55 of 56 official mnemonics).
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

{
    echo "# M0 step-3 probe summary — $(date -u +%FT%TZ)"
    echo "# Expected results (hand-computed, target-width oracle per PLAN §9;"
    echo "#   host-gcc cross-checked 2026-12-15; target execution verifies at M0 step 4):"
    echo "#   p-leaf sink=44 | p-nested sink=2 | p-ptrcopy sink=16 | p-div16 q=234 r=96 sinks=-4290"
    echo "# Verdict lines: FAIL / FLAGGED / DEFECT = problem; clean = ok."
} >> "$SUM"

fail=0
for probe in p-leaf p-nested p-ptrcopy p-div16; do
    src="$ROOT/tests/m0/$probe.c"
    for opt in O0 O2 Os; do
        d="$OUT/$probe-$opt"
        mkdir -p "$d"
        "$CC" "-$opt" -fno-lto -S "$src" -o "$d/$probe.s" || { echo "FAIL asm $probe $opt" >> "$SUM"; fail=1; continue; }
        "$CC" "-$opt" -fno-lto -c "$src" -o "$d/$probe.o" || { echo "FAIL obj $probe $opt" >> "$SUM"; fail=1; }
        "$CC" "-$opt" "$src" -o "$d/$probe.img" -Wl,-Map="$d/$probe.map" || { echo "FAIL link $probe $opt" >> "$SUM"; fail=1; continue; }
        elf="$d/$probe.img.elf"
        {
            echo
            echo "== $probe $opt =="
            echo "image_bytes=$(stat -c %s "$d/$probe.img")"
            echo "-- sections (name addr size):"
            "$RE" -S "$elf" 2>/dev/null | awk '/\] \./ {print "   " $3 " addr=" $5 " size=" $7}'
            echo "-- key symbols:"
            "$RE" -s "$elf" 2>/dev/null | awk '$8=="__stack" || $8=="__rc0" || $8=="__rc31" || $8=="probe_sink" || $8=="probe_q" || $8=="probe_r" || $8=="probe_sinks" || $8=="_start" || $8=="main" {printf "   %s %s size=%s\n", $2, $8, $3}'
            echo "-- zp region (sizes must be 0; __rc31 must be 8f):"
            "$RE" -S "$elf" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{print "   " $3 " size=" $7}'
            "$NM" "$elf" 2>/dev/null | grep -E " __rc31$" | awk '{print "   __rc31=" $1}'
        } >> "$SUM"
        # NMOS allowlist scan of the linked instruction stream
        "$OD" -d --no-show-raw-insn "$elf" 2>/dev/null |
            awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$d/$probe.mnemonics.txt"
        flagged=""
        while read -r m; do
            [ -z "$m" ] && continue
            case "$NMOS_WHL" in
                *" $m "*) ;;
                *) flagged="$flagged $m" ;;
            esac
        done < "$d/$probe.mnemonics.txt"
        if [ -n "$flagged" ]; then
            echo "NMOS-SCAN $probe $opt FLAGGED:$flagged" >> "$SUM"
            fail=1
        else
            echo "NMOS-SCAN $probe $opt: clean ($(tr '\n' ' ' < "$d/$probe.mnemonics.txt"))" >> "$SUM"
        fi
        # undocumented NOP encodings (documented nop = $ea)
        nops=$("$OD" -d "$elf" 2>/dev/null |
            awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
            sort -u | grep -v '^ea$')
        if [ -n "$nops" ]; then
            echo "NOP-ENCODING $probe $opt FLAGGED:$nops" >> "$SUM"
            fail=1
        fi
    done
done

# Negative fixture: deliberate RAM overflow must be REJECTED (PLAN §5/§6).
echo >> "$SUM"
echo "== overflow-ram fixture (expect link FAILURE) ==" >> "$SUM"
"$CC" -O0 "$ROOT/tests/m0/overflow-ram.c" -o "$OUT/overflow.img" > "$OUT/overflow-stderr.txt" 2>&1
ovf=$?
if [ "$ovf" -eq 0 ]; then
    echo "DEFECT: overflow fixture linked successfully" >> "$SUM"
    fail=1
else
    echo "rejected: driver exit=$ovf; lld report:" >> "$SUM"
    sed 's/^/   /' "$OUT/overflow-stderr.txt" >> "$SUM"
fi

echo >> "$SUM"
if [ "$fail" -eq 0 ]; then
    echo "RUNNER VERDICT: all probes built; NMOS scans clean; overflow rejected." >> "$SUM"
else
    echo "RUNNER VERDICT: see FAIL / FLAGGED / DEFECT lines above." >> "$SUM"
fi
exit "$fail"