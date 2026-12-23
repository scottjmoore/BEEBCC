#!/bin/sh
# tests/driver/run-alias-preflight.sh — audit follow-up WP1 regression suite:
# driver preflight input/output ALIAS data-loss defect (HIGH).
#
# The defect (BEEBCC-Audit-1.0.4 follow-up): preflight_outputs() compared
# paths with os.path.abspath() — purely lexical, symlinks NOT resolved:
#   echo 'int x;' > real.c; ln -s real.c source.c
#   beebcc -c source.c -o real.c
# deleted real.c, leaving source.c dangling. The fix canonicalises with
# os.path.realpath (symlinks INCLUDING parent directories) and double-checks
# filesystem identity with device+inode (hard links).
#
# Cases (audit table A01-A20) — isolated disposable /tmp fixtures ONLY,
# NEVER destructive against actual project sources (repo files are only
# READ as fixture material and copied into the run dir):
#   A01 identical paths            A11 derived artifact aliases input
#   A02 relative-vs-absolute       A12 two outputs share an inode
#   A03 input symlink -> output    A13 FIFO output (no blocking)
#   A04 output symlink -> input    A14 late collision preserves siblings
#   A05 hard links                 A15 ordinary successful rebuild
#   A06 parent-directory symlink   A16 legitimate input symlink + output
#   A07 chained symlinks           A17 compile-only (-S) alias collision
#   A08 dangling output symlink    A18 assembly-only (-S) alias collision
#   A09 output is a directory      A19 multiple TUs, one aliased
#   A10 derived map is a directory A20 legacy staging dir preserved
#
# B-series (v1.0.11 output-corruption defect, audit of ee3051e HIGH):
# preflight_outputs() ran canonical-path DEDUP before the symlink refusal,
# so a DERIVED sidecar symlink pointing at the primary (app.inf -> app.bin)
# canonicalised to primary_c, hit the dedup `continue`, and the .inf writer
# wrote THROUGH the link — silent primary corruption, exit 0 (all four
# formats). Fix: symlink refusal BEFORE dedup, every path.
#   B01 .inf symlink -> primary (.bin, absent)   B07 .img.inf -> primary (.ssd)
#   B02 .inf symlink -> primary (.bin, existing) B08 .rom.inf -> primary (.rom)
#   B03 .inf symlink -> primary (.ssd)           B09 chained sidecar links
#   B04 .inf symlink -> primary (.adl)           B10 sidecar hard link -> primary
#   B05 .inf symlink -> primary (.rom)           B11 ordinary build + truthful CRC
#   B06 .bin.inf -> primary (.bin)               B12 primary itself a symlink
# B13 dangling derived sidecar link (preservation).
#
# Every rejection case independently verifies: nonzero rc; correct
# diagnostic fragment; FULL filesystem snapshot (entry types, SHA-256,
# symlink targets, inode+nlink for regular files) unchanged before->after
# (covers: contents intact, directory structure intact, link relationships
# preserved, no earlier sibling removed, no unexpected artifacts or
# .beebcc-* staging residue — any new/changed/missing entry fails the diff).
#
# NEGATIVE CONTROLS (ALIAS_NEGCTL=1, default on): the PRE-FIX implementation
# (git show $ALIAS_NEGCTL_REF:driver/beebcc.py — the abspath version) runs
# the A03/A05/A06 fixtures in an ISOLATED disposable /tmp root (symlinked
# tools/targets/lib/build; the repo tree is NEVER modified) and MUST show
# the data loss (proof the defect was real and that this suite's
# snapshot-diff verification detects it); the same fixtures re-run on the
# FIXED driver must stay intact. The B-series negative control
# (ALIAS_B_NEGCTL=1, default on, $ALIAS_B_REF — default ee3051e) does the
# same for the output-corruption defect: the PRE-FIX impl MUST show the
# primary clobbered by .inf text (rc=0); the FIXED impl must reject.
#
# Exit conventions (repo doctrine): 0 PASS / 1 FAIL / 3 PARTIAL
# (recorded UNAVAILABLE, never a pass). Builder-only: no emulator legs.
# Usage: sh tests/driver/run-alias-preflight.sh < /dev/null
#        (override: ALIAS_RUN=..., ALIAS_NEGCTL=0, ALIAS_NEGCTL_REF=<rev>,
#         ALIAS_B_NEGCTL=0, ALIAS_B_REF=<rev>)
set -u

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
HELLO_SRC="$ROOT/tests/m1/hello.c"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${ALIAS_RUN:-/tmp/opencode/beebcc-check/alias-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac
NEGCTL="${ALIAS_NEGCTL:-1}"
NEGCTL_REF="${ALIAS_NEGCTL_REF:-9b650a9c5e374e4a4ee1c65a97514063891a9d83}"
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
bc_to() {   # bc with a 30s guard — A13: a FIFO rejection must NEVER block
    if command -v timeout >/dev/null 2>&1; then
        timeout 30 python3 "$DRIVER" "$@" < /dev/null > "$BCLOG" 2>&1
    else
        python3 "$DRIVER" "$@" < /dev/null > "$BCLOG" 2>&1
    fi
}

# snapshot DIR OUT — deterministic full-tree fingerprint: entry type,
# SHA-256 (regular), symlink target, inode+nlink (regular), directory
# structure, FIFO/device classification. Any before/after difference =
# the driver touched something it must not.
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

# check_reject CASE FRAG — the last bc/bc_to must have: nonzero rc; the
# diagnostic fragment; snapshot $CASE.before == $CASE.after (byte-identical
# contents, structure, links, inodes; no siblings lost; no residue).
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

# check_build DIR LABEL — the last bc must succeed and leave the expected
# artifacts under $RUN/DIR (existence only; content is covered by other
# suites' gates). Remaining args: artifact paths relative to $RUN/DIR.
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
    echo "# alias-preflight runner — $(date -u +%FT%TZ)"
    echo "# driver: $DRIVER; ref for negative control: $NEGCTL_REF"
    echo "# run dir: $RUN"
    echo "# verdict lines: PASS / FAIL / UNAVAILABLE."
} >> "$SUM"

