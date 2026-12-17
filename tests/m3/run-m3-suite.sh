#!/bin/sh
# tests/m3/run-m3-suite.sh — BeebCC M3 correctness-suite ORCHESTRATOR (M3-1).
#
# PLAN §8:197 (M3 · Correctness) + §8:204 (run the relevant subset at every
# milestone). Design authority: docs/m3-plan.md, design decisions RESOLVED
# 2026-12-17 (brief: /tmp/opencode/beebcc-check/m3-1-brief.md):
#
#  1. ORCHESTRATES the existing per-milestone runners UNMODIFIED (read-only;
#     QA#8 reproduced 10 legs byte-identically through them).
#  2. QA#8-proven git-archive SNAPSHOT harness: snapshot committed HEAD,
#     symlink tools/ + build/toolchain + build/upstream (no rebuilds),
#     fresh build/ + artifacts/ inside the snapshot. Runner evidence writes
#     land in the disposable snapshot; the suite extracts verdicts there and
#     records its OWN evidence into artifacts/m3/ (or --evidence-dir).
#  3. Replay unit = per leg: exact command (env + runner + args), snapshot
#     manifest, evidence dir, verdict lines, wall ms — recorded under
#     <evidence>/replay/. The --replay-leg CHECK MODE is M3-2.
#  4. Emulator coverage: runner-native only.
#  5. Integrity checks on every run: pre/post tree-drift baseline,
#     contamination (find -newermt), no-overwrite spot-manifest of the
#     recorded artifacts/ evidence (the artifacts/m2 set included).
#
# §9 discipline: skipped != pass; unavailable != pass; timeout/crash/missing
# output = FAILED (kept honestly). A leg's PARTIAL verdict is recorded as
# measured — NOT a pass, NOT a fail. FAILED runs are preserved (console +
# snapshot evidence), never masked.
#
# Usage:
#   sh tests/m3/run-m3-suite.sh [--domains CSV | --legs CSV | --all]
#        [--milestone m3-1|m3-2|m3-3] [--evidence-dir DIR]
#        [--timeout-per-leg SECS] [--list] [--help]
#
#   --domains CSV        legs whose domain tags intersect CSV (scope gate:
#                        scope <= --milestone applies)
#   --legs CSV           exact leg ids (scope gate BYPASSED — explicit
#                        override, recorded)
#   --all                every wired leg regardless of scope (M3-3 final run)
#   (no selector)        every leg with scope <= --milestone (default m3-1)
#   --milestone M        milestone scope bound (default m3-1)
#   --evidence-dir DIR   suite evidence base (default artifacts/m3; dev runs
#                        use /tmp dirs — the FINAL evidence run is M3-3)
#   --timeout-per-leg S  per-leg timeout wrapper (default 5400)
#   --list               print the leg manifest and exit
#
# Exit: 0 = all selected legs PASS + integrity CLEAN; 1 = any FAIL/MISSING
# or integrity VIOLATED; 3 = no FAIL but PARTIAL verdicts present (recorded,
# not passes). The suite continues past leg failures (§9 honest record).
set -u

SUITE_VERSION=1
REPO=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 1
LEGFILE="$REPO/tests/m3/legs.conf"
MILESTONE=m3-1
SELECTOR=""
DOMAINS=""
LEGLIST=""
EVID_BASE="$REPO/artifacts/m3"
LEG_TIMEOUT=5400
LIST_ONLY=0

usage()
{
    sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
    case $1 in
        --domains)          DOMAINS=${2-}; SELECTOR=domains; shift 2 ;;
        --legs)             LEGLIST=${2-}; SELECTOR=legs; shift 2 ;;
        --all)              SELECTOR=all; shift ;;
        --milestone)        MILESTONE=${2-}; shift 2 ;;
        --evidence-dir)     EVID_BASE=${2-}; shift 2 ;;
        --timeout-per-leg)  LEG_TIMEOUT=${2-}; shift 2 ;;
        --list)             LIST_ONLY=1; shift ;;
        --replay-leg)
            echo "run-m3-suite.sh: --replay-leg CHECK MODE is M3-2 scope." >&2
            echo "M3-1 records the replay commands: <evidence>/replay/<leg>.txt." >&2
            exit 2 ;;
        -h|--help)          usage; exit 0 ;;
        *)
            echo "run-m3-suite.sh: unknown argument: $1" >&2
            usage >&2
            exit 2 ;;
    esac
