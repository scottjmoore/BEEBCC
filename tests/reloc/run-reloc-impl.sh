#!/bin/sh
# BeebCC self-relocation IMPLEMENTATION wave — verifies the -mrelocate
# feature (post-1.0 owner directive 2026-12-20/21; design
# docs/design/self-relocation.md §6 test plan) + the bbc_reset() library
# function (owner addition 2026-12-21) on beebjit.
#
# Runner discipline from the page-sweep wave (run-reloc.sh): rule-7 path
# validation BEFORE any launch (fail-fast, never consume emulator time on
# a missing path); pinned ROM hashes; m0run recorder + ASLR bail
# retry-once; beebjit host-log strip; verdict vocabulary in verdict.txt;
# PLAN §9: timeout/crash/missing output FAIL the run; UNAVAILABLE is
# never a pass.
#
# Usage: sh tests/reloc/run-reloc-impl.sh [identity|warnings|rejects|
#        reloc-bbc|reloc-master|sweep-master|reset|all]
# Exit:  0 = every selected leg PASS; 1 = any leg FAIL; 3 = any leg
#        UNAVAILABLE (prereq/prerequisite failure — never a pass).
#
# Env: BEEBCC_BEEBJIT_FAST=1 adds beebjit -fast (default OFF — reference
# invocation, matching run-reloc.sh / tests/m1/run-neg.sh).

set -u

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
EV="$ROOT/artifacts/self-relocation-impl/reloc-stub-end"
BJJ="$ROOT/build/upstream/beebjit"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
OD="$ROOT/build/toolchain/llvm-mos/bin/llvm-objdump"
SUM="$EV/summary.txt"
WHICH=${1:-all}

# Byte-identity goldens (driver builds, tests/m1/hello.c -O0, MODE 7):
# recorded 2026-12-21 at the self-relocation implementation wave; the
# link.ld relocation symbols are absolute assignments that emit NO bytes
# (pre/post same-command comparison recorded in the wave report) — any
# drift below is an unintended codegen/link change, not a relocation.
GOLDEN_MODEL_B=04e77de0391f0959f6dfa6412857d25f0b1c458921f3168c10817e2a91bc8906
GOLDEN_MASTER=11919405a059e11ffffe7e7e86b60e7604d03d0ffcc2ebc062b049a78f0ead4c

BJJFAST=""
if [ "${BEEBCC_BEEBJIT_FAST:-0}" = "1" ]; then
    BJJFAST="-fast -accurate -opt bbc:cycles-per-run=4000"
fi

mkdir -p "$EV"
: > "$SUM"
{
    echo "# BeebCC self-relocation implementation wave — $(date -u +%FT%TZ)"
    echo "# design: docs/design/self-relocation.md; owner directives 2026-12-20/21"
    echo "# tree: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# dirty paths: $(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
    echo "# beebjit version: $(sed -n 's/#define BEEBJIT_VERSION \"\(.*\)\"/\1/p' "$BJJ/version.h" 2>/dev/null || echo unknown)"
    echo "# BJJFAST: ${BJJFAST:-<off>}"
} | tee -a "$SUM"

note() { echo "$1" | tee -a "$SUM"; }
pass() { note "PASS $1"; }
fail() { note "FAIL $1"; FAILN=$((FAILN + 1)); }
unav() { note "UNAVAILABLE $1"; UNAVN=$((UNAVN + 1)); }
FAILN=0
UNAVN=0

# ---- strip beebjit host-log lines (run-reloc.sh pattern) ----
strip_bjj() { python3 - "$1" "$2" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
}

# ============================================================================
# 0. Prerequisites — rule 7: validate EVERY path BEFORE any emulator
#    launch. Fail-fast loud; missing/broken -> UNAVAILABLE (never a pass).
# ============================================================================
echo >> "$SUM"
echo "== 0. prerequisites (rule 7 path validation) ==" | tee -a "$SUM"

prereq_ok=1

if [ ! -x "$BJJ/beebjit" ]; then
    fail "beebjit binary missing at build/upstream/beebjit/beebjit"
    prereq_ok=0
else
    pass "beebjit binary present ($(wc -c < "$BJJ/beebjit") bytes)"
fi

if [ ! -x "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang" ]; then
    fail "toolchain missing (mos-bbc-clang)"
    prereq_ok=0
else
    pass "toolchain present (mos-bbc-clang)"
fi

for t in "$ROOT/tools/mkssd.py" "$ROOT/tools/m0run.sh" "$ROOT/tools/m1check.py" \
         "$ROOT/driver/beebcc.py" "$ROOT/tests/reloc/reloc-fixture.c" \
         "$ROOT/tests/reloc/reset-direct.c"; do
    [ -f "$t" ] || { fail "tooling/fixture missing: $t"; prereq_ok=0; }
done
[ "$prereq_ok" -eq 1 ] && pass "tooling + fixtures present"

# ROM hashes — same pins as run-reloc.sh (2026-12-20 session values).
ROMHASH="$EV/rom-hashes.txt"
{
    echo "# ROM hashes — $(date -u +%FT%TZ)"
    echo "# pinned: os12/basic/DFS-0.9/mos3.20-mos/mos3.20-dfs (run-reloc.sh values)"
} > "$ROMHASH"

pin_check() {
    if [ ! -s "$BJJ/$1" ]; then
        echo "$3: MISSING/EMPTY ($BJJ/$1)" >> "$ROMHASH"
        fail "$3 ROM missing/empty — $1"
        return 1
    fi
    h=$(sha256sum "$BJJ/$1" | cut -d' ' -f1)
    echo "$3: $1 sha256=$h" >> "$ROMHASH"
    if [ "$h" = "$2" ]; then
        echo "  pinned-match: OK" >> "$ROMHASH"
        return 0
    else
        echo "  pinned-match: MISMATCH (expected $2)" >> "$ROMHASH"
        fail "$3 ROM hash mismatch — $1"
        return 1
    fi
}

roms_ok=1
pin_check "roms/os12.rom" \
    "2d9fea69017864f6962704481829f95fee08446c8c3a13826d5d4e44000ac9de" "os12" || roms_ok=0
