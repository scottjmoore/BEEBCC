#!/bin/sh
# BeebCC M7 WP3 — tube-6502 manifest consistency check (tests/m1/
# check-manifest.sh pattern; decision 0006 + docs/hardware/tube-client-
# memory-map.md).
#
# The manifest (targets/tube-6502/manifest.txt) is the target contract; the
# SDK platform files (targets/platform/bbc/) are the enforcement layer —
# tube-6502 REUSES the bbc platform (MOS bindings, crt0 chain, stack.S),
# plus the target-gated startup addition targets/tube-6502/tube-crt0.S
# (identity probe — driver-added for this target ONLY; model-b/master128
# never link it, so their builds stay byte-identical).
#
# Checks:
#   - capacity arithmetic (ceiling - load == capacity == code + stack)
#   - owner map 2026-12-20 budgets (load &0800; code 0xE800 = 59,392 B;
#     stack 0x800 = 2,048 B; ceiling 0xF800 = stack top = MOS copy start;
#     &8000-&BFFF FREE per owner map — 0006 owner-override note)
#   - link.ld defsym parameterisation (M7 WP3) + PROVIDE defaults
#   - zero page / stack / clang.cfg pairs (shared platform)
#   - tube-crt0.S probe structure (init priority, OSBYTE &EA path,
#     loud-failure exit via normal services)
#   - manifest Tube declarations (tube enabled, host filing system,
#     host-owned display, Tube registers excluded)
# Verdict: PASS (all pairs consistent) / FAIL (any mismatch), exit 0/1.
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
MAN="$ROOT/targets/tube-6502/manifest.txt"
CRT="$ROOT/targets/tube-6502/tube-crt0.S"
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
LOAD=$(mval load.base)          # expect 0x0800 (owner map 2026-12-20; was 0xC000 — 0006)
CEIL=$(mval display.ceiling)    # expect 0xF800 (stack top — MOS copy start)
ZP0=$(mval zero_page)           # expect 0x70-0x8F
STKR=$(mval stack.ram)          # expect 0xF000 (0006 window base)
CAP=$(mval capacity)            # expect 0xF000
CAPC=$(mval capacity.code)      # expect 0xE800 (59,392 B — owner map 2026-12-20)
CAPS=$(mval capacity.stack)     # expect 0x800  (2,048 B)

# --- arithmetic self-check of the manifest ------------------------------------
if [ "${ZP0%%-*}" != "0x70" ] || [ "${ZP0##*-}" != "0x8F" ]; then
    echo "FAIL: manifest zero_page $ZP0 != 0x70-0x8F (portable profile §6:163)"
    fail=1
else
    echo "OK  : zero_page 0x70-0x8F (portable profile)"
fi
if [ "$LOAD" != "0x0800" ] || [ "$CEIL" != "0xF800" ]; then
    echo "FAIL: manifest load.base/display.ceiling changed from &0800/&F800 (owner map 2026-12-20; 0006 owner-override note) — re-derive capacity"
    fail=1
fi
calc=$(printf '0x%x\n' $(( CEIL - LOAD )))
if [ "$(printf '%s' "$CAP" | tr 'A-F' 'a-f')" != "$calc" ]; then
    echo "FAIL: manifest capacity $CAP != ceiling-load $calc"
    fail=1
else
    echo "OK  : capacity $CAP == ceiling-load $calc"
fi
sum=$(printf '0x%x\n' $(( CAPC + CAPS )))
if [ "$CAPC" != "0xE800" ] || [ "$CAPS" != "0x800" ] || \
   [ "$(printf '%s' "$sum" | tr 'A-F' 'a-f')" != "$(printf '%s' "$CAP" | tr 'A-F' 'a-f')" ]; then
    echo "FAIL: capacity.code $CAPC + capacity.stack $CAPS != capacity $CAP (owner map 2026-12-20: 0xE800 + 0x800)"
    fail=1
else
    echo "OK  : capacity breakdown 0xE800 code+data + 0x800 stack (owner map 2026-12-20)"
fi
if [ "$STKR" != "0xF000" ]; then
    echo "FAIL: manifest stack.ram $STKR != 0xF000 (0006 window base)"
    fail=1
else
    echo "OK  : stack.ram 0xF000 (0006 window; linker places stack after code/data/BSS — worst-case window)"
fi

