#!/bin/sh
# BeebCC environment doctor — D7 (docs/m4-plan.md; PLAN.md §3:67-78).
#
# `make doctor` delegates here. Every check reports OK / FAIL / UNAVAILABLE
# — never silent (§3:78 "Report missing tools, ROMs or test machines as
# explicit unavailable results"). UNAVAILABLE is an explicit result, NOT a
# pass (§9). Read-only: this script changes nothing.
#
# Exit: 0 = no FAIL (unavailable counts are recorded, not failures);
#       1 = any FAIL.
#
# Paths follow repo convention (no hard-coded home dirs, §11.4): B-Em lives
# in-project at build/upstream/b-em (owner directive 2026-12-19), overridable
# via BEEBCC_BEM.
set -u
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd) || exit 1

fail=0
unavail=0
ok()   { printf 'OK  : %s\n' "$1"; }
bad()  { printf 'FAIL: %s\n' "$1"; fail=$((fail + 1)); }
unav() { printf 'UNAVAILABLE: %s\n' "$1"; unavail=$((unavail + 1)); }
# NOTE = informational deviation, recorded, exit-neutral (2026-12-20 audit
# E2: e.g. beebjit binary sha differs after a legitimate rebuild — the pin
# is source-revision, not binary).
note_i() { printf 'NOTE: %s\n' "$1"; }

# ---- 1. pinned toolchain: presence + version --------------------------------
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
PIN_REV=a40207a371b60ff787ece46817d9c0f62eada719   # toolchain/pins.md
if [ ! -x "$CC" ]; then
    unav "pinned toolchain: $CC missing (run 'make bootstrap')"
else
    ver=$("$CC" --version 2>/dev/null | head -1)
    case "$ver" in
        *"$PIN_REV"*) ok "toolchain: $ver" ;;
        *) bad "toolchain version: '$ver' — pinned revision $PIN_REV not found" ;;
    esac
fi

# ---- 2. ROM hashes (user-supplied; never bundled, §11.4) ---------------------
BEM="${BEEBCC_BEM:-$ROOT/build/upstream/b-em}"
BEMROMS="$BEM/roms"
# sha256 prefixes: docs/hardware/m0-inventory.md §identity table
# (full hashes: artifacts/m0/roms-bem.txt).
check_rom() { # <relpath> <prefix>
    if [ ! -f "$BEMROMS/$1" ]; then
        unav "ROM $1: $BEMROMS/$1 missing (user-supplied)"
    else
        h=$(sha256sum "$BEMROMS/$1" | cut -c1-12)
        if [ "$h" = "$2" ]; then
            ok "ROM $1: sha256 $h... matches m0-inventory"
        else
            bad "ROM $1: sha256 $h... != recorded $2..."
        fi
    fi
}
check_rom os/os12.rom 2d9fea690178
check_rom general/dfs09.rom ea8230cf0e93
check_rom general/basic2.rom 45bd55dc0f6f

# ---- 3. emulator binaries -----------------------------------------------------
BJJ="$ROOT/build/upstream/beebjit/beebjit"
BJJ_REF=12ddf575b880779fbd6082446ba6acfb0218165b6f7a0c3f232c14e19037d29a
if [ ! -x "$BJJ" ]; then
    unav "beebjit: $BJJ missing (tools/bootstrap-emulators.sh)"
else
    bsha=$(sha256sum "$BJJ" | cut -d' ' -f1)
    if [ "$bsha" = "$BJJ_REF" ]; then
        ok "beebjit: binary sha256 matches tools/bootstrap-emulators.sh reference"
    else
        note_i "beebjit: binary sha256 $bsha != reference $BJJ_REF — legitimate rebuilds differ (pin is source-revision, not binary; informational, 2026-12-20 audit E2)"
    fi
fi
if [ -x "$BEM/b-em" ]; then
    ok "B-Em: $BEM/b-em present (local rev — not publicly pinnable, 0001 caveat)"
else
    unav "B-Em: $BEM/b-em missing (secondary emulator)"
fi

# ---- 4. B-Em cfg guard (isolated HOME convention) -----------------------------
BEMHOME="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
BEMCFG="$BEMHOME/.config/b-em/b-em.cfg"
if [ ! -f "$BEMCFG" ]; then
    unav "B-Em cfg: $BEMCFG missing (created on first B-Em run; guard required: model=3 + vdfsenable=false)"
elif grep -q '^model=3' "$BEMCFG" && grep -q '^vdfsenable=false' "$BEMCFG"; then
    ok "B-Em cfg guard: model=3 + vdfsenable=false ($BEMCFG)"
else
    bad "B-Em cfg guard MISMATCH ($BEMCFG): model=3 + vdfsenable=false required"
fi

# ---- 5. X1 sockets (DISPLAY=:1 convention) -----------------------------------
if [ -e /tmp/.X11-unix/X1 ]; then
    ok "X1 socket: /tmp/.X11-unix/X1 present (DISPLAY=:1 convention)"
else
    unav "X1 socket: /tmp/.X11-unix/X1 missing (DISPLAY=:1 convention)"
fi

# ---- 6. git state --------------------------------------------------------------
head=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)
if [ -n "$head" ]; then
    por=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l)
    if [ "$por" -gt 0 ]; then
        ok "git: HEAD $head — working tree DIRTY ($por entries)"
    else
        ok "git: HEAD $head — clean"
    fi
else
    bad "git: rev-parse HEAD failed"
fi

# ---- verdict --------------------------------------------------------------------
printf 'DOCTOR SUMMARY: fail=%d unavailable=%d (unavailable = explicit result, NOT a pass — §9)\n' \
    "$fail" "$unavail"
if [ "$fail" -eq 0 ]; then
    printf 'DOCTOR VERDICT: OK\n'
    exit 0
else
    printf 'DOCTOR VERDICT: FAIL\n'
    exit 1
fi