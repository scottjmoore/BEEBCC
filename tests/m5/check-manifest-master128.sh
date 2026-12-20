#!/bin/sh
# BeebCC M5-1 — master128 manifest consistency check (tests/m1/
# check-manifest.sh pattern; docs/m5-plan.md D1).
#
# The manifest (targets/master128/manifest.txt) is the target contract; the
# SDK platform files (targets/platform/bbc/) are the enforcement layer — the
# master128 flat profile REUSES the model-b platform (D1: flat Model-B-
# compatible), so the platform pairs are identical, plus master128-specific
# declarations:
#   - capacity arithmetic (ceiling - load == capacity)
#   - HAZEL/ANDY private exclusion arithmetic (8 KiB + 4 KiB = 12 KiB,
#     PLAN §8:208; ARM addresses &C000-&DFFF / &8000-&8FFF)
#   - LYNNE 20 KiB + sideways 4 x 16 KiB window declared (budgets only)
#   - cpu.list present, non-empty, and free of CMOS/undocumented mnemonics
#   - ROM ids + measured sha256 prefixes recorded in the manifest comments
# Verdict: PASS (all pairs consistent) / FAIL (any mismatch), exit 0/1.
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
MAN="$ROOT/targets/master128/manifest.txt"
LD="$ROOT/targets/platform/bbc/link.ld"
STACK="$ROOT/targets/platform/bbc/stack.S"
CFG="$ROOT/targets/platform/bbc/clang.cfg"

fail=0
check() { # check LABEL PATTERN FILE
    label=$1; pat=$2; file=$3
    if grep -qE "$pat" "$file"; then
        echo "OK  : $label"
    else
        echo "FAIL: $label (pattern '$pat' not found in $(basename "$file"))"
        fail=1
    fi
}

mval() { # manifest value for KEY (ignores '#' comments after value)
    sed -n "s/^$1 *= *\([^ #]*\).*/\1/p" "$MAN" | head -1
}

# --- manifest-declared values -------------------------------------------------
LOAD=$(mval load.base)          # expect 0xE00 (owner directive 2026-12-18; model-b stays 0x1900)
CEIL=$(mval display.ceiling)    # expect 0x7C00
ZP0=$(mval zero_page)           # expect 0x70-0x8F (first token)
STKR=$(mval stack.ram)          # expect 0x800
CAP=$(mval capacity)            # expect 0x6E00 (&7C00 - &E00 = 28,160 B)
EXCLLO=$(mval memory.excl.low)  # expect 0x0000-0xDFF (below load base)
CPULIST=$(sed -n "s/^cpu\.list *= *\(.*\)/\1/p" "$MAN" | head -1)   # multi-word value: whole line
HAZEL=$(mval memory.excl.hazel) # expect 0xC000-0xDFFF
ANDY=$(mval memory.excl.andy)   # expect 0x8000-0x8FFF
LYNNE=$(mval memory.decl.lynne) # expect 0x3000-0x7FFF
SIDE=$(mval memory.decl.sideways) # expect 0x8000-0xBFFF

# --- arithmetic self-check of the manifest ------------------------------------
if [ "${ZP0%%-*}" != "0x70" ] || [ "${ZP0##*-}" != "0x8F" ]; then
    echo "FAIL: manifest zero_page $ZP0 != 0x70-0x8F (portable profile §6:163)"
    fail=1
fi
if [ "$LOAD" != "0xE00" ] || [ "$CEIL" != "0x7C00" ]; then
    echo "FAIL: manifest load.base/display.ceiling changed from &E00/&7C00 — re-derive capacity (owner directive 2026-12-18: master128 = &E00)"
    fail=1
fi
calc=$(printf '0x%x\n' $(( CEIL - LOAD )))
if [ "$(printf '%s' "$CAP" | tr 'A-F' 'a-f')" != "$calc" ]; then
    echo "FAIL: manifest capacity $CAP != ceiling-load $calc"
    fail=1
fi
# memory.excl.low must end exactly below the load base (no gap, no overlap)
excl_hi=$(printf '%s' "${EXCLLO##*-}" | tr 'A-F' 'a-f')
if [ "$excl_hi" != "$(printf '0x%x' $((LOAD - 1)))" ]; then
    echo "FAIL: manifest memory.excl.low $EXCLLO does not end below load.base $LOAD"
    fail=1
else
    echo "OK  : memory.excl.low ends below load.base ($EXCLLO < $LOAD)"
fi

