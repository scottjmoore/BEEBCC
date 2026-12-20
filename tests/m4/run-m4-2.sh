#!/bin/sh
# BeebCC M4-2b leg runner — the three committed examples (33eb300) through
# the DRIVER PRODUCT PATH (driver/beebcc.py, 9c3dd9c) end to end:
# build -> package -> dual-emulator verify -> assert.
#
# STANDALONE development evidence: /tmp/opencode/beebcc-check/ ONLY — no
# legs.conf edit, no suite wiring (M4-3/D6), no artifacts/ writes.
# Conventions: tests/m4/run-m4-1.sh + tests/launcher/run-launcher.sh
# (set -u, note(), PASS/FAIL/UNAVAILABLE verdicts, fresh run dirs, stdin
# isolation, m0run.sh recorder, B-Em hygiene, beebjit ASLR bail-retry).
# §9: timeout/crash/missing = FAILED; skipped/unavailable are never passes.
#
# Legs:
#   A. fileutil (D5): driver .ssd mode 7 -O0 -> 6-artifact set + FITS;
#      FRESH disc per emulator leg (save creates PATTERN); beebjit
#      (-writeable) m1check + negatives; B-Em break fileutil_end + dumps
#      + streamcheck bem --mask 0x7F + negatives (first &7C00 line glues
#      to break disassembly — M1 caveat; tokens start beyond the lost line).
#   B. sprite-demo (D4): driver .bin mode 2 -O0; report FITS + footprint
#      <= capacity MEASURED from the report (never hardcoded); SPRITE disc
#      boot route (a) MODE 7; beebjit m1check + PX negatives; B-Em
#      RUN-HEALTH only (exit 0 + sprite_end break + responder).
#      B-Em STREAM CAPTURE = explicit UNAVAILABLE (M4-2a measured across
#      5 experiments; MODE 7 control proves method — not re-litigated,
#      not faked, not counted as pass).
#   C. neg-oversize (element 6): driver product path -mmode=2 -O0 -> rc 1;
#      dir contains ONLY memory-report.json; status OVERFLOW;
#      failing_interval/excess_bytes/contributors per §6:153 with the
#      DIRECTOR-CORRECTED measured values (excess 2,864 B .noinit top —
#      mode-7 link geometry makes lld reject first; the older "~20 KB"
#      prediction was wrong and is NOT propagated).
#
# Usage: sh tests/m4/run-m4-2.sh < /dev/null   (override: M42_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
TC="$ROOT/build/toolchain/llvm-mos"
NM="$TC/bin/llvm-nm"
MKSSD="$ROOT/tools/mkssd.py"
BJJ="$ROOT/build/upstream/beebjit"
# (f) suite-speedup knob (owner directive 2026-12-17): BEEBCC_BEEBJIT_FAST=1
# adds the beebjit fast trio (host-speed CPU; the -cycles budget is unchanged):
#   -fast                         run CPU at host speed (beebjit 0.9.8)
#   -accurate                     keep peripherals cycle-driven: bare -fast
#                                 drops accurate mode -> wall-clocked VIAs
#                                 (smoke-measured: guest output diverges)
#   -opt bbc:cycles-per-run=4000  housekeeping at the normal-mode rate
#                                 (2MHz/500Hz); bare -fast uses 1M/pass ->
#                                 RS423 tick starvation (smoke: banner lost)
# Default OFF: BJJFAST empty -> invocation byte-for-byte as before.
if [ "${BEEBCC_BEEBJIT_FAST:-}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
else
    BJJFAST=""
fi
DFSROM="$BJJ/roms/DFS-0.9.rom"
DFSEXP="ea8230cf"          # m0-inventory general/dfs09.rom sha256 prefix
BEM="${BEEBCC_BEM:-}"  # user-supplied B-Em tree (BEEBCC_BEM); empty => explicit UNAVAILABLE
# Absolute-path normalization (2026-12-20 suite fix): runners pass $BEM as the
# m0run CWD tree AND reference $BEM/b-em inside the command string — a relative
# BEEBCC_BEM becomes unresolvable after cd (exit 127 = §9 FAIL).
if [ -n "$BEM" ]; then BEM=$(cd "$BEM" 2>/dev/null && pwd || printf '%s' "$BEM"); fi
# (g) suite-speedup knob (owner directive 2026-12-17): BEEBCC_BEM_HOME gives the
# suite per-slot B-Em HOME isolation; default = the documented local
# prerequisite path, byte-for-byte as before.
BEMHOME="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
if [ -n "$BEMHOME" ] && [ -d "$BEMHOME" ]; then BEMHOME=$(cd "$BEMHOME" && pwd); fi
BEMCFG="$BEMHOME/.config/b-em/b-em.cfg"
BEMROM="$BEM/roms/general/dfs09.rom"
MANIFEST="$ROOT/targets/model-b/manifest.txt"
CYC=40000000               # M4-2a proven cycle budget
TMO=90                     # M4-2a proven timeout (all emulator runs)
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M42_RUN:-/tmp/opencode/beebcc-check/m42-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$PWD/$RUN";; esac
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }
# REVIEW FIX 2026-12-19: B-Em tree is user-supplied (BEEBCC_BEM env;
# hard rule 5 — no hardcoded home). Unset -> the borrowed ROM source
# and B-Em sections are unavailable: explicit UNAVAILABLE + PARTIAL
# (§3:78/§9), never a confusing "ROM missing: /roms/..." FAIL.
if [ -z "$BEM" ]; then
    unav "BEEBCC_BEM unset — B-Em tree + borrowed ROM source unavailable (user-supplied prerequisite); export BEEBCC_BEM=<b-em tree> to enable"
    note "RUNNER VERDICT: PARTIAL (B-Em/ROM coverage unavailable — recorded, not a pass, §9)"
    exit 3
