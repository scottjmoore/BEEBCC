#!/bin/sh
# tests/m3/test-snapshot-provisioning.sh — M9.1 D-HIGH fixture.
#
# Proves that run-m3-suite.sh's shared make_snapshot helper provisions the
# gitignored build/qual-venv by symlink WHEN the live tree has it, and leaves
# it absent otherwise (so run-qual.sh's explicit UNAVAILABLE / exit-3 path
# remains honest on a clean checkout). The helper is extracted from the
# production script rather than reimplemented, so suite run / --jobs slots /
# --replay-leg cannot diverge from the tested behaviour.
set -u

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
SUITE="$ROOT/tests/m3/run-m3-suite.sh"
[ -f "$SUITE" ] || { echo "snapshot-provisioning: missing $SUITE" >&2; exit 1; }

WORK=$(mktemp -d /tmp/beebcc-snapshot-provisioning.XXXXXX) || exit 2
trap 'rm -rf "$WORK"' EXIT

FAKE="$WORK/repo"
mkdir -p "$FAKE" || exit 2
git -C "$FAKE" init -q || exit 2
printf 'tracked fixture\n' > "$FAKE/tracked.txt"
git -C "$FAKE" add tracked.txt || exit 2
git -C "$FAKE" -c user.name=BeebCC -c user.email=beebcc@example.invalid \
    commit -qm "snapshot provisioning fixture" || exit 2

# Live-tree optional resources. Only build/qual-venv is conditional; the
# toolchain/upstream links remain unconditional (they may be broken links in
# a bare synthetic fixture, which is irrelevant to this test).
mkdir -p "$FAKE/tools" "$FAKE/build/toolchain" "$FAKE/build/upstream" \
         "$FAKE/build/qual-venv/bin" || exit 2
printf '#!/bin/sh\nexit 0\n' > "$FAKE/tools/runner.sh"
printf '#!/bin/sh\nexit 0\n' > "$FAKE/build/qual-venv/bin/python"

sed -n '/^make_snapshot()$/,/^}$/p' "$SUITE" > "$WORK/make_snapshot.sh"
grep -q '^make_snapshot()$' "$WORK/make_snapshot.sh" || {
    echo "snapshot-provisioning: could not extract make_snapshot from $SUITE" >&2
    exit 1
}
REPO="$FAKE"
. "$WORK/make_snapshot.sh"

mkdir -p "$WORK/snap-present" || exit 2
make_snapshot "$WORK/snap-present" || {
    echo "snapshot-provisioning: make_snapshot (venv present) failed" >&2
    exit 1
}
[ -f "$WORK/snap-present/tracked.txt" ] || {
    echo "snapshot-provisioning: git archive payload missing" >&2
    exit 1
}
[ -L "$WORK/snap-present/build/qual-venv" ] || {
    echo "snapshot-provisioning: build/qual-venv not symlinked when present" >&2
    exit 1
}
[ "$(readlink "$WORK/snap-present/build/qual-venv")" = "$FAKE/build/qual-venv" ] || {
    echo "snapshot-provisioning: qual-venv symlink target wrong" >&2
    exit 1
}

rm -rf "$FAKE/build/qual-venv"
mkdir -p "$WORK/snap-absent" || exit 2
make_snapshot "$WORK/snap-absent" || {
    echo "snapshot-provisioning: make_snapshot (venv absent) failed" >&2
    exit 1
}
if [ -e "$WORK/snap-absent/build/qual-venv" ] || \
   [ -L "$WORK/snap-absent/build/qual-venv" ]; then
    echo "snapshot-provisioning: build/qual-venv provisioned when absent" >&2
    exit 1
fi

echo "SNAPSHOT PROVISIONING TEST: PASS — present=linked absent=absent"
exit 0