# ---- 0. prerequisites (rule 7: validate paths BEFORE use) ------------------
prereq_ok=1
for t in "$DRIVER" "$HELLO_SRC"; do
    [ -f "$t" ] || { fail "prereq missing: $t"; prereq_ok=0; }
done
[ -x "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang" ] || {
    # The driver checks the pinned clang BEFORE preflight — without it no
    # case (reject or build) can reach the code under test.
    prereq_ok=0
}
if [ "$prereq_ok" -ne 1 ]; then
    unav "prerequisites missing (driver, hello fixture, pinned clang) — all legs unavailable"
    note "RUNNER VERDICT: PARTIAL (exit 3)"
    exit 3
fi
pass "prereqs present (driver, hello fixture, pinned clang)"

HELLO() { cp "$HELLO_SRC" "$RUN/$1/hello.c"; }   # fixture copy per case dir

# ---- A01 identical paths (compile-only) ------------------------------------
d=a01; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/src.c"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/src.c" -o "$RUN/$d/src.c"; RC=$?
check_reject "$d" "input" || true

# ---- A02 relative-vs-absolute same input -----------------------------------
d=a02; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/src.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -O0 -c src.c -o "$RUN/$d/src.c"); RC=$?
check_reject "$d" "input" || true

# ---- A03 input symlink -> output (the director's repro) ---------------------
d=a03; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/real.c"
ln -s real.c "$RUN/$d/source.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -O0 -c source.c -o real.c); RC=$?
check_reject "$d" "input" || true

# ---- A04 output symlink -> input --------------------------------------------
d=a04; mkdir -p "$RUN/$d/out"; printf 'int x;\n' > "$RUN/$d/src.c"
ln -s ../src.c "$RUN/$d/out/t4.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/src.c" -o "$RUN/$d/out/t4.bin"; RC=$?
# Fragment 'input': an output symlink pointing AT AN INPUT is caught by the
# canonical-alias layer (realpath resolves the link to the input) — a MORE
# specific diagnostic than the generic symlink refusal (which covers links
# to non-input targets, e.g. A08's dangling link and audit f1.4).
check_reject "$d" "input" || true

