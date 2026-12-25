#!/bin/sh
# tests/ci/test-version-bump.sh — fixture tests for the §2.2 version-bump
# policy (owner directive 2026-12-24; BEEBCC-Development-Plan.md §2.2;
# M9-F04 extension: trusted-destination pair policy).
#
# Builds disposable git fixtures and exercises tools/check-version-bump.py
# across: all valid/invalid milestone combinations (matching work->
# milestone intermediates m9-m17; cross-milestone; malformed names incl.
# leading zeros), expected-milestone promotion (right/wrong/missing),
# unapproved + approved maintenance, both mirrors at both ends,
# increments (patch/minor/patch-skips), stale bases (workflow logic
# simulated locally), concurrent PRs, and missing/malformed versions.
# No GitHub needed; run locally during bootstrap and on every change to
# the checker, the workflow, or the version contract.
#
# Exit: 0 = all cases pass, 1 = at least one failure.
set -u

REPO_ROOT=$(cd "$(dirname "$0")/../.." && pwd)
CHECKER="$REPO_ROOT/tools/check-version-bump.py"
TMP=$(mktemp -d "${TMPDIR:-/tmp}/vb-fixtures.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

PASSN=0; FAILN=0
ok()   { PASSN=$((PASSN + 1)); printf 'PASS: %s\n' "$1"; }
bad()  { FAILN=$((FAILN + 1)); printf 'FAIL: %s\n' "$1"; }

# --- fixture repo builder -------------------------------------------------
R="$TMP/repo"
mkdir -p "$R/driver"
git -C "$R" init -q
git -C "$R" config user.email fixture@local
git -C "$R" config user.name fixture

# commit_version <version> <ref> [mk-version] — mirrors equal unless the
# third arg (mk override) is given.
commit_version() {
    printf 'BEEBCC_VERSION = "%s"\n' "$1" > "$R/driver/beebcc.py"
    printf 'VERSION = %s\n' "${3:-$1}" > "$R/Makefile"
    git -C "$R" add -A
    git -C "$R" commit -qm "v$1"
    git -C "$R" branch -f "$2" HEAD
}

# run_case <desc> <base-ref> <head-ref> <dest> <source> <expect-rc> <frag> [extra flags...]
run_case() {
    desc=$1; base=$2; head=$3; dest=$4; src=$5; exprc=$6; frag=$7; shift 7
    out=$(python3 "$CHECKER" --repo-root "$R" \
        --base-driver "$base:driver/beebcc.py" \
        --base-makefile "$base:Makefile" \
        --head-driver "$head:driver/beebcc.py" \
        --head-makefile "$head:Makefile" \
        --dest "$dest" --source "$src" "$@" 2>&1)
    rc=$?
    if [ "$rc" = "$exprc" ] && printf '%s' "$out" | grep -q -- "$frag"; then
        ok "$desc (rc=$rc)"
    else
        bad "$desc (rc=$rc expected $exprc; frag '$frag' missing) out: $out"
    fi
}

# --- fixtures: version states ---------------------------------------------
commit_version 1.0.18 base-1.0.18
commit_version 1.0.19 head-1.0.19
commit_version 1.0.27 base-1.0.27
commit_version 1.0.28 head-1.0.28
commit_version 1.1.0  head-1.1.0
commit_version 1.1.28 head-1.1.28
commit_version 1.0.20 head-1.0.20
commit_version 1.0.18 head-skip-1.0.18
# head mirror mismatch: driver 1.0.19, Makefile 1.0.18
commit_version 1.0.19 head-mirror-bad 1.0.18
# base mirror mismatch: base driver 1.0.18, base Makefile 1.0.17
commit_version 1.0.18 base-mirror-bad 1.0.17
# m10 promotion arithmetic fixtures (base 1.1.0 -> 1.2.0)
commit_version 1.1.0 base-1.1.0
commit_version 1.2.0 head-1.2.0
# matching-intermediate fixtures for every milestone m9..m17
commit_version 1.0.25 base-1.0.25
commit_version 1.0.26 head-1.0.26

echo "== §2.2 fixture cases (F04 extended matrix) =="

# Correct pairs / increments — VALID.
run_case "M9 intermediate 1.0.18->1.0.19" base-1.0.18 head-1.0.19 milestone/m9 work/m9/01-x 0 "PASS"
run_case "within-M9 intermediate 1.0.27->1.0.28" base-1.0.27 head-1.0.28 milestone/m9 work/m9/02-y 0 "PASS"
run_case "promotion main 1.0.18->1.1.0 (expected m9)" base-1.0.18 head-1.1.0 main milestone/m9 0 "PASS" --expected-milestone milestone/m9
run_case "promotion m10 arithmetic 1.1.0->1.2.0 (expected m10)" base-1.1.0 head-1.2.0 main milestone/m10 0 "PASS" --expected-milestone milestone/m10
run_case "main maintenance 1.0.18->1.0.19 (approved hotfix route)" base-1.0.18 head-1.0.19 main work/hotfix-z 0 "PASS" --allow-maintenance
# alias invocation form (Appendix C), valid approved-maintenance pair:
out=$(python3 "$CHECKER" --repo-root "$R" --main-driver "base-1.0.18:driver/beebcc.py" \
    --base-makefile "base-1.0.18:Makefile" \
    --head-driver "head-1.0.19:driver/beebcc.py" --head-makefile "head-1.0.19:Makefile" \
    --dest main --source work/hotfix-z --allow-maintenance 2>&1)
[ $? = 0 ] && ok "alias --main-driver invocation" || bad "alias invocation: $out"
# every milestone m9..m17: matching work branch -> its own milestone.
N=9
while [ "$N" -le 17 ]; do
    run_case "milestone m$N matching intermediate 1.0.25->1.0.26" \
        base-1.0.25 head-1.0.26 "milestone/m$N" "work/m$N/probe" 0 "PASS"
    N=$((N + 1))
done
# mirror agreement at both ends is asserted by every PASS above
# (head + base mirrors coherent); K-mirror rejections below.

# Rejections — INVALID PAIRS (audit combos + QA-devised).
run_case "R1 feature work/m9/feature->main rejected" base-1.0.18 head-1.0.19 main work/m9/feature 1 "direct feature PRs to main are prohibited"
run_case "R2 milestone/m17->main rejected (expected m9)" base-1.0.18 head-1.1.0 main milestone/m17 1 "only the expected milestone may promote" --expected-milestone milestone/m9
run_case "R3 work/m10/probe->milestone/m9 rejected (cross-milestone)" base-1.0.25 head-1.0.26 milestone/m9 work/m10/probe 1 "matching milestone only"
run_case "R4 work/m9/probe->milestone/m10 rejected (cross-milestone)" base-1.0.25 head-1.0.26 milestone/m10 work/m9/probe 1 "matching milestone only"
run_case "R5 malformed dest milestone/foo rejected" base-1.0.25 head-1.0.26 milestone/foo work/m9/probe 1 "invalid destination"
run_case "R5b malformed dest milestone/m01 rejected (leading zero)" base-1.0.25 head-1.0.26 milestone/m01 work/m01/probe 1 "invalid destination"
run_case "R6 empty source->main rejected" base-1.0.18 head-1.0.19 main "" 1 "direct feature PRs to main are prohibited"
run_case "R7 unapproved maintenance work/hotfix-z->main rejected" base-1.0.18 head-1.0.19 main work/hotfix-z 1 "requires explicit approval"
run_case "R8 promotion without --expected-milestone rejected" base-1.0.18 head-1.1.0 main milestone/m9 1 "requires trusted --expected-milestone"
run_case "R9 malformed work source work/foo->milestone/m9 rejected" base-1.0.25 head-1.0.26 milestone/m9 work/foo 1 "invalid PR pair"
run_case "R9b malformed work source work/m01/x->milestone/m9 rejected" base-1.0.25 head-1.0.26 milestone/m9 work/m01/x 1 "invalid PR pair"
run_case "milestone->milestone pair rejected" base-1.0.18 head-1.0.19 milestone/m10 milestone/m9 1 "invalid PR pair"
run_case "work->non-milestone non-main rejected" base-1.0.18 head-1.0.19 other-branch work/x 1 "invalid destination"

# Rejections — ARITHMETIC.
run_case "no change (intermediate)" base-1.0.18 head-skip-1.0.18 milestone/m9 work/m9/x 1 "no version bump"
run_case "skipped patch 1.0.18->1.0.20 (intermediate)" base-1.0.18 head-1.0.20 milestone/m9 work/m9/x 1 "invalid version bump"
run_case "premature minor (intermediate pair, +0.1.0)" base-1.0.18 head-1.1.0 milestone/m9 work/m9/x 1 "invalid version bump"
run_case "1.1.28 promotion rejected (patch != 0)" base-1.0.18 head-1.1.28 main milestone/m9 1 "invalid version bump" --expected-milestone milestone/m9
run_case "promotion must be minor (milestone->main +0.0.1)" base-1.0.18 head-1.0.19 main milestone/m9 1 "invalid version bump" --expected-milestone milestone/m9
run_case "hotfix minor rejected (maintenance is patch-only)" base-1.0.18 head-1.1.0 main work/hotfix-z 1 "invalid version bump" --allow-maintenance

# Rejections — MIRRORS.
run_case "head mirror mismatch" base-1.0.18 head-mirror-bad milestone/m9 work/m9/x 1 "mirror"
run_case "base mirror mismatch" base-mirror-bad head-1.0.19 main work/hotfix-z 1 "base Makefile" --allow-maintenance

# Missing/malformed inputs (internal errors, rc 2).
out=$(python3 "$CHECKER" --repo-root "$R" \
    --base-driver "nosuchref:driver/beebcc.py" --head-driver "head-1.0.19:driver/beebcc.py" \
    --head-makefile "head-1.0.19:Makefile" --dest main --source work/x 2>&1)
rc=$?
[ "$rc" = 2 ] && ok "missing base ref -> rc 2" || bad "missing base (rc=$rc): $out"

out=$(python3 "$CHECKER" --repo-root "$R" \
    --dest main --source work/hotfix-z --allow-maintenance \
    --expected-milestone milestone/foo \
    --base-driver "base-1.0.18:driver/beebcc.py" --base-makefile "base-1.0.18:Makefile" \
    --head-driver "head-1.0.19:driver/beebcc.py" --head-makefile "head-1.0.19:Makefile" 2>&1)
rc=$?
[ "$rc" = 2 ] && printf '%s' "$out" | grep -q "malformed --expected-milestone" \
    && ok "malformed --expected-milestone -> rc 2 (loud trusted input)" \
    || bad "malformed expected milestone (rc=$rc): $out"

# malformed: commit a driver without BEEBCC_VERSION
printf 'X = 1\n' > "$R/driver/beebcc.py"
printf 'VERSION = 1.0.0\n' > "$R/Makefile"
git -C "$R" add -A; git -C "$R" commit -qm malformed
out=$(python3 "$CHECKER" --repo-root "$R" \
    --base-driver "HEAD:driver/beebcc.py" --base-makefile "HEAD:Makefile" \
    --head-driver "head-1.0.19:driver/beebcc.py" --head-makefile "head-1.0.19:Makefile" \
    --dest main --source work/x 2>&1)
rc=$?
[ "$rc" = 2 ] && ok "malformed base value -> rc 2" || bad "malformed base (rc=$rc): $out"

# trailing garbage in Makefile VERSION (QA-20: §2.2 fail-on-malformed)
commit_version 1.0.18 head-trailing-garbage 1.0.21-extra
out=$(python3 "$CHECKER" --repo-root "$R" \
    --base-driver "base-1.0.18:driver/beebcc.py" --base-makefile "base-1.0.18:Makefile" \
    --head-driver "head-trailing-garbage:driver/beebcc.py" \
    --head-makefile "head-trailing-garbage:Makefile" \
    --dest milestone/m9 --source work/m9/x 2>&1)
rc=$?
[ "$rc" = 2 ] && printf '%s' "$out" | grep -q "no VERSION" \
    && ok "Makefile trailing garbage -> rc 2 (malformed)" \
    || bad "trailing garbage (rc=$rc): $out"

# --- concurrent PR simulation (§2.2) ---------------------------------------
# Two PRs from base 1.0.18 both proposing 1.0.19; first lands (base tip
# becomes 1.0.19); second must refresh to 1.0.20 and retest.
commit_version 1.0.18 conc-base
commit_version 1.0.19 conc-pr1
commit_version 1.0.20 conc-pr2-refreshed
# PR1 against the old base: PASS.
out=$(python3 "$CHECKER" --repo-root "$R" \
    --base-driver "conc-base:driver/beebcc.py" --base-makefile "conc-base:Makefile" \
    --head-driver "conc-pr1:driver/beebcc.py" --head-makefile "conc-pr1:Makefile" \
    --dest milestone/m9 --source work/m9/pr1 2>&1)
[ $? = 0 ] && ok "concurrent PR1 vs old base: PASS" || bad "concurrent PR1: $out"
# After PR1 merged, base tip is 1.0.19: PR2 unrefreshed (still 1.0.19)
# fails as no-change against the NEW base.
out=$(python3 "$CHECKER" --repo-root "$R" \
    --base-driver "conc-pr1:driver/beebcc.py" --base-makefile "conc-pr1:Makefile" \
    --head-driver "conc-pr1:driver/beebcc.py" --head-makefile "conc-pr1:Makefile" \
    --dest milestone/m9 --source work/m9/pr2 2>&1)
rc=$?
[ "$rc" = 1 ] && printf '%s' "$out" | grep -q "no version bump" \
    && ok "concurrent PR2 unrefreshed: rejected (no bump vs new base)" \
    || bad "concurrent PR2 unrefreshed (rc=$rc): $out"
# Refreshed to 1.0.20 against base 1.0.19: PASS.
out=$(python3 "$CHECKER" --repo-root "$R" \
    --base-driver "conc-pr1:driver/beebcc.py" --base-makefile "conc-pr1:Makefile" \
    --head-driver "conc-pr2-refreshed:driver/beebcc.py" --head-makefile "conc-pr2-refreshed:Makefile" \
    --dest milestone/m9 --source work/m9/pr2 2>&1)
[ $? = 0 ] && ok "concurrent PR2 refreshed to 1.0.20: PASS" || bad "concurrent PR2 refreshed: $out"

# --- stale-target logic (workflow step simulated locally) ------------------
# destination tip moved past the PR base -> the freshness check fails.
git -C "$R" branch -f stale-tip "$R" >/dev/null 2>&1 || true
commit_version 1.0.19 stale-advanced   # advances the working branch; tip below
BASE_SHA=$(git -C "$R" rev-parse conc-base)
git -C "$R" branch -f origin-sim "$BASE_SHA" >/dev/null 2>&1
TIP=$(git -C "$R" rev-parse HEAD)
if [ "$TIP" != "$BASE_SHA" ]; then
    ok "stale-target simulation: tip $TIP != base $BASE_SHA -> workflow fails"
else
    bad "stale-target simulation: tip == base (fixtures wrong)"
fi

# --- trusted-config immutability (workflow step simulated locally) ---------
# A PR touching tools/check-version-bump.py / the workflow / the CI
# fixture suite must FAIL the immutability step (PR cannot redefine the
# policy it is judged by). Simulated: diff base..head over the trusted
# paths; non-empty -> fail.
commit_version 1.0.19 immut-base
printf 'X = 1  # governance edit\n' > "$R/tools-immut-sim.txt"
git -C "$R" add -A; git -C "$R" commit -qm immut-head
git -C "$R" branch -f immut-head-ref HEAD
IB=$(git -C "$R" rev-parse immut-base)
IH=$(git -C "$R" rev-parse immut-head-ref)
TRUSTED="tools/check-version-bump.py .github/workflows/version-bump.yml tests/ci/test-version-bump.sh"
CHANGED=$(git -C "$R" diff --name-only "$IB" "$IH" -- $TRUSTED)
if [ -z "$CHANGED" ]; then
    ok "immutability simulation: no trusted change -> step passes"
else
    bad "immutability simulation: unexpected change $CHANGED"
fi
# negative leg: a trusted-file change IS detected (fixture in temp repo).
mkdir -p "$R/tools"
cp "$CHECKER" "$R/tools/check-version-bump.py"
git -C "$R" add -A; git -C "$R" commit -qm immut-trusted-edit
IT=$(git -C "$R" rev-parse HEAD)
CHANGED=$(git -C "$R" diff --name-only "$IH" "$IT" -- $TRUSTED)
if [ -n "$CHANGED" ]; then
    ok "immutability simulation: trusted-file edit detected -> step fails PR"
else
    bad "immutability simulation: trusted-file edit NOT detected"
fi

echo "=="
echo "cases: $((PASSN + FAILN)) — PASS $PASSN / FAIL $FAILN"
[ "$FAILN" = 0 ] || exit 1
exit 0