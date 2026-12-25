#!/bin/sh
# REG-M9F04-PAIRPOLICY — M9-F04 regression (HIGH, M9 corrective Phase 1;
# extended Phase 2 with the full reject/preserve matrix):
# branch-pair version governance must enforce the owner's branch model
# from TRUSTED destination information, not just bump arithmetic.
#
# Finding (audit M9-F04): tools/check-version-bump.py accepted three
# invalid combinations (rc=0 where policy demands rejection):
#   (a) work/m9/feature -> main, 1.0.18 -> 1.0.19 classified as
#       "maintenance" — direct feature PRs to main must be rejected;
#   (b) milestone/m17 -> main, 1.0.18 -> 1.1.0 accepted as a promotion
#       — only the EXPECTED milestone may promote (trusted
#       configuration; the checker had no expected-milestone concept);
#   (c) work/m10/probe -> milestone/m9, 1.0.25 -> 1.0.26 accepted as
#       "intermediate" — work branches target their MATCHING milestone
#       only.
# Root cause: pair_policy() mapped dest==main + any non-milestone
# source to 'maintenance' and dest==milestone/* + any non-milestone
# source to 'intermediate', with no work-branch/milestone matching and
# no expected-milestone input.
#
# Fix (Phase 2): the checker takes trusted destination information —
# --expected-milestone (workflow-pinned) and --allow-maintenance
# (explicit approval route): matching work->milestone intermediate
# only; expected-milestone promotion only; feature->main prohibited;
# unapproved maintenance rejected; malformed names rejected loudly.
# The workflow additionally rejects any PR modifying the trusted
# governance config (PR cannot redefine the policy it is judged by).
#
# First-principles expectation (owner policy, AGENTS.md / plan §2.1-2.2:
# work->matching-milestone only; intermediate +0.0.1; only the expected
# milestone promotes +0.1.0 patch-zero; no direct feature->main; both
# mirrors; trusted destination info):
#   R1  work/m9/feature -> main                 REJECT (feature->main)
#   R2  milestone/m17 -> main (expected m9)     REJECT (wrong milestone)
#   R3  work/m10/probe -> milestone/m9          REJECT (cross-milestone)
#   R4  work/m9/probe -> milestone/m10 (QA)     REJECT (cross-milestone)
#   R5  dest milestone/foo (QA)                 REJECT (malformed dest)
#   R6  empty source -> main (QA)               REJECT (no direct PR)
#   R7  work/hotfix-z -> main, NO approval (QA) REJECT (unapproved maint)
#   R8  milestone/m9 -> main, NO expected (QA)  REJECT (unverifiable promo)
#   R9  work/foo -> milestone/m9 (QA)           REJECT (malformed work src)
#   R10 --expected-milestone milestone/foo (QA) REJECT rc=2 (malformed
#       trusted input — loud, never guessed)
#   K1  work/m9/probe -> milestone/m9           PASS (matching)
#   K2  work/m10/probe -> milestone/m10         PASS (matching)
#   K3  milestone/m9 -> main (expected m9)      PASS (promotion)
#   K4  work/hotfix-z -> main + --allow-maintenance PASS (recognised)
#   K4b work/hotfix-z -> main minor bump + approval  REJECT (patch-only)
#   K5  head mirror mismatch                    REJECT
#   K6  base mirror mismatch                    REJECT
#
# Fails against c6a0dcf by design (R1/R3: rc=0 there; R2/R8: rc=2;
# R4/R9: rc=0; R7: rc=0). Phase-3 wiring: run alongside
# tests/ci/test-version-bump.sh (documentation-only until then).
# Runtime < 3 s. Usage: regression-m9f04-pair-policy.sh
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
    printf 'VERSION = %s\n' "${2:-$1}" > "$R/Makefile"
    git -C "$R" add -A; git -C "$R" commit -qm "v$1"
    git -C "$R" branch -f "$3" HEAD
}
cv 1.0.18 "" base-1.0.18; cv 1.0.19 "" head-1.0.19; cv 1.1.0 "" head-1.1.0
cv 1.0.25 "" base-1.0.25; cv 1.0.26 "" head-1.0.26
cv 1.0.18 1.0.17 base-mirror-bad      # base mirror mismatch (K6)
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
run R4 "cross-milestone work/m9/probe->milestone/m10 must be REJECTED" \
    base-1.0.25 head-1.0.26 milestone/m10 work/m9/probe 1
run R5 "malformed destination milestone/foo must be REJECTED" \
    base-1.0.25 head-1.0.26 milestone/foo work/m9/probe 1
run R6 "empty source->main must be REJECTED (no direct PR to main)" \
    base-1.0.18 head-1.0.19 main "" 1
run R7 "unapproved maintenance work/hotfix-z->main must be REJECTED" \
    base-1.0.18 head-1.0.19 main work/hotfix-z 1
run R8 "promotion without --expected-milestone must be REJECTED (unverifiable)" \
    base-1.0.18 head-1.1.0 main milestone/m9 1
run R9 "malformed work source work/foo->milestone/m9 must be REJECTED" \
    base-1.0.25 head-1.0.26 milestone/m9 work/foo 1
run R10 "malformed --expected-milestone milestone/foo -> rc=2 (loud)" \
    base-1.0.18 head-1.1.0 main milestone/m9 2 --expected-milestone milestone/foo
run K1 "work/m9/probe->milestone/m9 intermediate must PASS" \
    base-1.0.25 head-1.0.26 milestone/m9 work/m9/probe 0
run K2 "work/m10/probe->milestone/m10 (matching) must PASS" \
    base-1.0.25 head-1.0.26 milestone/m10 work/m10/probe 0
run K3 "milestone/m9->main promotion (expected m9) must PASS" \
    base-1.0.18 head-1.1.0 main milestone/m9 0 --expected-milestone milestone/m9
run K4 "maintenance work/hotfix-z->main (+0.0.1, approved) must PASS" \
    base-1.0.18 head-1.0.19 main work/hotfix-z 0 --allow-maintenance
run K4b "maintenance minor bump must be REJECTED (patch-only)" \
    base-1.0.18 head-1.1.0 main work/hotfix-z 1 --allow-maintenance
run K5 "head mirror mismatch must be REJECTED" \
    base-1.0.18 head-mirror-bad milestone/m9 work/m9/x 1
run K6 "base mirror mismatch must be REJECTED" \
    base-mirror-bad head-1.0.19 main work/hotfix-z 1 --allow-maintenance

echo "REG-M9F04-PAIRPOLICY: cases $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN"
[ "$FAILN" = 0 ] || exit 1
exit 0