done

case $MILESTONE in
    m3-1|m3-2|m3-3) ;;
    *) echo "run-m3-suite.sh: invalid --milestone '$MILESTONE' (m3-1|m3-2|m3-3)" >&2; exit 2 ;;
esac
case $LEG_TIMEOUT in
    ''|*[!0-9]*) echo "run-m3-suite.sh: --timeout-per-leg must be a positive integer" >&2; exit 2 ;;
esac

[ -f "$LEGFILE" ] || { echo "run-m3-suite.sh: missing legs.conf at $LEGFILE" >&2; exit 1; }

# ---------------------------------------------------------------- selection
# leg fields are read into per-leg globals; selection happens inline while
# parsing (no arrays in POSIX sh).
MS_SFX=${MILESTONE#m3-}

leg_selected=0        # 1 if the leg we just parsed belongs to this run
n_selected=0
n_total=0
sel_note=""

parse_leg()
{
    # $1..$10 = fields; sets lg_* globals; computes leg_selected.
    lg_id=$1; lg_runner=$2; lg_domains=$3; lg_scope=$4; lg_emu=$5
    lg_wall=$6; lg_sum=$7; lg_vreg=$8; lg_mode=$9; lg_env=${10}
    n_total=$((n_total + 1))
    leg_selected=0
    in_scope=0
    ssfx=${lg_scope#m3-}
    case $ssfx in ''|*[!0-9]*) return ;; esac
    [ "$ssfx" -le "$MS_SFX" ] && in_scope=1
    case $SELECTOR in
        legs)
            case ",$LEGLIST," in *",$lg_id,"*) leg_selected=1 ;; esac
            ;;
        all)
            leg_selected=1
            ;;
        domains)
            [ "$in_scope" -eq 1 ] || return
            ld=$lg_domains
            while [ -n "$ld" ]; do
                tag=${ld%%,*}
                [ "$ld" = "$tag" ] && ld="" || ld=${ld#*,}
                case ",$DOMAINS," in *",$tag,"*) leg_selected=1; break ;; esac
            done
            ;;
        *)
            [ "$in_scope" -eq 1 ] && leg_selected=1
            ;;
    esac
}

# --list mode: print manifest, exit.
if [ "$LIST_ONLY" -eq 1 ]; then
    echo "# M3 leg manifest (legs.conf) — milestone bound: $MILESTONE"
    printf '%-14s %-32s %-22s %-6s %-14s %8s  %s\n' \
        LEG RUNNER DOMAINS SCOPE EMULATOR WALL-EST SUMMARY
    while IFS='|' read -r f1 f2 f3 f4 f5 f6 f7 f8 f9 f10 || [ -n "$f1" ]; do
        case $f1 in ''|\#*) continue ;; esac
        printf '%-14s %-32s %-22s %-6s %-14s %8s  %s\n' \
            "$f1" "$f2" "$f3" "$f4" "$f5" "$f6" "$f7"
    done < "$LEGFILE"
    exit 0
fi

# Validate selector inputs exist before any work.
case $SELECTOR in
    domains)
        [ -n "$DOMAINS" ] || { echo "run-m3-suite.sh: --domains needs a CSV" >&2; exit 2; }
        ;;
    legs)
        [ -n "$LEGLIST" ] || { echo "run-m3-suite.sh: --legs needs a CSV" >&2; exit 2; }
        known=""
        while IFS='|' read -r f1 rest || [ -n "$f1" ]; do
            case $f1 in ''|\#*) continue ;; esac
            known="$known,$f1,"
        done < "$LEGFILE"
        ll=$LEGLIST
        while [ -n "$ll" ]; do
            id=${ll%%,*}
            [ "$ll" = "$id" ] && ll="" || ll=${ll#*,}
            case $known in *",$id,"*) ;; *)
                echo "run-m3-suite.sh: unknown leg id '$id' (--legs)" >&2; exit 2 ;;
            esac
        done
        ;;
