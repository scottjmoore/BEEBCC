#!/bin/sh
# tools/install.sh — BeebCC installer (docs/m4-plan.md D1 RESOLVED; PLAN.md
# §3:78, §11.4, §12:286-287). M4-3/WP1.
#
# Standalone POSIX-sh installer. OFFLINE: ZERO network access — nothing is
# downloaded, cloned, or installed from a network (hard rule 5 / §11.4).
# The pinned toolchain is a PREREQUISITE: checked and reported as an
# EXPLICIT OK / UNAVAILABLE result (§3:78), never installed and never
# fetched (toolchain/bootstrap.sh stays separate). ROMs are NEVER copied
# (user-supplied, outside version control).
#
# Usage:  sh tools/install.sh [--prefix DIR]
#         --prefix flag, else PREFIX env, else /usr/local (flag wins).
#
# Installs (D1): bin/ launchers (beebcc, beebdisc) + driver (beebcc) +
# tools (mkssd, streamcheck, launcher gen, report generator) + lib/ +
# targets/ (manifests + platform files incl. clang.cfg) + examples/ +
# minimal quickstart. Repo-layout mapping (recorded
# M4-3): the D1 components "crt/" and "include/bbc" live at
# targets/platform/bbc/ (crt0.S et al) and lib/include/bbc/ — they are
# installed as part of those trees.
#
# Deterministic: same prefix + inputs -> same tree (sorted regular-file
# copy, mtimes preserved, static quickstart + marker). Uninstall at M4 =
# documented removal note in the quickstart (NOT a script, D1); the
# versioned tarball / distribution = M8 (§12:287).
#
# Exit: 0 = tree installed (prerequisite UNAVAILABLE results are recorded
#       results, NOT failures); 1 = install error (missing source tree,
#       unwritable prefix, copy failure); 2 = usage error.
set -u

usage()
{
    cat <<'USAGE'
usage: sh tools/install.sh [--prefix DIR]

  --prefix DIR   installation prefix (flag; overrides PREFIX env;
                 default /usr/local)
  -h, --help     this text

Offline installer (zero network access, D1). The pinned toolchain, ROMs and
emulators are prerequisites: reported as explicit OK / UNAVAILABLE results
(§3:78), never installed or fetched. ROMs are user-supplied and never
copied. See $PREFIX/QUICKSTART after install; uninstall = documented
removal note (M4); versioned tarball = M8.
USAGE
}

die() { echo "install: error: $*" >&2; exit 1; }

PREFIX=${PREFIX-/usr/local}
while [ $# -gt 0 ]; do
    case $1 in
        --prefix)
            [ $# -ge 2 ] || die "--prefix needs a value"
            PREFIX=$2; shift 2 ;;
        --prefix=*)
            PREFIX=${1#--prefix=}; shift ;;
        -h|--help)
            usage; exit 0 ;;
        *)
            echo "install: unknown argument: $1" >&2
            usage >&2
            exit 2 ;;
    esac
done
[ -n "$PREFIX" ] || die "--prefix must not be empty"
[ "$PREFIX" != "/" ] || die "--prefix must not be / (dedicated prefix required)"

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd) || exit 1

fail=0
unavail=0
ok()   { printf 'OK  : %s\n' "$1"; }
bad()  { printf 'FAIL: %s\n' "$1"; fail=$((fail + 1)); }
unav() { printf 'UNAVAILABLE: %s\n' "$1"; unavail=$((unavail + 1)); }

echo "beebcc install: prefix $PREFIX (source $ROOT)"

# ---- prerequisite checks (§3:78: explicit results, never silent; never
# ---- install or fetch anything — the toolchain bootstrap is separate) ----
if command -v python3 >/dev/null 2>&1; then
    ok "python3: $(command -v python3) (driver + tools runtime)"
else
    unav "python3: not found — the driver and tools cannot run (explicit result, not a pass)"
fi

TC=${BEEBCC_TOOLCHAIN:-$ROOT/build/toolchain/llvm-mos}
if [ -x "$TC/bin/mos-bbc-clang" ]; then
    ok "pinned toolchain: $TC (BEEBCC_TOOLCHAIN override honoured)"
