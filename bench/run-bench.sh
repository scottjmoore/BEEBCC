#!/bin/sh
# bench/run-bench.sh — BeebCC bench runner skeleton (M6-1 foundation).
# Contract: PLAN.md §10; docs/m6-plan.md D1/D3/D5; bench/README.md protocol.
#
# Usage:  sh bench/run-bench.sh [workload ...]      (default: all under bench/workloads/)
# Knobs:  BEEBCC_BENCH_REPEATS   (default 5; D5 asks 5-10)
#         BEEBCC_BENCH_EV        evidence root (default /tmp/opencode/beebcc-check/m6-bench-ev)
#         BEEBCC_BENCH_TIMEOUT   per-run timeout seconds (default 120)
#         BEEBCC_BENCH_CYCLES_HI bisection upper budget (default 4000000;
#                                    precedence: explicit knob > meta
#                                    WB_CYCLES_HI (per-workload, M6-7) > default)
#         BEEBCC_BEEBJIT         beebjit dir (default build/upstream/beebjit)
#         BEEBCC_BEM_ROOT / BEEBCC_BEM_HOME  B-Em secondary adapter (launcher conventions)
#         BEEBCC_BENCH_NO_BEM    1 = skip the B-Em adapter entirely (recorded UNAVAILABLE-skipped)
#         BEEBCC_BENCH_BUILD_FLAGS  M6-4b (D8): replaces the meta WB_OPT token
#                                    with the given optimisation flags (multi-token
#                                    allowed, e.g. "-Oz" or "-O2 -fno-lto"). Default
#                                    (unset) = meta WB_OPT — the meta default stays.
#
# Exit codes: 0 = pass | 1 = fail | 3 = partial (PARTIAL/UNAVAILABLE rows, nothing failed)
# §9 discipline: timeout/crash/missing output = FAILED; skipped != pass;
# unavailable != pass. No silent substitution anywhere.
set -u
LC_ALL=C
export LC_ALL

ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd) || exit 1
BJJ="${BEEBCC_BEEBJIT:-$ROOT/build/upstream/beebjit}"
DRIVER="$ROOT/driver/beebcc.py"
MKSSD="$ROOT/tools/mkssd.py"
TC="$ROOT/build/toolchain/llvm-mos"
EV_ROOT="${BEEBCC_BENCH_EV:-/tmp/opencode/beebcc-check/m6-bench-ev}"
REPEATS="${BEEBCC_BENCH_REPEATS:-5}"
TMO="${BEEBCC_BENCH_TIMEOUT:-120}"
# Empty = knob unset (M6-7): lets a workload's meta WB_CYCLES_HI take effect
# without an explicit env var; the 4,000,000 default applies last.
CYCLES_HI="${BEEBCC_BENCH_CYCLES_HI:-}"
BEM_ROOT="${BEEBCC_BEM_ROOT:-}"  # user-supplied; empty => UNAVAILABLE
# Absolute-path normalization (2026-12-20 audit A1 — the m0run cd-then-reference
# class: "(cd "$BEM_ROOT" && "$BEM_ROOT/b-em")" double-relativizes a relative knob).
if [ -n "$BEM_ROOT" ]; then BEM_ROOT=$(cd "$BEM_ROOT" 2>/dev/null && pwd || printf '%s' "$BEM_ROOT"); fi
BEMHOME="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
NO_BEM="${BEEBCC_BENCH_NO_BEM:-0}"
# M6-4b (D8): optimisation-matrix override knob. Unset = meta WB_OPT (default
# unchanged); set = replaces WB_OPT for the driver invocation (word-splitting
# intentional — the flags may be multiple tokens, e.g. "-O2 -fno-lto").
BUILD_FLAGS="${BEEBCC_BENCH_BUILD_FLAGS:-}"

# beebjit fast trio (D1; tests/m2/run-m2-stack.sh:42-52): -fast alone drops
# accurate mode (wall-clocked VIAs); cycles-per-run=4000 keeps RS423 ticks.
BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"

fail=0
partial=0
note() { printf '%s\n' "$*"; }
badl() { note "FAIL: $*"; fail=1; }
part() { note "PARTIAL: $*"; partial=1; }
unav() { note "UNAVAILABLE: $*"; partial=1; }

