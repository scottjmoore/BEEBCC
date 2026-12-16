#!/bin/sh
# gen-launcher.sh — BeebCC M2 launcher generator (LAUNCH dispatch, P1 item 1).
#
# Reads targets/model-b/manifest.txt (KEY = VALUE lines, '#' comments — the
# machine-parseable target-contract layer, manifest header) + the built
# payload image's length, and emits into --outdir:
#   - launcher_baked.h  — the baked constants (the launcher's contract
#     inputs: load/exec base, payload length, manifest exclusion intervals,
#     ceiling, mode, capacity, payload name);
#   - launcher-tramp.S  — the transfer trampoline (JMP to the baked exec
#     base) + the B-Em debug sync markers (lnch_refused_dump /
#     lnch_done_dump — no-op call targets; the runner breaks on their
#     addresses; see launcher.c header).
#
# Decision 3 (resolved): payload length = manifest-baked constant + the
# disc-directory cross-check. The cross-check RUNS AT RUNTIME via the
# MEASURED OSFILE op-5 catalogue route (C5E a=01 + length at blk+10..+11;
# C5M a=00 missing plain) — see launcher.c's decision header for why the
# *INFO observability probe is skipped (op-5 returns data in the control
# block, not via the output stream).
#
# usage: gen-launcher.sh --manifest PATH (--payload-img PATH | --payload-len N)
#                        --name DFSNAME --outdir DIR [--case LABEL]
#   DFSNAME: <= 7 chars, [A-Z0-9] (the DFS name constraint; the CR
#            terminator is added by the generator).
# exits: 0 = emitted; 2 = usage/manifest error; 3 = name error.
# stdout: one "GEN OK ..." summary line + WARN lines (the runner records
# them verbatim in the summary).
set -u
LC_ALL=C
export LC_ALL

die() { printf '%s\n' "$@" >&2; exit 2; }

MANIFEST=""
PAYLOAD_IMG=""
PAYLOAD_LEN=""
NAME=""
OUTDIR=""
CASE="case"

while [ $# -gt 0 ]; do
    case "$1" in
        --manifest)    MANIFEST=${2-};    shift 2 ;;
        --payload-img) PAYLOAD_IMG=${2-}; shift 2 ;;
        --payload-len) PAYLOAD_LEN=${2-}; shift 2 ;;
        --name)        NAME=${2-};        shift 2 ;;
        --outdir)      OUTDIR=${2-};      shift 2 ;;
        --case)        CASE=${2-};        shift 2 ;;
        *) die "gen-launcher: unknown argument: $1" ;;
    esac
done

[ -n "$MANIFEST" ] && [ -f "$MANIFEST" ] || die "gen-launcher: --manifest required (existing file)"
[ -n "$NAME" ] || die "gen-launcher: --name required"
[ -n "$OUTDIR" ] || die "gen-launcher: --outdir required"
if [ -z "$PAYLOAD_IMG" ] && [ -z "$PAYLOAD_LEN" ]; then
    die "gen-launcher: --payload-img or --payload-len required"
fi
if [ -n "$PAYLOAD_IMG" ] && [ -n "$PAYLOAD_LEN" ]; then
    die "gen-launcher: --payload-img and --payload-len are exclusive"
fi

# ---- DFS name validation (<=7 chars, [A-Z0-9] only) -----------------------
case "$NAME" in
    ''|*[!A-Z0-9]*) die "gen-launcher: name '$NAME' — DFS names are <=7 chars [A-Z0-9] (uppercase)" ;;
esac
[ "${#NAME}" -le 7 ] || die "gen-launcher: name '$NAME' exceeds 7 characters"

# ---- payload length -------------------------------------------------------
if [ -n "$PAYLOAD_IMG" ]; then
    [ -f "$PAYLOAD_IMG" ] || die "gen-launcher: payload image not found: $PAYLOAD_IMG"
    PAYLOAD_LEN=$(stat -c %s "$PAYLOAD_IMG")
    SRC="$PAYLOAD_IMG"