pin_check "roms/basic.rom" \
    "45bd55dc0f6f0f8f1fe9e2481de7def206565eec8f600ba3068b849ca4132079" "basic" || roms_ok=0
pin_check "roms/DFS-0.9.rom" \
    "ea8230cf0e93bd874df81d12f797a2cbd5038dca6b3cdd05d4193673086f9a6c" "DFS-0.9" || roms_ok=0
pin_check "roms/mos3.20/mos.rom" \
    "3ddd234beca13cef755cb7be9dbefe66511b2aec1a30f906ac8b82fdb864bb17" "mos3.20-mos" || roms_ok=0
pin_check "roms/mos3.20/dfs.rom" \
    "dea28edbd297244384c694879b5c36f830da122b141028236c03544361e1d5e7" "mos3.20-dfs" || roms_ok=0
{
    echo "# master-mode secondary ROMs (existence + recorded hash, unpinned):"
    for r in viewsht edit basic4 adfs view terminal; do
        f="$BJJ/roms/mos3.20/$r.rom"
        if [ -s "$f" ]; then
            echo "mos3.20-$r: sha256=$(sha256sum "$f" | cut -d' ' -f1)"
        else
            echo "mos3.20-$r: MISSING/EMPTY"
        fi
    done
} >> "$ROMHASH"
for r in viewsht edit basic4 adfs view terminal; do
    [ -s "$BJJ/roms/mos3.20/$r.rom" ] || { fail "mos3.20/$r.rom missing"; roms_ok=0; }
done
[ "$roms_ok" -eq 1 ] && pass "ROMs present + pinned hashes match (rom-hashes.txt)"

if [ "$prereq_ok" -ne 1 ] || [ "$roms_ok" -ne 1 ]; then
    note "PREREQUISITES FAILED — no leg launched (UNAVAILABLE, never a pass)"
    exit 3
fi

# ============================================================================
# run_probe RUNDIR TIMEOUT CYCLES MASTER_FLAG DISC EXPECTED — recorded run
# with ASLR bail retry-once (run-reloc.sh convention). Sets: RC, RUNDIR.
# ============================================================================
run_probe() {
    rd_base=$1; to=$2; cyc=$3; mflag=$4; disc=$5; expected=$6
    attempt=1
    while :; do
        run="$rd_base-$attempt"
        M0RUN_EXPECTED="$expected" \
            sh "$ROOT/tools/m0run.sh" "$run" "$to" "$BJJ" -- \
            ./beebjit $BJJFAST $mflag -headless -terminal -autoboot \
            -disc0 "$disc" -cycles "$cyc" >> "$SUM" 2>&1
        RC=$?
        echo "   beebjit exit: $RC (attempt $attempt)" >> "$SUM"
        if grep -aq "BAILING" "$run/stderr.txt" 2>/dev/null || \
           { [ ! -s "$run/stdout.txt" ] && [ "$RC" -ne 0 ]; }; then
            if [ "$attempt" -eq 1 ]; then
                note "  ASLR startup bail (attempt 1) — retrying once into a fresh rundir"
                attempt=2
                continue
            fi
        fi
        break
    done
    RUNDIR="$run"
    strip_bjj "$run/stdout.txt" "$run/stdout-assert.txt"
}

# disc_build <path.ssd> <title> <boot> <spec> — rule-7: build + read-back
# + non-empty check; returns nonzero on any failure (launch must skip).
disc_build() {
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$1" -t "$2" \
            --boot "$3" "$4" > "$EV/disc-$$.txt" 2>&1 \
        || ! python3 "$ROOT/tools/mkssd.py" read "$1" >> "$EV/disc-$$.txt" 2>&1 \
        || [ ! -s "$1" ]; then
        sed 's/^/   /' "$EV/disc-$$.txt" >> "$SUM"
        rm -f "$EV/disc-$$.txt"
        return 1
    fi
    rm -f "$EV/disc-$$.txt"
    return 0
}

# ============================================================================
# LEG identity — byte-identity gate: non-relocate builds unchanged.
# ============================================================================
leg_identity() {
    echo >> "$SUM"
    echo "== leg identity: byte-identity gate (non-relocate builds) ==" | tee -a "$SUM"
    P="$EV/identity"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "identity" ] && return 0

    rc=0
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            "$ROOT/tests/m1/hello.c" -o "$P/bbc.bin" \
            < /dev/null > "$P/build-bbc.txt" 2>&1; then
        fail "identity: model-b hello build"; rc=1
    else
        h=$(sha256sum "$P/bbc.bin" | cut -d' ' -f1)
        if [ "$h" = "$GOLDEN_MODEL_B" ]; then
            pass "identity: model-b hello == golden ($h)"
        else
            fail "identity: model-b hello DRIFT — got $h want $GOLDEN_MODEL_B"; rc=1
        fi
    fi
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=master128 -mmode=7 -O0 \
            "$ROOT/tests/m1/hello.c" -o "$P/mst.bin" \
            < /dev/null > "$P/build-mst.txt" 2>&1; then
        fail "identity: master128 hello build"; rc=1
    else
        h=$(sha256sum "$P/mst.bin" | cut -d' ' -f1)
        if [ "$h" = "$GOLDEN_MASTER" ]; then
            pass "identity: master128 hello == golden ($h)"
        else
            fail "identity: master128 hello DRIFT — got $h want $GOLDEN_MASTER"; rc=1
        fi
    fi
    # reloc build must NOT match the non-reloc golden (stub present)
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            -mrelocate=0x0400 "$ROOT/tests/m1/hello.c" -o "$P/reloc.bin" \
            < /dev/null > "$P/build-reloc.txt" 2>&1; then
        fail "identity: reloc hello build"; rc=1
    else
        h=$(sha256sum "$P/reloc.bin" | cut -d' ' -f1)
        if [ "$h" != "$GOLDEN_MODEL_B" ]; then
            pass "identity: reloc build differs from golden (stub linked — $h)"
        else
            fail "identity: reloc build == golden — stub NOT linked"; rc=1
        fi
    fi
    [ "$rc" -eq 0 ] || fail "identity leg: see above"
}

