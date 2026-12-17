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
#     recorded artifacts/ evidence (artifacts/m3 FROZEN — joined the
#     artifacts/m2/RUNTIME2 set at M4-3; artifacts/m4 excluded as the
#     live M4 evidence dir).
#
# §9 discipline: skipped != pass; unavailable != pass; timeout/crash/missing
# output = FAILED (kept honestly). A leg's PARTIAL verdict is recorded as
# measured — NOT a pass, NOT a fail. FAILED runs are preserved (console +
# snapshot evidence), never masked.
#
# Suite v3 (M4-3, D6): milestone vocabulary extended with m4-1|m4-2|m4-3
# (M3 backlog item (e) ABSORBED; the parser is suffix-generic — scope
# comparison is numeric on the suffix, m3-N/m4-N share the 1..3 scale).
# M4 legs wired (scope tags m4-N; legs.conf is a POST-M3-EVIDENCE edit per
# the backlog (c) convention — the M3 final-run snapshot manifest preserves
# the old legs.conf sha as history). Relative env values in legs.conf
# (evidence-dir knobs M41_RUN/M42_RUN/M43_RUN/M43C_RUN) are expanded
# against the snapshot root at invocation time ("suite sets them to
# snapshot paths", M4-2b Part 3 item 2 — runners stay UNMODIFIED); ONLY
# path-like values (containing "/") expand — non-path values (e.g.
# BEEBCC_M2_LEGACY_RUN=1) pass verbatim (WP4 attempt-1 fix). Replay
# records keep the RELATIVE form and replay re-executes expanded against
# the fresh snapshot. A relative --evidence-dir is normalized to
# repo-relative absolute (EV_PRUNE contract; WP4 attempt-1 fix). M4 close
# runs: full M4 scope (--milestone m4-3) + the M3 --all regression into
# artifacts/m4/ (D6).
#
# Usage:
#   sh tests/m3/run-m3-suite.sh [--domains CSV | --legs CSV | --all]
#        [--milestone m3-1|m3-2|m3-3|m4-1|m4-2|m4-3] [--evidence-dir DIR]
#        [--timeout-per-leg SECS] [--list] [--help]
#
#   sh tests/m3/run-m3-suite.sh --replay-leg LEGID [--replay-record FILE]
#        [--evidence-dir DIR] [--timeout-per-leg SECS]
#
#   --domains CSV        legs whose domain tags intersect CSV (scope gate:
#                        scope <= --milestone applies)
#   --legs CSV           exact leg ids (scope gate BYPASSED — explicit
#                        override, recorded)
#   --all                every wired leg regardless of scope (M3-3 final
#                        run; M4 close regression pattern per D6)
#   (no selector)        every leg with scope <= --milestone (default m3-1)
#   --milestone M        milestone scope bound (default m3-1; m4-N vocab
#                        from M4-3 — M3 backlog item (e) ABSORBED)
#   --evidence-dir DIR   suite evidence base (default artifacts/m3; dev
#                        runs use /tmp dirs; formal close runs are
#                        dispatch-driven — M4 close -> artifacts/m4, D6)
#   --timeout-per-leg S  per-leg timeout wrapper (default 5400)
#   --list               print the leg manifest and exit
#   --replay-leg LEGID   CHECK MODE (M3-2): consume the recorded
#                        replay/<leg>.txt of a prior run, build a FRESH
#                        snapshot harness, re-execute the exact recorded
#                        command, diff the verdict lines BYTE-IDENTICALLY
#                        against the recorded verdict. Exit 0 =
#                        byte-identical; exit 1 = DRIFT (§9: a replay drift
#                        is a FAILED replay — recorded, never masked).
#                        Mutually exclusive with the selectors/--list.
#   --replay-record FILE explicit replay record to consume (default: latest
#                        $EVID_BASE/m3-suite-*/replay/<leg>.txt; if none
#                        exists, exit 2 with guidance — re-recording is a
#                        normal suite run, not something check mode fakes)
#
# Exit: 0 = all selected legs PASS + integrity CLEAN; 1 = any FAIL/MISSING
# or integrity VIOLATED; 3 = no FAIL but PARTIAL verdicts present (recorded,
# not passes). The suite continues past leg failures (§9 honest record).
# Replay-check mode: 0 = byte-identical verdict, 1 = drift, 2 = usage/record
# problems (no verdict produced). Replay mode runs NO integrity checks (the
# full-suite run owns those); its evidence lands under
# $EVID_BASE/m3-replay-<leg>-<stamp>/ (dev: /tmp dirs).
set -u