esac

# ---------------------------------------------------------------- evidence dir
STAMP=$(date -u +%Y%m%d-%H%M%S)
EV="$EVID_BASE/m3-suite-$STAMP"
sn=2
while [ -e "$EV" ]; do
    EV="$EVID_BASE/m3-suite-$STAMP-$sn"
    sn=$((sn + 1))
done
mkdir -p "$EV/console" "$EV/verdicts" "$EV/replay" "$EV/integrity" || exit 1

# ---------------------------------------------------------------- snapshot
M3BUILD="$REPO/build/m3"
SNAP="$M3BUILD/snap-$STAMP"
sns=2
while [ -e "$SNAP" ]; do
    SNAP="$M3BUILD/snap-$STAMP-$sns"
    sns=$((sns + 1))
done
mkdir -p "$M3BUILD" "$SNAP" || exit 1

HEAD_SHA=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo unknown)
DIRTY_N=$(git -C "$REPO" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
if [ "$DIRTY_N" = "0" ]; then TREE_STATE="clean"; else TREE_STATE="dirty ($DIRTY_N uncommitted paths)"; fi

git -C "$REPO" archive --format=tar HEAD | tar -x -C "$SNAP" || {
    echo "run-m3-suite.sh: git archive failed" >&2; exit 1; }
# QA#8 harness pattern: symlink tools/ (m0run.sh then records the REAL HEAD —
# git -C follows the symlinked path's real parent), symlink the toolchain and
# upstream emulator (no rebuilds), fresh build/artifacts dirs.
rm -rf "$SNAP/tools"
ln -s "$REPO/tools" "$SNAP/tools"
mkdir -p "$SNAP/build"
ln -s "$REPO/build/toolchain" "$SNAP/build/toolchain"
ln -s "$REPO/build/upstream" "$SNAP/build/upstream"
# Runner needs: artifacts/m2/scratch + artifacts/launcher/scratch pre-created
# (QA#8 enum first-attempt FAIL was a harness gap here, NOT a runner defect).
mkdir -p "$SNAP/artifacts/m0" "$SNAP/artifacts/m1" "$SNAP/artifacts/m2/scratch" \
         "$SNAP/artifacts/launcher/scratch" "$SNAP/artifacts/host"

MANIFEST="$EV/snapshot-manifest.txt"
{
    echo "# M3 suite snapshot manifest — $STAMP (suite v$SUITE_VERSION)"
    echo "head: $HEAD_SHA"
    echo "tree: $TREE_STATE"
    echo "milestone: $MILESTONE"
    echo "selection: ${SELECTOR:-default(milestone-scope)} ${DOMAINS:-}${LEGLIST:-}"
    echo "evidence-dir: $EV"
    echo "snapshot: $SNAP"
    echo "compiler: $("$REPO/build/toolchain/llvm-mos/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
    echo "beebjit-sha256: $(sha256sum "$REPO/build/upstream/beebjit/beebjit" 2>/dev/null | cut -d' ' -f1)"
    echo "# key file hashes:"
    sha256sum "$LEGFILE" \
        "$REPO/targets/model-b/manifest.txt" \
        "$REPO/tests/m2/host-oracle.c" \
        "$REPO/tests/m2/enumlayout.c" \
        "$REPO/tests/m2/layout.c" \
        "$REPO/tools/m0run.sh" \
        "$REPO/tools/mkssd.py" \
        "$REPO/tools/m1check.py" \
        "$REPO/tools/streamcheck.py" \
        2>/dev/null
    while IFS='|' read -r f1 f2 rest || [ -n "$f1" ]; do
        case $f1 in ''|\#*) continue ;; esac
        sha256sum "$REPO/$f2" 2>/dev/null
    done < "$LEGFILE"
} > "$MANIFEST"
MANIFEST_SHA=$(sha256sum "$MANIFEST" | cut -d' ' -f1)

# ---------------------------------------------------------------- integrity PRE
START_TS=$(date -u '+%Y-%m-%d %H:%M:%S')
DRIFT_PRE="$EV/integrity/drift-baseline-pre.txt"
NOWOW_PRE="$EV/integrity/nowow-pre.txt"

{
    git -C "$REPO" ls-files -z |
    while IFS= read -r -d '' f; do
        printf '%s %s %s\n' "$f" "$(stat -c %Y "$REPO/$f" 2>/dev/null)" \
            "$(sha256sum "$REPO/$f" 2>/dev/null | cut -d' ' -f1)"
    done
} > "$DRIFT_PRE"

# No-overwrite spot manifest: EVERY recorded evidence file under artifacts/
# except the suite's own dir (m3). Covers the artifacts/m2 evidence set
# (RUNTIME2 triple + all recorded summaries/run dirs) and m0/m1/launcher.
nowow_list()
{
    find "$REPO/artifacts" -path "$REPO/artifacts/m3" -prune -o -type f -print \
        | LC_ALL=C sort
}
nowow_list > "$EV/integrity/nowow-files-pre.txt"
while IFS= read -r f; do sha256sum "$f"; done < "$EV/integrity/nowow-files-pre.txt" > "$NOWOW_PRE"
NOWOW_PRE_N=$(wc -l < "$NOWOW_PRE" | tr -d ' ')

# ---------------------------------------------------------------- summary head
SUMMARY="$EV/m3-suite-summary.txt"
{
    echo "# M3 suite run — $(date -u +%FT%TZ) (suite v$SUITE_VERSION)"
    echo "head: $HEAD_SHA  tree: $TREE_STATE"
    echo "milestone: $MILESTONE  selection: ${SELECTOR:-default(milestone-scope)}"
    echo "snapshot: $SNAP (manifest sha256 $MANIFEST_SHA)"
    echo "evidence: $EV"
    echo "per-leg timeout: ${LEG_TIMEOUT}s"
    echo "start-ts (contamination anchor): $START_TS"
    echo "#"
    echo "# per-leg verdict lines are copied to verdicts/<leg>.txt; exact"
    echo "# replay commands to replay/<leg>.txt; runner consoles to console/<leg>.log."
    echo "#"
} > "$SUMMARY"

echo "M3 suite run $STAMP: evidence $EV"
echo "snapshot: $SNAP (HEAD $HEAD_SHA, tree $TREE_STATE)"

# ---------------------------------------------------------------- leg loop
legs_pass=0
legs_fail=0
legs_partial=0
legs_missing=0

run_leg()
{
    console="$EV/console/$lg_id.log"
    vfile="$EV/verdicts/$lg_id.txt"
    rfile="$EV/replay/$lg_id.txt"

    if [ ! -f "$SNAP/$lg_runner" ]; then
        lg_rc=97; lg_class=MISSING; lg_vline="runner missing from snapshot: $lg_runner"
        lg_wall=0; lg_sumfile=""
    else
        t0=$(date +%s%3N)
        # < /dev/null (director fix A, M3-1 dev-run defect): runner chains must
        # NOT inherit the leg loop's stdin (= legs.conf's shared file
        # description) — beebjit -terminal via tools/m0run.sh reads stdin and
        # consumed the manifest tail, truncating selection. Consumers vary
        # (beebjit, python tools), so the fix is consumer-agnostic. Runners are
        # batch scripts; none legitimately needs stdin.
        if [ "$lg_env" != "-" ] && [ -n "$lg_env" ]; then
            ( cd "$SNAP" && env $lg_env timeout "$LEG_TIMEOUT" \
              sh "$SNAP/$lg_runner" ) < /dev/null > "$console" 2>&1
        else
            ( cd "$SNAP" && timeout "$LEG_TIMEOUT" \
              sh "$SNAP/$lg_runner" ) < /dev/null > "$console" 2>&1
        fi
        lg_rc=$?
        t1=$(date +%s%3N)
        lg_wall=$((t1 - t0))

        # ---- verdict extraction ----
        # lg_sumfile MUST be absolute: the ls runs inside (cd "$SNAP") but the
        # grep/cp below run with the suite's cwd (repo root). (M3-1 dev-run
        # attempt-1 bug: relative path -> verdict grep missed -> MISSING.)
        lg_sumfile=""
        if [ "$lg_sum" != "-" ]; then
            rel=$(cd "$SNAP" && ls -1t $lg_sum 2>/dev/null | head -1)
            [ -n "$rel" ] && lg_sumfile="$SNAP/$rel"
        fi
        lg_vline=""
        lg_class=MISSING
        if [ "$lg_mode" = "exit" ]; then
            lg_vline=$(grep -E "$lg_vreg" "$console" 2>/dev/null | tail -1)
            if [ "$lg_rc" -eq 0 ] && [ -n "$lg_vline" ]; then
                lg_class=PASS
            else
                lg_class=FAIL
            fi
        elif [ -z "$lg_sumfile" ]; then
            lg_class=MISSING
            lg_vline="no summary file matched: $lg_sum"
        else
            lg_vline=$(grep -E "$lg_vreg" "$lg_sumfile" 2>/dev/null | tail -1)
            if [ -z "$lg_vline" ]; then
                lg_class=MISSING
                lg_vline="verdict line absent from $lg_sumfile"
            else
                # first word after the verdict keyword, lowercased
                lw=$(printf '%s' "$lg_vline" \
                     | sed 's/^.*[A-Z ]VERDICT:[[:space:]]*//; s/^.*CHECK:[[:space:]]*//' \
                     | awk '{print tolower($1)}')
                case $lg_mode in
                    standard)
                        case $lw in
                            pass)   lg_class=PASS ;;
                            partial) lg_class=PARTIAL ;;
                            fail)   lg_class=FAIL ;;
                            *)      lg_class=MISSING ;;
                        esac
                        ;;
                    probe)
                        # two-form runners: "see FAIL / FLAGGED / DEFECT ..." = FAIL
                        case $lw in
                            see) lg_class=FAIL ;;
                            *)   lg_class=PASS ;;
                        esac
                        ;;
                    runtime)
                        # exact known forms (run-m2-runtime.sh note())
                        case $lw in
                            partial)  lg_class=PARTIAL ;;
                            see)      lg_class=FAIL ;;
                            sections) lg_class=PASS ;;
                            *)        lg_class=MISSING ;;
                        esac
                        ;;
                esac
            fi
        fi

        # §9 overlays: suite timeout = FAILED; signal death = FAILED; PASS
        # verdict + nonzero exit = recorded mismatch (PARTIAL, honest).
        if [ "$lg_rc" -eq 124 ]; then
            lg_class=FAIL
            lg_vline="TIMEOUT after ${LEG_TIMEOUT}s (§9: timeout = FAILED) — $lg_vline"
        elif [ "$lg_rc" -ge 128 ]; then
            lg_class=FAIL
            lg_vline="SIGNAL DEATH (runner exit $lg_rc — §9: crash = FAILED) — $lg_vline"
        elif [ "$lg_class" = "PASS" ] && [ "$lg_rc" -ne 0 ]; then
            lg_class=PARTIAL
            lg_vline="EXIT-MISMATCH (verdict PASS, runner exit $lg_rc) — $lg_vline"
        fi
    fi

    # ---- per-leg records ----
    {
        echo "leg: $lg_id"
        echo "runner: $lg_runner"
        echo "domains: $lg_domains   scope: $lg_scope   emulator: $lg_emu"
        echo "exit: $lg_rc"
        echo "wall_ms: $lg_wall"
        echo "verdict_class: $lg_class"
        echo "verdict_line: $lg_vline"
        echo "summary_in_snapshot: ${lg_sumfile:-none}"
        echo "console: $console"
        echo "verdicts: $vfile"
    } > "$vfile"

    {
        echo "# M3 replay record — leg $lg_id (suite $STAMP)"
        echo "suite_run_dir: $EV"
        echo "snapshot_dir: $SNAP"
        echo "snapshot_manifest_sha256: $MANIFEST_SHA"
        echo "head: $HEAD_SHA  tree: $TREE_STATE"
        echo "cwd: $SNAP"
        if [ "$lg_env" != "-" ] && [ -n "$lg_env" ]; then
            echo "command: env $lg_env timeout $LEG_TIMEOUT sh $SNAP/$lg_runner"
        else
            echo "command: timeout $LEG_TIMEOUT sh $SNAP/$lg_runner"
        fi
        echo "# replay procedure: fresh snapshot harness (git archive HEAD +"
        echo "#   tools/build-toolchain/build-upstream symlinks + fresh build/"
        echo "#   artifacts + scratch pre-create) + re-execute the recorded"
        echo "#   command + diff verdict lines byte-identically. The"
        echo "#   --replay-leg CHECK MODE is M3-2."
        echo "exit: $lg_rc"
        echo "wall_ms: $lg_wall"
        echo "verdict_class: $lg_class"
        echo "verdict_line: $lg_vline"
        echo "summary_in_snapshot: ${lg_sumfile:-none}"
    } > "$rfile"

    printf 'LEG %-14s exit %-4s wall %-7sms VERDICT %-8s %s\n' \
        "$lg_id" "$lg_rc" "$lg_wall" "$lg_class" "$lg_vline" >> "$SUMMARY"

    case $lg_class in
        PASS)    legs_pass=$((legs_pass + 1)) ;;
        PARTIAL) legs_partial=$((legs_partial + 1)) ;;
        FAIL)    legs_fail=$((legs_fail + 1)) ;;
        MISSING) legs_missing=$((legs_missing + 1)) ;;
    esac
    echo "  -> $lg_id: $lg_class (exit $lg_rc, ${lg_wall}ms)"
}