# ---- setarch check (D1): ASLR bypass is the harness standard ---------------
ARCH=$(uname -m)
if command -v setarch >/dev/null 2>&1; then
    SETARCH_OK=1
else
    SETARCH_OK=0
fi

# Fresh run-id under EV_ROOT (never overwrites evidence; M2 convention).
fresh_rid() {
    rid=$1; n=1
    while [ -e "$EV_ROOT/${rid}-$n" ]; do n=$((n + 1)); done
    rid="$rid-$n"
    mkdir -p "$EV_ROOT/$rid" || { note "FAIL: cannot create $EV_ROOT/$rid"; fail=1; exit 1; }
    printf '%s' "$rid"
}

# beebjit run: cwd = beebjit dir (ROMs are cwd-relative). Records rc/wall.
# BEEB_BJJ_RC / BEEB_WALL_MS / BEEB_SETARCH_MODE set for the caller.
run_bjj() {   # run_bjj OUTDIR BUDGET EXTRA_FLAGS
    outd=$1; bud=$2; extra=$3
    mkdir -p "$outd" 2>/dev/null
    T0=$(date +%s%N)
    if [ "$SETARCH_OK" = "1" ]; then
        ( cd "$BJJ" && timeout "$TMO" setarch "$ARCH" -R ./beebjit $BJJFAST \
            -no-log-stdout $extra -headless -terminal -autoboot -disc0 "$DISC" -cycles "$bud" \
          ) > "$outd/stdout.txt" 2> "$outd/stderr.txt" < /dev/null
        rc=$?
        BEEB_SETARCH_MODE="-R (ASLR bypass)"
    else
        ( cd "$BJJ" && timeout "$TMO" ./beebjit $BJJFAST \
            -no-log-stdout $extra -headless -terminal -autoboot -disc0 "$DISC" -cycles "$bud" \
          ) > "$outd/stdout.txt" 2> "$outd/stderr.txt" < /dev/null
        rc=$?
        BEEB_SETARCH_MODE="fallback (setarch missing — recorded, not substituted silently)"
    fi
    # M6-1b FIX: capture $? INSIDE each branch — after if/fi the assignment
    # BEEB_SETARCH_MODE=... resets $? to 0, masking the subshell rc (MEASURED:
    # gate segfault rc=139 read as rc=0 -> misclassified FAIL, gate retried).
    BEEB_BJJ_RC=$rc
    T1=$(date +%s%N)
    BEEB_WALL_MS=$(( (T1 - T0) / 1000000 ))
}

# marker_present RID_DIR MARKER BUDGET -> rc 0 iff marker in captured stdout
marker_present() {
    # M6-4a: WB_BJJ_EXTRA threaded through (e.g. -master for srcopy);
    # inherited by the bisect_marker command-substitution subshell.
    run_bjj "$1/runs/b$3" "$3" "${WB_BJJ_EXTRA:-}"
    grep -q "$2" "$1/runs/b$3/stdout.txt" 2>/dev/null
}

# bisect_marker EVDIR MARKER [BUDGET] -> echoes exact emission cycle (±1) or "" on fail
# Measured machine cycles via the -cycles budget surface (README §4).
# BUDGET defaults to WB_HI (the per-workload effective budget set by
# run_workload: env knob > meta WB_CYCLES_HI > 4,000,000 default; M6-7).
bisect_marker() {
    evd=$1; mark=$2; bud=${3:-$WB_HI}
    if ! marker_present "$evd" "$mark" "$bud"; then
        note "   bisection: marker '$mark' absent at budget $bud (rc=$BEEB_BJJ_RC) — raise budget (BEEBCC_BENCH_CYCLES_HI knob or meta WB_CYCLES_HI) or FAIL"
        printf ''
        return 1
    fi
    lo=0; hi=$bud
    crash_seen=0   # 2026-12-20 audit F3: a probe rc!=0 is a crash/timeout,
                   # NOT merely budget exhaustion — recorded, not silent.
    while [ $((hi - lo)) -gt 1 ]; do
        mid=$(( (lo + hi) / 2 ))
        if marker_present "$evd" "$mark" "$mid"; then hi=$mid; else lo=$mid; fi
        [ "${BEEB_BJJ_RC:-0}" -ne 0 ] && crash_seen=1
    done
    [ "$crash_seen" -eq 1 ] && note "   bisection: a probe run exited rc!=0 (crash/timeout — distinguished from budget exhaustion, §9)"
    printf '%s' "$hi"
}