fi

# beebcc invocation with stdin isolation (suite invariant) + capture
bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }
# json field probe: <file> <dotted.path> (list indices allowed)
jf() { python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."):
    r = r[int(k)] if isinstance(r, list) else r[k]
print(r)' "$1" "$2" 2>/dev/null; }

RID_N=0
fresh_rid() { RID_N=$((RID_N + 1)); printf '%s-%d' "$1" "$RID_N"; }

# strip beebjit HOST log lines (info:/unimplemented:) from the assertion
# basis — M2 rt_run / launcher IMPL#5b precedent; raw stdout.txt kept.
strip_host_logs() {   # strip_host_logs RUNDIR
    python3 - "$1/stdout.txt" "$1/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
}

# beebjit run: FRESH RUNDIR + ASLR bail-retry (launcher 5c pattern).
# Sets RUN_RC / RUN_FINAL. Extra flags (e.g. -writeable) as trailing args.
run_bjj_case() {   # run_bjj_case BASE EXPECTED DISK [extra flags...]
    base=$1; RUN_EXPECTED=$2; disc=$3; shift 3
    rid=$(fresh_rid "$base")
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$RUN/$rid" \
        "$TMO" "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$CYC" "$@"
    RUN_RC=$?
    RUN_FINAL="$RUN/$rid"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$RUN/$rid/stderr.txt" ] \
            && grep -aq "BAILING" "$RUN/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$RUN/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$RUN/$retry_rid"
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$RUN/$retry_rid" \
            "$TMO" "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$CYC" "$@"
        RUN_RC=$?
    fi
    note "   $rid: beebjit exit $RUN_RC (DFS ROM sha256 $(sha256sum "$DFSROM" | cut -d' ' -f1 | cut -c1-16)...)"
    strip_host_logs "$RUN_FINAL"
}

# B-Em cfg guard: model=3 + vdfsenable=false (bem-headless.md §7; B-Em
# writes config back on exit — verify before AND after, restore on drift).
bem_cfg_verify() {   # bem_cfg_verify PHASE
    if grep -q '^model=3' "$BEMCFG" 2>/dev/null && grep -q '^vdfsenable=false' "$BEMCFG" 2>/dev/null; then
        note "   cfg verify $1: model=3 + vdfsenable=false OK"
        return 0
    fi
    note "   cfg verify $1: MISMATCH — attempting restore"
    sed -i 's/^model=.*/model=3/; s/^vdfsenable=.*/vdfsenable=false/' "$BEMCFG" 2>/dev/null
    if grep -q '^model=3' "$BEMCFG" && grep -q '^vdfsenable=false' "$BEMCFG"; then
        note "   cfg restore OK (post-restore verify passed)"
        return 0
    fi
    note "   cfg RESTORE FAILED — B-Em runs invalid as model-b evidence"; fail=$((fail + 1))
    return 1
}

# B-Em availability: returns 0 when all legs may run.
bem_available() {
    if [ ! -x "$BEM/b-em" ]; then
        unav "B-Em binary not found at $BEM/b-em — B-Em runs not performed (not passes)"
        return 1
    elif [ ! -d "$BEMHOME/.config/b-em" ]; then
        unav "isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — B-Em runs not performed (not passes)"
        return 1
    elif [ ! -s "$BEMROM" ]; then
        unav "B-Em DFS ROM missing/empty ($BEMROM) — B-Em runs not performed (not passes)"
        return 1
    elif [ ! -s "$DFSROM" ]; then
        unav "beebjit DFS ROM missing/empty ($DFSROM) — beebjit runs not performed (not passes)"
        return 1
    fi
    local_dfs=$(sha256sum "$DFSROM" | cut -d' ' -f1)
    case "$local_dfs" in
        "$DFSEXP"*) : ;;
        *) badl "DFS ROM hash not as expected (sha256=$local_dfs, want prefix $DFSEXP) — runs recorded against UNVERIFIED ROM evidence" ;;
    esac
    return 0
}