# ---- A05 hard links (input <-> output, -c) ----------------------------------
d=a05; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/real.c"
ln "$RUN/$d/real.c" "$RUN/$d/alias.c"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/alias.c" -o "$RUN/$d/real.c"; RC=$?
check_reject "$d" "input" || true

# ---- A06 parent-directory symlink alias -------------------------------------
d=a06; mkdir -p "$RUN/$d/dirA"; printf 'int x;\n' > "$RUN/$d/dirA/real.c"
ln -s dirA "$RUN/$d/dirB"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/dirB/real.c" -o "$RUN/$d/dirA/real.c"; RC=$?
check_reject "$d" "input" || true

# ---- A07 chained symlinks (leaf -> mid -> real) -----------------------------
d=a07; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/real.c"
ln -s real.c "$RUN/$d/mid.c"; ln -s mid.c "$RUN/$d/leaf.c"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/leaf.c" -o "$RUN/$d/real.c"; RC=$?
check_reject "$d" "input" || true

# ---- A08 dangling output symlink --------------------------------------------
d=a08; mkdir -p "$RUN/$d/out"; printf 'int x;\n' > "$RUN/$d/src.c"
ln -s nowhere "$RUN/$d/out/t8.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/src.c" -o "$RUN/$d/out/t8.bin"; RC=$?
check_reject "$d" "symlink" || true
[ -L "$RUN/$d/out/t8.bin" ] && [ ! -e "$RUN/$d/out/nowhere" ] \
    && pass "A08: dangling link untouched, 'nowhere' never created" \
    || badl "A08: dangling link state damaged"

# ---- A09 output is an existing directory -----------------------------------
d=a09; mkdir -p "$RUN/$d/out/t9.bin"; printf 'KEEP\n' > "$RUN/$d/out/t9.bin/KEEP"
printf 'int x;\n' > "$RUN/$d/src.c"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -c "$RUN/$d/src.c" -o "$RUN/$d/out/t9.bin"; RC=$?
check_reject "$d" "director" || true

# ---- A10 derived map path is a directory (link build) ------------------------
d=a10; mkdir -p "$RUN/$d/out/t10.map"; printf 'KEEP\n' > "$RUN/$d/out/t10.map/KEEP"
printf 'OLD\n' > "$RUN/$d/out/t10.bin"; HELLO a10
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t10.bin"; RC=$?
check_reject "$d" "director" || true

# ---- A11 derived artifact aliases an input (hard link) -----------------------
d=a11; mkdir -p "$RUN/$d/out"; HELLO a11
ln "$RUN/$d/hello.c" "$RUN/$d/out/t11.map"
printf 'OLD\n' > "$RUN/$d/out/t11.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t11.bin"; RC=$?
check_reject "$d" "input" || true

# ---- A12 two outputs share an inode (derived pair hard link) -----------------
d=a12; mkdir -p "$RUN/$d/out"; printf 'A\n' > "$RUN/$d/out/t12.bin"
ln "$RUN/$d/out/t12.bin" "$RUN/$d/out/t12.elf"; HELLO a12
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t12.bin"; RC=$?
check_reject "$d" "same file" || true

# ---- A13 FIFO output — rejected WITHOUT blocking -----------------------------
d=a13; mkdir -p "$RUN/$d/out"; printf 'int x;\n' > "$RUN/$d/src.c"
mkfifo "$RUN/$d/out/t13.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
bc_to -mtarget=model-b -O0 -c "$RUN/$d/src.c" -o "$RUN/$d/out/t13.bin"; RC=$?
check_reject "$d" "regular file" || true
[ -p "$RUN/$d/out/t13.bin" ] \
    && pass "A13: FIFO still a FIFO, driver never blocked on it" \
    || badl "A13: FIFO state damaged"

# ---- A14 late preflight collision preserves ALL siblings ---------------------
# report_final is LAST in the destination list: its directory collision must
# reject before the earlier siblings (t14.bin, t14.map) are removed.
d=a14; mkdir -p "$RUN/$d/out/memory-report.json"
printf 'KEEP\n' > "$RUN/$d/out/memory-report.json/KEEP"
printf 'OLD\n' > "$RUN/$d/out/t14.bin"; printf 'OLD\n' > "$RUN/$d/out/t14.map"
HELLO a14
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t14.bin"; RC=$?
check_reject "$d" "director" || true