# Parse-completeness guard setup (director fix B): count manifest legs up
# front. A silently truncated run (a leg child consuming legs.conf via the
# loop's inherited fd 0) is a FAILED run per §9, never a quiet short
# selection. Same line filter as the parse loop below.
n_manifest=0
while IFS='|' read -r f1 rest || [ -n "$f1" ]; do
    case $f1 in ''|\#*) continue ;; esac
    n_manifest=$((n_manifest + 1))
done < "$LEGFILE"
parse_incomplete=0

# Parse legs.conf once; run selected legs in manifest order.
while IFS='|' read -r f1 f2 f3 f4 f5 f6 f7 f8 f9 f10 || [ -n "$f1" ]; do
    case $f1 in ''|\#*) continue ;; esac
    parse_leg "$f1" "$f2" "$f3" "$f4" "$f5" "$f6" "$f7" "$f8" "$f9" "$f10"
    if [ "$leg_selected" -eq 1 ]; then
        n_selected=$((n_selected + 1))
        run_leg
    fi
done < "$LEGFILE"

# Parse-completeness guard (§9): n_total counts every parsed manifest line.
if [ "$n_total" -ne "$n_manifest" ]; then
    parse_incomplete=1
    echo "run-m3-suite.sh: manifest parse incomplete (n_total=$n_total of $n_manifest legs parsed) — stdin consumption suspected (§9: truncated run = FAILED)" >&2
