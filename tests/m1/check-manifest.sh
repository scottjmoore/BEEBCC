#!/bin/sh
# BeebCC M1 — manifest consistency check (PLAN.md §5.1).
#
# The manifest (targets/model-b/manifest.txt) is the target contract; the
# SDK platform files (targets/platform/bbc/) are the enforcement layer.
# This script checks the two agree on every address/size the manifest
# fixes, so a manifest edit that the linker would not enforce is caught.
# Verdict: PASS (all pairs consistent) / FAIL (any mismatch), exit 0/1.
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
MAN="$ROOT/targets/model-b/manifest.txt"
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
LOAD=$(mval load.base)          # expect 0x1900
CEIL=$(mval display.ceiling)    # expect 0x7C00
ZP0=$(mval zero_page)           # expect 0x70-0x8F
STKR=$(mval stack.ram)          # expect 0x800
CAP=$(mval capacity)            # expect 0x6300

# --- arithmetic self-check of the manifest ------------------------------------
if [ "$LOAD" != "0x1900" ] || [ "$CEIL" != "0x7C00" ]; then
    echo "FAIL: manifest load.base/display.ceiling changed from &1900/&7C00 — re-derive capacity"
    fail=1
fi
calc=$(printf '0x%x\n' $(( CEIL - LOAD )))
if [ "$(printf '%s' "$CAP" | tr 'A-F' 'a-f')" != "$calc" ]; then
    echo "FAIL: manifest capacity $CAP != ceiling-load $calc"
    fail=1
fi

# --- manifest <-> link.ld (base + ceiling manifest-driven via driver
# --defsym since M6-E00 / M7-WP3; PROVIDE defaults are the model-b
# conventions for direct clang use) -----------------------------------------
check "link.ld ram ORIGIN == __bbc_load_base (manifest-driven)" "ORIGIN = __bbc_load_base" "$LD"
check "link.ld ram LENGTH == ceiling-load (defsym-parameterised, M7 WP3)" "LENGTH = __bbc_display_ceiling - __bbc_load_base" "$LD"
check "link.ld PROVIDE default __bbc_load_base == model-b load.base ($LOAD)" 'PROVIDE\(__bbc_load_base = 0x1900\)' "$LD"
check "link.ld PROVIDE default __bbc_display_ceiling == 0x7C00 (model-b MODE 7)" 'PROVIDE\(__bbc_display_ceiling = 0x7C00\)' "$LD"
check "link.ld __rc0 == zero_page low (0x70)"          "__rc0 = 0x70" "$LD"
check "link.ld ASSERT __rc31 == zero_page high (0x8F)" "__rc31 == 0x8F" "$LD"
check "link.ld zp region empty (no spare scratch)"     "LENGTH = 0" "$LD"
check "link.ld raw image output (TRIM(ram))"           'TRIM\(ram\)' "$LD"

# --- manifest <-> stack.S ------------------------------------------------------
if [ "$STKR" = "0x800" ]; then
    check "stack.S reserve parameterized (.fill __bbc_stack_size)" \
        '\.fill __bbc_stack_size' "$STACK"
    check "stack.S default == stack.ram ($STKR) (#ifndef fallback)" \
        '#define __bbc_stack_size 0x800' "$STACK"
else
    echo "FAIL: stack.ram $STKR != 0x800 — stack.S default must change with it"
    fail=1
fi
check "stack.S software stack in .noinit (linker places after data/BSS)" \
    '\.section \.noinit' "$STACK"

# --- manifest <-> clang.cfg ----------------------------------------------------
check "clang.cfg LTO zp allocator off (-mlto-zp=0)"    "^-mlto-zp=0" "$CFG"
check "clang.cfg forces startup inclusion (-Wl,-u,__bbc_crt0_init)" \
    "__bbc_crt0_init" "$CFG"

if [ "$fail" -eq 0 ]; then
    echo "MANIFEST CHECK: PASS"
else
    echo "MANIFEST CHECK: FAIL"
fi
exit "$fail"