# ---- A15 ordinary successful rebuild passes ---------------------------------
d=a15; mkdir -p "$RUN/$d/out"; HELLO a15
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t15.bin"; RC=$?
check_build a15 A15 out/t15.bin out/t15.bin.inf out/t15.elf out/t15.map \
    out/memory-report.json || true
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t15.bin"; RC=$?
check_build a15 A15-rebuild out/t15.bin out/t15.bin.inf out/t15.elf out/t15.map \
    out/memory-report.json || true

# ---- A16 legitimate input symlink + independent output passes ----------------
d=a16; mkdir -p "$RUN/$d/out"; HELLO a16
ln -s hello.c "$RUN/$d/link.c"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/link.c" -o "$RUN/$d/out/t16.bin"; RC=$?
check_build a16 A16 out/t16.bin out/t16.bin.inf out/t16.elf out/t16.map \
    out/memory-report.json || true
[ -L "$RUN/$d/link.c" ] && [ "$(readlink "$RUN/$d/link.c")" = hello.c ] \
    && pass "A16: legitimate input symlink intact" \
    || badl "A16: input symlink damaged"

# ---- A17 compile-only (-S) alias collision via hard link ---------------------
d=a17; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/src.c"
ln "$RUN/$d/src.c" "$RUN/$d/alias.c"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -S "$RUN/$d/alias.c" -o "$RUN/$d/src.c"; RC=$?
check_reject "$d" "input" || true

# ---- A18 assembly-only (-S) alias collision via input symlink ---------------
d=a18; mkdir -p "$RUN/$d"; printf 'int x;\n' > "$RUN/$d/src.c"
ln -s src.c "$RUN/$d/link.c"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -O0 -S "$RUN/$d/link.c" -o "$RUN/$d/src.c"; RC=$?
check_reject "$d" "input" || true

# ---- A19 multiple TUs with one aliased ---------------------------------------
d=a19; mkdir -p "$RUN/$d/out"; printf 'int a;\n' > "$RUN/$d/a.c"
printf 'int b;\n' > "$RUN/$d/b.c"
ln "$RUN/$d/a.c" "$RUN/$d/out/t19.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/a.c" "$RUN/$d/b.c" \
    -o "$RUN/$d/out/t19.bin"; RC=$?
check_reject "$d" "input" || true

# ---- A20 existing user-owned legacy staging directory preserved --------------
d=a20; mkdir -p "$RUN/$d/out/.beebcc-t20.stage"
printf 'KEEP\n' > "$RUN/$d/out/.beebcc-t20.stage/KEEP"; HELLO a20
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t20.bin"; RC=$?
if [ "$RC" -ne 0 ]; then
    badl "A20: build with legacy stage sentinel failed (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
elif [ -f "$RUN/$d/out/.beebcc-t20.stage/KEEP" ] \
     && [ "$(find "$RUN/$d/out" -maxdepth 1 -name '.beebcc-t20*' | wc -l)" -eq 1 ]; then
    pass "A20: legacy .beebcc-t20.stage sentinel survives; no staging residue"
else
    badl "A20: legacy sentinel lost or staging residue left behind"
fi

# ============================================================================
# B-series — v1.0.11 output-corruption defect (derived sidecar symlink ->
# primary output bypassed the symlink check via canonical dedup).
# ============================================================================

# ---- B01 .inf symlink -> primary, .bin format, primary ABSENT ---------------
d=b01; mkdir -p "$RUN/$d/out"; HELLO b01
ln -s t1.bin "$RUN/$d/out/t1.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t1.bin"; RC=$?
check_reject "$d" "symlink" || true
[ -L "$RUN/$d/out/t1.inf" ] && [ ! -e "$RUN/$d/out/t1.bin" ] \
    && pass "B01: link intact, primary never created" \
    || badl "B01: link/primary state damaged"