else
    unav "pinned toolchain: $TC/bin/mos-bbc-clang missing — run 'make bootstrap' in the source checkout (offline check) or set BEEBCC_TOOLCHAIN to the toolchain prefix; the installer never fetches it (§3:78)"
fi

BJJ="$ROOT/build/upstream/beebjit/beebjit"
if [ -x "$BJJ" ]; then
    ok "beebjit: $BJJ (test machine — source checkout)"
else
    unav "beebjit: $BJJ missing (test machine — run tools/bootstrap-emulators.sh in the source checkout; explicit result, not a pass)"
fi

if [ -n "${BEEBCC_BEM:-}" ]; then
    if [ -x "$BEEBCC_BEM/b-em" ] && [ -f "$BEEBCC_BEM/roms/general/dfs09.rom" ]; then
        ok "B-Em + DFS ROM: $BEEBCC_BEM (user-supplied; hashes via 'make doctor' in the source checkout)"
    else
        unav "B-Em/ROMs at BEEBCC_BEM=$BEEBCC_BEM incomplete (user-supplied; explicit result, not a pass)"
    fi
else
    unav "B-Em + ROMs: not checked (BEEBCC_BEM unset) — ROMs are user-supplied and NEVER bundled or copied (hard rule 5 / §11.4); verify with 'make doctor' in the source checkout"
fi

# ---- copy machinery (deterministic: sorted regular files, mtimes kept) --
# Repo install paths contain no whitespace/glob characters; set -f around
# the list iteration keeps the expansion literal.
copy_tree() {   # copy_tree SRC_REL DST_REL — every regular file under SRC_REL
    src="$ROOT/$1"; dst="$PREFIX/$2"
    [ -d "$src" ] || { bad "missing source tree: $1"; return; }
    mkdir -p "$dst" || { bad "cannot create $dst"; return; }
    n=0
    set -f
    for f in $( cd "$src" && find . -type f | LC_ALL=C sort ); do
        mkdir -p "$dst/$(dirname "$f")" || { bad "cannot create $dst/$f"; continue; }
        if cp -p "$src/$f" "$dst/$f"; then
            n=$((n + 1))
        else
            bad "copy failed: $1/$f"
        fi
    done
    set +f
    printf 'component: %s -> %s (%d files)\n' "$1" "$2" "$n"
}

copy_file() {   # copy_file SRC_REL DST_REL — one regular file
    src="$ROOT/$1"; dst="$PREFIX/$2"
    [ -f "$src" ] || { bad "missing source file: $1"; return; }
    mkdir -p "$(dirname "$dst")" || { bad "cannot create $(dirname "$dst")"; return; }
    if cp -p "$src" "$dst"; then
        printf 'component: %s -> %s\n' "$1" "$2"
    else
        bad "copy failed: $1"
    fi
}

# ---- D1 component set ----------------------------------------------------
copy_file bin/beebcc bin/beebcc
copy_file bin/beebdisc bin/beebdisc
copy_file driver/beebcc.py driver/beebcc.py
copy_file tools/mkssd.py tools/mkssd.py
copy_file tools/mkadfs.py tools/mkadfs.py
copy_file tools/beebdisc.py tools/beebdisc.py
copy_file tools/streamcheck.py tools/streamcheck.py
copy_file tools/memory-report.py tools/memory-report.py
copy_tree tools/launcher tools/launcher
copy_tree lib lib
copy_tree targets targets
copy_tree examples examples

# ---- minimal quickstart (STATIC content — determinism: same prefix +
# ---- inputs -> same tree; no timestamps, no prefix interpolation) --------
mkdir -p "$PREFIX" || die "cannot create prefix $PREFIX"
cat > "$PREFIX/QUICKSTART" <<'QUICKSTART'
BeebCC SDK quickstart (M4 preview — "Model B preview")
======================================================