# ============================================================================
# LEG warnings — caveat-zone warning cases (inform, never block).
# ============================================================================
leg_warnings() {
    echo >> "$SUM"
    echo "== leg warnings: -mrelocate caveat-zone warnings ==" | tee -a "$SUM"
    P="$EV/warnings"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "warnings" ] && return 0

    # clean: -mstack-size=0x40 keeps the footprint under &0800 -> NO warning
    if python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            -mstack-size=0x40 -mrelocate=0x0400 "$ROOT/tests/m1/hello.c" \
            -o "$P/clean.bin" < /dev/null > "$P/clean.txt" 2>&1; then
        if grep -q "beebcc: warning" "$P/clean.txt"; then
            fail "warnings: clean footprint (&0400-&07FF) warned — want none"
        else
            pass "warnings: clean footprint &0400-&07FF — no warning"
        fi
    else
        fail "warnings: clean build failed"; sed 's/^/   /' "$P/clean.txt" >> "$SUM"
    fi

    # LIVE overlap (model-b): E=&0800, default stack -> footprint reaches
    # &0D00 (LIVE) + &1000-&12FF (LIVE) + conditional + paged-ROM
    if python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            -mrelocate=0x0800 "$ROOT/tests/m1/hello.c" \
            -o "$P/live.bin" < /dev/null > "$P/live.txt" 2>&1; then
        if grep -q "warning: reloc footprint" "$P/live.txt" \
           && grep -q "&0D00-&0DFF" "$P/live.txt"; then
            pass "warnings: LIVE overlap warned (one concise line, informs only — build rc=0)"
            note "   $(grep 'warning: reloc footprint' "$P/live.txt" | head -1)"
        else
            fail "warnings: LIVE overlap NOT warned"
        fi
    else
        fail "warnings: live-overlap build rejected (warning must NEVER block)"; rc=1
    fi

    # Master: E=&0800 -> footprint reaches &0D00 (Master LIVE page)
    if python3 "$ROOT/driver/beebcc.py" -mtarget=master128 -mmode=7 -O0 \
            -mrelocate=0x0800 "$ROOT/tests/m1/hello.c" \
            -o "$P/mst.bin" < /dev/null > "$P/mst.txt" 2>&1; then
        if grep -q "warning: reloc footprint" "$P/mst.txt" \
           && grep -q "&0D00-&0DFF" "$P/mst.txt"; then
            pass "warnings: master128 LIVE overlap warned"
        else
            fail "warnings: master128 LIVE overlap NOT warned"
        fi
    else
        fail "warnings: master live-overlap build rejected"; rc=1
    fi
}

# ============================================================================
# LEG rejects — loud rejection cases (design §4). Each must exit nonzero
# with a clear message; NONE may produce output artifacts.
# ============================================================================
leg_rejects() {
    echo >> "$SUM"
    echo "== leg rejects: -mrelocate validation rejections ==" | tee -a "$SUM"
    P="$EV/rejects"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "rejects" ] && return 0

    reject_case() { # label, expected-message-fragment, args...
        lbl=$1; frag=$2; shift 2
        python3 "$ROOT/driver/beebcc.py" "$@" \
            > "$P/$lbl.out" 2> "$P/$lbl.err"
        rc=$?
        if [ "$rc" -eq 0 ]; then
            fail "rejects[$lbl]: exit 0 — rejection missing"
            return
        fi
        if grep -qi -- "$frag" "$P/$lbl.err"; then
            pass "rejects[$lbl]: rc=$rc, message matches"
        else
            fail "rejects[$lbl]: rc=$rc but message lacks '$frag': $(head -1 "$P/$lbl.err")"
        fi
        if [ -e "$P/$lbl.bin" ] || [ -e "$P/$lbl.ssd" ] || [ -e "$P/$lbl.rom" ]; then
            fail "rejects[$lbl]: output artifact exists — stale-output discipline"
        fi
    }

    H="$ROOT/tests/m1/hello.c"
    reject_case floor  "below the relocation floor" \
        -mtarget=model-b -O0 -mrelocate=0x0300 "$H" -o "$P/floor.bin"
    reject_case eq-l   "not below the load base" \
        -mtarget=model-b -O0 -mrelocate=0x1900 "$H" -o "$P/eq.bin"
    reject_case above  "not below the load base" \
        -mtarget=model-b -O0 -mrelocate=0x2000 "$H" -o "$P/above.bin"
    reject_case tube   "tube-6502" \
        -mtarget=tube-6502 -O0 -mrelocate=0x0400 "$H" -o "$P/tube.ssd"
    reject_case rom    "FILE.rom" \
        -mtarget=model-b -O0 -mrelocate=0x0400 "$H" -o "$P/rom.rom"
    reject_case sc     "-S/-c" \
        -mtarget=model-b -O0 -S -mrelocate=0x0400 "$H" -o "$P/sc.s"
    reject_case dup    "duplicate -mrelocate=" \
        -mtarget=model-b -O0 -mrelocate=0x0400 -mrelocate=0x0500 "$H" -o "$P/dup.bin"
    reject_case acorn  "0x-hex" \
        -mtarget=model-b -O0 "-mrelocate=&0400" "$H" -o "$P/acorn.bin"
    # -mload-base + -mrelocate interaction: allowed, L = override; the
    # stub-at-END exec field = L + stub_off (owner directive 2026-12-21)
    if python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            -mload-base=0x2000 -mrelocate=0x1000 "$H" -o "$P/both.bin" \
            < /dev/null > "$P/both.txt" 2>&1; then
        off2=$("$NM" "$P/both.elf" | awk '$3=="__reloc_stub_off"{print $1}')
        exec2=$((0x2000 + 0x${off2:-0}))
        if grep -q "$(printf '%08X %08X' 0x2000 "$exec2")" "$P/both.bin.inf"; then
            pass "rejects[load-base+relocate]: allowed; inf load = L override (0x2000), exec = L+stub_off (0x$(printf '%04X' "$exec2"))"
        else
            fail "rejects[load-base+relocate]: inf identity wrong: $(cat "$P/both.bin.inf")"
        fi
    else
        fail "rejects[load-base+relocate]: build failed (E<L must be allowed)"
    fi
}