# B-Em run: FRESH RUNDIR + fresh CMOS; sets BEM_RC / BEM_FINAL.
run_bem_case() {   # run_bem_case BASE EXPECTED DISK CMDFILE
    base=$1; RUN_EXPECTED=$2; disc=$3; cmdbuf=$4
    rid=$(fresh_rid "$base")
    rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$RUN/$rid" \
        "$TMO" "$BEM" -- \
        sh -c "printf 'exec $cmdbuf\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m3 -autoboot -disc $disc -debug -sp9"
    BEM_RC=$?
    BEM_FINAL="$RUN/$rid"
    cp "$BEMHOME/.config/b-em/b-emlog.txt" "$RUN/$rid/b-emlog.txt" 2>/dev/null || true
    bresp=$(grep -a -m1 -o 'format Acorn DFS' "$RUN/$rid/b-emlog.txt" 2>/dev/null || true)
    note "   $rid: B-Em exit $BEM_RC (DFS ROM sha256 $(sha256sum "$BEMROM" | cut -d' ' -f1 | cut -c1-16)...; responder: ${bresp:-ABSENT})"
    if [ -n "$bresp" ]; then
        pass "$base responder: disc recognised as Acorn DFS (vdfs inert at vdfsenable=false)"
    else
        badl "$base responder 'format Acorn DFS' ABSENT in b-emlog.txt"
    fi
}

# strict 16-pair dump filter (LAUNCH2 D-7 precedent; streamcheck.py ASCII-
# column defect recorded for the director — tools/ read-only here).
strict_dump_filter() {   # strict_dump_filter SRC DST
    python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
pat = re.compile(rb"^([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})")
out = []
for line in open(src, 'rb').read().splitlines():
    m = pat.match(line)
    if m:
        out.append(m.group(1) + b" : " + m.group(2))
open(dst, 'wb').write(b"\n".join(out) + (b"\n" if out else b""))
print(f"bem-assert: {len(out)} strict dump lines kept (16 bytes each)")
PYEOF
}

