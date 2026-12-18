#!/bin/sh
# bench/matrix.sh — M6-4b optimisation-matrix loop (docs/m6-plan.md D8; PLAN §10).
#
# For each variant x workload: invoke bench/run-bench.sh with the BUILD_FLAGS
# override knob (BEEBCC_BENCH_BUILD_FLAGS) and capture window cycles, checksum
# verdict, loaded bytes and runner rc into a TSV.
#
# Protocol choices (recorded per D3/D5):
#   REPEATS=1 — the noise floor is 0 (M6-1b, MEASURED spread 0 at REPEATS=3
#               across m6-2/m6-3a/m6-3b/m6-4a); single runs suffice for matrix
#               comparison. The -O2 column REUSES the existing REPEATS=3
#               baselines (identical build — the knob does not change them).
#   NO_BEM=1  — B-Em headless surfaces UNAVAILABLE (M6-2/M6-3 record: runner
#               rc=3 partial, never a pass); the matrix is beebjit-only.
#   CYCLES_HI — per-workload bisection upper budget: default 4,000,000;
#               mosout 20,000,000 (M6-4a established); div-hw 24,000,000
#               (window ~20.0M + boot ~1.9M; D9 scaled variant); mandel7
#               50,000,000 (M6-7; window ~41.3-42.5M measured). run-bench.sh
#               ALSO honours a meta WB_CYCLES_HI field per workload (env wins).
#   Interrupt policy / emulator settings: inherited from run-bench.sh (D1 trio
#   under setarch -R; D3 fields in each cell's meta.txt).
#
# run-bench.sh rc: 0 = pass | 1 = fail (REJECT: build/fit/checksum failure) |
#                  3 = partial (PARTIAL rows only — expected on every cell:
#                  gate rc=139 D1 discrepancy + B-Em skip).
#
# Usage: sh bench/matrix.sh EVDIR label=flags [label=flags ...] -- workload ...
#   Example trio:  sh bench/matrix.sh /tmp/.../m6-4b-trio \
#                      O0=-O0 Os=-Os -- sieve crc16 mul div mandel copy0 fill0 sort sprite mosout
#   Example ext:   sh bench/matrix.sh /tmp/.../m6-4b-ext \
#                      Oz=-Oz O3=-O3 O2-nolto="-O2 -fno-lto" Os-nolto="-Os -fno-lto" \
#                      -- sieve crc16 mul div mandel copy0 fill0 sort sprite mosout
# Output: $EVDIR/matrix.tsv (TSV) + one console line per cell.
set -u
LC_ALL=C
export LC_ALL

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd) || exit 1

[ $# -ge 2 ] || { printf 'usage: %s EVDIR label=flags... -- workload...\n' "$0" >&2; exit 2; }
EV=$1; shift

VARIANTS=""
WORKLOADS=""
seen_wl=0
for a in "$@"; do
    if [ "$a" = "--" ]; then seen_wl=1; continue; fi
    if [ "$seen_wl" = "1" ]; then
        WORKLOADS="$WORKLOADS $a"
    else
        # NEWLINE-separated (M6-4c fix): a variant's flags may carry multiple
        # tokens ("O2-nolto=-O2 -fno-lto"); space-joining + re-splitting would
        # tear the flags apart (M6-4c pass-1 incident: O2-nolto ran plain -O2,
        # Os-nolto never ran). Iteration below uses IFS=newline.
        VARIANTS="$VARIANTS
$a"
    fi
done
[ -n "$VARIANTS" ] || { printf 'matrix: no variants given\n' >&2; exit 2; }
[ -n "$WORKLOADS" ] || { printf 'matrix: no workloads given\n' >&2; exit 2; }

mkdir -p "$EV" || { printf 'matrix: cannot create %s\n' "$EV" >&2; exit 1; }
TSV="$EV/matrix.tsv"

hi_for() {   # per-workload bisection upper budget (cycles)
    # BEEBCC_MATRIX_HI_OVERRIDE (optional): global override for every cell in
    # this invocation — used to re-run slow -O0 cells whose markers fall
    # beyond the default budget (recorded per-cell in the report).
    if [ -n "${BEEBCC_MATRIX_HI_OVERRIDE:-}" ]; then
        printf '%s' "$BEEBCC_MATRIX_HI_OVERRIDE"
        return
    fi
    case "$1" in
        mosout) printf '20000000' ;;   # M6-4a established (window 16.4M + boot)
        div-hw) printf '24000000' ;;   # D9 scaled: window ~20.0M + boot ~1.9M
        mandel7) printf '50000000' ;;  # M6-7: MODE 4 30x30 progressive renderer,
                                      # window MEASURED ~41.3-42.5M cycles (DONE
                                      # present 42.5M / absent 41.25M); 50M headroom.
                                      # (The old "TIME ~23.9 s" anchor is wall-ish —
                                      # -fast drops cycle-accurate VIAs; superseded.)
        *)      printf '4000000' ;;    # M6-1 default (covers every trio/ext workload)
    esac
}