SUITE_VERSION=3
REPO=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 1
LEGFILE="$REPO/tests/m3/legs.conf"
MILESTONE=m3-1
SELECTOR=""
DOMAINS=""
LEGLIST=""
REPLAY_LEG=""
REPL_RECORD=""
EVID_BASE="$REPO/artifacts/m3"
LEG_TIMEOUT=5400
LIST_ONLY=0

usage()
{
    sed -n '2,88p' "$0" | sed 's/^# \{0,1\}//'
}

# Defect fixed M3-2 (found by dev testing — §9 honest): a value-taking
# option given WITHOUT its value made `shift 2` fail in dash ("shift count
# out of range") WITHOUT consuming any argument — the while loop then spun
# forever printing the error (observed: sh run-m3-suite.sh --replay-leg
# hung, killed by exact PID; the same latent hang existed for --milestone/
# --domains/--legs/--evidence-dir/--timeout-per-leg since M3-1, never
# tested valueless). Every value-taking option now guards $# >= 2 first.
while [ $# -gt 0 ]; do
    case $1 in
        --domains)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --domains needs a value" >&2; exit 2; }
            DOMAINS=$2; SELECTOR=domains; shift 2 ;;
        --legs)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --legs needs a value" >&2; exit 2; }
            LEGLIST=$2; SELECTOR=legs; shift 2 ;;
        --all)              SELECTOR=all; shift ;;
        --milestone)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --milestone needs a value" >&2; exit 2; }
            MILESTONE=$2; shift 2 ;;
        --evidence-dir)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --evidence-dir needs a value" >&2; exit 2; }
            EVID_BASE=$2; shift 2 ;;
        --timeout-per-leg)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --timeout-per-leg needs a value" >&2; exit 2; }
            LEG_TIMEOUT=$2; shift 2 ;;
        --list)             LIST_ONLY=1; shift ;;
        --replay-leg)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --replay-leg needs a leg id" >&2; exit 2; }
            REPLAY_LEG=$2; SELECTOR=replay; shift 2 ;;
        --replay-record)
            [ $# -ge 2 ] || { echo "run-m3-suite.sh: --replay-record needs a file path" >&2; exit 2; }
            REPL_RECORD=$2; shift 2 ;;
        -h|--help)          usage; exit 0 ;;
        *)
            echo "run-m3-suite.sh: unknown argument: $1" >&2
            usage >&2
            exit 2 ;;
    esac
done