else
    SRC="(explicit --payload-len)"
fi
# shell arithmetic accepts 0x-prefixed hex; reject empty/garbage.
case "$PAYLOAD_LEN" in
    ''|*[!0-9a-fA-FxX]*) die "gen-launcher: bad payload length: $PAYLOAD_LEN" ;;
esac
PAYLOAD_DEC=$((PAYLOAD_LEN))
[ "$PAYLOAD_DEC" -ge 1 ] || die "gen-launcher: payload length must be >= 1"
[ "$PAYLOAD_DEC" -le 65535 ] || die "gen-launcher: payload length $PAYLOAD_DEC exceeds 16 bits (DFS catalogue length field)"

# ---- manifest parse (KEY = VALUE; '#' comments whole-line or trailing) -----
mval() {   # mval KEY -> value (empty if absent)
    awk -v key="$1" '
        { sub(/#.*$/, "") }
        {
            eq = index($0, "=")
            if (eq == 0) next
            k = substr($0, 1, eq - 1)
            v = substr($0, eq + 1)
            gsub(/^[ \t]+|[ \t]+$/, "", k)
            gsub(/^[ \t]+|[ \t]+$/, "", v)
            if (k == key) { print v; exit }
        }
    ' "$MANIFEST"
}

LOAD_BASE=$(mval load.base)
EXEC_BASE=$(mval exec.base)
CAPACITY=$(mval capacity)
CEILING=$(mval display.ceiling)
MODE=$(mval display.mode)
EXCL_LO=$(mval memory.excl.low)
EXCL_HI=$(mval memory.excl.high)

for kv in "load.base=$LOAD_BASE" "exec.base=$EXEC_BASE" "capacity=$CAPACITY" \
          "display.ceiling=$CEILING" "display.mode=$MODE" \
          "memory.excl.low=$EXCL_LO" "memory.excl.high=$EXCL_HI"; do
    val=${kv#*=}
    key=${kv%%=*}
    [ -n "$val" ] || die "gen-launcher: manifest key '$key' missing/unparsable"
done

# range split (0xVVVV-0xVVVV)
EXCL_LO_START=${EXCL_LO%%-*}
EXCL_LO_END=${EXCL_LO##*-}
EXCL_HI_START=${EXCL_HI%%-*}
EXCL_HI_END=${EXCL_HI##*-}
for r in "$EXCL_LO_START" "$EXCL_LO_END" "$EXCL_HI_START" "$EXCL_HI_END"; do
    case "$r" in 0x*) ;; *) die "gen-launcher: bad exclusion range in manifest: $r" ;; esac
done

# ---- manifest consistency (cheap asserts — M1-style, generator-local) ------
[ $((CEILING)) -gt $((LOAD_BASE)) ] || die "gen-launcher: display.ceiling $CEILING not above load.base $LOAD_BASE"
if [ $((CEILING - LOAD_BASE)) -ne $((CAPACITY)) ]; then
    die "gen-launcher: manifest inconsistent: ceiling-load.base=$((CEILING - LOAD_BASE)) != capacity=$CAPACITY"
fi
[ $((LOAD_BASE)) -gt $((EXCL_LO_END)) ] || die "gen-launcher: manifest inconsistent: load.base $LOAD_BASE not above memory.excl.low end $EXCL_LO_END"
[ $((LOAD_BASE + PAYLOAD_DEC)) -le $((CEILING)) ] || \
    printf 'WARN: payload length 0x%04X makes the interval [&%04X, &%04X) exceed display.ceiling &%04X — runtime refusal expected (refusal-case builds are legitimate)\n' \
        "$PAYLOAD_DEC" "$LOAD_BASE" "$((LOAD_BASE + PAYLOAD_DEC))" "$CEILING"

mkdir -p "$OUTDIR" || die "gen-launcher: cannot create outdir $OUTDIR"

# ---- emit launcher_baked.h --------------------------------------------------
HDR="$OUTDIR/launcher_baked.h"
{
    printf '/* Generated by tools/launcher/gen-launcher.sh — DO NOT EDIT.\n'
    printf ' * case: %s\n' "$CASE"
    printf ' * manifest: %s\n' "$MANIFEST"
    printf ' * payload source: %s (length %u = 0x%04X)\n' "$SRC" "$PAYLOAD_DEC" "$PAYLOAD_DEC"
    printf ' * generated: %s\n' "$(date -u +%FT%TZ)"
    printf ' */\n'
    printf '#define BAKE_PAYLOAD_NAME     "%s\\r"\n' "$NAME"
    printf '#define BAKE_PAYLOAD_NAME_TXT "%s"\n' "$NAME"
    printf '#define BAKE_LOAD_BASE        %s\n' "$LOAD_BASE"
    printf '#define BAKE_EXEC_BASE        %s\n' "$EXEC_BASE"
    printf '#define BAKE_PAYLOAD_LEN      %du\n' "$PAYLOAD_DEC"
    printf '#define BAKE_EXCL_LO_START    %s\n' "$EXCL_LO_START"
    printf '#define BAKE_EXCL_LO_END      %s\n' "$EXCL_LO_END"
    printf '#define BAKE_EXCL_HI_START    %s\n' "$EXCL_HI_START"
    printf '#define BAKE_EXCL_HI_END      %s\n' "$EXCL_HI_END"
    printf '#define BAKE_CEILING          %s\n' "$CEILING"
    printf '#define BAKE_MODE             %s\n' "$MODE"
    printf '#define BAKE_CAPACITY         %s\n' "$CAPACITY"
} > "$HDR" || die "gen-launcher: cannot write $HDR"

# ---- emit launcher-tramp.S --------------------------------------------------
TRAMP="$OUTDIR/launcher-tramp.S"
EXEC_HEX=$(printf '0x%04X' "$EXEC_BASE")
{
    printf '; Generated by tools/launcher/gen-launcher.sh — DO NOT EDIT.\n'
    printf '; case: %s — exec base %s\n' "$CASE" "$EXEC_BASE"
    printf '; Transfer trampoline (launcher.c decision header: JSR-via-trampoline\n'
    printf '; model): launch_tramp is JSR'"'"'d from the launcher'"'"'s main and tail-jumps\n'
    printf '; (JMP) to the payload exec base; the payload'"'"'s exit (crt0 __exit_return\n'
    printf '; RTS) returns to the launcher, which returns to the MOS through the\n'
    printf '; EXISTING crt0 exit. NMOS-clean (absolute JMP = $4C).\n'
    printf '.section .text.launch_tramp, "ax", @progbits\n'
    printf '.globl launch_tramp\n'
    printf 'launch_tramp:\n'
    printf '\tjmp %s\n' "$EXEC_HEX"
    printf '\n'
    printf '; B-Em debug sync markers (no-op call targets; the runner breaks on the\n'
    printf '; label addresses — see launcher.c header):\n'
    printf '.globl lnch_refused_dump\n'
    printf 'lnch_refused_dump:\n'
    printf '\trts\n'
    printf '.globl lnch_done_dump\n'
    printf 'lnch_done_dump:\n'
    printf '\trts\n'
} > "$TRAMP" || die "gen-launcher: cannot write $TRAMP"

printf 'GEN OK case=%s name=%s load_base=%s exec_base=%s payload_len=%u (0x%04X) capacity=%s ceiling=%s mode=%s\n' \
    "$CASE" "$NAME" "$LOAD_BASE" "$EXEC_BASE" "$PAYLOAD_DEC" "$PAYLOAD_DEC" "$CAPACITY" "$CEILING" "$MODE"
exit 0