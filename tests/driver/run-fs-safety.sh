#!/bin/sh
# tests/driver/run-fs-safety.sh — v1.0.12 driver filesystem-safety suite:
# the three HIGH data-loss defects of the v1.0.11 audit (F-11/F-12/F-13)
# + the option-sweep rejections + the single planning stage.
#
# Defects (independent audit of v1.0.11 @ 2e37e5f, director-reproduced):
#   F-11 dependency output overwrites source files — argument parsing lost
#     option-value associations for -M*: joined -MFdep.c wrote its dep file
#     OVER the input dep.c (rc=0); separated -MF main.d misclassified the
#     value as an input TU (clang: no such file).
#   F-12 forced-include files can be deleted — -include/-imacros values are
#     FILES THE BUILD READS but were never registered as protected inputs:
#     -include app.map with -o app.bin derived the name app.map, the stale
#     cleaner deleted it, the compile then failed 'file not found'.
#   F-13 incorrect output destination through symlink parents —
#     os.path.abspath collapsed '..' LEXICALLY before symlink resolution:
#     -o alias/../app.ssd (alias -> actual/sub) overwrote the ROOT app.ssd
#     while the OS-resolved destination actual/app.ssd stayed untouched.
#
# Cases (F-series) — isolated disposable /tmp fixtures ONLY, NEVER
# destructive against actual project sources (repo files are only READ as
# fixture material and copied into the run dir):
#   F01 F-11a exact repro (joined -MF over input)   F20 F-12 exact repro
#   F02 F-11b exact repro (separated -MF)           F21 -include/-imacros honoured
#   F03 joined -MF aliases second input             F22..F26 derived-type collisions
#   F04 dep dest == primary -o                      F27 joined -include spelling
#   F05 -MT/-MQ target names are not paths          F28 -I dirs are not file inputs
#   F06 implicit dep default (<dir>/<stem>.d)       F30 -include == primary -o
#   F06c implicit dest symlinked at an input        F06d implicit dest regenerated
#       (F-11a via the implicit dest)               F06e implicit dest == input
#   F06f implicit dest == primary output            F06g stdout modes (-M/-MM)
#       leave an existing <stem>.d alone            F06h resolved-path success message
#   F07 duplicate -MF rejected                      F40 F-13 exact repro
#   F08 -MF without -M* inert (clang warns)         F41 chained symlink parents
#   F09 -M* on a LINK build rejected                F42/F43 final-component links
#   F10 unknown -M* rejected                        F44 plain '..' unchanged
#   F11 dep dest is a directory                     F45 fs-order input alias (WP1 x F-13)
#   F12 dep dest dangling symlink                   F46 dep dest through symlink '..'
#   F13 dep dest hard-linked to input
#   F50..F54 option sweep: -save-temps/-X*/joined -o/-Wl,-o/cache paths
#   F60 ordinary build + rebuild sanity
#
# Every rejection case independently verifies: nonzero rc; correct
# diagnostic fragment; FULL filesystem snapshot (entry types, SHA-256,
# symlink targets, inode+nlink for regular files) unchanged before->after
# (WP1/alias-preflight precedent).
#
# NEGATIVE CONTROLS (FS_NEGCTL=1, default on): the PRE-FIX implementation
# (git show $FS_REF:driver/beebcc.py — v1.0.11 @ 2e37e5f) runs the
# F01/F02/F06c/F20/F40 fixtures in an ISOLATED disposable /tmp root
# (symlinked tools/targets/lib/build; the repo tree is NEVER modified) and
# MUST show the defects (F-11a clobber / F-11b misclassification / F-11a-via-
# implicit clobber / F-12 deleted include / F-13 wrong destination); the
# same fixtures re-run on the FIXED driver must reject / resolve correctly.
#
# Exit conventions (repo doctrine): 0 PASS / 1 FAIL / 3 PARTIAL
# (recorded UNAVAILABLE, never a pass). Builder-only: no emulator legs.
# Usage: sh tests/driver/run-fs-safety.sh < /dev/null
#        (override: FS_RUN=..., FS_NEGCTL=0, FS_REF=<rev>)
set -u

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${FS_RUN:-/tmp/opencode/beebcc-check/fs-safety-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac
NEGCTL="${FS_NEGCTL:-1}"
FS_REF="${FS_REF:-2e37e5f}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"
# Suite hygiene: no bytecode caches from driver/tool imports (suite-window
# integrity discipline; the driver importlib-loads tools/*.py).
export PYTHONDONTWRITEBYTECODE=1

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM"; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

BCLOG="$RUN/.last-driver.txt"
bc() {
    python3 "$DRIVER" "$@" < /dev/null > "$BCLOG" 2>&1
}

# snapshot DIR OUT — deterministic full-tree fingerprint (alias-preflight
# precedent): entry type, SHA-256 (regular), symlink target, inode+nlink
# (regular), directory structure, FIFO/device classification. Any
# before/after difference = the driver touched something it must not.
snapshot() {
    {
        find "$1" -mindepth 1 2>/dev/null | LC_ALL=C sort | while IFS= read -r e; do
            if [ -L "$e" ]; then
                printf 'LINK %s -> %s\n' "$e" "$(readlink "$e")"
            elif [ -d "$e" ]; then
                printf 'DIR %s\n' "$e"
            elif [ -p "$e" ]; then
                printf 'FIFO %s\n' "$e"
            elif [ -f "$e" ]; then
                printf 'FILE %s sha=%s ino=%s nlink=%s\n' "$e" \
                    "$(sha256sum "$e" | cut -d' ' -f1)" \
                    "$(stat -c '%i' "$e")" "$(stat -c '%h' "$e")"
            else
                printf 'OTHER %s\n' "$e"
            fi
        done
    } > "$2"
}

# check_reject CASE FRAG — the last bc must have: nonzero rc; the
# diagnostic fragment; snapshot $CASE.before == $CASE.after.
check_reject() {
    c=$1; frag=$2
    if [ "$RC" -eq 0 ]; then
        badl "$c: build SUCCEEDED — rejection missing"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
        return 1
    fi
    ok=1
    if grep -qi -- "$frag" "$BCLOG"; then
        :
    else
        badl "$c: rc=$RC but diagnostic lacks '$frag'"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
        ok=0
    fi
    snapshot "$RUN/$c" "$RUN/$c.after"
    if diff -u "$RUN/$c.before" "$RUN/$c.after" > "$RUN/$c.diff" 2>&1; then
        :
    else
        badl "$c: filesystem CHANGED by the rejected build (data-loss check)"
        sed 's/^/   /' "$RUN/$c.diff" >> "$SUM"
        ok=0
    fi
    [ "$ok" -eq 1 ] && pass "$c: rejected rc=$RC, diagnostic matches, filesystem byte-identical"
    return "$ok"
}

# check_build CASE LABEL [artifact paths relative to $RUN/CASE]
check_build() {
    c=$1; lbl=$2; shift 2
    if [ "$RC" -ne 0 ]; then
        badl "$lbl: build FAILED (rc=$RC)"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
        return 1
    fi
    ok=1
    for f in "$@"; do
        [ -s "$RUN/$c/$f" ] || { ok=0; badl "$lbl: missing/empty $f"; }
    done
    [ "$ok" -eq 1 ] && pass "$lbl: build OK; artifacts present: $*"
    return "$ok"
}

{
    echo "# fs-safety runner — $(date -u +%FT%TZ)"
    echo "# driver: $DRIVER; ref for negative control: $FS_REF"
    echo "# run dir: $RUN"
    echo "# verdict lines: PASS / FAIL / UNAVAILABLE."
} >> "$SUM"

# ---- 0. prerequisites (rule 7: validate paths BEFORE use) ------------------
prereq_ok=1
for t in "$DRIVER"; do
    [ -f "$t" ] || { fail "prereq missing: $t"; prereq_ok=0; }
done
[ -x "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang" ] || {
    prereq_ok=0
}
if [ "$prereq_ok" -ne 1 ]; then
    unav "prerequisites missing (driver, pinned clang) — all legs unavailable"
    note "RUNNER VERDICT: PARTIAL (exit 3)"
    exit 3
fi
pass "prereqs present (driver, pinned clang)"

# ============================================================================
# F-series F-11 — dependency destinations are planned outputs (never an
# unregistered write over an input/another artifact).
# ============================================================================

# ---- F01 F-11a exact repro: joined -MFdep.c over the input dep.c -----------
d=f01; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/dep.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD -MFdep.c dep.c -o dep.o); RC=$?
check_reject "$d" "input" || true
grep -q 'int main' "$RUN/$d/dep.c" && [ ! -e "$RUN/$d/dep.o" ] \
    && pass "F01: dep.c intact, dep.o never created" \
    || badl "F01: source/artifact state damaged"