# Suite v3 fix (found by WP4 attempt-1, §9 honest): a RELATIVE
# --evidence-dir broke EV_PRUNE (the case below compares against
# "$REPO"/*) — the suite's own evidence files then landed in the
# contamination list (self-reference). Relative evidence dirs are
# repo-relative by convention; normalize to absolute before any use.
case $EVID_BASE in
    /*) ;;
    *)  EVID_BASE="$REPO/$EVID_BASE" ;;
esac

case $MILESTONE in
    m3-1|m3-2|m3-3|m4-1|m4-2|m4-3) ;;
    *) echo "run-m3-suite.sh: invalid --milestone '$MILESTONE' (m3-1|m3-2|m3-3|m4-1|m4-2|m4-3)" >&2; exit 2 ;;
esac
case $LEG_TIMEOUT in
    ''|*[!0-9]*) echo "run-m3-suite.sh: --timeout-per-leg must be a positive integer" >&2; exit 2 ;;
esac
case $SELECTOR in
    replay)
        [ -n "$REPLAY_LEG" ] || { echo "run-m3-suite.sh: --replay-leg needs a leg id" >&2; exit 2; }
        [ "$LIST_ONLY" -eq 0 ] || { echo "run-m3-suite.sh: --replay-leg and --list are mutually exclusive" >&2; exit 2; }
        ;;
esac
if [ -n "$REPL_RECORD" ] && [ "$SELECTOR" != "replay" ]; then
    echo "run-m3-suite.sh: --replay-record applies only to --replay-leg" >&2
    exit 2
fi

[ -f "$LEGFILE" ] || { echo "run-m3-suite.sh: missing legs.conf at $LEGFILE" >&2; exit 1; }

# ---------------------------------------------------------------- selection
# leg fields are read into per-leg globals; selection happens inline while
# parsing (no arrays in POSIX sh).
# Suite v3: suffix-generic — MILESTONE is m3-N|m4-N (validated above); the
# numeric suffix compares scopes across milestones (m3-N/m4-N share 1..3).
MS_SFX=${MILESTONE#*-}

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
    ssfx=${lg_scope#*-}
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

# classify_leg_result SNAP SUMGLOB VREG MODE CONSOLE RC TIMEOUT
# Sets RCL (class), RVL (verdict line), RSM (summary file, "" if none),
# RDN (discrepancy note, "" unless the discrepancy treatment fired).
# ONE implementation shared by the suite run_leg path and the M3-2
# --replay-leg check mode (no divergence risk between record and check).
# Verdict extraction (M3-1, proven) + §9 overlays (rc 124 timeout = FAIL;
# rc >= 128 signal death = FAIL; PASS + nonzero exit = PARTIAL
# EXIT-MISMATCH).
classify_leg_result()
{
    cl_snap=$1; cl_sum=$2; cl_vreg=$3; cl_mode=$4; cl_console=$5; cl_rc=$6; cl_tmo=$7
    RSM=""
    RDN=""
    if [ "$cl_sum" != "-" ]; then
        cl_rel=$(cd "$cl_snap" && ls -1t $cl_sum 2>/dev/null | head -1)
        [ -n "$cl_rel" ] && RSM="$cl_snap/$cl_rel"
    fi
    RVL=""
    RCL=MISSING
    if [ "$cl_mode" = "exit" ]; then
        RVL=$(grep -E "$cl_vreg" "$cl_console" 2>/dev/null | tail -1)
        if [ "$cl_rc" -eq 0 ] && [ -n "$RVL" ]; then
            RCL=PASS
        else
            RCL=FAIL
        fi
    elif [ -z "$RSM" ]; then
        RCL=MISSING
        RVL="no summary file matched: $cl_sum"
    else
        RVL=$(grep -E "$cl_vreg" "$RSM" 2>/dev/null | tail -1)
        if [ -z "$RVL" ]; then
            RCL=MISSING
            RVL="verdict line absent from $RSM"
        else
            # first word after the verdict keyword, lowercased
            cl_lw=$(printf '%s' "$RVL" \
                 | sed 's/^.*[A-Z ]VERDICT:[[:space:]]*//; s/^.*CHECK:[[:space:]]*//' \
                 | awk '{print tolower($1)}')
            case $cl_mode in
                standard)
                    case $cl_lw in
                        pass)   RCL=PASS ;;
                        partial) RCL=PARTIAL ;;
                        fail)   RCL=FAIL ;;
                        *)      RCL=MISSING ;;
                    esac
                    ;;
                probe)
                    # two-form runners: "see FAIL / FLAGGED / DEFECT ..." = FAIL
                    case $cl_lw in
                        see) RCL=FAIL ;;
                        *)   RCL=PASS ;;
                    esac
                    ;;
                runtime)
                    # exact known forms (run-m2-runtime.sh note())
                    case $cl_lw in
                        partial)  RCL=PARTIAL ;;
                        see)      RCL=FAIL ;;
                        sections) RCL=PASS ;;
                        *)        RCL=MISSING ;;
                    esac
                    ;;
                discrepancy)
                    # m2-files (director design decision 2026-12-17; ADR 0003
                    # §Consequences + QA#8 F7): the runner's by-design NAUG-
                    # discrepancy flag ("FAIL M: P1 returned a=00 ... discrepancy
                    # recorded for the director") is DOCUMENTED EXPECTED OUTPUT,
                    # not a defect — but a suite whose verdict is permanently
                    # FAIL carries no regression signal. Treatment: FAIL + the
                    # runner's stable signature in the summary -> PARTIAL
                    # (recorded, NOT a pass; same semantics as exitbrk's
                    # injection UNAVAILABLE; exit-3-on-PARTIAL convention).
                    # RAW verdict line preserved verbatim (RVL untouched);
                    # RDN carries the explanation into the per-leg records.
                    # FAIL-SAFE: the downgrade requires the EXACT signature
                    # (grep -qF) — runner wording change -> no downgrade ->
                    # leg FAILs -> suite notices. Unknown FAIL lines still
                    # FAIL (exit 1).
                    case $cl_lw in
                        pass)   RCL=PASS ;;
                        partial) RCL=PARTIAL ;;
                        fail)   RCL=FAIL ;;
                        *)      RCL=MISSING ;;
                    esac
                    if [ "$RCL" = "FAIL" ] && [ -n "$RSM" ] && \
                       grep -qF "discrepancy recorded for the director" "$RSM" 2>/dev/null; then
                        RCL=PARTIAL
                        RDN="discrepancy-signature present (FAIL->PARTIAL per ADR 0003 §Consequences + QA#8 F7 + director decision 2026-12-17; recorded, NOT a pass; raw verdict line preserved verbatim; signature: 'discrepancy recorded for the director')"
                    fi
                    ;;
            esac
        fi
    fi

    # §9 overlays: suite timeout = FAILED; signal death = FAILED; PASS
    # verdict + nonzero exit = recorded mismatch (PARTIAL, honest).
    if [ "$cl_rc" -eq 124 ]; then
        RCL=FAIL
        RVL="TIMEOUT after ${cl_tmo}s (§9: timeout = FAILED) — $RVL"
    elif [ "$cl_rc" -ge 128 ]; then
        RCL=FAIL
        RVL="SIGNAL DEATH (runner exit $cl_rc — §9: crash = FAILED) — $RVL"
    elif [ "$RCL" = "PASS" ] && [ "$cl_rc" -ne 0 ]; then
        RCL=PARTIAL
        RVL="EXIT-MISMATCH (verdict PASS, runner exit $cl_rc) — $RVL"
    fi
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