# ============================================================================
# reloc_leg <mach> <target> <E> <load> <cycles> <timeout> <master-flag>
#   boot-chain prefix — static gate (rule-7 style, fail before launch) +
#   build + disc + run + verdict.
# ============================================================================
reloc_leg() {
    mach=$1; target=$2; E=$3; load=$4; cyc=$5; to=$6; mflag=$7; bootpre=$8
    echo >> "$SUM"
    echo "== leg reloc-$mach: -mrelocate=$E (L=&$(printf '%04X' "$load")) ==" | tee -a "$SUM"
    P="$EV/reloc-$mach"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "reloc-$mach" ] && return 0

    # --- build ---
    if ! python3 "$ROOT/driver/beebcc.py" -mtarget="$target" -mmode=7 -O0 \
            -mrelocate="$E" "$ROOT/tests/reloc/reloc-fixture.c" \
            -o "$P/probe.bin" < /dev/null > "$P/build.txt" 2>&1; then
        fail "reloc-$mach build"
        sed 's/^/   /' "$P/build.txt" >> "$SUM"
        return
    fi
    pass "reloc-$mach build (-mrelocate=$E)"

    # --- static gate (fail-fast, no launch on failure) ---
    # Stub-at-END layout (owner directive 2026-12-21): the image head is
    # .init.050 (__bbc_crt0_init) = E+0 = _start; the stub sits at the
    # image END (.bbc.reloc_stub) and its final jmp targets E+0; the disc
    # EXEC field = L + __reloc_stub_off (the stub's loaded position).
    st=$("$NM" "$P/probe.elf" | awk '$3=="_start"{print $1}')
    stub=$("$NM" "$P/probe.elf" | awk '$3=="__bbc_reloc_stub"{print $1}')
    send=$("$NM" "$P/probe.elf" | awk '$3=="__reloc_stub_end"{print $1}')
    crt0=$("$NM" "$P/probe.elf" | awk '$3=="__bbc_crt0_init"{print $1}')
    off=$("$NM" "$P/probe.elf" | awk '$3=="__reloc_stub_off"{print $1}')
    len=$("$NM" "$P/probe.elf" | awk '$3=="__reloc_len"{print $1}')
    after=$("$NM" "$P/probe.elf" | awk '$3=="__after_main"{print $1}')
    reset=$("$NM" "$P/probe.elf" | awk '$3=="bbc_reset"{print $1}')
    extent=$(wc -c < "$P/probe.bin" | tr -d ' ')
    exec_addr=$((load + 0x${off:-0}))
    {
        echo "# reloc-$mach static gate (stub-at-END)"
        echo "_start=$st stub=$stub stub_end=$send crt0=$crt0 off=$off len=$len after_main=$after bbc_reset=$reset (E=$E extent=$extent)"
        ok=1
        [ -n "$st" ] && [ "$st" = "$crt0" ] && [ "$((0x$st))" = "$((E))" ] || {
            echo "STATIC FAIL: _start != crt0_init != E (head must be the crt0 chain)"; ok=0; }
        [ -n "$off" ] && [ -n "$len" ] && [ "$((0x$len))" = "$extent" ] || {
            echo "STATIC FAIL: __reloc_len ($len) != image extent ($extent)"; ok=0; }
        [ -n "$off" ] && [ -n "$send" ] && [ -n "$stub" ] && \
            [ "$((0x$off + 0x$send - 0x$stub))" = "$extent" ] || {
            echo "STATIC FAIL: stub_off + stub_size != extent (stub not at image end)"; ok=0; }
        jmp_ln=$("$OD" -d --no-show-raw-insn "$P/probe.elf" | \
                awk '/<__bbc_reloc_stub>:/{f=1;next} f&&/jmp/{print;exit}')
        first_ln=$("$OD" -d --no-show-raw-insn "$P/probe.elf" | \
                awk '/<__bbc_reloc_stub>:/{f=1;next} f&&NF{print;exit}')
        echo "$jmp_ln" | grep -q "<_start>" || \
            echo "$jmp_ln" | grep -qE "jmp[[:space:]]+\\\$0*$(printf '%X' "$E")" || {
            echo "STATIC FAIL: stub final jmp does not target E+0 (_start): $jmp_ln"; ok=0; }
        echo "$first_ln" | grep -q 'lda.*#\$53' || {
            echo "STATIC FAIL: stub entry marker (lda #\$53) not first: $first_ln"; ok=0; }
        if ! "$OD" -d --no-show-raw-insn "$P/probe.elf" | \
                awk '/<__after_main>:/{f=1;next} f&&/jmp/{print;exit}' | \
                grep -q "bbc_reset"; then
            echo "STATIC FAIL: __after_main does not jmp bbc_reset"; ok=0
        fi
        if ! "$OD" -d --no-show-raw-insn "$P/probe.elf" | \
                awk '/<bbc_reset>:/{f=1;next} f&&/jmp/{print;exit}' | \
                grep -qi '(\s*\$fffc)'; then
            echo "STATIC FAIL: bbc_reset is not jmp ($FFFC)"; ok=0
        fi
        if grep -qE "exit-return|_Exit\.S" "$P/probe.map"; then
            echo "STATIC FAIL: SDK exit machinery linked into reloc build"; ok=0
        fi
        if ! grep -q "$(printf '%08X %08X' "$load" "$exec_addr")" "$P/probe.bin.inf"; then
            echo "STATIC FAIL: inf load/exec != L/(L+stub_off) (&$(printf '%04X' "$load")/&$(printf '%04X' "$exec_addr"))"; ok=0
        fi
        [ "$ok" -eq 1 ] && echo "STATIC OK"
    } > "$P/static.txt"
    sed 's/^/   /' "$P/static.txt" >> "$SUM"
    if ! grep -q "^STATIC OK" "$P/static.txt"; then
        fail "reloc-$mach static gate — launch skipped (UNAVAILABLE never a pass)"
        return
    fi
    pass "reloc-$mach static gate (_start=crt0=E head; stub@end jmp E+0; marker 'S' first; len=extent; after_main->bbc_reset; jmp (\$FFFC); no exit-return; inf=L/(L+off))"

    # --- disc + run ---
    BOOT="${bootpre}*RUN R1"
    if ! disc_build "$P/R1.ssd" "RELOC $mach" "$BOOT" \
            "R1:$load:$exec_addr:$P/probe.bin"; then
        fail "reloc-$mach disc build/read-back (launch skipped)"
        return
    fi
    pass "reloc-$mach disc built + read-back verified"

    run_probe "$P/bjj" "$to" "$cyc" "$mflag" "$P/R1.ssd" \
        "reloc-$mach: -mrelocate=$E fixture — copy to E + reset-exit re-boot"

    # --- verdict ---
    run_ct=$(grep -aoF '>*RUN' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    ban_ct=$(grep -aoF 'BBC Computer' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    start_ct=$(grep -aoF 'R1-START' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    done_ct=$(grep -aoF 'R1-DONE' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    bytes_line=$(grep -aoE 'R1-BYTES:[0-9A-F]{16}' "$RUNDIR/stdout-assert.txt" 2>/dev/null | head -1 | sed 's/R1-BYTES://')
    img_head=$(head -c 8 "$P/probe.bin" | od -An -tx1 | tr -d ' \n' | tr 'a-f' 'A-F')
    # re-boot detection (BBC B): banner >= 2 (the reset prints the
    # cold-start banner) OR *RUN echo >= 2 — either proves the reset
    # exit re-booted. MASTER: re-boot detection is N/A — the reset exit
    # (jmp ($FFFC)) writes the &FEE0-&FEFF tube region -> beebjit's
    # &FEE2 exit trap -> beebjit exits cleanly (rc=0); the machine does
    # NOT re-run inside beebjit (KNOWN limitation — sweep-leg header +
    # docs/progress.md). Master verdict = stub-ran + program-ran +
    # clean exit (owner decision recorded; the old re-boot model could
    # never pass on Master — measured RESET-EXIT-FAILED in the prior
    # wave too, artifacts/self-relocation-impl/reloc-master/).
    if [ "$RC" -eq 124 ]; then
        verdict="RUN-FAILED-TIMEOUT"     # §9: timeout fails, never a pass
    elif [ "$start_ct" -lt 1 ] || [ "$done_ct" -lt 1 ]; then
        verdict="RELOC-FAILED"           # fixture never ran/completed
    elif [ -z "$bytes_line" ] || [ "$bytes_line" != "$img_head" ]; then
        verdict="COPY-FAILED"            # bytes at E != image head
    elif [ "$mach" = "master" ]; then
        # Master verdict model: stub ran (marker 'S' — 'SR1-' adjacency;
        # the stub's final jmp to E+0 is the ONLY path to the fixture) +
        # program ran (START/DONE checked above) + clean exit (rc=0).
        mkt_ct=$(grep -aoF 'SR1-' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
        if [ "$mkt_ct" -lt 1 ]; then
            verdict="RELOC-FAILED:STUB-NOT-RAN"
        elif [ "$RC" -ne 0 ]; then
            verdict="RELOC-FAILED:EXIT-rc=$RC"
        else
            verdict="RELOC-OK (re-boot N/A: &FEE2 trap, clean exit)"
        fi
    elif [ "$ban_ct" -lt 2 ] && [ "$run_ct" -lt 2 ]; then
        verdict="RESET-EXIT-FAILED"      # no re-boot: exit did not reset
    else
        verdict="RELOC-OK + RESET-EXIT-OK"
    fi
    {
        echo "# reloc-$mach verdict — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "repro: sh tests/reloc/run-reloc-impl.sh reloc-$mach (full cmd in $RUNDIR/meta.txt)"
        echo "rc=$RC  *RUN-count=$run_ct  banner-count=$ban_ct  R1-START=$start_ct  R1-DONE=$done_ct"
        echo "bytes-at-E: ${bytes_line:-<none>}  image-head: $img_head"
        echo "VERDICT: $verdict"
        if [ "$mach" = "master" ]; then
            echo "note: Master re-boot detection N/A — reset exit writes the &FEE0-&FEFF"
            echo "  tube region -> beebjit &FEE2 exit trap -> clean exit rc=0 (KNOWN"
            echo "  Master limitation, NOT a reloc failure). Verdict = stub-ran + program-ran + clean exit."
        else
            echo "note: re-boot = banner >= 2 (BBC B). The boot chain re-runs"
            echo "  after reset, so markers accumulate across iterations by design."
        fi
    } > "$P/verdict.txt"
    sed 's/^/   /' "$P/verdict.txt" >> "$SUM"
    case "$verdict" in
        "RELOC-OK + RESET-EXIT-OK"|"RELOC-OK (re-boot N/A: &FEE2 trap, clean exit)") pass "reloc-$mach: $verdict" ;;
        *) fail "reloc-$mach: $verdict" ;;
    esac
}

# ============================================================================
# LEG reset — bbc_reset() direct call (NON-relocated build; lib convention:
# lib/src/bbc-reset.S compiled in explicitly). The machine must re-boot.
# ============================================================================
leg_reset() {
    echo >> "$SUM"
    echo "== leg reset: bbc_reset() direct call (non-relocated build) ==" | tee -a "$SUM"
    P="$EV/reset"
    mkdir -p "$P"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "reset" ] && return 0

    if ! python3 "$ROOT/driver/beebcc.py" -mtarget=model-b -mmode=7 -O0 \
            "$ROOT/tests/reloc/reset-direct.c" "$ROOT/lib/src/bbc-reset.S" \
            -o "$P/probe.bin" < /dev/null > "$P/build.txt" 2>&1; then
        fail "reset build"
        sed 's/^/   /' "$P/build.txt" >> "$SUM"
        return
    fi
    pass "reset build (model-b, normal profile + lib/src/bbc-reset.S)"

    # static: bbc_reset = jmp ($FFFC)
    if "$OD" -d --no-show-raw-insn "$P/probe.elf" | \
            awk '/<bbc_reset>:/{f=1;next} f&&/jmp/{print;exit}' | \
            grep -qi '(\s*\$fffc)'; then
        pass "reset static: bbc_reset = jmp (\$FFFC)"
    else
        fail "reset static: bbc_reset is not jmp (\$FFFC) — launch skipped"
        return
    fi

    BOOT=$(printf '*BASIC\rMODE 7\r*RUN R2')
    if ! disc_build "$P/R2.ssd" "RELOC RST" "$BOOT" \
            "R2:0x1900:0x1900:$P/probe.bin"; then
        fail "reset disc build/read-back (launch skipped)"
        return
    fi
    pass "reset disc built + read-back verified"

    run_probe "$P/bjj" 60 20000000 "" "$P/R2.ssd" \
        "reset: bbc_reset() direct call — machine must re-boot"

    run_ct=$(grep -aoF '>*RUN' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    ban_ct=$(grep -aoF 'BBC Computer' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    start_ct=$(grep -aoF 'R2-START' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    call_ct=$(grep -aoF 'R2-CALLING' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    done_ct=$(grep -aoF 'R2-DONE' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
    if [ "$RC" -eq 124 ]; then
        verdict="RUN-FAILED-TIMEOUT"
    elif [ "$start_ct" -lt 1 ] || [ "$call_ct" -lt 1 ]; then
        verdict="RESET-FAILED"           # marker/call never emitted
    elif [ "$done_ct" -ne 0 ]; then
        verdict="RESET-RETURNED"         # call returned — reset vector not taken
    elif [ "$ban_ct" -lt 2 ] && [ "$run_ct" -lt 2 ]; then
        verdict="RESET-NO-REBOOT"        # no re-boot detected
    else
        verdict="RESET-OK"
    fi
    {
        echo "# reset leg verdict — $(date -u +%FT%TZ)"
        echo "run: $RUNDIR (rc=$RC)"
        echo "rc=$RC  *RUN-count=$run_ct  banner-count=$ban_ct  R2-START=$start_ct  R2-CALLING=$call_ct  R2-DONE=$done_ct"
        echo "VERDICT: $verdict"
        echo "note: R2-DONE (post-call marker) must be ABSENT — bbc_reset never returns;"
        echo "  re-boot = banner >= 2 (BBC B) OR *RUN echo >= 2 (Master — no banner)."
    } > "$P/verdict.txt"
    sed 's/^/   /' "$P/verdict.txt" >> "$SUM"
    case "$verdict" in
        "RESET-OK") pass "reset: $verdict" ;;
        *) fail "reset: $verdict" ;;
    esac
}

# ============================================================================
# LEG sweep-master — Master destination sweep (owner directive 2026-12-21:
# "relocation-destination sweep"). Per 256-byte-step destination E in
# 0x0800..0x0D00 (L=&0E00, -master): build -mrelocate=E -> static gate ->
# disc -> beebjit -> verdict. Driver caveat warnings are RECORDED per
# destination (warn-only, never blocks). Distinct from the committed
# run-reloc.sh "sweep" (that is the MOS-free page-clobber probe).
#
# NON-GATING (owner decision 2026-12-21, recorded docs/progress.md): this
# leg is an EXPLORATORY REPORT — it maps usable destinations; unusable
# ones are FINDINGS, not bugs, so a non-OK runtime verdict is noted (and
# tabulated), never FAILS the `all` wave. Build/static-gate/disc failures
# ARE harness problems and keep gating.
#
# Stub-at-END (owner directive 2026-12-21): the safe-copy constraint is
# gap >= stub-size (~87 B measured), NOT gap >= extent — destinations
# &0B00/&0C00/&0D00 (gaps 768/512/256) now qualify.
#
# Master RE-BOOT detection is N/A — KNOWN Master limitation, NOT a reloc
# failure: the reset exit (jmp ($FFFC)) writes the &FEE0-&FEFF tube region
# -> beebjit's &FEE2 exit trap -> beebjit exits cleanly (rc=0). The verdict
# rests on: stub ran (entry marker 'S' = $53, emitted BEFORE any store —
# lands immediately before the fixture output, so 'SR1-START' / 'SR1-'
# detect it without colliding with the fixture text) + program ran
# (R1-START / R1-DONE) + BYTES == image head + clean exit (rc=0).
# Evidence: artifacts/self-relocation-impl/reloc-stub-end/reloc-sweep-master/.
# ============================================================================
leg_sweep_master() {
    echo >> "$SUM"
    echo "== leg sweep-master: Master destination sweep E=&0800..&0D00 step &100 (L=&0E00) ==" | tee -a "$SUM"
    P="$EV/reloc-sweep-master"
    mkdir -p "$P"
    SWEEPT="$P/sweep-summary.txt"
    [ "$WHICH" != "all" ] && [ "$WHICH" != "sweep-master" ] && return 0

    {
        echo "# sweep-master table — $(date -u +%FT%TZ)"
        echo "# marker: 'S' (\$53) at stub entry — boot-adjacent count '*RUN R1\\n\\rS' (also 'SR1-START'/'SR1-')"
        echo "# Master re-boot N/A: reset exit writes &FEE0-&FEFF -> beebjit &FEE2 exit trap -> clean rc=0"
        echo "# E | caveat-warning | marker(S) | START-seq/DONE | BYTES==head | rc | verdict"
        echo "# NON-GATING (owner decision 2026-12-21): exploratory report — non-OK"
        echo "#   runtime verdicts are findings, never wave failures"
    } > "$SWEEPT"

    E=$((0x0800))
    while [ "$E" -le $((0x0D00)) ]; do
        hex=$(printf '%04X' "$E")
        EHEX=$(printf '0x%04X' "$E")
        Q="$P/E$hex"
        mkdir -p "$Q"
        echo "-- sweep-master E=&$hex (L=&0E00) --" | tee -a "$SUM"

        # --- build (caveat warnings recorded — warn-only, never block) ---
        if ! python3 "$ROOT/driver/beebcc.py" -mtarget=master128 -mmode=7 -O0 \
                -mrelocate="$EHEX" "$ROOT/tests/reloc/reloc-fixture.c" \
                -o "$Q/probe.bin" < /dev/null > "$Q/build.txt" 2>&1; then
            fail "sweep-master[E=&$hex] build"
            sed 's/^/   /' "$Q/build.txt" >> "$SUM"
            echo "&$hex | BUILD-FAILED | - | - | - | - | FAIL" >> "$SWEEPT"
            E=$((E + 0x100)); continue
        fi
        pass "sweep-master[E=&$hex] build (-mrelocate=$EHEX)"
        warn=$(grep -F 'warning: reloc footprint' "$Q/build.txt" | head -1 | sed 's/^beebcc: //')
        [ -n "$warn" ] || warn="none"
        note "   caveat warning: $warn"

        # --- static gate (fail-fast, no launch on failure — reloc_leg pattern) ---
        # Stub-at-END: head = crt0 = E; stub at image end; final jmp E+0;
        # EXEC = L + __reloc_stub_off.
        st=$("$NM" "$Q/probe.elf" | awk '$3=="_start"{print $1}')
        stub=$("$NM" "$Q/probe.elf" | awk '$3=="__bbc_reloc_stub"{print $1}')
        send=$("$NM" "$Q/probe.elf" | awk '$3=="__reloc_stub_end"{print $1}')
        crt0=$("$NM" "$Q/probe.elf" | awk '$3=="__bbc_crt0_init"{print $1}')
        off=$("$NM" "$Q/probe.elf" | awk '$3=="__reloc_stub_off"{print $1}')
        len=$("$NM" "$Q/probe.elf" | awk '$3=="__reloc_len"{print $1}')
        extent=$(wc -c < "$Q/probe.bin" | tr -d ' ')
        ssz=$((0x${send:-0} - 0x${stub:-0}))
        exec_addr=$((0x0E00 + 0x${off:-0}))
        {
            echo "# sweep-master[E=&$hex] static gate (stub-at-END)"
            echo "_start=$st stub=$stub stub_end=$send crt0=$crt0 off=$off len=$len (E=$E extent=$extent stub_size=$ssz)"
            ok=1
            [ -n "$st" ] && [ "$st" = "$crt0" ] && [ "$((0x$st))" = "$((E))" ] || {
                echo "STATIC FAIL: _start != crt0_init != E (head must be the crt0 chain)"; ok=0; }
            [ -n "$off" ] && [ -n "$len" ] && [ "$((0x$len))" = "$extent" ] || {
                echo "STATIC FAIL: __reloc_len ($len) != image extent ($extent)"; ok=0; }
            [ -n "$off" ] && [ -n "$send" ] && [ -n "$stub" ] && \
                [ "$((0x$off + 0x$send - 0x$stub))" = "$extent" ] || {
                echo "STATIC FAIL: stub_off + stub_size != extent (stub not at image end)"; ok=0; }
            jmp_ln=$("$OD" -d --no-show-raw-insn "$Q/probe.elf" | \
                    awk '/<__bbc_reloc_stub>:/{f=1;next} f&&/jmp/{print;exit}')
            first_ln=$("$OD" -d --no-show-raw-insn "$Q/probe.elf" | \
                    awk '/<__bbc_reloc_stub>:/{f=1;next} f&&NF{print;exit}')
            echo "$jmp_ln" | grep -q "<_start>" || \
                echo "$jmp_ln" | grep -qE "jmp[[:space:]]+\\\$0*$(printf '%X' "$E")" || {
                echo "STATIC FAIL: stub final jmp does not target E+0 (_start): $jmp_ln"; ok=0; }
            echo "$first_ln" | grep -q 'lda.*#\$53' || {
                echo "STATIC FAIL: stub entry marker (lda #\$53) not first: $first_ln"; ok=0; }
            [ "$ok" -eq 1 ] && echo "STATIC OK"
        } > "$Q/static.txt"
        sed 's/^/   /' "$Q/static.txt" >> "$SUM"
        if ! grep -q "^STATIC OK" "$Q/static.txt"; then
            fail "sweep-master[E=&$hex] static gate — launch skipped (UNAVAILABLE never a pass)"
            echo "&$hex | STATIC-FAIL | - | - | - | - | FAIL" >> "$SWEEPT"
            E=$((E + 0x100)); continue
        fi

        # --- disc + run (rule 7: disc_build validates build/read-back first) ---
        BOOT=$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r*RUN R1')
        if ! disc_build "$Q/R1.ssd" "RELOC SWEEP" "$BOOT" \
                "R1:0x0E00:$exec_addr:$Q/probe.bin"; then
            fail "sweep-master[E=&$hex] disc build/read-back (launch skipped)"
            echo "&$hex | DISC-FAIL | - | - | - | - | FAIL" >> "$SWEEPT"
            E=$((E + 0x100)); continue
        fi
        run_probe "$Q/bjj" 90 40000000 "-master" "$Q/R1.ssd" \
            "sweep-master E=&$hex: stub marker + R1 fixture + clean exit (&FEE2 trap)"

        # --- verdict (Master: re-boot N/A — see leg header) ---
        # Marker detection is THREE-fold: the stub's entry 'S' lands
        # immediately after the '*RUN R1' boot echo (mkt_ct — the
        # boot-adjacent count, independent of the fixture text), plus the
        # 'SR1-' / 'SR1-START' sequences when the program output follows.
        seq_ct=$(grep -aoF 'SR1-START' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
        pre_ct=$(grep -aoF 'SR1-' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
        mkt_ct=$(python3 -c 'import sys; print(open(sys.argv[1],"rb").read().count(b"*RUN R1\n\rS"))' "$RUNDIR/stdout-assert.txt" 2>/dev/null || echo 0)
        start_ct=$(grep -aoF 'R1-START' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
        done_ct=$(grep -aoF 'R1-DONE' "$RUNDIR/stdout-assert.txt" 2>/dev/null | wc -l)
        bytes_line=$(grep -aoE 'R1-BYTES:[0-9A-F]{16}' "$RUNDIR/stdout-assert.txt" 2>/dev/null | head -1 | sed 's/R1-BYTES://')
        img_head=$(head -c 8 "$Q/probe.bin" | od -An -tx1 | tr -d ' \n' | tr 'a-f' 'A-F')
        bytes_ok="no"
        [ -n "$bytes_line" ] && [ "$bytes_line" = "$img_head" ] && bytes_ok="yes"
        extent=$(wc -c < "$Q/probe.bin" | tr -d ' ')
        gap=$((0x0E00 - E))
        if [ "$RC" -eq 124 ]; then
            verdict="RUN-FAILED-TIMEOUT"          # §9: timeout fails, never a pass
        elif [ "$mkt_ct" -lt 1 ] && [ "$seq_ct" -lt 1 ] && [ "$pre_ct" -lt 1 ]; then
            verdict="RELOC-FAILED:STUB-NOT-RAN"   # marker absent
        elif [ "$seq_ct" -lt 1 ]; then
            verdict="RELOC-FAILED:COPY-RESUME-FAILED"  # marker ran, no complete START
        elif [ "$done_ct" -lt 1 ]; then
            verdict="RELOC-FAILED:CRASH"          # START without DONE
        elif [ "$bytes_ok" != "yes" ]; then
            verdict="RELOC-FAILED:COPY-FAILED"    # bytes at E != image head
        elif [ "$RC" -ne 0 ]; then
            verdict="RELOC-FAILED:EXIT-rc=$RC"    # clean exit expected (rc=0 via &FEE2 trap)
        else
            verdict="RELOC-OK"
        fi
        {
            echo "# sweep-master[E=&$hex] verdict — $(date -u +%FT%TZ)"
            echo "run: $RUNDIR (rc=$RC)"
            echo "repro: sh tests/reloc/run-reloc-impl.sh sweep-master (full cmd in $RUNDIR/meta.txt)"
            echo "caveat-warning: $warn"
            echo "rc=$RC  marker(S)=$mkt_ct  marker+START(SR1-START)=$seq_ct  SR1-=$pre_ct  R1-START=$start_ct  R1-DONE=$done_ct"
            echo "bytes-at-E: ${bytes_line:-<none>}  image-head: $img_head  match: $bytes_ok"
            echo "extent=0x$(printf '%X' "$extent")  gap(L-E)=$gap  stub-size=$ssz  safe-copy-requires: gap >= stub-size (stub-at-END)"
            echo "VERDICT: $verdict"
            echo "note: Master re-boot detection N/A — reset exit writes the &FEE0-&FEFF tube"
            echo "  region -> beebjit &FEE2 exit trap -> clean exit rc=0. KNOWN Master"
            echo "  limitation, NOT a reloc failure. Verdict = stub-ran + program-ran + clean exit."
        } > "$Q/verdict.txt"
        # COPY-RESUME-FAILED root-cause note (stub-at-END, 2026-12-21):
        # the write head (E+i) reaches the END stub at i = gap + stub_off;
        # it can clobber the EXECUTING stub before the loop finishes only
        # when gap < stub-size. A marker-ran/no-START verdict with
        # gap >= stub-size is a DIFFERENT cause (e.g. the footprint
        # clobbering LIVE MOS structures — the &0800 finding).
        if [ "$verdict" = "RELOC-FAILED:COPY-RESUME-FAILED" ] && [ "$gap" -lt "$ssz" ]; then
            echo "root-cause: gap ($gap) < stub-size ($ssz) — the copy write head" >> "$Q/verdict.txt"
            echo "  overwrites the EXECUTING end-stub before the loop finishes." >> "$Q/verdict.txt"
        elif [ "$verdict" = "RELOC-FAILED:COPY-RESUME-FAILED" ]; then
            echo "root-cause: gap ($gap) >= stub-size ($ssz) — NOT self-overwrite;" >> "$Q/verdict.txt"
            echo "  a different clobber cause (e.g. footprint over LIVE MOS structures)." >> "$Q/verdict.txt"
        fi
        sed 's/^/   /' "$Q/verdict.txt" >> "$SUM"
        # NON-GATING (owner decision 2026-12-21): a non-OK runtime verdict
        # is a FINDING (the sweep maps usable destinations), never a wave
        # failure. Build/static/disc failures above keep gating.
        case "$verdict" in
            RELOC-OK) pass "sweep-master[E=&$hex]: $verdict" ;;
            *) note "FINDING (non-gating): sweep-master[E=&$hex]: $verdict" ;;
        esac
        echo "&$hex | $warn | $mkt_ct | $seq_ct/$done_ct | $bytes_ok | $RC | $verdict" >> "$SWEEPT"
        E=$((E + 0x100))
    done

    echo >> "$SUM"
    echo "== sweep-master summary (EXPLORATORY — non-gating, owner decision 2026-12-21) ==" | tee -a "$SUM"
    sed 's/^/   /' "$SWEEPT" >> "$SUM"
}

# ============================================================================
# dispatch
# ============================================================================
case "$WHICH" in
    all)         leg_identity; leg_warnings; leg_rejects; \
                 leg_reset; \
                 reloc_leg bbc model-b 0x0400 0x1900 20000000 60 "" \
                     "$(printf '*BASIC\rMODE 7\r')"; \
                 reloc_leg master master128 0x0400 0x0E00 40000000 90 "-master" \
                     "$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r')"; \
                 leg_sweep_master ;;
    identity)    leg_identity ;;
    warnings)    leg_warnings ;;
    rejects)     leg_rejects ;;
    reset)       leg_reset ;;
    reloc-bbc)   reloc_leg bbc model-b 0x0400 0x1900 20000000 60 "" \
                     "$(printf '*BASIC\rMODE 7\r')" ;;
    reloc-master) reloc_leg master master128 0x0400 0x0E00 40000000 90 "-master" \
                     "$(printf '*FX2,1\r*FX3,5\r*BASIC\rMODE 7\r')" ;;
    sweep-master) leg_sweep_master ;;
    *) echo "usage: run-reloc-impl.sh [identity|warnings|rejects|reset|reloc-bbc|reloc-master|sweep-master|all]" >&2; exit 2 ;;
esac

echo >> "$SUM"
echo "== wave complete — $(date -u +%FT%TZ) ==" | tee -a "$SUM"
note "legs: FAIL=$FAILN UNAVAILABLE=$UNAVN"
if [ "$FAILN" -ne 0 ]; then
    echo "RUNNER VERDICT: FAIL (exit 1)" | tee -a "$SUM"
    exit 1
elif [ "$UNAVN" -ne 0 ]; then
    echo "RUNNER VERDICT: UNAVAILABLE (exit 3 — never a pass)" | tee -a "$SUM"
    exit 3
else
    echo "RUNNER VERDICT: PASS (exit 0)" | tee -a "$SUM"
    exit 0
fi