# ---- F02 F-11b exact repro: separated -MF main.d is a destination ----------
d=f02; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -MMD -MF main.d -c main.c -o main.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F02: legitimate separated -MF build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/main.d" ] || { ok=0; badl "F02: main.d missing"; }
    grep -q '^main\.o: main\.c' "$RUN/$d/main.d" 2>/dev/null \
        || { ok=0; badl "F02: main.d content wrong: $(head -1 "$RUN/$d/main.d" 2>/dev/null)"; }
    [ -s "$RUN/$d/main.o" ] || { ok=0; badl "F02: main.o missing"; }
    grep -q 'int main' "$RUN/$d/main.c" || { ok=0; badl "F02: source damaged"; }
    [ "$ok" = 1 ] && pass "F02: separated -MF honoured: main.d='main.o: main.c', main.o built, source intact" \
        || true
fi

# ---- F03 joined -MF aliases a SECOND input ---------------------------------
d=f03; mkdir -p "$RUN/$d"
printf 'int a;\n' > "$RUN/$d/a.c"; printf 'int b;\n' > "$RUN/$d/b.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD -MFa.c -MP a.c b.c -o z.o); RC=$?
# -MFa.c with a.c ALSO an input: the dep destination aliases an input ->
# refuse before anything is written (pre-fix: clang wrote the dep file
# over a.c — the F-11a class).
check_reject "$d" "input" || true