# ---- B02 .inf symlink -> primary, .bin format, primary EXISTS (old content) --
d=b02; mkdir -p "$RUN/$d/out"; HELLO b02
printf 'OLD CONTENT\n' > "$RUN/$d/out/t2.bin"
ln -s t2.bin "$RUN/$d/out/t2.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t2.bin"; RC=$?
check_reject "$d" "symlink" || true
[ "$(cat "$RUN/$d/out/t2.bin" 2>/dev/null)" = "OLD CONTENT" ] \
    && pass "B02: existing primary content untouched" \
    || badl "B02: existing primary clobbered"

# ---- B03 .inf symlink -> primary, .ssd format --------------------------------
d=b03; mkdir -p "$RUN/$d/out"; HELLO b03
ln -s t3.ssd "$RUN/$d/out/t3.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t3.ssd"; RC=$?
check_reject "$d" "symlink" || true

# ---- B04 .inf symlink -> primary, .adl format --------------------------------
d=b04; mkdir -p "$RUN/$d/out"; HELLO b04
ln -s t4.adl "$RUN/$d/out/t4.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=master128 -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t4.adl"; RC=$?
check_reject "$d" "symlink" || true

# ---- B05 .inf symlink -> primary, .rom format --------------------------------
d=b05; mkdir -p "$RUN/$d/out"; HELLO b05
ln -s t5.rom "$RUN/$d/out/t5.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=master128 -O0 -mrom-workspace=0x4000:0x1000 \
    "$RUN/$d/hello.c" -o "$RUN/$d/out/t5.rom"; RC=$?
check_reject "$d" "symlink" || true

# ---- B06 format-specific sidecar: .bin.inf -> primary ------------------------
d=b06; mkdir -p "$RUN/$d/out"; HELLO b06
ln -s t6.bin "$RUN/$d/out/t6.bin.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t6.bin"; RC=$?
check_reject "$d" "symlink" || true

# ---- B07 format-specific sidecar: .img.inf -> primary (.ssd) -----------------
d=b07; mkdir -p "$RUN/$d/out"; HELLO b07
ln -s t7.ssd "$RUN/$d/out/t7.img.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t7.ssd"; RC=$?
check_reject "$d" "symlink" || true

# ---- B08 format-specific sidecar: .rom.inf -> primary (.rom) -----------------
d=b08; mkdir -p "$RUN/$d/out"; HELLO b08
ln -s t8.rom "$RUN/$d/out/t8.rom.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=master128 -O0 -mrom-workspace=0x4000:0x1000 \
    "$RUN/$d/hello.c" -o "$RUN/$d/out/t8.rom"; RC=$?
check_reject "$d" "symlink" || true

# ---- B09 chained sidecar symlinks (t9.inf -> t9.mid -> t9.bin) ---------------
d=b09; mkdir -p "$RUN/$d/out"; HELLO b09
ln -s t9.bin "$RUN/$d/out/t9.mid"; ln -s t9.mid "$RUN/$d/out/t9.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t9.bin"; RC=$?
check_reject "$d" "symlink" || true

# ---- B10 sidecar HARD LINK -> primary (distinct paths, same destination;
#      non-symlink canon/inode collision must still die as conflicting) -------
d=b10; mkdir -p "$RUN/$d/out"; HELLO b10
printf 'OLD\n' > "$RUN/$d/out/t10.bin"
ln "$RUN/$d/out/t10.bin" "$RUN/$d/out/t10.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t10.bin"; RC=$?
check_reject "$d" "same file" || true

# ---- B11 ordinary build passes AND the .inf CRC is truthful ------------------
d=b11; mkdir -p "$RUN/$d/out"; HELLO b11
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t11.bin"; RC=$?
if [ "$RC" -ne 0 ]; then
    badl "B11: ordinary .bin build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    for f in t11.bin t11.elf t11.map t11.inf t11.bin.inf memory-report.json; do
        [ -s "$RUN/$d/out/$f" ] || { ok=0; badl "B11: missing/empty $f"; }
    done
    # CRC-16/CCITT-FALSE over the ACTUAL image bytes must equal the .inf field
    inf_crc=$(sed -n 's/.*CRC=\(....\).*/\1/p' "$RUN/$d/out/t11.inf" | head -1)
    real_crc=$(python3 - "$RUN/$d/out/t11.bin" <<'EOF'
import sys
crc = 0xFFFF
for b in open(sys.argv[1], "rb").read():
    crc ^= b << 8
    for _ in range(8):
        crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
print("%04X" % crc)
EOF
)
    [ -n "$inf_crc" ] && [ "$inf_crc" = "$real_crc" ] \
        && pass "B11: build OK, artifacts present, .inf CRC=$inf_crc truthful (matches image)" \
        || { ok=0; badl "B11: .inf CRC $inf_crc != image CRC $real_crc"; }
    cmp -s "$RUN/$d/out/t11.inf" "$RUN/$d/out/t11.bin.inf" \
        && pass "B11: mmb twin matches FILE.inf" \
        || { ok=0; badl "B11: t11.bin.inf twin mismatch"; }
    [ "$ok" = 1 ] && pass "B11: artifact set sane" || true