# ---------------------------------------------------------------- replay-check mode (M3-2)
# --replay-leg LEGID: consume the recorded replay/<leg>.txt of a prior run,
# build a FRESH snapshot harness, re-execute the exact recorded command, and
# diff the verdict lines BYTE-IDENTICALLY against the recorded verdict.
# Exit 0 = byte-identical; exit 1 = DRIFT (§9: a replay drift is a FAILED
# replay — recorded, never masked). Check mode runs NO integrity checks (the
# full-suite run owns those); evidence under $EVID_BASE/m3-replay-<leg>-<stamp>/.
# It never fabricates a record: with no record to consume it exits 2 with
# guidance (re-recording = a normal suite run).
if [ "$SELECTOR" = "replay" ]; then
    # -- locate the leg in the manifest (fields f1..f10 as in the suite run)
    rl_lg_id=""; rl_lg_runner=""; rl_lg_sum=""; rl_lg_vreg=""; rl_lg_mode=""
    while IFS='|' read -r f1 f2 f3 f4 f5 f6 f7 f8 f9 f10 || [ -n "$f1" ]; do
        case $f1 in ''|\#*) continue ;; esac
        if [ "$f1" = "$REPLAY_LEG" ]; then
            rl_lg_id=$f1; rl_lg_runner=$f2; rl_lg_sum=$f7; rl_lg_vreg=$f8; rl_lg_mode=$f9
            break
        fi
    done < "$LEGFILE"
    [ -n "$rl_lg_id" ] || { echo "run-m3-suite.sh: unknown leg id '$REPLAY_LEG' (--replay-leg)" >&2; exit 2; }

    # -- locate the replay record (explicit, or latest under EVID_BASE)
    RC_FILE=""
    if [ -n "$REPL_RECORD" ]; then
        [ -f "$REPL_RECORD" ] || { echo "run-m3-suite.sh: --replay-record not found: $REPL_RECORD" >&2; exit 2; }
        RC_FILE=$REPL_RECORD
    else
        RC_FILE=$(ls -1t "$EVID_BASE"/m3-suite-*/replay/"$REPLAY_LEG".txt 2>/dev/null | head -1)
        if [ -z "$RC_FILE" ]; then
            echo "run-m3-suite.sh: no replay record for leg '$REPLAY_LEG' under $EVID_BASE (searched m3-suite-*/replay/)." >&2
            echo "Re-record by running the suite with the leg selected (normal mode), or pass" >&2
            echo "--replay-record FILE explicitly. Check mode never fabricates a record." >&2
            exit 2
        fi
    fi

    # -- parse the recorded fields
    # Leg identity: NO replay record carries a `leg:` field — the leg id
    # lives in the header comment "# M3 replay record — leg <LEGID>
    # (suite <stamp>)" (found by dev testing, §9 honest: first demo attempt
    # rc 2 "record is for leg ''"). Parse the field if ever present, else
    # fall back to the header comment. (verdicts/<leg>.txt DOES carry
    # `leg:` — different file, not consumed here.)
    rc_leg=$(sed -n 's/^leg: //p' "$RC_FILE" | head -1)
    [ -n "$rc_leg" ] || rc_leg=$(sed -n 's/^# M3 replay record — leg \([^ ]*\) .*/\1/p' "$RC_FILE" | head -1)
    rc_cmd=$(sed -n 's/^command: //p' "$RC_FILE" | head -1)
    rc_exit=$(sed -n 's/^exit: //p' "$RC_FILE" | head -1)
    rc_class=$(sed -n 's/^verdict_class: //p' "$RC_FILE" | head -1)
    rc_vline=$(sed -n 's/^verdict_line: //p' "$RC_FILE" | head -1)
    rc_head=$(sed -n 's/^head: \([^ ]*\).*/\1/p' "$RC_FILE" | head -1)
    rc_wall=$(sed -n 's/^wall_ms: //p' "$RC_FILE" | head -1)
    [ -n "$rc_cmd" ] && [ -n "$rc_exit" ] && [ -n "$rc_class" ] && [ -n "$rc_vline" ] || {
        echo "run-m3-suite.sh: replay record malformed (missing command/exit/verdict_class/verdict_line): $RC_FILE" >&2
        exit 2; }
    [ "$rc_leg" = "$REPLAY_LEG" ] || {
        echo "run-m3-suite.sh: replay record is for leg '$rc_leg', not '$REPLAY_LEG': $RC_FILE" >&2
        exit 2; }
    case $rc_exit in ''|*[!0-9]*)
        echo "run-m3-suite.sh: replay record exit field malformed: $rc_exit" >&2; exit 2 ;;
    esac

    # -- rebuild the command against a FRESH snapshot: env + timeout come
    # from the recorded command; the runner path is cross-checked against
    # the manifest (a record from a different manifest is rejected).
    set -- $rc_cmd
    rl_env=""
    rl_tmo=$LEG_TIMEOUT
    case $1 in
        env) rl_env=$2; shift 2 ;;
    esac
    case $1 in
        timeout) rl_tmo=$2; shift 2 ;;
    esac
    case $1 in
        sh) rl_rec_runner=$2; shift 2 ;;
        *) echo "run-m3-suite.sh: replay record command not parseable: $rc_cmd" >&2; exit 2 ;;
    esac
    case $rl_rec_runner in
        */$rl_lg_runner) ;;
        *) echo "run-m3-suite.sh: record runner '$rl_rec_runner' != manifest runner '$rl_lg_runner' for leg $REPLAY_LEG" >&2; exit 2 ;;
    esac

    # -- fresh evidence dir + snapshot harness (the suite-run pattern)
    RSTAMP=$(date -u +%Y%m%d-%H%M%S)
    REV="$EVID_BASE/m3-replay-$REPLAY_LEG-$RSTAMP"
    rsn=2
    while [ -e "$REV" ]; do
        REV="$EVID_BASE/m3-replay-$REPLAY_LEG-$RSTAMP-$rsn"
        rsn=$((rsn + 1))
    done
    mkdir -p "$REV/console" || exit 1

    M3BUILD="$REPO/build/m3"
    RSNAP="$M3BUILD/snap-$RSTAMP"
    rsn2=2
    while [ -e "$RSNAP" ]; do
        RSNAP="$M3BUILD/snap-$RSTAMP-$rsn2"
        rsn2=$((rsn2 + 1))
    done
    mkdir -p "$M3BUILD" "$RSNAP" || exit 1

    RHEAD_SHA=$(git -C "$REPO" rev-parse HEAD 2>/dev/null || echo unknown)
    RDIRTY_N=$(git -C "$REPO" status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    if [ "$RDIRTY_N" = "0" ]; then RTREE_STATE="clean"; else RTREE_STATE="dirty ($RDIRTY_N uncommitted paths)"; fi

    git -C "$REPO" archive --format=tar HEAD | tar -x -C "$RSNAP" || {
        echo "run-m3-suite.sh: git archive failed (replay-check)" >&2; exit 1; }
    rm -rf "$RSNAP/tools"
    ln -s "$REPO/tools" "$RSNAP/tools"
    mkdir -p "$RSNAP/build"
    ln -s "$REPO/build/toolchain" "$RSNAP/build/toolchain"
    ln -s "$REPO/build/upstream" "$RSNAP/build/upstream"
    mkdir -p "$RSNAP/artifacts/m0" "$RSNAP/artifacts/m1" "$RSNAP/artifacts/m2/scratch" \
             "$RSNAP/artifacts/launcher/scratch" "$RSNAP/artifacts/host"

    RSUM="$REV/replay-check-summary.txt"
    {
        echo "# M3 replay check — leg $REPLAY_LEG — $(date -u +%FT%TZ) (suite v$SUITE_VERSION)"
        echo "record consumed: $RC_FILE"
        echo "recorded head: ${rc_head:-unknown}   replay head: $RHEAD_SHA  tree: $RTREE_STATE"
        echo "recorded command: $rc_cmd"
        echo "recorded exit: $rc_exit  recorded wall_ms: ${rc_wall:-?}  recorded class: $rc_class"
        echo "replay snapshot: $RSNAP"
    } > "$RSUM"
    cp "$RC_FILE" "$REV/record-consumed.txt"

    RCONSOLE="$REV/console/$REPLAY_LEG.log"
    rt0=0; rt1=0
    if [ ! -f "$RSNAP/$rl_lg_runner" ]; then
        rr_rc=97
        classify_leg_result "$RSNAP" "$rl_lg_sum" "$rl_lg_vreg" "$rl_lg_mode" "$RCONSOLE" "$rr_rc" "$rl_tmo"
    else
        rt0=$(date +%s%3N)
        # < /dev/null (director fix A): same stdin isolation as the suite run.
        # Suite v3: the recorded env is RELATIVE (replay-record convention);
        # re-expand against the FRESH snapshot (run_leg expands the same way).
        if [ -n "$rl_env" ]; then
            rl_kv_k=${rl_env%%=*}; rl_kv_v=${rl_env#*=}
            case $rl_kv_v in
                /*)  rl_envr=$rl_env ;;
                */*) rl_envr="$rl_kv_k=$RSNAP/$rl_kv_v" ;;
                *)   rl_envr=$rl_env ;;
            esac
            ( cd "$RSNAP" && env $rl_envr timeout "$rl_tmo" sh "$RSNAP/$rl_lg_runner" ) < /dev/null > "$RCONSOLE" 2>&1
        else
            ( cd "$RSNAP" && timeout "$rl_tmo" sh "$RSNAP/$rl_lg_runner" ) < /dev/null > "$RCONSOLE" 2>&1
        fi
        rr_rc=$?
        rt1=$(date +%s%3N)
        classify_leg_result "$RSNAP" "$rl_lg_sum" "$rl_lg_vreg" "$rl_lg_mode" "$RCONSOLE" "$rr_rc" "$rl_tmo"
    fi
    rr_wall=$((rt1 - rt0))

    # -- byte-identical verdict diff (class + line; exit/head recorded)
    printf '%s\n' "$rc_vline" > "$REV/verdict-recorded.txt"
    printf '%s\n' "$RVL" > "$REV/verdict-replayed.txt"
    diff -u "$REV/verdict-recorded.txt" "$REV/verdict-replayed.txt" > "$REV/verdict-diff.txt" 2>&1
    drift=0
    [ "$RCL" = "$rc_class" ] || drift=1
    cmp -s "$REV/verdict-recorded.txt" "$REV/verdict-replayed.txt" || drift=1

    rc_exit_match=0
    [ "$rr_rc" -eq "$rc_exit" ] && rc_exit_match=1
    head_match=0
    [ "$RHEAD_SHA" = "$rc_head" ] && head_match=1

    {
        echo "replayed class: $RCL  exit: $rr_rc  wall_ms: $rr_wall"
        echo "exit-match: $rc_exit_match   head-match: $head_match (head mismatch = determinism spans the code change; the verdict diff is the contract)"
        echo "verdict-line diff: verdict-diff.txt (byte cmp of recorded vs replayed lines)"
        if [ -n "$RDN" ]; then echo "replayed note: $RDN"; fi
    } >> "$RSUM"

    if [ "$drift" -eq 0 ]; then
        echo "REPLAY VERDICT: PASS — byte-identical (verdict_class + verdict_line) — leg $REPLAY_LEG, head-match $head_match, exit-match $rc_exit_match" >> "$RSUM"
        echo "exit: 0" >> "$RSUM"
        echo "M3 replay check: leg $REPLAY_LEG — VERDICT PASS (byte-identical) — evidence $REV"
        exit 0
    fi
    echo "REPLAY VERDICT: FAIL — DRIFT (§9: replay drift = FAILED replay; recorded, never masked) — leg $REPLAY_LEG" >> "$RSUM"
    {
        echo "  recorded class: $rc_class | replayed class: $RCL"
        echo "  recorded line:  $rc_vline"
        echo "  replayed line:  $RVL"
    } >> "$RSUM"
    echo "exit: 1" >> "$RSUM"
    echo "M3 replay check: leg $REPLAY_LEG — VERDICT FAIL (DRIFT) — evidence $REV"
    exit 1