# ---- F04 dep destination == primary -o --------------------------------------
d=f04; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD -MFm.o m.c -o m.o); RC=$?
check_reject "$d" "primary" || true

# ---- F05 -MT/-MQ values are target NAMES, never filesystem paths ------------
d=f05; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
(cd "$RUN/$d" && bc -MMD -MT MYTGT -MQ MYQTGT -MFm.d -c m.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F05: -MT/-MQ build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q '^MYTGT MYQTGT: m\.c' "$RUN/$d/m.d" 2>/dev/null \
        || { ok=0; badl "F05: dep targets wrong: $(head -1 "$RUN/$d/m.d" 2>/dev/null)"; }
    # the -MT/-MQ VALUES must not have been treated as paths anywhere:
    [ ! -e "$RUN/$d/MYTGT" ] && [ ! -e "$RUN/$d/MYQTGT" ] \
        || { ok=0; badl "F05: -MT/-MQ value created as a path"; }
    [ "$ok" = 1 ] && pass "F05: -MT/-MQ target names in dep content, no path side-effects" || true
fi

# ---- F06 implicit dep default: <input dir>/<input stem>.d -------------------
d=f06; mkdir -p "$RUN/$d/sub"; printf 'int q;\n' > "$RUN/$d/sub/q.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -c sub/q.c -o sub/q.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F06: implicit dep build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/sub/q.d" ] || { ok=0; badl "F06: sub/q.d missing (implicit default not planned)"; }
    grep -q '^sub/q\.o: .*q\.c' "$RUN/$d/sub/q.d" 2>/dev/null \
        || { ok=0; badl "F06: sub/q.d content wrong"; }
    grep -q 'int q' "$RUN/$d/sub/q.c" || { ok=0; badl "F06: source damaged"; }
    [ "$ok" = 1 ] && pass "F06: implicit dep default planned+written at sub/q.d" || true
fi
# stale implicit dep removed before rebuild (stale-output discipline)
printf 'STALE\n' > "$RUN/$d/sub/q.d"
(cd "$RUN/$d" && bc -MMD -c sub/q.c -o sub/q.o); RC=$?
[ "$RC" -eq 0 ] && ! grep -q STALE "$RUN/$d/sub/q.d" 2>/dev/null \
    && pass "F06b: stale implicit dep replaced (discipline)" \
    || badl "F06b: stale implicit dep not replaced"

# ---- F06c implicit dep dest is a SYMLINK -> refuse, target intact -----------
# (QA follow-up: the F-11a pattern via the IMPLICIT destination — clang
# writes <input>.d unguarded, GCC-consistent; the plan must refuse the
# symlinked dest like every other output.)
d=f06c; mkdir -p "$RUN/$d"
printf 'int d;\n' > "$RUN/$d/dep.c"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
ln -s dep.c "$RUN/$d/main.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MD main.c -o main.o); RC=$?
check_reject "$d" "symlink" || true
grep -q 'int d' "$RUN/$d/dep.c" && [ -L "$RUN/$d/main.d" ] \
    && pass "F06c: symlinked implicit dep dest refused, dep.c + link intact" \
    || badl "F06c: implicit-dest target damaged"

