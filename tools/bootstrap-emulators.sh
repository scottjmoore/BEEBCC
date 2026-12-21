#!/bin/sh
# BeebCC emulator acquisition — versioned reproduction of test prerequisites.
#
# Addresses QA#2 D2 (PLAN §3/§12 clean-checkout reproducibility): the
# emulator half of the test report must be reproducible from versioned
# dependencies.
#
# beebjit (PRIMARY emulator) — pinned-source build, fully reproducible here:
#   Repo:    https://github.com/scarybeasts/beebjit  (NOT hoglet67 — M0
#            inventory correction)
#   Tag:     v0.9.8 = 0921edac44e45a35b04324c7c00d83bf26864da3
#   Licence: NOASSERTION — local test prerequisite only; never bundled or
#            distributed with BeebCC (docs/decisions/0001-toolchain.md).
#   Build deviation (M0 record: artifacts/m0/beebjit-build.txt, gitignored):
#            upstream build_headless_opt.sh fails under gcc 16 — new
#            warnings become errors under -Werror, and the script passes
#            clang-only -Wno-unknown-warning-option. The gcc command below
#            is the upstream script EXACTLY minus those two flags; upstream
#            sources are untouched.
#
# B-Em (SECONDARY) — IN-PROJECT pinned-source build (owner directive
# 2026-12-19: "pull the repo into this project like the other emulators
# and build it there; don't reference anything in my home folder outside
# this project" — supersedes the old home-workspace convention):
#   Repo:    https://github.com/stardot/b-em
#   Pin:     a76c3655140a9fc3c70ecef25660932e0890b1e5 (public HEAD at
#            acquisition 2026-12-19). History: the M0-inventoried rev
#            fb059ceb5f054e863d3e2f554572e3a8e6bc7f5f was a LOCAL
#            unpushed commit (caveat in 0001) — confirmed NOT publicly
#            fetchable (git cat-file miss on the public clone); the
#            in-project pin replaces it, delta recorded honestly.
#   Build:   autotools (autogen.sh + configure + make); prerequisite:
#            SDL2 dev (pkg-config sdl2). Binary: $DEST/b-em.
#   ROMs:    SHIPPED IN THE REPO (roms/general + roms/os + roms/tube);
#            required hashes verified against docs/hardware/m0-inventory.md
#            at acquisition: dfs09.rom ea8230cf0e93bd87…, basic2.rom
#            45bd55dc0f6f0f8f…, os12.rom 2d9fea690178…. Never bundled or
#            distributed with BeebCC (0001); build/upstream/ is gitignored.
#   Runner convention: export BEEBCC_BEM=build/upstream/b-em (tree root;
#            runners take $BEM/b-em + $BEM/roms/...).
# beebasm (SECONDARY) — LOCAL prerequisite, revision recorded, NOT
# fetched here (M0 asm fixtures only; M1+ runners do not use it):
#   https://github.com/stardot/beebasm
#   rev 92fff61ef1a2db3b804e2e53fbbc7f49c9ef0b3f.
#
# Usage:
#   tools/bootstrap-emulators.sh           clone+build beebjit AND b-em
#                                          (DEST or build/upstream/beebjit,
#                                          BEM_DEST or build/upstream/b-em)
#   tools/bootstrap-emulators.sh --check   verify both existing builds
#                                          (source pins + reference sha)
set -eu

REPO=https://github.com/scarybeasts/beebjit
TAG=v0.9.8
COMMIT=0921edac44e45a35b04324c7c00d83bf26864da3
REF_SHA=12ddf575b880779fbd6082446ba6acfb0218165b6f7a0c3f232c14e19037d29a
DEST=${BEEBJIT_DEST:-build/upstream/beebjit}
# Absolute-path normalization (2026-12-20 audit E4: the script cd's
# into DEST/BEM_DEST; a relative dest would shift every subsequent
# cwd-relative reference).
[ -d "$DEST" ] && DEST=$(cd "$DEST" && pwd)
BEM_REPO=https://github.com/stardot/b-em
BEM_COMMIT=a76c3655140a9fc3c70ecef25660932e0890b1e5
BEM_DEST=${BEM_DEST:-build/upstream/b-em}
[ -d "$BEM_DEST" ] && BEM_DEST=$(cd "$BEM_DEST" && pwd)

check_source_pin() {
    got=$(git -C "$DEST" rev-parse HEAD 2>/dev/null || echo missing)
    if [ "$got" != "$COMMIT" ]; then
        echo "bootstrap-emulators: FAIL source pin: expected $COMMIT, got $got" >&2
        exit 1
    fi
}