# HAZEL + ANDY = 12 KiB private exclusion (PLAN §8:208; ARM memory map)
hz_lo=${HAZEL%-*}; hz_hi=${HAZEL#*-}
an_lo=${ANDY%-*};  an_hi=${ANDY#*-}
hz_n=$(( hz_hi - hz_lo + 1 ))
an_n=$(( an_hi - an_lo + 1 ))
if [ "$hz_n" -ne 8192 ] || [ "$an_n" -ne 4096 ] || [ $((hz_n + an_n)) -ne 12288 ]; then
    echo "FAIL: HAZEL/ANDY arithmetic ($HAZEL=$hz_n, $ANDY=$an_n, total $((hz_n+an_n)) — want 8192/4096/12288)"
    fail=1
else
    echo "OK  : HAZEL+ANDY = 12 KiB private exclusion (8192 + 4096 = 12288)"
fi
# LYNNE = 20 KiB; sideways window = 4 x 16 KiB banks in &8000-&BFFF
ln_lo=${LYNNE%-*}; ln_hi=${LYNNE#*-}
sw_lo=${SIDE%-*};  sw_hi=${SIDE#*-}
ln_n=$(( ln_hi - ln_lo + 1 ))
sw_n=$(( sw_hi - sw_lo + 1 ))
if [ "$ln_n" -ne 20480 ]; then
    echo "FAIL: LYNNE $LYNNE = $ln_n bytes (want 20480 = 20 KiB)"
    fail=1
else
    echo "OK  : LYNNE declared = 20 KiB"
fi
if [ "$sw_n" -ne 16384 ]; then
    echo "FAIL: sideways window $SIDE = $sw_n bytes (want 16384 = one 16 KiB bank slot; 4 banks overlay it)"
    fail=1
else
    echo "OK  : sideways window = 16 KiB bank slot x4 (64 KiB total, runtime-discovered)"
fi

# --- cpu.list: present, non-empty, NMOS-subset only ---------------------------
if [ -z "$CPULIST" ]; then
    echo "FAIL: manifest cpu.list missing/empty (§2:37 explicit supported-instruction list)"
    fail=1
else
    n=$(printf '%s' "$CPULIST" | wc -w)
    if [ "$n" -lt 40 ]; then
        echo "FAIL: cpu.list has only $n mnemonics (documented NMOS 6502 set is ~55)"
        fail=1
    else
        echo "OK  : cpu.list present ($n mnemonics)"
    fi
    # CMOS/65C02-only + undocumented + other-65C02-implementation mnemonics
    # must NOT appear (§2:37). Case-insensitive word-boundary scan.
    cmos=$(printf '%s' "$CPULIST" | tr 'A-Z' 'a-z' | tr -s ' ' '\n' |
        grep -xE "stz|bra|trb|tsb|bbr0|bbr1|bbr2|bbr3|bbr4|bbr5|bbr6|bbr7|bsr0|bsr1|bsr2|bsr3|bsr4|bsr5|bsr6|bsr7|cop|wai|stp|jam|kil|rmb|smb|stzx|stzy|inc16|dec16|ce02.*|.*65c02.*|.*cmos.*" |
        tr '\n' ' ')
    if [ -n "$cmos" ]; then
        echo "FAIL: cpu.list contains excluded mnemonics: $cmos"
        fail=1
    else
        echo "OK  : cpu.list free of CMOS/undocumented/foreign mnemonics"
    fi
fi

# --- ROM ids + measured hashes recorded (M5-1 recon) ---------------------------
for pat in "3ddd234b" "dea28edb" "da7a9afb" "a5f86f4c" "8336c2e3"; do
    check "manifest records ROM sha256 prefix $pat" "$pat" "$MAN"
done
check "manifest records DFS 2.24 / Acorn 1770 DFS id" "DFS 2.24" "$MAN"
check "manifest records Advanced DFS 1.50 id" "Advanced DFS 1.50" "$MAN"

# --- manifest <-> link.ld (shared platform — flat profile; base + ceiling
# manifest-governed via driver --defsym since M6-E00 / M7-WP3; the link.ld
# PROVIDE defaults are the model-b conventions for direct clang use) -------
check "link.ld ram ORIGIN == __bbc_load_base (manifest-driven)" "ORIGIN = __bbc_load_base" "$LD"
check "link.ld ram LENGTH == ceiling-load (defsym-parameterised, M7 WP3)" "LENGTH = __bbc_display_ceiling - __bbc_load_base" "$LD"
check "link.ld PROVIDE default __bbc_load_base = 0x1900 (model-b convention)" 'PROVIDE\(__bbc_load_base = 0x1900\)' "$LD"
check "link.ld PROVIDE default __bbc_display_ceiling = 0x7C00 (model-b MODE 7)" 'PROVIDE\(__bbc_display_ceiling = 0x7C00\)' "$LD"
check "link.ld __rc0 == zero_page low (0x70)"          "__rc0 = 0x70" "$LD"
check "link.ld ASSERT __rc31 == zero_page high (0x8F)" "__rc31 == 0x8F" "$LD"
check "link.ld zp region empty (no spare scratch)"     "LENGTH = 0" "$LD"
check "link.ld raw image output (TRIM(ram))"           'TRIM\(ram\)' "$LD"

# --- manifest <-> stack.S -------------------------------------------------------
if [ "$STKR" = "0x800" ]; then
    # 2026-12-20 fix: stack.S is parameterised since wave 3.2 (-mstack-size;
    # m1 checker already updated) — expect the parameterised .fill + default.
    check "stack.S reserve parameterized (.fill __bbc_stack_size) == stack.ram ($STKR)" \
        '\.fill __bbc_stack_size' "$STACK"
    check "stack.S default == stack.ram ($STKR) (#ifndef fallback)" \
        '#define __bbc_stack_size 0x800' "$STACK"
else
    echo "FAIL: stack.ram $STKR != 0x800 — stack.S .fill must change with it"
    fail=1
fi
check "stack.S software stack in .noinit (linker places after data/BSS)" \
    '\.section \.noinit' "$STACK"

# --- manifest <-> clang.cfg -----------------------------------------------------
check "clang.cfg LTO zp allocator off (-mlto-zp=0)"    "^-mlto-zp=0" "$CFG"
check "clang.cfg forces startup inclusion (-Wl,-u,__bbc_crt0_init)" \
    "__bbc_crt0_init" "$CFG"

if [ "$fail" -eq 0 ]; then
    echo "MANIFEST CHECK master128: PASS"
else
    echo "MANIFEST CHECK master128: FAIL"
fi
exit "$fail"