M6_IFS=$IFS
IFS='
'
for vspec in $VARIANTS; do
    # The outer word list was expanded ONCE at loop start (POSIX: `for`
    # operands expand once), so resetting IFS inside the body is safe — the
    # inner workload loop below needs DEFAULT splitting (M6-4c fix: the
    # newline IFS must not leak into `for wl in $WORKLOADS`).
    IFS=$M6_IFS
    label=${vspec%%=*}
    flags=${vspec#*=}
    [ "$label" != "$vspec" ] || { printf 'matrix: variant %s missing =flags\n' "$vspec" >&2; exit 2; }
    vdir="$EV/$label"
    mkdir -p "$vdir"
    for wl in $WORKLOADS; do
        printf '== %s x %s (flags: %s) ==\n' "$label" "$wl" "$flags"
        BEEBCC_BENCH_BUILD_FLAGS="$flags" \
        BEEBCC_BENCH_REPEATS=1 \
        BEEBCC_BENCH_NO_BEM=1 \
        BEEBCC_BENCH_EV="$vdir" \
        BEEBCC_BENCH_CYCLES_HI="$(hi_for "$wl")" \
            sh "$ROOT/bench/run-bench.sh" "$wl" > "$vdir/$wl.log" 2>&1
        rc=$?
        # newest evidence dir for this cell (fresh_rid naming m6-<wl>-N)
        evd=$(ls -d "$vdir"/m6-"$wl"-* 2>/dev/null | tail -1)
        win="n/a"; ck="n/a"; loaded="n/a"
        if [ -n "$evd" ] && [ -f "$evd/report.txt" ]; then
            # report.txt lines carry MULTIPLE key=value tokens — grep -o the
            # exact token, never cut on '=' across the whole line.
            win=$(grep -o 'window_min=[0-9]*' "$evd/report.txt" | head -1 | cut -d= -f2)
            ck=$(grep -o 'checksum_ok=[0-9/]*' "$evd/report.txt" | head -1 | cut -d= -f2)
            loaded=$(grep -o 'loaded_bytes=[0-9]*' "$evd/report.txt" | head -1 | cut -d= -f2)
        fi
        printf '%s\t%s\trc=%s\twindow=%s\tck=%s\tloaded=%s\t%s\n' \
            "$label" "$wl" "$rc" "${win:-n/a}" "${ck:-n/a}" "${loaded:-n/a}" "${evd:-none}" >> "$TSV"
        printf '   rc=%s window=%s ck=%s loaded=%s\n' "$rc" "${win:-n/a}" "${ck:-n/a}" "${loaded:-n/a}"
        # rc=1 = REJECT path (build failed / checksum mismatch / marker absent):
        # keep the evidence, never mask (PLAN §9 / §10 reject rule).
    done
done
IFS=$M6_IFS
printf 'matrix done: %s\n' "$TSV"