fi

# ---- B12 the PRIMARY -o itself is a symlink (every path, not just derived) ---
d=b12; mkdir -p "$RUN/$d/out"; HELLO b12
printf 'KEEP\n' > "$RUN/$d/out/real12.bin"
ln -s real12.bin "$RUN/$d/out/t12.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t12.bin"; RC=$?
check_reject "$d" "symlink" || true
[ "$(cat "$RUN/$d/out/real12.bin" 2>/dev/null)" = "KEEP" ] \
    && pass "B12: symlinked primary refused, target untouched" \
    || badl "B12: symlinked-primary target damaged"

# ---- B13 dangling derived sidecar link (preservation of WP1 item 5) ---------
d=b13; mkdir -p "$RUN/$d/out"; HELLO b13
ln -s nowhere13 "$RUN/$d/out/t13.inf"
snapshot "$RUN/$d" "$RUN/$d.before"
bc -mtarget=model-b -mmode=7 -O0 "$RUN/$d/hello.c" -o "$RUN/$d/out/t13.bin"; RC=$?
check_reject "$d" "symlink" || true
[ -L "$RUN/$d/out/t13.inf" ] && [ ! -e "$RUN/$d/out/nowhere13" ] \
    && pass "B13: dangling sidecar link untouched, 'nowhere13' never created" \
    || badl "B13: dangling sidecar link state damaged"