# ---- one workload ----------------------------------------------------------
run_workload() {   # run_workload WDIR
    wname=$(basename "$1")
    # shellcheck source=/dev/null
    # M6-2: workload generalisation — WB_DEFS carries extra -D params (empty-safe
    # under set -u); WB_CK_PREFIX generalises the checksum token (probe default).
    # UNSET before sourcing: run_workload vars are global in POSIX sh — a prior
    # workload's WB_DEFS must never leak into the next one.
    # M6-4a additions (platform group): WB_MARK_SETUP (3rd marker — setup
    # overhead measured OUTSIDE the window, D3), WB_BJJ_EXTRA (extra beebjit
    # flags, e.g. -master for master128/sideways), WB_EXTRA_SRC (extra C
    # sources, workload-relative, e.g. lib/src/bbc-sideways.c), WB_DISC_NAME/
    # WB_DISC_DATA (extra DFS data file on the workload disc, workload-relative
    # path; LOAD/EXEC = 0,0 — guest OSFILE +2 field specifies the target).
    # M6-7 addition: WB_CYCLES_HI (per-workload bisection budget — slow
    # workloads declare it in meta so the default all-workload sweep does not
    # need a global env override; precedence: env knob > meta > 4,000,000).
    unset WB_DEFS WB_CK_PREFIX WB_MARK_SETUP WB_BJJ_EXTRA WB_EXTRA_SRC \
          WB_DISC_NAME WB_DISC_DATA WB_CYCLES_HI
    . "$1/meta" || { badl "$wname: meta unreadable"; return; }
    # M6-E00: DFS spec load/exec base flows from the workload target's
    # manifest (model-b &1900; master128 &E00 — owner directive 2026-12-18),
    # never hard-coded: the driver links the .bin at the manifest base.
    WB_LOAD=$(sed -n 's/^load\.base *= *\(0x[0-9a-fA-F]*\).*/\1/p' \
        "$ROOT/targets/$WB_TARGET/manifest.txt" | head -1)
    [ -n "$WB_LOAD" ] || { badl "$wname: no load.base in targets/$WB_TARGET/manifest.txt"; return; }
    WB_DEFS="${WB_DEFS:-}"
    WB_MARK_SETUP="${WB_MARK_SETUP:-}"
    WB_BJJ_EXTRA="${WB_BJJ_EXTRA:-}"
    WB_EXTRA_SRC="${WB_EXTRA_SRC:-}"
    WB_DISC_NAME="${WB_DISC_NAME:-}"
    WB_DISC_DATA="${WB_DISC_DATA:-}"
    # M6-7: effective bisection budget for THIS workload — explicit env knob
    # (BEEBCC_BENCH_CYCLES_HI; matrix.sh sets it per cell) > meta WB_CYCLES_HI
    # (per-workload declaration) > 4,000,000 default (M6-1). Scoped here, not
    # global: the next workload's meta/default applies again.
    WB_HI="${CYCLES_HI:-${WB_CYCLES_HI:-4000000}}"
    ckp="${WB_CK_PREFIX:-PROBE-CK}"
    # M6-4b: effective optimisation flags — BUILD_FLAGS override replaces the
    # meta WB_OPT token; the meta default stays when the knob is unset.
    if [ -n "$BUILD_FLAGS" ]; then opt_used="$BUILD_FLAGS"; else opt_used="$WB_OPT"; fi
    note "== workload: $wname (target=$WB_TARGET mode=$WB_MODE opt=$opt_used iter=$WB_ITER) =="

    rid=$(fresh_rid "m6-$wname")
    evd="$EV_ROOT/$rid"
    {
        echo "# workload: $wname"
        echo "# date_start_utc: $(date -u +%FT%TZ)"
        echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
        echo "# beebjit: $BJJ ($("$BJJ/beebjit" -version 2>/dev/null || echo no-version))"
        # 2026-12-20 audit D1: hash the ROM the workload ACTUALLY runs — model-b
        # boots os12+DFS-0.9 (beebjit defaults), not mos3.20 (the old line
        # mislabelled every run's MOS evidence).
        case "$WB_TARGET" in
            model-b)
                echo "# os12.rom sha256 (MOS 1.20 — beebjit model-b default): $(sha256sum "$BJJ/roms/os12.rom" 2>/dev/null | cut -d' ' -f1)"
                echo "# DFS-0.9.rom sha256: $(sha256sum "$BJJ/roms/DFS-0.9.rom" 2>/dev/null | cut -d' ' -f1)" ;;
            *)
                echo "# mos.rom sha256 (MOS 3.20): $(sha256sum "$BJJ/roms/mos3.20/mos.rom" 2>/dev/null | cut -d' ' -f1)" ;;
        esac
        echo "# compiler: $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
        echo "# setarch: $SETARCH_OK (1=available)"
        echo "# repeats: $REPEATS  timeout_s: $TMO  cycles_hi: $WB_HI (env knob=${CYCLES_HI:-unset} meta WB_CYCLES_HI=${WB_CYCLES_HI:-unset})"
        echo "# build_flags: $opt_used (meta WB_OPT=$WB_OPT; override=${BUILD_FLAGS:-none})"
        echo "# interrupt policy: as MOS leaves them (no bench-generated interrupts; bench/README.md §2.5)"
        echo "# bjj_extra: ${WB_BJJ_EXTRA:-none} | setup_marker: ${WB_MARK_SETUP:-none} | extra_src: ${WB_EXTRA_SRC:-none} | disc_data: ${WB_DISC_NAME:-} ${WB_DISC_DATA:-none}"
    } > "$evd/meta.txt"

    # ---- build (driver; .bin raw image) + DFS package (mkssd !BOOT) ---------
    mkdir -p "$evd/b"
    # M6-4a: optional extra source (workload-relative; driver adds -I
    # lib/include itself — M5-2 build precedent: sd-bound.c + bbc-sideways.c).
    extra_src=""
    if [ -n "$WB_EXTRA_SRC" ]; then extra_src="$1/$WB_EXTRA_SRC"; fi
    # shellcheck source=/dev/null
    # M6-4b: $opt_used UNQUOTED on purpose — the override may carry multiple
    # tokens ("-O2 -fno-lto"); word-splitting is the intended mechanism.
    if ! python3 "$DRIVER" -mtarget="$WB_TARGET" -mmode="$WB_MODE" $opt_used \
            -DWB_ITER="$WB_ITER" $WB_DEFS "$1/$WB_SRC" $extra_src -o "$evd/b/$wname.bin" \
            > "$evd/b/build.log" 2>&1; then
        badl "$wname: build failed"; sed 's/^/   /' "$evd/b/build.log" | head -5
        return
    fi
    pass_note="$evd/b/memory-report.json"
    boot=$(printf '*FX2,1\r*FX3,5\r*RUN %s\r' "$WB_NAME")   # RS423 bootstrap (M5-5 pattern)
    # M6-2 FIX (MEASURED): mkssd caps the disc title at 12 chars — "BEEBCC MANDEL"
    # is 13 -> "title exceeds 12 characters" -> packaging FAILED. Fallback: bare
    # workload name (all <= 7 chars, DFS catalog convention). The title is catalog
    # metadata only — never loaded into guest RAM, ZERO cycle impact (program load
    # reads the program sectors only), so other workloads' evidence is unaffected.
    ttl="BEEBCC $wname"
    [ "${#ttl}" -gt 12 ] && ttl="$wname"
    # M6-4a: optional extra DFS data file (workload-relative fixture path;
    # catalog LOAD/EXEC 0,0 — guest OSFILE +2 specifies the load target,
    # osfile.c LD0 precedent). Name <=7 chars as-is (pad_name, no case fold).
    disc_extra=""
    if [ -n "$WB_DISC_DATA" ]; then
        # §9 pre-launch path validation: workload-referenced external fixture
        # must exist + be non-empty BEFORE it is packaged into the disc.
        if [ ! -s "$1/$WB_DISC_DATA" ]; then
            badl "$wname: WB_DISC_DATA fixture missing/empty ($1/$WB_DISC_DATA) — workload skipped (not a pass)"
            return
        fi
        disc_extra="${WB_DISC_NAME:-DATA}:-:-:$1/$WB_DISC_DATA"
    fi
    if ! python3 "$MKSSD" build -o "$evd/b/$wname.ssd" -t "$ttl" \
            --boot "$boot" "$WB_NAME:$WB_LOAD:$WB_LOAD:$evd/b/$wname.bin" $disc_extra \
            > "$evd/b/mkssd.log" 2>&1; then
        badl "$wname: mkssd package failed"; sed 's/^/   /' "$evd/b/mkssd.log" | head -5
        return
    fi
    DISC="$evd/b/$wname.ssd"
    # §9 pre-launch path validation: the packaged disc must be non-empty
    # before any emulator time is spent (build exit-0 alone is not enough).
    if [ ! -s "$DISC" ]; then
        badl "$wname: packaged disc missing/empty ($DISC) — workload skipped (not a pass)"
        return
    fi
    note "   build OK: bin=$(stat -c %s "$evd/b/$wname.bin")B ssd_sha256=$(sha256sum "$DISC" | cut -d' ' -f1 | cut -c1-16)"
    if [ -f "$pass_note" ]; then
        # M6-1b FIX: memory-report keys are NESTED (sizes/checks) — top-level
        # 'stack'/'heap'/'fit' filter printed {} (MEASURED). Extract properly.
        note "   memory-report: $(python3 -c "
