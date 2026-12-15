#!/bin/sh
# BeebCC toolchain bootstrap — M0 step 2 (PLAN.md §3–4).
#
# Acquires the pinned LLVM-MOS toolchain (prebuilt, Linux x86-64) and the
# matching llvm-mos-sdk source clone, both OUTSIDE version control:
#   build/toolchain/llvm-mos          — install prefix (absolute path recorded
#                                       in toolchain/pins.md)
#   build/upstream/llvm-mos-sdk       — SDK source at the pinned tag
#
# Properties:
#   - Idempotent: safe to re-run; verifies checksums/commits and skips work
#     already done. Fails loudly (exit 1) on any mismatch — never improvises.
#   - Repo-relative paths only (prefix derives from this script's location).
#     Never touches ~/.local/bin (broken symlinks there; not on PATH).
#   - Offline-friendly: reuses a previously downloaded asset in
#     build/toolchain/ after re-verifying its SHA-256.
#
# Usage:  sh toolchain/bootstrap.sh
set -eu

REPO_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd) || {
    echo "bootstrap: cannot resolve repository root" >&2; exit 1; }

# ---- Pins (keep in sync with toolchain/pins.md) ---------------------------
SDK_REPO="https://github.com/llvm-mos/llvm-mos-sdk.git"
SDK_TAG="v23.4.0"
SDK_COMMIT="327de902ffc49f8455ca5447b7682bc77be5de05"
ASSET="llvm-mos-linux.tar.xz"
ASSET_URL="https://github.com/llvm-mos/llvm-mos-sdk/releases/download/${SDK_TAG}/${ASSET}"
ASSET_SHA256="0b1dbc8a2b15db88a1a400a687ea24cf1a38548c5ba9fdd61a473e4580ba00c1"

TOOLCHAIN_DIR="$REPO_ROOT/build/toolchain"
PREFIX="$TOOLCHAIN_DIR/llvm-mos"           # install prefix
SDK_SRC="$REPO_ROOT/build/upstream/llvm-mos-sdk"
MARKER="$PREFIX/.beebeecc-pin"
ASSET_PATH="$TOOLCHAIN_DIR/$ASSET"

# Safety: refuse to delete anything outside the expected build subtree.
case "$PREFIX" in
    "$REPO_ROOT"/build/toolchain/llvm-mos) : ;;
    *) echo "bootstrap: refusing unexpected prefix: $PREFIX" >&2; exit 1 ;;
esac

need() {
    command -v "$1" >/dev/null 2>&1 || {
        echo "bootstrap: required command not found: $1" >&2; exit 1; }
}
need curl; need tar; need xz; need sha256sum; need git; need mktemp

sha256_of() { sha256sum "$1" | awk '{print $1}'; }

# ---- 1. Acquire the release asset ----------------------------------------
mkdir -p "$TOOLCHAIN_DIR" "$REPO_ROOT/build/upstream"

if [ -f "$ASSET_PATH" ]; then
    got=$(sha256_of "$ASSET_PATH")
    if [ "$got" = "$ASSET_SHA256" ]; then
        echo "bootstrap: reusing verified local asset $ASSET_PATH"
    else
        echo "bootstrap: local asset $ASSET_PATH FAILED checksum" >&2
        echo "  expected: $ASSET_SHA256" >&2
        echo "  got:      $got" >&2
        echo "bootstrap: removing corrupt local asset and re-downloading" >&2
        rm -f "$ASSET_PATH"
    fi
fi

if [ ! -f "$ASSET_PATH" ]; then
    echo "bootstrap: downloading $ASSET_URL"
    tmp=$(mktemp "$TOOLCHAIN_DIR/.download.XXXXXX")
    curl --fail --location --silent --show-error \
         --output "$tmp" "$ASSET_URL" || {
        rm -f "$tmp"
        echo "bootstrap: download failed" >&2; exit 1; }
    got=$(sha256_of "$tmp")
    if [ "$got" != "$ASSET_SHA256" ]; then
        rm -f "$tmp"
        echo "bootstrap: CHECKSUM MISMATCH for $ASSET" >&2
        echo "  expected: $ASSET_SHA256" >&2
        echo "  got:      $got" >&2
        exit 1
    fi
    mv "$tmp" "$ASSET_PATH"
    echo "bootstrap: checksum verified"
fi

# ---- 2. Install to the recorded prefix ------------------------------------
if [ -f "$MARKER" ] && grep -qx "$ASSET_SHA256" "$MARKER"; then
    echo "bootstrap: prefix already installed ($PREFIX)"
else
    echo "bootstrap: installing to $PREFIX"
    rm -rf "$PREFIX"
    mkdir -p "$PREFIX"
    # Archive top-level directory is llvm-mos/; extract into TOOLCHAIN_DIR.
    tar -xJf "$ASSET_PATH" -C "$TOOLCHAIN_DIR" || {
        echo "bootstrap: extraction failed" >&2; exit 1; }
    [ -x "$PREFIX/bin/clang" ] || {
        echo "bootstrap: install incomplete (no bin/clang)" >&2; exit 1; }
    # Smoke test: the compiler must run and report the MOS target.
    ver=$("$PREFIX/bin/clang" --version) || {
        echo "bootstrap: installed clang does not run" >&2; exit 1; }
    echo "$ver"
    "$PREFIX/bin/clang" --print-targets | grep -qi 'mos' || {
        echo "bootstrap: installed clang has no MOS target" >&2; exit 1; }
    printf '%s\n%s\n' "$SDK_TAG" "$ASSET_SHA256" > "$MARKER"
    echo "bootstrap: install verified"
fi

# ---- 3. SDK source clone at the pinned tag --------------------------------
if [ -d "$SDK_SRC/.git" ]; then
    head=$(git -C "$SDK_SRC" rev-parse HEAD)
    if [ "$head" != "$SDK_COMMIT" ]; then
        echo "bootstrap: $SDK_SRC is at $head, expected $SDK_COMMIT" >&2
        echo "bootstrap: refusing to modify an unexpected tree; resolve manually" >&2
        exit 1
    fi
    echo "bootstrap: SDK source already at $SDK_COMMIT ($SDK_TAG)"
else
    echo "bootstrap: cloning $SDK_REPO (tag $SDK_TAG) into $SDK_SRC"
    git clone --branch "$SDK_TAG" "$SDK_REPO" "$SDK_SRC" || {
        echo "bootstrap: clone failed" >&2; exit 1; }
    head=$(git -C "$SDK_SRC" rev-parse HEAD)
    if [ "$head" != "$SDK_COMMIT" ]; then
        echo "bootstrap: cloned commit $head != pinned $SDK_COMMIT" >&2
        echo "bootstrap: tag moved upstream? Re-pin deliberately; not auto-accepting." >&2
        exit 1
    fi
    echo "bootstrap: SDK source verified at $SDK_COMMIT"
fi

echo "bootstrap: done. Toolchain prefix: $PREFIX"
echo "bootstrap: SDK source:            $SDK_SRC"