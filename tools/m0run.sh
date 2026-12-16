#!/bin/sh
# BeebCC M0/M1 run recorder — PLAN.md §9 run discipline.
#
# Every run records: the complete reproduction command, working directory,
# relevant environment, start/end times, wall time, timeout limit, exit
# status, and the full stdout/stderr captures. Timeout/crash/missing output
# are reported honestly in meta.txt; a recorded run is never a pass unless
# the verifier says so.
#
# Usage:
#   m0run.sh RUNDIR TIMEOUT_SECS CWD -- COMMAND [ARGS...]
#
# Environment:
#   M0RUN_EXPECTED  optional expected-result text; recorded verbatim in
#                   meta.txt (§9 "expected result" field).
#
# RUNDIR is created (artifacts/m0/emulator/<run-id> convention). Exit status
# of this script is the exit status of the recorded command (124 = timeout
# kill, per GNU timeout).
set -u

RUNDIR=$1
TIMEOUT=$2
CWD=$3
shift 3
if [ "${1-}" = "--" ]; then shift; fi
if [ $# -eq 0 ]; then
    echo "usage: m0run.sh RUNDIR TIMEOUT_SECS CWD -- COMMAND [ARGS...]" >&2
    exit 2
fi

mkdir -p "$RUNDIR"

# Shell-single-quote helper: every ' in the argument becomes '\' so the
# recorded command round-trips through a shell (implementer Q6 fix —
# `echo "# command: $*"` dropped the quoting structure of piped commands).
# Arguments are recorded WRAPPED in single quotes: 'arg' with internal
# ' rendered as '\''.
shquote() {
    printf "%s" "$1" | sed "s/'/'\\\\''/g"
}

CMD=""
for a in "$@"; do
    CMD="$CMD '$(shquote "$a")'"
done

{
    echo "# run: $(basename "$RUNDIR")"
    echo "# date_start_utc: $(date -u +%FT%TZ)"
    echo "# cwd: '$(shquote "$CWD")'"
    echo "# timeout_s: $TIMEOUT"
    REV=$(git -C "$(dirname "$0")/.." rev-parse HEAD 2>/dev/null || echo unknown)
    echo "# source_rev: $REV"
    NP=$(git -C "$(dirname "$0")/.." status --porcelain 2>/dev/null | wc -l | tr -d ' ')
    if [ "$NP" = "0" ]; then
        echo "# tree: clean"
    else
        echo "# tree: dirty ($NP uncommitted paths at run time)"
    fi
    if [ -n "${M0RUN_EXPECTED-}" ]; then
        echo "# expected: $(shquote "$M0RUN_EXPECTED")"
    fi
    echo "# command:$CMD"
    echo "# env:"
    env | grep -E '^(SDL_VIDEODRIVER|SDL_AUDIODRIVER|DISPLAY|TERM|LANG)=' | sed 's/^/#   /'
    echo "# host: $(uname -srm)"
} > "$RUNDIR/meta.txt"

T0=$(date +%s%N)
( cd "$CWD" && timeout "$TIMEOUT" "$@" ) > "$RUNDIR/stdout.txt" 2> "$RUNDIR/stderr.txt"
rc=$?
T1=$(date +%s%N)

{
    echo "# exit_status: $rc"
    if [ "$rc" -eq 124 ]; then
        echo "# verdict_note: TIMEOUT — run FAILED (PLAN §9)"
    fi
    echo "# wall_ms: $(( (T1 - T0) / 1000000 ))"
    echo "# stdout_bytes: $(stat -c %s "$RUNDIR/stdout.txt" 2>/dev/null || echo missing)"
    echo "# stderr_bytes: $(stat -c %s "$RUNDIR/stderr.txt" 2>/dev/null || echo missing)"
    echo "# date_end_utc: $(date -u +%FT%TZ)"
} >> "$RUNDIR/meta.txt"

exit "$rc"