if [ "${1-}" = "--check" ]; then
    if [ ! -d "$DEST" ]; then
        echo "bootstrap-emulators: --check: $DEST missing (run without --check to build)" >&2
        exit 1
    fi
    check_source_pin
    bsha=$(sha256sum "$DEST/beebjit" 2>/dev/null | cut -d' ' -f1)
    echo "beebjit source pin: OK ($COMMIT @ $TAG)"
    if [ "$bsha" = "$REF_SHA" ]; then
        echo "beebjit binary sha256: OK (matches the reference build on this host)"
    else
        echo "beebjit binary sha256: DIFFERS from reference ($bsha)"
        echo "               informational — the source pin is authoritative;"
        echo "               binary bytes can vary with the host toolchain."
    fi
    # B-Em (--check verifies both trees; owner directive 2026-12-19)
    if [ ! -d "$BEM_DEST" ]; then
        echo "bootstrap-emulators: --check: $BEM_DEST missing (run without --check to build)" >&2
        exit 1
    fi
    gema=$(git -C "$BEM_DEST" rev-parse HEAD 2>/dev/null || echo missing)
    if [ "$gema" != "$BEM_COMMIT" ]; then
        echo "bootstrap-emulators: FAIL b-em source pin: expected $BEM_COMMIT, got $gema" >&2
        exit 1
    fi
    if [ ! -x "$BEM_DEST/b-em" ]; then
        echo "bootstrap-emulators: FAIL b-em binary missing ($BEM_DEST/b-em)" >&2
        exit 1
    fi
    echo "b-em source pin:  OK ($BEM_COMMIT; repo-shipped ROMs, hashes per m0-inventory.md)"
    echo "b-em binary:      OK ($BEM_DEST/b-em)"
    echo "EMULATOR CHECK: PASS"
    exit 0
fi

if [ ! -d "$DEST/.git" ]; then
    git clone --branch "$TAG" --depth 1 "$REPO" "$DEST"
fi
check_source_pin

cd "$DEST"
# Relaxed build: upstream build_headless_opt.sh EXACTLY minus -Werror and
# -Wno-unknown-warning-option (gcc-16 deviation; sources untouched).
gcc -Wall -W \
    -Wno-address-of-packed-member \
    -fno-pie -no-pie -Wa,--noexecstack \
    -O3 -DNDEBUG -flto -DBEEBJIT_HEADLESS -o beebjit \
    main.c config.c bbc.c defs_6502.c state.c video.c via.c \
    emit_6502.c interp.c inturbo.c state_6502.c sound.c timing.c \
    jit_compiler.c cpu_driver.c \
    jit_optimizer.c jit_opcode.c keyboard.c \
    teletext.c render.c mc6850.c serial_ula.c \
    log.c test.c adc.c cmos.c joystick.c \
    tape.c tape_csw.c tape_uef.c \
    intel_fdc.c wd_fdc.c \
    disc_drive.c disc.c ibm_disc_format.c disc_tool.c \
    disc_fsd.c disc_hfe.c disc_ssd.c disc_adl.c \
    disc_rfi.c disc_kryo.c disc_scp.c disc_dfi.c \
    debug.c expression.c jit.c \
    util.c util_string.c util_container.c util_compress.c \
    os.c \
    asm/asm_abi.c asm/asm_tables.c asm/asm_util.c \
    asm/asm_common.c asm/asm_common.S \
    asm/asm_inturbo.c asm/asm_inturbo.S \
    asm/asm_jit.c asm/asm_jit.S \
    -lm -lpthread

echo "bootstrap-emulators: built $DEST/beebjit"
sha256sum beebjit
echo "bootstrap-emulators: beebjit DONE (source pin $COMMIT @ $TAG)"

# --- B-Em (secondary): clone at the pin + autotools build (SDL2 dev required) ---
if [ ! -d "$BEM_DEST/.git" ]; then
    git clone --quiet "$BEM_REPO" "$BEM_DEST"
fi
got=$(git -C "$BEM_DEST" rev-parse HEAD 2>/dev/null || echo missing)
if [ "$got" != "$BEM_COMMIT" ]; then
    git -C "$BEM_DEST" checkout --quiet "$BEM_COMMIT"
fi
cd "$BEM_DEST"
[ -f configure ] || sh autogen.sh
./configure
make -j4
test -x ./b-em
echo "bootstrap-emulators: built $BEM_DEST/b-em"
echo "bootstrap-emulators: b-em DONE (source pin $BEM_COMMIT; repo-shipped ROMs)"