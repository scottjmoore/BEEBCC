#!/bin/sh
# REG-M9F04-PAIRPOLICY — M9-F04 regression (HIGH, M9 corrective Phase 1):
# branch-pair version governance must enforce the owner's branch model,
# not just bump arithmetic.
#
# Finding (audit M9-F04): tools/check-version-bump.py accepted three
# invalid combinations (rc=0 where policy demands rejection):
#   (a) work/m9/feature -> main, 1.0.18 -> 1.0.19 classified as
#       "maintenance" — direct feature PRs to main must be rejected;
#   (b) milestone/m17 -> main, 1.0.18 -> 1.1.0 accepted as a promotion —
#       only the EXPECTED milestone may promote (trusted configuration;
#       the checker currently has no expected-milestone concept at all);
#   (c) work/m10/probe -> milestone/m9, 1.0.25 -> 1.0.26 accepted as
#       "intermediate" — work branches target their MATCHING milestone
#       only.
# Root cause: pair_policy() maps dest==main + any non-milestone source
# to 'maintenance' and dest==milestone/* + any non-milestone source to
# 'intermediate', with no work-branch/milestone matching and no
# expected-milestone input.
#
# First-principles expectation (owner policy, AGENTS.md / plan §2.1-2.2:
# work->matching-milestone only; intermediate +0.0.1; only the expected
# milestone promotes +0.1.0 patch-zero; no direct feature->main; both
# mirrors; trusted destination info):
#   R1  work/m9/feature -> main            REJECT (rc=1)
#   R2  milestone/m17 -> main (expected m9) REJECT (rc=1)
#   R3  work/m10/probe -> milestone/m9      REJECT (rc=1)
#   K1  work/m9/probe -> milestone/m9       PASS (rc=0)
#   K2  work/m10/probe -> milestone/m10     PASS (rc=0, matching)
#   K3  milestone/m9 -> main (expected m9)  PASS (rc=0)
#   K4  maintenance work/hotfix-z -> main   PASS (rc=0, +0.0.1)
#   K5  head mirror mismatch               REJECT (rc=1)
# Interface note: R2/K3 pass the trusted expected milestone via
# --expected-milestone milestone/m9 (proposed interface — the current
# checker has no such concept; rc=2 there). If Phase 2 implements the
# expected milestone through a different trusted channel, reconcile the
# invocation; the POLICY assertions (mismatched milestone cannot
# promote) are invariant.
#
# Fails against c6a0dcf by design (R1/R3: rc=0 there; R2/K3: rc=2).
# Intended Phase-3 wiring: CI fixture suite extension (run alongside
# tests/ci/test-version-bump.sh; NOT wired in Phase 1). Runtime < 2 s.
# Usage: regression-m9f04-pair-policy.sh
# Exit: 0 = expectations met, 1 = regression violated, 2 = usage.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
CHECKER="$ROOT/tools/check-version-bump.py"
[ -f "$CHECKER" ] || { echo "REG-M9F04: UNAVAILABLE ($CHECKER)" >&2; exit 2; }

W=$(mktemp -d "${TMPDIR:-/tmp}/vb-reg-m9f04.XXXXXX") || exit 2
trap 'rm -rf "$W"' EXIT
R="$W/repo"; mkdir -p "$R/driver"
git -C "$R" init -q
git -C "$R" config user.email fixture@local
git -C "$R" config user.name fixture
cv() {
    printf 'BEEBCC_VERSION = "%s"\n' "$1" > "$R/driver/beebcc.py"
    printf 'VERSION = %s\n' "$1" > "$R/Makefile"
    git -C "$R" add -A; git -C "$R" commit -qm "v$1"
    git -C "$R" branch -f "$2" HEAD
}
cv 1.0.18 base-1.0.18; cv 1.0.19 head-1.0.19; cv 1.1.0 head-1.1.0
cv 1.0.25 base-1.0.25; cv 1.0.26 head-1.0.26
# head mirror mismatch: driver 1.0.19, Makefile 1.0.18
printf 'BEEBCC_VERSION = "1.0.19"\n' > "$R/driver/beebcc.py"
printf 'VERSION = 1.0.18\n' > "$R/Makefile"
git -C "$R" add -A; git -C "$R" commit -qm mirror-bad
git -C "$R" branch -f head-mirror-bad HEAD

PASSN=0; FAILN=0
run() { # run <id> <name> <base> <head> <dest> <source> <expect-rc> [extra...]
    id=$1; name=$2; base=$3; head=$4; dest=$5; src=$6; exprc=$7; shift 7
    out=$(python3 "$CHECKER" --repo-root "$R" \
        --base-driver "$base:driver/beebcc.py" \
        --base-makefile "$base:Makefile" \
        --head-driver "$head:driver/beebcc.py" \
        --head-makefile "$head:Makefile" \
        --dest "$dest" --source "$src" "$@" 2>&1)
    rc=$?
    if [ "$rc" = "$exprc" ]; then
        PASSN=$((PASSN + 1)); printf 'PASS: %s %s (rc=%s)\n' "$id" "$name" "$rc"
    else
        FAILN=$((FAILN + 1))
        printf 'FAIL: %s %s (rc=%s expected %s) out: %s\n' "$id" "$name" "$rc" "$exprc" "$out"
    fi
}

run R1 "work/m9/feature->main must be REJECTED (no direct feature PRs)" \
    base-1.0.18 head-1.0.19 main work/m9/feature 1
run R2 "milestone/m17->main must be REJECTED (only expected milestone promotes)" \
    base-1.0.18 head-1.1.0 main milestone/m17 1 --expected-milestone milestone/m9
run R3 "work/m10/probe->milestone/m9 must be REJECTED (matching milestone only)" \
    base-1.0.25 head-1.0.26 milestone/m9 work/m10/probe 1
run K1 "work/m9/probe->milestone/m9 intermediate must PASS" \
    base-1.0.25 head-1.0.26 milestone/m9 work/m9/probe 0
run K2 "work/m10/probe->milestone/m10 (matching) must PASS" \
    base-1.0.25 head-1.0.26 milestone/m10 work/m10/probe 0
run K3 "milestone/m9->main promotion (expected m9) must PASS" \
    base-1.0.18 head-1.1.0 main milestone/m9 0 --expected-milestone milestone/m9
run K4 "maintenance work/hotfix-z->main (+0.0.1) must PASS" \
    base-1.0.18 head-1.0.19 main work/hotfix-z 0
run K5 "head mirror mismatch must be REJECTED" \
    base-1.0.18 head-mirror-bad milestone/m9 work/m9/x 1

echo "REG-M9F04-PAIRPOLICY: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN"
[ "$FAILN" = 0 ] || exit 1
exit 0