fi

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

# No-overwrite spot manifest (suite v3, D6): EVERY recorded evidence file
# under artifacts/ EXCEPT artifacts/m4 (the live M4 evidence dir). Covers
# the artifacts/m2 evidence set (RUNTIME2 triple + all recorded summaries/
# run dirs), m0/m1/launcher/host AND artifacts/m3 (FROZEN from M4-3: the
# M3 close evidence joins RUNTIME2 as protected recorded evidence).
nowow_list()
{
    find "$REPO/artifacts" -path "$REPO/artifacts/m4" -prune -o -type f -print \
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
        lg_wall=0; lg_sumfile=""; lg_note=""
    else
        t0=$(date +%s%3N)
        # < /dev/null (director fix A, M3-1 dev-run defect): runner chains must
        # NOT inherit the leg loop's stdin (= legs.conf's shared file
        # description) — beebjit -terminal via tools/m0run.sh reads stdin and
        # consumed the manifest tail, truncating selection. Consumers vary
        # (beebjit, python tools), so the fix is consumer-agnostic. Runners are
        # batch scripts; none legitimately needs stdin.
        # Suite v3 (M4-2b Part 3 item 2): relative env values (evidence-dir
        # knobs) are expanded against the snapshot root at invocation —
        # "suite sets them to snapshot paths". Runners receive ABSOLUTE
        # paths (emulator CWDs differ from the runner CWD); the replay
        # record below keeps the RELATIVE form (replay re-expands against
        # the fresh snapshot), so runners stay UNMODIFIED.
        lg_envrun=""
        if [ "$lg_env" != "-" ] && [ -n "$lg_env" ]; then
            for kv in $lg_env; do
                kv_k=${kv%%=*}; kv_v=${kv#*=}
                case $kv_v in
                    /*)  lg_envrun="$lg_envrun $kv_k=$kv_v" ;;
                    */*) lg_envrun="$lg_envrun $kv_k=$SNAP/$kv_v" ;;
                    *)   lg_envrun="$lg_envrun $kv" ;;
                esac
            done
        fi
        if [ -n "$lg_envrun" ]; then
            ( cd "$SNAP" && env $lg_envrun timeout "$LEG_TIMEOUT" \
              sh "$SNAP/$lg_runner" ) < /dev/null > "$console" 2>&1
        else
            ( cd "$SNAP" && timeout "$LEG_TIMEOUT" \
              sh "$SNAP/$lg_runner" ) < /dev/null > "$console" 2>&1
        fi
        lg_rc=$?
        t1=$(date +%s%3N)
        lg_wall=$((t1 - t0))

        # ---- verdict extraction ----
        # ONE shared implementation (classify_leg_result, M3-2): the suite
        # run and the --replay-leg check mode classify identically — no
        # divergence risk between a recorded verdict and its replay diff.
        # lg_sumfile stays ABSOLUTE inside the function: the ls runs inside
        # (cd "$SNAP") but the grep reads the absolute path from the suite's
        # cwd. (M3-1 dev-run attempt-1 bug: relative path -> verdict grep
        # missed -> MISSING; fixed f30b13b.)
        classify_leg_result "$SNAP" "$lg_sum" "$lg_vreg" "$lg_mode" \
            "$console" "$lg_rc" "$LEG_TIMEOUT"
        lg_sumfile=$RSM
        lg_vline=$RVL
        lg_class=$RCL
        lg_note=$RDN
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
        if [ -n "$lg_note" ]; then echo "note: $lg_note"; fi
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
        echo "#   --replay-leg CHECK MODE (implemented M3-2, suite v2) consumes"
        echo "#   this record: exit 0 = byte-identical, exit 1 = DRIFT (§9)."
        echo "exit: $lg_rc"
        echo "wall_ms: $lg_wall"
        echo "verdict_class: $lg_class"
        echo "verdict_line: $lg_vline"
        if [ -n "$lg_note" ]; then echo "note: $lg_note"; fi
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
    echo "no-overwrite: $nowow_status ($NOWOW_PRE_N files pre, $NOWOW_POST_N post; delta: nowow-delta.txt) — covers ALL recorded artifacts/ evidence EXCEPT artifacts/m4 (live M4 evidence dir); artifacts/m3 FROZEN (joined the artifacts/m2/RUNTIME2 set, D6)"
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