# --- manifest Tube declarations (0006 / PLAN §8 M7) ----------------------------
check "manifest tube enabled (host-side)"        "^tube += *enabled" "$MAN"
check "manifest filing_system host-provided-via-Tube" "^filing_system += *host-provided-via-Tube" "$MAN"
check "manifest display host-owned"              "^display\.mode += *host-owned" "$MAN"
check "manifest heap disabled"                   "^heap += *disabled" "$MAN"
check "manifest Tube registers excluded (never touch)" "^memory\.excl\.tube += *0xFEF8-0xFEFF" "$MAN"
if grep -qE "^memory\.excl\.lang" "$MAN"; then
    echo "FAIL: manifest declares memory.excl.lang — owner map 2026-12-20: &8000-&BFFF is FREE client RAM (0006 owner-override note; language-ROM residency = hardware-confirm candidate)"
    fail=1
else
    echo "OK  : no language-ROM exclusion (&8000-&BFFF free per owner map 2026-12-20)"
fi
check "manifest excl.low below the &0800 load base" "^memory\.excl\.low += *0x0000-0x07FF" "$MAN"
check "manifest stack window declared (owner map; -mload-base bound)" "^stack\.window += *0xF000-0xF7FF" "$MAN"
check "manifest MOS copy excluded (high)"        "^memory\.excl\.high += *0xF800-0xFFFF" "$MAN"

# --- manifest <-> link.ld (shared platform — defsym-parameterised since M7 WP3)
check "link.ld ram ORIGIN == __bbc_load_base (manifest-driven)" "ORIGIN = __bbc_load_base" "$LD"
check "link.ld ram LENGTH == ceiling-load (defsym-parameterised, M7 WP3)" "LENGTH = __bbc_display_ceiling - __bbc_load_base" "$LD"
check "link.ld PROVIDE default __bbc_load_base = 0x1900 (model-b convention)" 'PROVIDE\(__bbc_load_base = 0x1900\)' "$LD"
check "link.ld PROVIDE default __bbc_display_ceiling = 0x7C00 (model-b MODE 7)" 'PROVIDE\(__bbc_display_ceiling = 0x7C00\)' "$LD"
check "link.ld __rc0 == zero_page low (0x70)"          "__rc0 = 0x70" "$LD"
check "link.ld ASSERT __rc31 == zero_page high (0x8F)" "__rc31 == 0x8F" "$LD"
check "link.ld zp region empty (no spare scratch)"     "LENGTH = 0" "$LD"
check "link.ld raw image output (TRIM(ram))"           'TRIM\(ram\)' "$LD"

# --- manifest <-> stack.S (shared platform) ------------------------------------
# 2026-12-20 fix: shared platform stack.S is parameterised since wave 3.2
# (-mstack-size) — expect the parameterised .fill + the 0x800 default.
check "stack.S reserve parameterized (.fill __bbc_stack_size; default = capacity.stack)" \
    '\.fill __bbc_stack_size' "$STACK"
check "stack.S default reserve == 0x800 (#ifndef fallback)" \
    '#define __bbc_stack_size 0x800' "$STACK"
check "stack.S software stack in .noinit (linker places after data/BSS)" \
    '\.section \.noinit' "$STACK"

# --- manifest <-> clang.cfg (shared platform) ----------------------------------
check "clang.cfg LTO zp allocator off (-mlto-zp=0)"    "^-mlto-zp=0" "$CFG"
check "clang.cfg forces startup inclusion (-Wl,-u,__bbc_crt0_init)" \
    "__bbc_crt0_init" "$CFG"

# --- tube-crt0.S identity probe structure (0006: OSBYTE &EA; loud failure) -----
check "probe at .init.060 (after .init.050 cld, before .init.100 stack)" \
    '\.section \.init\.060' "$CRT"
check "probe entry symbol __bbc_tube_init" '__bbc_tube_init' "$CRT"
check "probe uses OSBYTE (&EA presence call — osbyte wrapper)" 'jsr +osbyte' "$CRT"
check "probe loads &EA call number" 'lda +#\$EA' "$CRT"
check "probe failure path exits via OSWRCH (loud, never silent)" 'jsr +oswrch' "$CRT"
check "probe failure path terminates with RTS (normal services)" 'rts' "$CRT"
check "probe zero page __rc2 declared" '\.zeropage __rc2' "$CRT"

if [ "$fail" -eq 0 ]; then
    echo "MANIFEST CHECK: PASS"
else
    echo "MANIFEST CHECK: FAIL"
fi
exit "$fail"