# ---- F06d regular implicit dest OVERWRITTEN + regenerated -------------------
# (Makefile semantics preserved: dep generation is the whole point.)
d=f06d; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'STALE\n' > "$RUN/$d/main.d"
(cd "$RUN/$d" && bc -c -MD main.c -o main.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F06d: regular implicit-dest build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q '^main\.o: main\.c' "$RUN/$d/main.d" 2>/dev/null \
        || { ok=0; badl "F06d: main.d not regenerated: $(head -1 "$RUN/$d/main.d" 2>/dev/null)"; }
    [ "$ok" = 1 ] && pass "F06d: regular implicit dest overwritten + regenerated (Makefile semantics)" || true
fi

# ---- F06e implicit dest == input -> refuse -----------------------------------
d=f06e; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/main.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MD main.d -o main.o); RC=$?
check_reject "$d" "input" || true

# ---- F06f implicit dest collides with the primary output -> refuse -----------
d=f06f; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD main.c -o main.d); RC=$?
check_reject "$d" "primary" || true

# ---- F06g stdout modes (-M/-MM alone) leave an existing <stem>.d alone -------
# (MEASURED clang: -M/-MM write deps to STDOUT — there is no implicit file
# dest to plan; planning one would delete a <stem>.d the build never
# regenerates — the over-deletion mirror of the F-11 class.)
for mode in -MM -M; do
    d=f06g; mkdir -p "$RUN/$d"
    printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
    printf 'KEEP\n' > "$RUN/$d/main.d"
    (cd "$RUN/$d" && bc -c $mode main.c -o main.o); RC=$?
    if [ "$RC" -ne 0 ]; then
        badl "F06g($mode): build FAILED (rc=$RC)"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
    elif [ "$(cat "$RUN/$d/main.d" 2>/dev/null)" = KEEP ]; then
        pass "F06g($mode): stdout mode leaves an existing main.d untouched"
    else
        badl "F06g($mode): stdout mode deleted/rewrote main.d"
    fi
done

# ---- F06h compile-only success message shows the OS-RESOLVED path -----------
d=f06h; mkdir -p "$RUN/$d/actual/sub"
ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -c main.c -o alias/../out.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F06h: build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q 'compile-only OK — .*/actual/out\.o' "$BCLOG" \
        || { ok=0; badl "F06h: message lacks the resolved path: $(grep 'compile-only OK' "$BCLOG")"; }
    [ -s "$RUN/$d/actual/out.o" ] \
        || { ok=0; badl "F06h: resolved output actual/out.o missing"; }
    [ "$ok" = 1 ] && pass "F06h: compile-only message reports the OS-resolved destination" || true
fi

# ---- F07 duplicate -MF rejected (clang silently takes the last) -------------
d=f07; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFx.d -MFy.d -c m.c -o m.o); RC=$?
check_reject "$d" "duplicate" || true

# ---- F08 -MF without -M* is inert (clang warns; nothing planned/written) ----
d=f08; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
printf 'KEEP\n' > "$RUN/$d/keep.d"
(cd "$RUN/$d" && bc -MFkeep.d -c m.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F08: inert -MF build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/keep.d" ] && [ "$(cat "$RUN/$d/keep.d")" = KEEP ] \
        || { ok=0; badl "F08: inert -MF value was deleted/overwritten"; }
    [ ! -e "$RUN/$d/m.d" ] || { ok=0; badl "F08: unexpected dep file"; }
    [ "$ok" = 1 ] && pass "F08: -MF without -M* inert (clang warns, no plan entry)" || true
fi

# ---- F09 -M* on a LINK build: explicit rejection, nothing written -----------
d=f09; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/l.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFl.d l.c -o l.bin); RC=$?
check_reject "$d" "compile-only" || true

# ---- F10 unknown -M* rejected ------------------------------------------------
d=f10; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MXYZ -c m.c -o m.o); RC=$?
check_reject "$d" "unsupported dependency" || true

# ---- F11 dep destination is a directory -------------------------------------
d=f11; mkdir -p "$RUN/$d/depdir"; printf 'KEEP\n' > "$RUN/$d/depdir/KEEP"
printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFdepdir -c m.c -o m.o); RC=$?
check_reject "$d" "director" || true

# ---- F12 dep destination is a dangling symlink -------------------------------
d=f12; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
ln -s nowhere "$RUN/$d/m.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFm.d -c m.c -o m.o); RC=$?
check_reject "$d" "symlink" || true

# ---- F13 dep destination hard-linked to the input ----------------------------
d=f13; mkdir -p "$RUN/$d"
printf 'int a;\n' > "$RUN/$d/a.c"
ln "$RUN/$d/a.c" "$RUN/$d/a.d"
printf 'int b;\n' > "$RUN/$d/b.c"
snapshot "$RUN/$d" "$RUN/$d.before"
# -MFa.d where a.d IS the input a.c (hard link, distinct paths, one inode):
# the dep destination aliases the input by filesystem identity -> refuse.
(cd "$RUN/$d" && bc -c -MMD -MFa.d a.c -o a.o); RC=$?
check_reject "$d" "input" || true