fi

if [ "$n_selected" -eq 0 ]; then
    echo "run-m3-suite.sh: selection matched NO legs (selector/milestone)" >&2
    echo "M3 SUITE VERDICT: FAIL — no legs selected" >> "$SUMMARY"
    exit 1
fi

# ---------------------------------------------------------------- integrity POST
echo "integrity checks..."
DRIFT_POST="$EV/integrity/drift-baseline-post.txt"
NOWOW_POST="$EV/integrity/nowow-post.txt"
{
    git -C "$REPO" ls-files -z |
    while IFS= read -r -d '' f; do
        printf '%s %s %s\n' "$f" "$(stat -c %Y "$REPO/$f" 2>/dev/null)" \
            "$(sha256sum "$REPO/$f" 2>/dev/null | cut -d' ' -f1)"
    done
} > "$DRIFT_POST"
if diff -u "$DRIFT_PRE" "$DRIFT_POST" > "$EV/integrity/drift-delta.txt" 2>&1; then
    drift_status="CLEAN"
else
    drift_status="DRIFT"
fi

nowow_list > "$EV/integrity/nowow-files-post.txt"
while IFS= read -r f; do sha256sum "$f"; done < "$EV/integrity/nowow-files-post.txt" > "$NOWOW_POST"
NOWOW_POST_N=$(wc -l < "$NOWOW_POST" | tr -d ' ')
if diff -u "$NOWOW_PRE" "$NOWOW_POST" > "$EV/integrity/nowow-delta.txt" 2>&1; then
    nowow_status="INTACT"