# ---- negative controls: the PRE-FIX impl must SHOW the defect ----------------
if [ "$NEGCTL" = 1 ]; then
    note
    note "== NEGATIVE CONTROLS: pre-fix (abspath) implementation =="
    NEG="$RUN/negctl"
    rm -rf "$NEG"; mkdir -p "$NEG/driver"
    if ! git -C "$ROOT" show "$NEGCTL_REF:driver/beebcc.py" \
            > "$NEG/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $NEGCTL_REF:driver/beebcc.py failed"
    else
        # Isolated root: the old driver's ROOT-relative reads (manifest,
        # tools, clang) resolve through symlinks to the REAL repo dirs —
        # the repo tree itself is never written.
        ln -s "$ROOT/tools" "$NEG/tools"
        ln -s "$ROOT/targets" "$NEG/targets"
        ln -s "$ROOT/lib" "$NEG/lib"
        ln -s "$ROOT/build" "$NEG/build"
        oldbc() {
            python3 "$NEG/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg-last.txt" 2>&1
        }
        # N-A03: input symlink -> output. OLD impl deletes real.c (defect).
        n="$NEG/fix-a03"; mkdir -p "$n"
        printf 'int x;\n' > "$n/real.c"; ln -s real.c "$n/source.c"
        (cd "$n" && oldbc -mtarget=model-b -O0 -c source.c -o real.c); RC=$?
        if [ "$RC" -eq 0 ] || [ -f "$n/real.c" ]; then
            badl "NEG-A03: old impl did NOT delete real.c — defect NOT reproduced"
        else
            pass "NEG-A03: old impl DELETED real.c, left source.c dangling — defect reproduced; this suite's snapshot diff detects it"
        fi
        # N-A05: hard link. OLD impl misses the alias: it removes real.c,
        # clang then RECREATES it from alias.c — the hard-link RELATIONSHIP
        # is destroyed (separate inodes) even when content survives.
        n="$NEG/fix-a05"; mkdir -p "$n"
        printf 'int x;\n' > "$n/real.c"; ln "$n/real.c" "$n/alias.c"
        oldbc -mtarget=model-b -O0 -c "$n/alias.c" -o "$n/real.c"; RC=$?
        if [ "$(stat -c '%i' "$n/real.c" 2>/dev/null)" \
             = "$(stat -c '%i' "$n/alias.c" 2>/dev/null)" ] \
           && [ "$RC" -ne 0 ]; then
            badl "NEG-A05: old impl preserved the hard link — defect NOT reproduced"
        else
            pass "NEG-A05: old impl broke the hard-link relationship (alias missed; real.c removed/recreated as a separate file) — defect reproduced"
        fi
        # N-A06: parent-directory symlink. OLD impl deletes the target.
        n="$NEG/fix-a06"; mkdir -p "$n/dirA"
        printf 'int x;\n' > "$n/dirA/real.c"; ln -s dirA "$n/dirB"
        oldbc -mtarget=model-b -O0 -c "$n/dirB/real.c" -o "$n/dirA/real.c"; RC=$?
        if [ "$RC" -eq 0 ] || [ -f "$n/dirA/real.c" ]; then
            badl "NEG-A06: old impl did NOT delete dirA/real.c — defect NOT reproduced"
        else
            pass "NEG-A06: old impl DELETED dirA/real.c via the dirB symlink — defect reproduced"
        fi
        # Same three fixtures on the FIXED driver: intact.
        for c in a03 a05 a06; do
            case $c in
                a03) n="$NEG/re-a03"; mkdir -p "$n"
                     printf 'int x;\n' > "$n/real.c"; ln -s real.c "$n/source.c"
                     (cd "$n" && bc -mtarget=model-b -O0 -c source.c -o real.c); RC=$? ;;
                a05) n="$NEG/re-a05"; mkdir -p "$n"
                     printf 'int x;\n' > "$n/real.c"; ln "$n/real.c" "$n/alias.c"
                     bc -mtarget=model-b -O0 -c "$n/alias.c" -o "$n/real.c"; RC=$? ;;
                a06) n="$NEG/re-a06"; mkdir -p "$n/dirA"
                     printf 'int x;\n' > "$n/dirA/real.c"; ln -s dirA "$n/dirB"
                     bc -mtarget=model-b -O0 -c "$n/dirB/real.c" -o "$n/dirA/real.c"; RC=$? ;;
            esac
            if [ "$RC" -eq 0 ]; then
                badl "NEG-RE-$c: fixed impl ACCEPTED the alias — regression"
            else
                pass "NEG-RE-$c: fixed impl rejects the same alias (rc=$RC)"
            fi
        done
    fi
fi