import json
d = json.load(open('$pass_note'))
s = d.get('sizes', {})
st = s.get('reserved_stack', {})
h = s.get('heap', {})
hb = h.get('bytes') if isinstance(h, dict) else h
print('status=' + str(d.get('checks', {}).get('status'))
      + ' footprint=' + str(s.get('runtime_footprint_bytes')) + 'B'
      + ' stack_reserved=' + str(st.get('bytes')) + 'B'
      + ' heap=' + str(hb) + 'B')
" 2>/dev/null || echo "keys not parsed (raw JSON in evidence)")"
    fi

    # ---- measurement rounds (D5 noise floor) --------------------------------
    note "   measurement: $REPEATS rounds; markers '$WB_MARK_BEGIN' / '$WB_MARK_DONE'"
    r=1
    wb_lo=999999999; wb_hi=0; wd_lo=999999999; wd_hi=0; win_lo=999999999; win_hi=0
    ws_lo=999999999; ws_hi=0
    cks_ok=0; gated=0; gate_unav=0
    while [ "$r" -le "$REPEATS" ]; do
        # wall measured in the PARENT shell: bisect_marker runs in a command
        # substitution (subshell), so run_bjj's BEEB_WALL_MS never propagates
        # here (M6-1b MEASURED: set -u aborted the round loop on it).
        TR0=$(date +%s%N)
        cb=$(bisect_marker "$evd" "$WB_MARK_BEGIN") || { badl "$wname: begin-marker bisection failed (round $r)"; return; }
        cd_=$(bisect_marker "$evd" "$WB_MARK_DONE")  || { badl "$wname: done-marker bisection failed (round $r)"; return; }
        TR1=$(date +%s%N)
        round_wall=$(( (TR1 - TR0) / 1000000 ))
        win=$((cd_ - cb))
        note "   round $r: C(begin)=$cb C(done)=$cd_ window=$win bisect_wall_ms=$round_wall"
        [ "$cb" -lt "$wb_lo" ] && wb_lo=$cb
        [ "$cb" -gt "$wb_hi" ] && wb_hi=$cb
        [ "$cd_" -lt "$wd_lo" ] && wd_lo=$cd_
        [ "$cd_" -gt "$wd_hi" ] && wd_hi=$cd_
        [ "$win" -lt "$win_lo" ] && win_lo=$win
        [ "$win" -gt "$win_hi" ] && win_hi=$win

        # M6-4a: optional third marker — SETUP emitted at program entry;
        # setup overhead = C(BEGIN) - C(SETUP), measured OUTSIDE the
        # computation window (D3: startup/setup separate from compute).
        setup_cyc=""
        if [ -n "$WB_MARK_SETUP" ]; then
            cs=$(bisect_marker "$evd" "$WB_MARK_SETUP") || { badl "$wname: setup-marker bisection failed (round $r)"; return; }
            setup_cyc=$((cb - cs))
            note "   round $r: C(setup)=$cs setup_cyc=$setup_cyc"
            [ "$cs" -lt "$ws_lo" ] && ws_lo=$cs
            [ "$cs" -gt "$ws_hi" ] && ws_hi=$cs
        fi

        # checksum verdict on the final (largest-budget) run of this round
        run_bjj "$evd/runs/cks$r" "$WB_HI" "${WB_BJJ_EXTRA:-}"
        if grep -q "$ckp=$WB_CKS_EXPECT" "$evd/runs/cks$r/stdout.txt" 2>/dev/null; then
            cks_ok=$((cks_ok + 1))
        else
            badl "$wname: checksum mismatch round $r (want $ckp=$WB_CKS_EXPECT)"
            grep -o "$ckp=[0-9A-F]*" "$evd/runs/cks$r/stdout.txt" 2>/dev/null | head -1
        fi

        # -test-map completion gate (README §3.2): ONE gated run per workload
        if [ "$gated" = "0" ] && [ "$gate_unav" = "0" ]; then
            run_bjj "$evd/runs/gate" "$WB_HI" "${WB_BJJ_EXTRA:-} -test-map -expect 434241"
            grc=$BEEB_BJJ_RC
            if [ "$grc" = "0" ] && grep -q "$WB_MARK_DONE" "$evd/runs/gate/stdout.txt" 2>/dev/null; then
                gated=1
                note "   gate: -test-map -expect 434241 PASS (rc=0, DONE marker present)"
            elif [ "$grc" = "139" ] || [ "$grc" = "134" ]; then
                # M6-1 MEASURED: the &FEE2 exit path under -test-map SEGFAULTS
                # (beebjit 0.9.8; mode- and ASLR-independent; crashed runs lose
                # buffered stdout). NEW DISCREPANCY per D1 — recorded, not masked.
                gate_unav=1
                part "$wname: gate run CRASHED rc=$grc on the &FEE2 exit path under -test-map — NEW DISCREPANCY (beebjit 0.9.8); completion gate UNAVAILABLE; marker-based validation only"
            elif grep -q "$WB_MARK_DONE" "$evd/runs/gate/stdout.txt" 2>/dev/null; then
                # Program reached the intended end point; the gate itself
                # mismatched or is inert -> mechanism UNAVAILABLE (never masked).
                gate_unav=1
                part "$wname: -test-map gate mismatch (rc=$grc, DONE present) — completion gate UNAVAILABLE, marker-based validation only; recorded"
                sed 's/^/   /' "$evd/runs/gate/stderr.txt" 2>/dev/null | head -3
            else
                badl "$wname: gate run — program did NOT reach intended end point (rc=$grc, DONE absent)"
            fi
        fi
        r=$((r + 1))
    done

    # ASLR-bail discrepancy check (D1): any -R run failing is a NEW DISCREPANCY candidate
    if [ "$SETARCH_OK" = "1" ]; then
        for f in "$evd"/runs/*/stderr.txt; do
            [ -f "$f" ] || continue
            if grep -qi "bail" "$f" 2>/dev/null; then
                part "$wname: beebjit bail observed under setarch -R in $f — NEW DISCREPANCY candidate (D1); recorded, retry stays fallback"
            fi
        done
    fi

    # ---- noise floor summary (D5) -------------------------------------------
    spread_b=$((wb_hi - wb_lo)); spread_d=$((wd_hi - wd_lo)); spread_w=$((win_hi - win_lo))
    note "   noise floor ($REPEATS runs): C(begin) min=$wb_lo max=$wb_hi spread=$spread_b | window min=$win_lo max=$win_hi spread=$spread_w | checksum $cks_ok/$REPEATS"
    {
        echo "# noise floor (beebjit deterministic-cycles expectation; spread 0 = deterministic)"
        echo "c_begin_min=$wb_lo c_begin_max=$wb_hi c_begin_spread=$spread_b"
        echo "c_done_min=$wd_lo c_done_max=$wd_hi c_done_spread=$spread_d"
        echo "window_min=$win_lo window_max=$win_hi window_spread=$spread_w"
        if [ -n "$WB_MARK_SETUP" ]; then
            echo "c_setup_min=$ws_lo c_setup_max=$ws_hi c_setup_spread=$((ws_hi - ws_lo))"
            echo "setup_cyc=C(BEGIN)-C(SETUP) — setup overhead OUTSIDE the computation window (D3)"
        fi
        echo "checksum_ok=$cks_ok/$REPEATS expected=$WB_CKS_EXPECT"
        echo "cycles_est=$WB_CYCLES_EST (ESTIMATED instruction cost — separate from measured; README §4)"
        echo "gate=$([ "$gated" = "1" ] && echo PASS || echo "UNAVAILABLE/FAIL — see above")"
        echo "loaded_bytes=$(stat -c %s "$evd/b/$wname.bin")"
        # M6-1b FIX: honest label — memory-report carries the RESERVED stack
        # (static reservation), not a measured runtime stack peak.
        echo "stack_reserved=$(python3 -c "import json; d=json.load(open('$pass_note')); print(d.get('sizes',{}).get('reserved_stack',{}).get('bytes','n/a'))" 2>/dev/null || echo n/a) (reserved, static — no measured runtime peak surface in-repo)"
    } >> "$evd/report.txt"

    # ---- B-Em secondary adapter (README §3.3; optional for M6-1) ------------
    if [ "$NO_BEM" = "1" ]; then
        unav "$wname: B-Em adapter skipped by knob (BEEBCC_BENCH_NO_BEM=1) — not a pass"
    elif [ ! -x "$BEM_ROOT/b-em" ]; then
        unav "$wname: B-Em binary not found at $BEM_ROOT/b-em — B-Em runs not performed (not passes)"
    elif [ ! -d "$BEMHOME/.config/b-em" ]; then
        unav "$wname: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — not performed (not passes)"
    elif [ ! -s "$BEM_ROOT/roms/general/dfs09.rom" ]; then
        unav "$wname: B-Em DFS ROM missing/empty — not performed (not passes)"
    else
        rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
        mkdir -p "$evd/runs/bem" 2>/dev/null || true   # M6-1b FIX: redirect target dir (MEASURED: missing dir aborted the B-Em attempt before exec)
        bemcmds="$evd/b/bem-cmds.txt"
        # M6-2 FIX (M6-1b root cause, MEASURED): the old line inlined the
        # multi-line command file into ONE 'exec <content>' arg
        # (printf 'exec %s\n' "$(cat file)") -> b-em push_exec() tried to open
        # "*FX2,1" as a FILE -> "unable to open exec file '*FX2,1'" -> debugger
        # hit stdin EOF -> "Treating EOF on console as 'continue'" with nothing
        # booted -> hang rc=124. Fix, two parts:
        # (a) pass the FILENAME to the debugger (b-em -exec <file> CLI option,
        #     src/main.c:299/318 -> debug_start -> push_exec; same convention as
        #     tests/launcher/run-launcher.sh:717 "exec $bcmds");
        # (b) the file holds DEBUGGER commands (src/debugger.c helptext), not
        #     guest commands — the guest bootstrap (*FX2,1 *FX3,5 *RUN <name>)
        #     is in the disc !BOOT (same disc as the beebjit path, like-for-like).
        {
            printf '# B-Em debugger commands (src/debugger.c syntax); guest bootstrap: disc !BOOT\n'
            printf 'breakw FEE2\n'   # stop at the program's final &FEE2 write (AFTER the checksum emit)
            printf 'c\n'
            printf 'q\n'
        } > "$bemcmds"
        T0=$(date +%s%N)
        ( cd "$BEM_ROOT" && timeout "$TMO" env HOME="$BEMHOME" XDG_CONFIG_HOME="$BEMHOME/.config" DISPLAY=:1 \
            "$BEM_ROOT/b-em" -m3 -autoboot -disc "$DISC" -debug -sp9 -exec "$bemcmds" \
          ) > "$evd/runs/bem/stdout.txt" 2> "$evd/runs/bem/stderr.txt" < /dev/null
        bemrc=$?
        T1=$(date +%s%N)
        # M6-2 MEASURED verdict logic: b-em headless has NO serial-capture
        # surface (sysacia_tx_hook -> sysacia_fp, opened ONLY by the GUI file
        # dialog, src/sysacia.c + src/main.c helptext) — guest tokens can never
        # appear in headless stdout. Execution IS verifiable: the program's
        # final &FEE2 write fires the breakw (stdout shows "break on write to
        # FEE2"). So: rc!=0 = did not complete (PARTIAL); rc=0 + token = PASS;
        # rc=0 + breakpoint evidence = executed-to-endpoint, checksum/cycles
        # surfaces UNAVAILABLE (PARTIAL — never a silent pass, never a FAIL of
        # the workload itself; the checksum verdict comes from beebjit).
        if [ "$bemrc" != "0" ]; then
            part "$wname: B-Em run rc=$bemrc (wall $(( (T1-T0)/1000000 ))ms) — secondary adapter did not complete; recorded"
        elif grep -q "$ckp=$WB_CKS_EXPECT" "$evd/runs/bem/stdout.txt" 2>/dev/null; then
            note "   B-Em: EXECUTED, checksum OK (rc=0)"
        elif grep -q "break on write to FEE2" "$evd/runs/bem/stdout.txt" 2>/dev/null; then
            part "$wname: B-Em EXECUTED to end point (rc=0, &FEE2 write breakpoint fired) but headless checksum capture UNAVAILABLE (sysacia tx -> NULL fp; src/sysacia.c) — checksum verdict carried by beebjit; recorded, not a silent pass"
        elif [ "$cks_ok" -ge "$REPEATS" ]; then
            # M6-3 MEASURED (mandel7, 2026-12-18): B-Em ran the guest but it
            # BRK-crashed before the &FEE2 write, so no execution evidence. The
            # PRIMARY adapter (beebjit) verified the checksum every round this
            # run ($cks_ok/$REPEATS), so the WORKLOAD IS CORRECT; the secondary
            # adapter's inability to complete is an adapter/environment limitation
            # (measured root cause + evidence: workload notes.md), NOT a workload
            # failure. Recorded as UNAVAILABLE (partial), never a silent pass and
            # never a fabricated B-Em number. Gated on primary-verified so a real
            # correctness failure (beebjit mismatch -> fail above) still fails.
            unav "$wname: B-Em ran (rc=0) but no execution evidence (no &FEE2 breakpoint, no checksum token) — secondary adapter could not complete/verify; beebjit verified the checksum ($cks_ok/$REPEATS) so the workload verdict is CORRECT; B-Em leg recorded UNAVAILABLE (adapter limitation, see notes.md), not a workload FAIL"
        else
            badl "$wname: B-Em ran (rc=0) but no execution evidence (no &FEE2 breakpoint, no checksum token) — secondary adapter outcome UNVERIFIED; recorded"
        fi
        # cycle surface: no established headless cycle-stat surface in-repo — record honestly
        if grep -qi "cycles" "$evd/runs/bem/stdout.txt" 2>/dev/null; then
            note "   B-Em cycle surface: token 'cycles' present in output — inspect $evd/runs/bem/stdout.txt before claiming"
        else
            unav "$wname: B-Em headless cycle reporting UNAVAILABLE (no established surface; docs/hardware/bem-headless.md covers breakpoints only) — recorded, never a silent pass"
        fi
    fi

    note "   evidence: $evd"
}

# ---- main -------------------------------------------------------------------
if [ ! -x "$BJJ/beebjit" ]; then
    note "FAIL: beebjit not found at $BJJ/beebjit — no runs performed (not passes)"
    exit 1
fi
mkdir -p "$EV_ROOT" || { note "FAIL: cannot create evidence root $EV_ROOT"; exit 1; }

wl_args="$*"
if [ -z "$wl_args" ]; then
    wl_list=$(find "$ROOT/bench/workloads" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort)
    [ -z "$wl_list" ] && { note "FAIL: no workloads under bench/workloads/"; exit 1; }
else
    wl_list=""
    for w in $wl_args; do wl_list="$wl_list $w"; done
fi

for w in $wl_list; do
    wdir="$ROOT/bench/workloads/$w"
    if [ ! -f "$wdir/meta" ]; then
        badl "$w: no meta file at bench/workloads/$w — workload not runnable (not skipped)"
        continue
    fi
    run_workload "$wdir"
done

note "== runner verdict: fail=$fail partial=$partial =="
if [ "$fail" != "0" ]; then exit 1; fi
if [ "$partial" != "0" ]; then exit 3; fi
exit 0