# ============================================================================
# F-series F-12 — file-bearing option values are protected inputs.
# ============================================================================

# ---- F20 F-12 exact repro: -include app.map with -o app.bin -----------------
d=f20; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/app.map"
printf 'int main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.map main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/app.map" \
    && pass "F20: app.map (the -include file) intact — collision refused" \
    || badl "F20: include file damaged"

# ---- F21 -include/-imacros honoured when NOT colliding ----------------------
d=f21; mkdir -p "$RUN/$d"
printf '#define USEV 7\n' > "$RUN/$d/inc.h"
printf '#define MACV 3\n' > "$RUN/$d/mac.h"
printf 'int main(void){return USEV + MACV;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include inc.h -imacros mac.h main.c -o app.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F21: non-colliding -include/-imacros build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    for f in app.bin app.elf app.map; do
        [ -s "$RUN/$d/$f" ] || { ok=0; badl "F21: missing $f"; }
    done
    # headers must survive (they are inputs, not artifacts):
    grep -q 'define USEV' "$RUN/$d/inc.h" && grep -q 'define MACV' "$RUN/$d/mac.h" \
        || { ok=0; badl "F21: header inputs damaged"; }
    # and the build must genuinely have used them (a missing include = fatal
    # clang error, so rc=0 IS the proof) — plus app.map here is the DERIVED
    # artifact, distinct from F20's collision:
    [ "$ok" = 1 ] && pass "F21: -include/-imacros honoured (rc=0), headers intact, derived set complete" || true
fi

# ---- F22..F26 -include collides with EVERY derived output type ---------------
# F22 .elf
d=f22; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.elf"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.elf main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
# F23 memory-report.json (fixed name)
d=f23; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/memory-report.json"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include memory-report.json main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
# F24 .img (disc build)
d=f24; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.img"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.img main.c -o app.ssd); RC=$?
check_reject "$d" "input" || true
# F25 .meta.json (disc build)
d=f25; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.meta.json"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.meta.json main.c -o app.ssd); RC=$?
check_reject "$d" "input" || true
# F26 .inf sidecar (disc build)
d=f26; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.inf"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.inf main.c -o app.ssd); RC=$?
check_reject "$d" "input" || true

# ---- F27 joined -include spelling is protected the same way ------------------
d=f27; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/app.map"
printf 'int main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -includeapp.map main.c -o app.bin); RC=$?
check_reject "$d" "input" || true