# ---- B negative controls: the ee3051e (v1.0.10) impl must SHOW the
#      output-corruption defect; the fixed impl must reject the same fixtures.
if [ "${ALIAS_B_NEGCTL:-1}" = 1 ]; then
    B_REF="${ALIAS_B_REF:-ee3051e}"
    note
    note "== B NEGATIVE CONTROLS: pre-fix ($B_REF) implementation =="
    BNEG="$RUN/bnegctl"
    rm -rf "$BNEG"; mkdir -p "$BNEG/driver"
    if ! git -C "$ROOT" show "$B_REF:driver/beebcc.py" \
            > "$BNEG/driver/beebcc.py" 2>/dev/null; then
        unav "B negative control: git show $B_REF:driver/beebcc.py failed"
    else
        # Isolated root: the old driver's ROOT-relative reads (manifest,
        # tools, clang) resolve through symlinks to the REAL repo dirs —
        # the repo tree itself is never written (WP1 negctl precedent).
        ln -s "$ROOT/tools" "$BNEG/tools"
        ln -s "$ROOT/targets" "$BNEG/targets"
        ln -s "$ROOT/lib" "$BNEG/lib"
        ln -s "$ROOT/build" "$BNEG/build"
        oldbc_b() {
            python3 "$BNEG/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.bneg-last.txt" 2>&1
        }
        # corruption detector: the primary is now the .inf TEXT that the
        # sidecar writer pushed through the symlink (rc=0, filename line
        # "STEM LLLLLLLL EEEEEEEE CRC=####" — a binary image never matches)
        b_clobbered() {   # $1 = primary path
            head -1 "$1" 2>/dev/null \
                | grep -Eq '^[A-Z0-9_]+ [0-9A-F]{8} [0-9A-F]{8} CRC=[0-9A-F]{4}$'
        }
        # N-B01: .bin — old impl: rc=0 + primary clobbered by .inf text.
        n="$BNEG/fix-b01"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/real.c"
        (cd "$n" && ln -s app.bin app.inf
         oldbc_b real.c -o app.bin); RC=$?
        if [ "$RC" -eq 0 ] && b_clobbered "$n/app.bin"; then
            pass "N-B01: ee3051e impl rc=0 and CLOBBERED app.bin with .inf text — corruption reproduced"
        else
            badl "N-B01: old impl did NOT clobber app.bin (rc=$RC) — defect NOT reproduced"
        fi
        # N-B03: .ssd — same class, disc primary.
        n="$BNEG/fix-b03"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/real.c"
        (cd "$n" && ln -s app.ssd app.inf
         oldbc_b -mtarget=model-b -mmode=7 -O0 real.c -o app.ssd); RC=$?
        if [ "$RC" -eq 0 ] && b_clobbered "$n/app.ssd"; then
            pass "N-B03: ee3051e impl rc=0 and CLOBBERED app.ssd — corruption reproduced (.ssd)"
        else
            badl "N-B03: old impl did NOT clobber app.ssd (rc=$RC) — defect NOT reproduced"
        fi
        # N-B08: .rom — same class, ROM primary.
        n="$BNEG/fix-b08"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/real.c"
        (cd "$n" && ln -s app.rom app.inf
         oldbc_b -mtarget=master128 -O0 -mrom-workspace=0x4000:0x1000 \
                 real.c -o app.rom); RC=$?
        if [ "$RC" -eq 0 ] && b_clobbered "$n/app.rom"; then
            pass "N-B08: ee3051e impl rc=0 and CLOBBERED app.rom — corruption reproduced (.rom)"
        else
            badl "N-B08: old impl did NOT clobber app.rom (rc=$RC) — defect NOT reproduced"
        fi
        # N-B09: chained sidecar links — same dedup bypass.
        n="$BNEG/fix-b09"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/real.c"
        (cd "$n" && ln -s app.bin mid.inf && ln -s mid.inf app.inf
         oldbc_b -mtarget=model-b -mmode=7 -O0 real.c -o app.bin); RC=$?
        if [ "$RC" -eq 0 ] && b_clobbered "$n/app.bin"; then
            pass "N-B09: ee3051e impl rc=0 and CLOBBERED app.bin via chained links — corruption reproduced"
        else
            badl "N-B09: old impl did NOT clobber app.bin via chain (rc=$RC) — defect NOT reproduced"
        fi
        # Same four fixtures on the FIXED driver: rejected, nothing damaged.
        for c in b01 b03 b08 b09; do
            n="$BNEG/re-$c"; mkdir -p "$n"
            printf 'int main(void){return 0;}\n' > "$n/real.c"
            case $c in
                b01) (cd "$n" && ln -s app.bin app.inf
                      bc -mtarget=model-b -mmode=7 -O0 real.c -o app.bin); RC=$? ;;
                b03) (cd "$n" && ln -s app.ssd app.inf
                      bc -mtarget=model-b -mmode=7 -O0 real.c -o app.ssd); RC=$? ;;
                b08) (cd "$n" && ln -s app.rom app.inf
                      bc -mtarget=master128 -O0 -mrom-workspace=0x4000:0x1000 \
                        real.c -o app.rom); RC=$? ;;
                b09) (cd "$n" && ln -s app.bin mid.inf && ln -s mid.inf app.inf
                      bc -mtarget=model-b -mmode=7 -O0 real.c -o app.bin); RC=$? ;;
            esac
            if [ "$RC" -eq 0 ]; then
                badl "NEG-REB-$c: fixed impl ACCEPTED the sidecar symlink — regression"
            else
                pass "NEG-REB-$c: fixed impl rejects the same fixture (rc=$RC)"
            fi
        done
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