else
    nowow_status="VIOLATED"
fi

# Contamination: nothing in the repo newer than suite start, outside the
# suite's declared dirs (evidence dir, build/m3 scratch, .git VCS metadata —
# git archive/ls-files/rev-parse are read-only; an index stat-cache refresh
# is excluded by policy and recorded here).
CONTAM="$EV/integrity/contamination.txt"
EV_PRUNE=""
case $EVID_BASE in
    "$REPO"/*) EV_PRUNE="-path $EVID_BASE -prune -o" ;;
esac
# shellcheck disable=SC2046
find "$REPO" -path "$REPO/.git" -prune -o -path "$M3BUILD" -prune -o \
    $EV_PRUNE -type f -newermt "$START_TS" -print > "$CONTAM"
CONTAM_N=$(wc -l < "$CONTAM" | tr -d ' ')
if [ "$CONTAM_N" -eq 0 ]; then contam_status="CLEAN"; else contam_status="CONTAMINATED"; fi

integrity_ok=1
[ "$drift_status" = "CLEAN" ] || integrity_ok=0
[ "$nowow_status" = "INTACT" ] || integrity_ok=0
[ "$contam_status" = "CLEAN" ] || integrity_ok=0

{
    echo "#"
    echo "# integrity (P2):"
    echo "tree-drift: $drift_status (baseline: $DRIFT_PRE -> $DRIFT_POST; delta: drift-delta.txt)"
    echo "no-overwrite: $nowow_status ($NOWOW_PRE_N files pre, $NOWOW_POST_N post; delta: nowow-delta.txt) — covers ALL recorded artifacts/ evidence except artifacts/m3 (the RUNTIME2 triple included)"
    echo "contamination: $contam_status ($CONTAM_N files newer than $START_TS outside declared dirs; list: contamination.txt)"
    echo "#"
    echo "legs: total $n_selected — PASS $legs_pass, FAIL $legs_fail, PARTIAL $legs_partial, MISSING $legs_missing"
    if [ "$n_total" -eq "$n_manifest" ]; then
        echo "manifest-parse: complete ($n_total of $n_manifest legs)"
    else
        echo "manifest-parse: INCOMPLETE ($n_total of $n_manifest — stdin consumption suspected; §9: truncated run = FAILED)"
    fi
    if [ "$parse_incomplete" -eq 1 ] || [ "$legs_fail" -gt 0 ] || [ "$legs_missing" -gt 0 ]; then
        suite_verdict="FAIL"
    elif [ "$legs_partial" -gt 0 ]; then
        suite_verdict="PARTIAL — recorded, not passes"
    else
        suite_verdict="PASS"
    fi
    if [ "$integrity_ok" -eq 0 ]; then
        echo "M3 INTEGRITY: VIOLATED (see integrity/ deltas)"
        echo "M3 SUITE VERDICT: FAIL — integrity violation ($drift_status / $nowow_status / $contam_status)" >> "$SUMMARY"
        echo "$STAMP" > "$EV/SUITE-DONE.txt"
        echo "exit: 1" >> "$EV/SUITE-DONE.txt"
        echo "M3 suite complete: $EV — VERDICT FAIL (integrity)"
        exit 1
    fi
    echo "M3 INTEGRITY: CLEAN"
    echo "M3 SUITE VERDICT: $suite_verdict"
} >> "$SUMMARY"

echo "$STAMP" > "$EV/SUITE-DONE.txt"
if [ "$parse_incomplete" -eq 1 ] || [ "$legs_fail" -gt 0 ] || [ "$legs_missing" -gt 0 ]; then
    echo "exit: 1" >> "$EV/SUITE-DONE.txt"
    echo "M3 suite complete: $EV — VERDICT FAIL"
    exit 1
elif [ "$legs_partial" -gt 0 ]; then
    echo "exit: 3" >> "$EV/SUITE-DONE.txt"
    echo "M3 suite complete: $EV — VERDICT PARTIAL (recorded, not passes)"
    exit 3
fi
echo "exit: 0" >> "$EV/SUITE-DONE.txt"
echo "M3 suite complete: $EV — VERDICT PASS"
exit 0