# B-Em negative-token check: reassemble the filtered dump (tools/
# streamcheck.py parse_bem_dump — READ-ONLY tool use), mask 0x7F, assert
# tokens ABSENT.
bem_negative_check() {   # bem_negative_check BAMFILE TOKEN...
    bam=$1; shift
    python3 - "$bam" "$@" <<'PYEOF'
import os, sys
sys.path.insert(0, os.path.join(os.environ["M42_ROOT"], "tools"))
import streamcheck
base, data = streamcheck.parse_bem_dump(open(sys.argv[1], 'rb').read().decode('ascii', 'replace'))
data = bytes(b & 0x7F for b in data)
text = data.decode('latin-1')
bad = [t for t in sys.argv[2:] if t in text]
if bad:
    print("FAIL: negative tokens PRESENT in masked dump: " + ", ".join(bad))
    sys.exit(1)
print("OK: negative tokens absent from masked &7C10-based dump (" + ", ".join(sys.argv[2:]) + ")")
PYEOF
}

{
    echo "# M4-2b leg summary — $(date -u +%FT%TZ)"
    echo "# Driver product path: driver/beebcc.py (9c3dd9c) + examples (33eb300)"
    echo "# Run dir: $RUN (dev evidence — /tmp only, no suite wiring)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
    echo "# UNAVAILABLE items are recorded, NEVER passes (§9)."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"
note "   clang $("$TC/bin/mos-bbc-clang" --version 2>/dev/null | head -1)"
note "   manifest sha256 $(sha256sum "$MANIFEST" | cut -d' ' -f1)"
note "   examples sha256:"
sha256sum "$ROOT/examples/fileutil.c" "$ROOT/examples/fileutil.expected" \
          "$ROOT/examples/sprite-demo.c" "$ROOT/examples/sprite-demo.expected" \
          "$ROOT/examples/neg-oversize/oversize.c" 2>/dev/null \
    | sed "s|$ROOT/||; s/^/   /" | tee -a "$SUM" >/dev/null

# ==============================================================================
note
note "== A. fileutil (D5) — driver .ssd build + dual-emulator verify =="
# ==============================================================================
mkdir -p "$RUN/a"
FU_EXP=$(cat "$ROOT/examples/fileutil.expected")
if bc -mtarget=model-b -mmode=7 -O0 "$ROOT/examples/fileutil.c" \
        -o "$RUN/a/fileutil.ssd"; then
    pass "A1: driver build .ssd mode 7 -O0 exit 0"
else
    badl "A1: driver build failed"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
note "   $(grep -a 'DFS name truncated\|build OK' "$RUN/.last-stdout.txt" | head -2 | tr '\n' '|')"

ok=1
for f in fileutil.ssd fileutil.img fileutil.elf fileutil.map fileutil.meta.json \
        memory-report.json; do
    [ -s "$RUN/a/$f" ] || { ok=0; badl "A2: missing $RUN/a/$f"; }
done
st=$(jf "$RUN/a/memory-report.json" checks.status)
cap=$(jf "$RUN/a/memory-report.json" capacity.capacity_bytes)
fp=$(jf "$RUN/a/memory-report.json" sizes.runtime_footprint_bytes)
imgsz=$(stat -c %s "$RUN/a/fileutil.img" 2>/dev/null || echo missing)
metan=$(jf "$RUN/a/fileutil.meta.json" files.0.name)
metal=$(jf "$RUN/a/fileutil.meta.json" files.0.length_bytes)
[ "$st" = "FITS" ] || { ok=0; badl "A2: report status=$st (expected FITS)"; }
[ "$cap" = "25344" ] || { ok=0; badl "A2: capacity=$cap (expected 25344 — §6 MODE 7)"; }
[ "$metan" = "FILEUTI" ] || { ok=0; badl "A2: meta name=$metan (expected FILEUTI — 7-char truncation)"; }
[ "$metal" = "$imgsz" ] || { ok=0; badl "A2: meta length=$metal != img size $imgsz"; }
[ "$(ls -A "$RUN/a" | grep -c '^\.beebcc-.*\.stage$')" -eq 0 ] \
    || { ok=0; badl "A2: staging directory left behind"; }
[ "$ok" -eq 1 ] && pass "A2: 6-artifact set exact; FITS; meta FILEUTI len=$imgsz; footprint $fp B"
note "   measured: img $imgsz B; footprint $fp B; ceiling $cap B; headroom $((cap - fp)) B"

if bem_available; then
    # --- A3. beebjit leg (FRESH disc: save creates PATTERN; -writeable) ---
    mkdir -p "$RUN/a/disc-bjj"
    cp "$RUN/a/fileutil.ssd" "$RUN/a/disc-bjj/FILEUTI.ssd"
    # Pre-launch path validation (§9): never consume emulator time on a missing/empty disc.
    if [ ! -s "$RUN/a/disc-bjj/FILEUTI.ssd" ]; then
        badl "A3: FILEUTI.ssd missing/empty after cp — beebjit run skipped (not a pass)"
    else
        run_bjj_case bjj-fileutil \
            "PASSING case: FILEUTI round trip — CAT-MISS a=00, SAVE, CAT-HIT a=01, LOAD, CMP R=01, DONE; negatives R=00 / CAT-MISS a=01 absent; exit 0" \
            "$RUN/a/disc-bjj/FILEUTI.ssd" -writeable
        if [ "$RUN_RC" -eq 0 ]; then
            if python3 "$ROOT/tools/m1check.py" "$RUN_FINAL/stdout-assert.txt" \
                    "$FU_EXP:1" 'R=00:0' 'CAT-MISS a=01:0' \
                    > "$RUN_FINAL/m1check.txt" 2>&1; then
                pass "A3: beebjit m1check — expected line x1 + negatives absent"
                sed 's/^/   /' "$RUN_FINAL/m1check.txt" | tail -4 >> "$SUM"
            else
                badl "A3: beebjit m1check FAIL"
                sed 's/^/   /' "$RUN_FINAL/m1check.txt" >> "$SUM"
            fi
        else
            badl "A3: beebjit exit $RUN_RC (§9: timeout/crash = FAILED run)"
        fi
    fi

    # --- A4. B-Em leg (FRESH disc; break fileutil_end; dumps; streamcheck) ---
    if bem_cfg_verify "before-fileutil"; then
        bmarker=$("$NM" "$RUN/a/fileutil.elf" 2>/dev/null | awk '$3=="fileutil_end"{print $1}')
        if [ -z "$bmarker" ]; then
            badl "A4: marker symbol fileutil_end not found in fileutil ELF — run not performed"
        else
            bhex=$(printf '%X' "$((16#$bmarker))")
            cmdbuf="$RUN/a/bem-fileutil-cmds.txt"
            {
                printf 'break %s\n' "$bhex"
                printf 'c\n'
                printf 'm 7C00\nm 7D00\nm 7E00\nm 7F00\n'
                printf 'bclear 0\nq\n'
            } > "$cmdbuf"
            mkdir -p "$RUN/a/disc-bem"
            cp "$RUN/a/fileutil.ssd" "$RUN/a/disc-bem/FILEUTI.ssd"
            # Pre-launch path validation (§9): never consume emulator time on a missing/empty disc.
            if [ ! -s "$RUN/a/disc-bem/FILEUTI.ssd" ]; then
                badl "A4: FILEUTI.ssd missing/empty after cp — B-Em run skipped (not a pass)"
            else
                run_bem_case bem-fileutil \
                    "PASSING case: fileutil_end break HIT, dumps &7C00-&7FFF carry the expected stream (mask 0x7F), negatives absent; exit 0" \
                    "$RUN/a/disc-bem/FILEUTI.ssd" "$cmdbuf"
                if [ "$BEM_RC" -eq 0 ]; then
                    if grep -aiq "break at $bhex" "$BEM_FINAL/stdout.txt"; then
                        pass "A4: breakpoint fileutil_end @ 0x$bhex HIT"
                    else
                        badl "A4: breakpoint fileutil_end @ 0x$bhex NOT hit (run-health fail)"
                    fi
                    bamnote=$(strict_dump_filter "$BEM_FINAL/stdout.txt" "$BEM_FINAL/bem-assert.txt")
                    note "   A4 assertion basis: $bamnote — strict 16-pair filter (raw stdout.txt kept; first &7C00 line glues to break disassembly — M1 caveat; tokens start beyond the lost line)"
                    if python3 "$ROOT/tools/streamcheck.py" bem "$BEM_FINAL/bem-assert.txt" \
                            --mask 0x7F \
                            '<<<BC-START>>>' 'FILEUTIL MODE 7' 'CAT-MISS a=00' 'SAVE PATTERN' \
                            'CAT-HIT a=01' 'LOAD PATTERN' 'CMP R=01' 'DONE <<<BC-END>>>' \
                            > "$BEM_FINAL/streamcheck.txt" 2>&1; then
                        pass "A4: B-Em streamcheck bem --mask 0x7F — all 8 tokens"
                        sed 's/^/   /' "$BEM_FINAL/streamcheck.txt" | tail -3 >> "$SUM"
                    else
                        badl "A4: B-Em streamcheck FAIL"
                        sed 's/^/   /' "$BEM_FINAL/streamcheck.txt" >> "$SUM"
                    fi
                    M42_ROOT="$ROOT" bem_negative_check "$BEM_FINAL/bem-assert.txt" \
                        'R=00' 'CAT-MISS a=01' > "$BEM_FINAL/negcheck.txt" 2>&1 \
                        && { pass "A4: B-Em negatives absent"; note "   $(cat "$BEM_FINAL/negcheck.txt")"; } \
                        || { badl "A4: B-Em negatives check FAIL"; sed 's/^/   /' "$BEM_FINAL/negcheck.txt" >> "$SUM"; }
                else
                    badl "A4: B-Em exit $BEM_RC (§9: timeout/crash = FAILED run)"
                fi
            fi
        fi
        bem_cfg_verify "after-fileutil" || true
    else
        unav "A4: B-Em fileutil leg — cfg guard failed (not a pass)"
    fi
else
    unav "A3/A4: fileutil emulator legs — emulator prerequisites missing (not passes)"
fi

# ==============================================================================
note
note "== B. sprite-demo (D4) — driver .bin build + fit + dual-emulator =="
# ==============================================================================
mkdir -p "$RUN/b"
SP_EXP=$(cat "$ROOT/examples/sprite-demo.expected")
if bc -mtarget=model-b -mmode=2 -O0 "$ROOT/examples/sprite-demo.c" \
        -o "$RUN/b/sprite-demo.bin"; then
    pass "B1: driver build .bin mode 2 -O0 exit 0"
else
    badl "B1: driver build failed"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

ok=1
for f in sprite-demo.bin sprite-demo.elf sprite-demo.map memory-report.json; do
    [ -s "$RUN/b/$f" ] || { ok=0; badl "B2: missing $RUN/b/$f"; }
done
[ -e "$RUN/b/sprite-demo.meta.json" ] \
    && { ok=0; badl "B2: .bin build must NOT write disk metadata"; }
st=$(jf "$RUN/b/memory-report.json" checks.status)
cap=$(jf "$RUN/b/memory-report.json" capacity.capacity_bytes)
fp=$(jf "$RUN/b/memory-report.json" sizes.runtime_footprint_bytes)
raw=$(jf "$RUN/b/memory-report.json" sizes.file_size_bytes.raw_image)
binsz=$(stat -c %s "$RUN/b/sprite-demo.bin" 2>/dev/null || echo missing)
[ "$st" = "FITS" ] || { ok=0; badl "B2: report status=$st (expected FITS)"; }
# §6 contract check on the REPORT's table (single owner), then the
# MEASURED footprint vs the MEASURED ceiling — sizes never hardcoded.
[ "$cap" = "5888" ] || { ok=0; badl "B2: capacity=$cap (expected 5888 — §6 MODE 2)"; }
if [ -n "$fp" ] && [ -n "$cap" ] && [ "$fp" -le "$cap" ] 2>/dev/null; then
    :
else
    ok=0; badl "B2: footprint $fp > ceiling $cap"
fi
[ "$raw" = "$binsz" ] || { ok=0; badl "B2: report raw_image $raw != .bin size $binsz"; }
[ "$(ls -A "$RUN/b" | grep -c '^\.beebcc-.*\.stage$')" -eq 0 ] \
    || { ok=0; badl "B2: staging directory left behind"; }
[ "$ok" -eq 1 ] && pass "B2: 4-artifact set exact; FITS; footprint $fp <= ceiling $cap MEASURED"
note "   measured: img $binsz B; footprint $fp B; ceiling $cap B; headroom $((cap - fp)) B"

# Disc wrap (M4-2a handoff note 2): SPRITE:0x1900:0x1900:bin, boot route
# (a) MODE 7 (*BASIC / MODE 7 / *RUN SPRITE — program self-switches via
# VDU 22,2). Fresh disc per emulator leg not required (read-only program);
# one disc, both legs (M4-2a precedent). Read-back verified.
mkdir -p "$RUN/b/disc"
SPRITE_BOOT=$(printf '*BASIC\rMODE 7\r*RUN SPRITE')
if python3 "$MKSSD" build -o "$RUN/b/disc/SPRITE.ssd" -t "BEEBCC" \
        --boot "$SPRITE_BOOT" \
        "SPRITE:0x1900:0x1900:$RUN/b/sprite-demo.bin" \
        > "$RUN/b/mkssd-build.txt" 2>&1 \
    && python3 "$MKSSD" read "$RUN/b/disc/SPRITE.ssd" \
        > "$RUN/b/mkssd-read.txt" 2>&1; then
    pass "B3: SPRITE disc built + read-back verified (boot route (a) MODE 7)"
    sed 's/^/   /' "$RUN/b/mkssd-read.txt" | tail -3 >> "$SUM"
else
    badl "B3: SPRITE disc build/read-back failed"
    sed 's/^/   /' "$RUN/b/mkssd-build.txt" "$RUN/b/mkssd-read.txt" >> "$SUM"
fi

if bem_available && [ -s "$RUN/b/disc/SPRITE.ssd" ]; then
    # --- B4. beebjit leg (read-only: NO -writeable — M4-2a precedent) ---
    run_bjj_case bjj-sprite \
        "PASSING case: SPRITE MODE 2 VDU render — expected single line once; negatives PX=143 / PX=145 absent; exit 0" \
        "$RUN/b/disc/SPRITE.ssd"
    if [ "$RUN_RC" -eq 0 ]; then
        if python3 "$ROOT/tools/m1check.py" "$RUN_FINAL/stdout-assert.txt" \
                "$SP_EXP:1" 'PX=143:0' 'PX=145:0' \
                > "$RUN_FINAL/m1check.txt" 2>&1; then
            pass "B4: beebjit m1check — expected line x1 + PX negatives absent"
            sed 's/^/   /' "$RUN_FINAL/m1check.txt" | tail -4 >> "$SUM"
        else
            badl "B4: beebjit m1check FAIL"
            sed 's/^/   /' "$RUN_FINAL/m1check.txt" >> "$SUM"
        fi
    else
        badl "B4: beebjit exit $RUN_RC (§9: timeout/crash = FAILED run)"
    fi

    # --- B5. B-Em RUN-HEALTH only (stream capture = B6 UNAVAILABLE) ---
    if bem_cfg_verify "before-sprite"; then
        bmarker=$("$NM" "$RUN/b/sprite-demo.elf" 2>/dev/null | awk '$3=="sprite_end"{print $1}')
        if [ -z "$bmarker" ]; then
            badl "B5: marker symbol sprite_end not found in sprite ELF — run not performed"
        else
            bhex=$(printf '%X' "$((16#$bmarker))")
            cmdbuf="$RUN/b/bem-sprite-cmds.txt"
            {
                printf 'break %s\n' "$bhex"
                printf 'c\n'
                printf 'bclear 0\nq\n'
            } > "$cmdbuf"
            run_bem_case bem-sprite \
                "RUN-HEALTH case: sprite_end break HIT (program completed; all VDU + text emitted pre-break); exit 0" \
                "$RUN/b/disc/SPRITE.ssd" "$cmdbuf"
            if [ "$BEM_RC" -eq 0 ]; then
                if grep -aiq "break at $bhex" "$BEM_FINAL/stdout.txt"; then
                    pass "B5: B-Em run-health — exit 0 + sprite_end @ 0x$bhex HIT"
                else
                    badl "B5: B-Em breakpoint sprite_end @ 0x$bhex NOT hit (run-health fail)"
                fi
            else
                badl "B5: B-Em exit $BEM_RC (§9: timeout/crash = FAILED run)"
            fi
        fi
        bem_cfg_verify "after-sprite" || true
    else
        unav "B5: B-Em sprite run-health — cfg guard failed (not a pass)"
    fi
else
    unav "B4/B5: sprite emulator legs — prerequisites missing (not passes)"
fi

# --- B6. explicit UNAVAILABLE (M4-2a measurement stands; no re-litigation) ---
unav "B6: B-Em STREAM CAPTURE for sprite-demo — UNAVAILABLE per M4-2a (measured across 5 experiments: MODE 2 text/PLOT effects not observable via B-Em debugger dumps in &3000-&7FFF; MODE 7 control proves the method). Recorded, NOT a pass; B5 run-health is the available evidence. Root cause routed to emulator/researcher (M4-2a Q1)."

# ==============================================================================
note
note "== C. neg-oversize (element 6) — driver product path must FAIL clearly =="
# ==============================================================================
mkdir -p "$RUN/c"
if bc -mtarget=model-b -mmode=2 -O0 "$ROOT/examples/neg-oversize/oversize.c" \
        -o "$RUN/c/oversize.bin"; then
    badl "C1: overflow build unexpectedly succeeded"
else
    rc_c=$?
    [ "$rc_c" = "1" ] && pass "C1: driver exit 1 (overflow verdict)" \
        || badl "C1: driver exit $rc_c (expected 1)"
    # stale discipline: ONLY memory-report.json (M4-1 handoff note 3)
    listing=$(ls -A "$RUN/c" | tr '\n' ' ')
    if [ "$listing" = "memory-report.json " ]; then
        pass "C2: dir contains ONLY memory-report.json (stale discipline; $listing)"
    else
        badl "C2: dir contents unexpected: $listing"
    fi
    st=$(jf "$RUN/c/memory-report.json" checks.status)
    ex=$(jf "$RUN/c/memory-report.json" overflow.excess_bytes)
    fis=$(jf "$RUN/c/memory-report.json" overflow.failing_interval.start)
    fie=$(jf "$RUN/c/memory-report.json" overflow.failing_interval.end)
    c0n=$(jf "$RUN/c/memory-report.json" overflow.contributors.0.name)
    c0b=$(jf "$RUN/c/memory-report.json" overflow.contributors.0.bytes)
    c1n=$(jf "$RUN/c/memory-report.json" overflow.contributors.1.name)
    c1b=$(jf "$RUN/c/memory-report.json" overflow.contributors.1.bytes)
    # §6:153 fields present + DIRECTOR-CORRECTED measured values (input 3:
    # lld rejects first under mode-7 link geometry — excess 2,864 B,
    # .noinit top, .bss 815; NOT the ~20 KB prediction).
    if [ "$st" = "OVERFLOW" ] && [ "$ex" = "2864" ] \
            && [ -n "$fis" ] && [ -n "$fie" ] \
            && [ "$c0n" = ".noinit" ] && [ "$c0b" = "2864" ] \
            && [ "$c1n" = ".bss" ] && [ "$c1b" = "815" ]; then
        pass "C3: OVERFLOW diagnostics — interval $fis..$fie excess=$ex contributors $c0n=$c0b/$c1n=$c1b (§6:153, measured)"
    else
        badl "C3: overflow fields wrong (status=$st ex=$ex iv=$fis..$fie c0=$c0n/$c0b c1=$c1n/$c1b)"
    fi
    note "   lld rejection (driver stderr, verbatim):"
    grep -a 'ld.lld' "$RUN/.last-stderr.txt" | sed 's/^/   /' | tee -a "$SUM" >/dev/null
fi

# ==============================================================================
note
if [ "$fail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — examples verified through the driver product path (A fileutil D5, B sprite D4, C neg-oversize element 6); $unavail UNAVAILABLE recorded (not passes — B6 B-Em sprite stream per M4-2a)."
    rc=0
else
    note "RUNNER VERDICT: FAIL — $fail FAIL(s), $unavail UNAVAILABLE; see FAIL lines above."
    rc=1
fi
exit "$rc"