Layout (installed under the prefix)
  bin/                  beebcc (build driver launcher) + beebdisc (disc
                        tool launcher) — put <prefix>/bin on PATH to use
                        them as bare commands
  driver/beebcc.py      the beebcc build driver (bin/beebcc execs it;
                        explicit: python3 <prefix>/driver/beebcc.py)
  tools/                mkssd.py (DFS builder), mkadfs.py (ADFS builder),
                        beebdisc.py (disc package/management tool, driven
                        via the bin/beebdisc launcher), streamcheck.py
                        (stream capture), memory-report.py (memory-report
                        generator), launcher/ (launcher generator:
                        gen-launcher.sh)
  lib/                  lib.h (lib/include/bbc) + bbc-lib.c (lib/src)
  targets/              model-b/manifest.txt + platform/bbc/ (clang.cfg,
                        link.ld, crt0.S and the crt sources, mos.h)
  examples/             fileutil.c (MODE 7 file utility), sprite-demo.c
                        (MODE 2 sprite demo), neg-oversize/oversize.c
                        (deliberate-overflow fixture), filedemo.c (frozen
                        M2/M3 test fixture — documented, not the quickstart)
  QUICKSTART            this file

Prerequisites (§3:78 — explicit results; the installer never fetches)
  - Pinned LLVM-MOS toolchain (toolchain/pins.md): set BEEBCC_TOOLCHAIN to
    the toolchain prefix (e.g. <checkout>/build/toolchain/llvm-mos), or run
    'make bootstrap' in the source checkout. The driver defaults to
    <prefix>/build/toolchain/llvm-mos when BEEBCC_TOOLCHAIN is unset.
  - python3 (driver + tools runtime).
  - ROMs: user-supplied, NEVER bundled or copied (hard rule 5 / §11.4).
  - Emulators (beebjit, B-Em): test machines for running images; optional
    for building.

First builds (§3:59-60 forms, through the INSTALLED tree; PATH must
include <prefix>/bin — else prefix the commands with <prefix>/bin/)
  export BEEBCC_TOOLCHAIN=<toolchain prefix>
  beebcc -mtarget=model-b -mmode=7 -Os \
      <prefix>/examples/fileutil.c -o /tmp/fileutil.ssd
  beebcc -mtarget=model-b -mmode=2 -Os \
      <prefix>/examples/sprite-demo.c -o /tmp/sprite.bin
  beebdisc blank -o /tmp/prog.ssd -t PROG   # disc assembly tool (0008)

  -o FILE.ssd packages a DFS disc image (via tools/mkssd.py); -o FILE.bin
  is a raw image. Alongside every build the driver places the ELF, the
  link map, the raw image, disk metadata (.ssd builds only) and
  memory-report.json (D3 schema v1: file size separate from runtime
  footprint; §6:153 overflow diagnostics when a build does not fit).
  An oversized build fails clearly: nonzero exit, diagnostics in
  memory-report.json, no stale output looking successful (§3:65).

Offline (§3:78)
  After bootstrap, builds and tests work offline. This installer itself
  performs zero network access.

Uninstall (M4 — documented removal note, D1; NOT a script)
  The installer creates exactly these entries under the prefix:
  bin/ driver/ tools/ lib/ targets/ examples/ QUICKSTART .beebcc-install
  To remove: delete those entries (or the whole prefix if it is dedicated
  to BeebCC, e.g. rm -rf <prefix>). Nothing outside the prefix is touched.
  Versioned tarball / distribution + full install/removal documentation
  = M8 (§12:287) — not at M4.
QUICKSTART

# Install marker (static content — determinism).
printf 'BeebCC M4 SDK install marker (D1). Uninstall: see QUICKSTART (rm of the installed entries).\n' \
    > "$PREFIX/.beebcc-install" || die "cannot write $PREFIX/.beebcc-install"

# ---- verdict --------------------------------------------------------------
printf 'INSTALL SUMMARY: fail=%d unavailable=%d (unavailable = explicit prerequisite result, NOT a failure/pass — §3:78)\n' \
    "$fail" "$unavail"
if [ "$fail" -ne 0 ]; then
    printf 'INSTALL VERDICT: FAIL\n'
    exit 1
fi
printf 'INSTALL VERDICT: OK — tree installed to %s (quickstart + uninstall note present; deterministic: same prefix + inputs -> same tree)\n' \
    "$PREFIX"
exit 0