# ---- F28 -I search-path dirs are NOT file inputs ------------------------------
d=f28; mkdir -p "$RUN/$d/inc"; printf 'int q;\n' > "$RUN/$d/inc/q.c"
(cd "$RUN/$d" && bc -Iinc -c inc/q.c -o inc/q.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F28: build with -I dir + output inside it FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    pass "F28: -I dir values are not registered as file inputs (output inside the dir is fine)"
fi

# ---- F30 -include value == primary -o (compile-only) -------------------------
d=f30; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/x.o"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include x.o -c main.c -o x.o); RC=$?
check_reject "$d" "input" || true

# ============================================================================
# F-series F-13 — filesystem-order path resolution (OS semantics).
# ============================================================================

# ---- F40 F-13 exact repro: symlink parent + '..' -----------------------------
d=f40; mkdir -p "$RUN/$d/actual/sub"; ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL\n' > "$RUN/$d/app.ssd"
printf 'REQUESTED\n' > "$RUN/$d/actual/app.ssd"
(cd "$RUN/$d" && bc main.c -o alias/../app.ssd); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F40: OS-resolved build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    # ROOT app.ssd must be the SENTINEL (untouched), actual/app.ssd the disc:
    head -1 "$RUN/$d/app.ssd" 2>/dev/null | grep -q SENTINEL \
        || { ok=0; badl "F40: ROOT app.ssd overwritten (lexical collapse — the defect)"; }
    head -c 6 "$RUN/$d/actual/app.ssd" 2>/dev/null | grep -q BEEBCC \
        || { ok=0; badl "F40: actual/app.ssd not written (OS-resolved destination missed)"; }
    [ -s "$RUN/$d/actual/app.elf" ] && [ -s "$RUN/$d/actual/app.map" ] \
        || { ok=0; badl "F40: derived set not in the resolved dir"; }
    [ -s "$RUN/$d/actual/memory-report.json" ] \
        || { ok=0; badl "F40: report not in the resolved dir"; }
    [ "$ok" = 1 ] && pass "F40: destination resolved in filesystem order — actual/app.ssd written, ROOT SENTINEL intact" || true
fi

# ---- F41 chained symlink parents ----------------------------------------------
# l2 -> l1 -> realdir/sub: '..' through the chain resolves (OS order) to
# realdir — the lexical collapse would land f.bin at the case root instead.
d=f41; mkdir -p "$RUN/$d/realdir/sub"
ln -s realdir/sub "$RUN/$d/l1"; ln -s l1 "$RUN/$d/l2"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc main.c -o l2/../f.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F41: chained-parent build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/realdir/f.bin" ] || { ok=0; badl "F41: realdir/f.bin missing"; }
    [ ! -e "$RUN/$d/f.bin" ] || { ok=0; badl "F41: lexical-location f.bin created"; }
    [ "$ok" = 1 ] && pass "F41: chained symlink parents resolved in filesystem order" || true
fi

# ---- F42 final-component output symlink still refused ------------------------
d=f42; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/real.bin"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
ln -s real.bin "$RUN/$d/t.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o t.bin); RC=$?
check_reject "$d" "symlink" || true
[ "$(cat "$RUN/$d/real.bin" 2>/dev/null)" = "KEEP" ] \
    && pass "F42: symlinked primary refused, target untouched" \
    || badl "F42: symlinked-primary target damaged"

# ---- F43 dangling final-component symlink refused ----------------------------
d=f43; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
ln -s nowhere43 "$RUN/$d/t.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o t.bin); RC=$?
check_reject "$d" "symlink" || true

# ---- F44 plain '..' WITHOUT symlinks behaves as before -----------------------
d=f44; mkdir -p "$RUN/$d/out"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc main.c -o out/../x.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F44: plain-.. build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/x.bin" ] || { ok=0; badl "F44: x.bin missing"; }
    [ ! -e "$RUN/$d/out/x.bin" ] || { ok=0; badl "F44: unexpected out/x.bin"; }
    [ "$ok" = 1 ] && pass "F44: plain '..' (no symlink) resolved as expected" || true
fi

# ---- F45 fs-order input alias: output '..' through a symlink resolves onto
#      the input (WP1 protection applied to filesystem-order paths) ----------
# Compile-only (-c accepts any output extension): -o alias/../in.c resolves
# (OS order: alias -> actual/sub, '..' -> actual) onto the input actual/in.c.
d=f45; mkdir -p "$RUN/$d/actual/sub"
ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/actual/in.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c actual/in.c -o alias/../in.c); RC=$?
check_reject "$d" "input" || true

# ---- F46 dep destination through a symlink parent with '..' ------------------
d=f46; mkdir -p "$RUN/$d/actual/sub"
ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
(cd "$RUN/$d" && bc -MMD -MF alias/../dep.d -c m.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F46: dep-through-symlink build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    # clang resolves the -MF value in OS order too: actual/dep.d:
    [ -s "$RUN/$d/actual/dep.d" ] || { ok=0; badl "F46: actual/dep.d missing (plan/clang destination mismatch)"; }
    [ ! -e "$RUN/$d/dep.d" ] || { ok=0; badl "F46: lexical-location dep.d created"; }
    [ "$ok" = 1 ] && pass "F46: dep destination planned+written at the OS-resolved location (actual/dep.d)" || true
fi

# ============================================================================
# Option-sweep rejections (unsafe/passthrough-escape options: loud, never
# silent — audit: "explicitly reject unsafe unsupported options").
# ============================================================================

# ---- F50 -save-temps / cache-writing options ---------------------------------
for opt in "-save-temps" "-index-store-path=/tmp/x" "-fmodules-cache-path=/tmp/x"; do
    d=f50; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
    snapshot "$RUN/$d" "$RUN/$d.before"
    (cd "$RUN/$d" && bc $opt -c m.c -o m.o); RC=$?
    check_reject "$d" "unsupported file-writing" || true
done

# ---- F51 -Xclang/-Xassembler/-Xlinker escape hatches --------------------------
for opt in "-Xclang" "-Xassembler" "-Xlinker"; do
    d=f51; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
    snapshot "$RUN/$d" "$RUN/$d.before"
    (cd "$RUN/$d" && bc $opt -foo -c m.c -o m.o); RC=$?
    check_reject "$d" "escape hatches" || true
done

# ---- F52 joined -oFILE rejected (would bypass the artifact plan) --------------
d=f52; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -oOUT.bin m.c); RC=$?
check_reject "$d" "separated spelling" || true

# ---- F53 -Wl,-o/--output reserved (linker output must not compete) ------------
d=f53; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Wl,-oSMUG m.c -o m.bin); RC=$?
check_reject "$d" "OUTPUT flag" || true
snapshot "$RUN/$d" "$RUN/$d.before2"
(cd "$RUN/$d" && bc -Wl,--output=SMUG2 m.c -o m.bin); RC=$?
check_reject "$d" "OUTPUT flag" || true
# the pre-existing -Wl,-Map reservation must still hold:
(cd "$RUN/$d" && bc -Wl,-Map=x.map m.c -o m.bin); RC=$?
check_reject "$d" "reserves the linker map" || true

# ---- F60 ordinary build + rebuild sanity --------------------------------------
d=f60; mkdir -p "$RUN/$d/out"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b -mmode=7 -O0 main.c -o out/t.bin); RC=$?
check_build f60 F60 out/t.bin out/t.bin.inf out/t.elf out/t.map \
    out/memory-report.json || true
(cd "$RUN/$d" && bc -mtarget=model-b -mmode=7 -O0 main.c -o out/t.bin); RC=$?
check_build f60 F60-rebuild out/t.bin out/t.bin.inf out/t.elf out/t.map \
    out/memory-report.json || true

# ============================================================================
# Negative controls: the PRE-FIX impl (v1.0.11 @ $FS_REF) must SHOW the
# defects; the fixed impl must reject/resolve correctly on the same fixtures.
# ============================================================================
if [ "$NEGCTL" = 1 ]; then
    note
    note "== NEGATIVE CONTROLS: pre-fix ($FS_REF) implementation =="
    NEG="$RUN/negctl"
    rm -rf "$NEG"; mkdir -p "$NEG/driver"
    if ! git -C "$ROOT" show "$FS_REF:driver/beebcc.py" \
            > "$NEG/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $FS_REF:driver/beebcc.py failed"
    else
        # Isolated root: the old driver's ROOT-relative reads (manifest,
        # tools, clang) resolve through symlinks to the REAL repo dirs —
        # the repo tree itself is never written (WP1/alias-preflight precedent).
        ln -s "$ROOT/tools" "$NEG/tools"
        ln -s "$ROOT/targets" "$NEG/targets"
        ln -s "$ROOT/lib" "$NEG/lib"
        ln -s "$ROOT/build" "$NEG/build"
        oldbc() {
            python3 "$NEG/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg-last.txt" 2>&1
        }
        # N-F01: F-11a — old impl must CLOBBER dep.c with the dep file.
        n="$NEG/fix-f01"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/dep.c"
        (cd "$n" && oldbc -c -MMD -MFdep.c dep.c -o dep.o); RC=$?
        if [ "$RC" -eq 0 ] && ! grep -q 'int main' "$n/dep.c" 2>/dev/null; then
            pass "N-F01: pre-fix impl rc=0 and CLOBBERED dep.c with the dep file — F-11a reproduced"
        else
            badl "N-F01: pre-fix impl did NOT clobber dep.c (rc=$RC) — defect NOT reproduced"
        fi
        # N-F02: F-11b — old impl must misclassify the separated -MF value.
        n="$NEG/fix-f02"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        (cd "$n" && oldbc -MMD -MF main.d -c main.c -o main.o); RC=$?
        if [ "$RC" -ne 0 ] && ! [ -s "$n/main.d" ]; then
            pass "N-F02: pre-fix impl failed on the separated -MF value (main.d misclassified as input) — F-11b reproduced"
        else
            badl "N-F02: pre-fix impl handled -MF main.d correctly (rc=$RC) — defect NOT reproduced"
        fi
        # N-F20: F-12 — old impl must DELETE the -include file.
        n="$NEG/fix-f20"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/app.map"
        printf 'int main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && oldbc -include app.map main.c -o app.bin); RC=$?
        if [ ! -e "$n/app.map" ]; then
            pass "N-F20: pre-fix impl DELETED the -include file app.map (compile fails) — F-12 reproduced"
        else
            badl "N-F20: pre-fix impl preserved app.map — defect NOT reproduced"
        fi
        # N-F40: F-13 — old impl must overwrite the ROOT app.ssd (wrong dest).
        n="$NEG/fix-f40"; mkdir -p "$n/actual/sub"
        ln -s actual/sub "$n/alias"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL\n' > "$n/app.ssd"
        printf 'REQUESTED\n' > "$n/actual/app.ssd"
        (cd "$n" && oldbc main.c -o alias/../app.ssd); RC=$?
        if ! head -1 "$n/app.ssd" 2>/dev/null | grep -q SENTINEL \
           && [ "$(cat "$n/actual/app.ssd" 2>/dev/null)" = "REQUESTED" ]; then
            pass "N-F40: pre-fix impl overwrote ROOT app.ssd, left actual/app.ssd untouched — F-13 reproduced"
        else
            badl "N-F40: pre-fix impl resolved the destination correctly — defect NOT reproduced"
        fi
        # (N-F45 deliberately absent: the F45 fixture is a PARITY case —
        # the pre-fix preflight canon (realpath) already caught that alias;
        # the true pre-fix defects are F-11a/F-11b/F-12/F-13 above.)
        # N-F06c: implicit dep dest symlinked at an input — the pre-fix
        # impl passes -MD through opaquely and clang writes THROUGH the
        # link (the F-11a pattern via the implicit destination).
        n="$NEG/fix-f06c"; mkdir -p "$n"
        printf 'int d;\n' > "$n/dep.c"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        ln -s dep.c "$n/main.d"
        (cd "$n" && oldbc -c -MD main.c -o main.o); RC=$?
        if [ "$RC" -eq 0 ] && ! grep -q 'int d' "$n/dep.c" 2>/dev/null; then
            pass "N-F06c: pre-fix impl rc=0 and CLOBBERED dep.c through the symlinked implicit dest — F-11a-via-implicit reproduced"
        else
            badl "N-F06c: pre-fix impl did NOT clobber dep.c (rc=$RC) — defect NOT reproduced"
        fi
        # RE-F06c: fixed impl refuses, target intact.
        n="$NEG/re-f06c"; mkdir -p "$n"
        printf 'int d;\n' > "$n/dep.c"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        ln -s dep.c "$n/main.d"
        (cd "$n" && bc -c -MD main.c -o main.o); RC=$?
        if [ "$RC" -ne 0 ] && grep -q 'int d' "$n/dep.c" 2>/dev/null; then
            pass "RE-F06c: fixed impl refuses, dep.c intact"
        else
            badl "RE-F06c: fixed impl misbehaved (rc=$RC)"
        fi
        # Same fixtures on the FIXED driver: correct behaviour.
        # F01: reject, source intact.
        n="$NEG/re-f01"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/dep.c"
        (cd "$n" && bc -c -MMD -MFdep.c dep.c -o dep.o); RC=$?
        if [ "$RC" -ne 0 ] && grep -q 'int main' "$n/dep.c" 2>/dev/null; then
            pass "RE-F01: fixed impl rejects, dep.c intact"
        else
            badl "RE-F01: fixed impl misbehaved (rc=$RC)"
        fi
        # F02: succeed, dep file correct.
        n="$NEG/re-f02"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        (cd "$n" && bc -MMD -MF main.d -c main.c -o main.o); RC=$?
        if [ "$RC" -eq 0 ] && grep -q '^main\.o: main\.c' "$n/main.d" 2>/dev/null; then
            pass "RE-F02: fixed impl builds, main.d correct"
        else
            badl "RE-F02: fixed impl misbehaved (rc=$RC)"
        fi
        # F20: reject, include intact.
        n="$NEG/re-f20"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/app.map"
        printf 'int main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && bc -include app.map main.c -o app.bin); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/app.map" ]; then
            pass "RE-F20: fixed impl rejects, app.map intact"
        else
            badl "RE-F20: fixed impl misbehaved (rc=$RC)"
        fi
        # F40: OS-resolved destination, ROOT sentinel intact.
        n="$NEG/re-f40"; mkdir -p "$n/actual/sub"
        ln -s actual/sub "$n/alias"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL\n' > "$n/app.ssd"
        printf 'REQUESTED\n' > "$n/actual/app.ssd"
        (cd "$n" && bc main.c -o alias/../app.ssd); RC=$?
        if [ "$RC" -eq 0 ] && head -1 "$n/app.ssd" 2>/dev/null | grep -q SENTINEL \
           && head -c 6 "$n/actual/app.ssd" 2>/dev/null | grep -q BEEBCC; then
            pass "RE-F40: fixed impl writes the OS-resolved destination, ROOT sentinel intact"
        else
            badl "RE-F40: fixed impl misbehaved (rc=$RC)"
        fi
    fi
fi

note
if [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL ($fail)"
    exit 1
elif [ "$unavail" -ne 0 ]; then
    note "RUNNER VERDICT: PARTIAL ($unavail unavailable)"
    exit 3
else
    note "RUNNER VERDICT: PASS"
    exit 0
fi