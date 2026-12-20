#!/bin/sh
# BeebCC M2 launcher runner (LAUNCH dispatch) — the RUNTIME half of PLAN
# §6:151 (docs/launcher-design.md). Tests tools/launcher/ (launcher source +
# generator) against tests/launcher/ payloads on beebjit (primary) and B-Em
# (secondary, P3).
#
# TREE DISCIPLINE: this runner writes ONLY build/launcher/,
# artifacts/launcher/ (+ artifacts/launcher/scratch/ discs). tests/m2/,
# tests/m1/, tests/m0/, artifacts/m0|m1|m2/, build/m0|m1|m2/ and every
# committed tree are UNTOUCHED (QA#7 audits artifacts/m2/ + tests/m2/
# concurrently). Scratch discs ONLY under artifacts/launcher/scratch/.
#
# RUN DISCIPLINE (run-m2-files5c.sh pattern, §9):
#  - fresh RUNDIR naming on EVERY path, primary AND bail-retry (fresh_rid —
#    the twice-learned violation pattern);
#  - DFS ROM sha256 recorded in the header AND on every run line (prefix
#    ea8230cf — m0-inventory general/dfs09.rom); prefix mismatch FAILS the
#    run section;
#  - tools/m0run.sh recording (M0RUN_EXPECTED per run); timeout/crash/
#    missing output = FAILED run, kept honestly; skipped != pass;
#  - filtered-stdout token assertions (beebjit host-log lines stripped from
#    the assertion copy; the RAW capture remains the recorded evidence);
#  - NMOS allowlist scan + nop-encoding check on every image (launcher,
#    payloads, generated trampoline);
#  - zp profile checks: .zp.data/.zp.bss sizes 0 + __rc31 == 0x8F
#    (runtime objects + wrappers, not just C symbols);
#  - launcher extent assertion: all ram sections end <= &7C00 and .text at
#    the declared base &6400 (link overflow fails the build — lld region
#    report is the M1-style refusal, one level up);
#  - beebjit: cwd build/upstream/beebjit; ASLR bail-retry convention
#    (bailed run = exit != 0 + BAILING stderr + empty stdout: recorded as
#    FAILED per §9, dir KEPT, retried into a FRESH RUNDIR; never patch the
#    pinned source);
#  - B-Em (P3): isolated HOME=/tmp/opencode/bem-home (cfg model=3 +
#    vdfsenable=false VERIFIED before every run and after — B-Em writes
#    config back on exit; restore if changed); responder-check (b-emlog
#    "format Acorn DFS" — vdfs inert at vdfsenable=false per EMU#2; §7
#    guard docs/hardware/bem-headless.md); DFS ROM hash + vdfsenable state
#    recorded per run; fresh CMOS per run; cwd = B-Em clone root;
#    debugger sync via the generated marker addresses (lnch_refused_dump /
#    lnch_done_dump); stream verified with tools/streamcheck.py bem.
#
# BUILD DISCLOSURE: the launcher links with DIRECT ld.lld +
# tools/launcher/launcher.ld because mos-bbc-clang ALWAYS appends its
# platform -Tlink.ld (absolute, probe-verified) and lld processes every -T
# script — a second script defining MEMORY regions fails with "region 'zp'
# already defined" (probe evidence recorded in the dispatch report). The
# command line mirrors the driver's ld.lld invocation captured via -v
# (--gc-sections --sort-section=alignment -u __bbc_crt0_init, the platform
# lib paths, -l:crt0.o -lcrt0 -lcrt -lc). Payloads link through the normal
# driver (platform link.ld, load/exec &1900 — the payload contract).
#
# CASES:
#   OK   — legitimate payload (PLDOK1, payload_ok.img): load proceeds,
#          payload runs, clean return (P2).
#   BIG  — synthetic oversized file (PLDBIG1 = payload_ok + zero padding to
#          0x6400 > capacity 0x6300): refusal "exceeds HIMEM" (check 3),
#          payload NEVER written (P1). The real payload_big.c ALSO gets a
#          negative-link attempt: the platform linker must REFUSE it (M1
#          build-time rule re-confirmed; the synthetic file represents a
#          build-time check bypassed — e.g. a foreign/legacy file on the
#          disc — which the runtime half must still catch).
#   MID  — mid-sized real image (PLDMID1, payload_mid.img, length in
#          (0x4B00, 0x6300]): fits HIMEM (check 3 passes) but overlaps the
#          launcher's declared extent -> refusal "launcher extent" (check
#          4 — the placement-protection case).
#   MIS  — baked name PLDMIS1 absent from the disc: refusal "file missing"
#          via the MEASURED op-5 plain-A=00 path (C5M, 5b/5c2 re-confirmed)
#          (P4a). The load is never attempted (op-255-missing is unmeasured
#          — D6; see launcher.c decision header).
set -u
LC_ALL=C
export LC_ALL

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
TC="$ROOT/build/toolchain/llvm-mos"
CC="$TC/bin/mos-bbc-clang"
NM="$TC/bin/llvm-nm"
OD="$TC/bin/llvm-objdump"
RE="$TC/bin/llvm-readelf"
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
OUT="$ROOT/build/launcher"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT";; esac
EV="$ROOT/artifacts/launcher"
DFSROM="$BJJ/roms/DFS-0.9.rom"
DFSEXP="ea8230cf"          # m0-inventory general/dfs09.rom sha256 prefix
LAUNCH_BASE_HEX=6400       # declared launcher base (launcher.ld + launcher.c)
LAUNCH_END_HEX=7C00        # declared extent end (exclusive)

# B-Em (P3) — isolated home + clone root (docs/hardware/bem-headless.md)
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

# ---- summary file (fresh naming; never overwrites evidence) -----------------
SUM="$EV/launcher-summary.txt"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/launcher-summary-$sn.txt"; done
mkdir -p "$OUT" "$EV" "$EV/scratch"
: > "$SUM"

# First unused run-dir name under $EV for BASE (primary AND every retry).
fresh_rid() {   # fresh_rid BASE
    fr_base=$1
    fr_rid=$fr_base
    fr_n=1
    while [ -e "$EV/$fr_rid" ]; do
        fr_n=$((fr_n + 1))
        fr_rid="$fr_base-$fr_n"
    done
    printf '%s\n' "$fr_rid"
}

fail=0
unavail=0

note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
# REVIEW FIX 2026-12-19: B-Em tree is user-supplied (BEEBCC_BEM env;
# hard rule 5 — no hardcoded home). Unset -> explicit UNAVAILABLE +
# PARTIAL (§3:78/§9), never a confusing "ROM missing: /roms/..." FAIL.
if [ -z "$BEM" ]; then
    note "UNAVAILABLE B-Em tree + borrowed ROM source: BEEBCC_BEM unset (user-supplied prerequisite, hard rule 5); export BEEBCC_BEM=<b-em tree> to enable"
    echo "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)." >> "$SUM"
    exit 3
fi

# Documented NMOS 6502 mnemonic allowlist — same set as run-m2-*.sh.
NMOS_WWH=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

FLAGGED=""
nmos_scan() {   # nmos_scan ELF — allowlist scan; sets global FLAGGED
    "$OD" -d --no-show-raw-insn "$1" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$1.mnemonics"
    FLAGGED=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WWH" in
            *" $m "*) ;;
            *) FLAGGED="$FLAGGED $m" ;;
        esac
    done < "$1.mnemonics"
}

nop_check() {
    "$OD" -d "$1" 2>/dev/null |
        awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
        sort -u | grep -v '^ea$'
}

wrk() {   # wrk ELF SYMBOL COUNT — first COUNT instructions of a symbol
    "$OD" -d --no-show-raw-insn "$1" 2>/dev/null |
        awk -v sym="<$2>:" -v want="$3" '$0 ~ sym {f=1;next} f&&/^[[:space:]]*[0-9a-f]+:/{n++;print $2,$3; if(n>=want)exit}'
}

# Section-extent helper: max end address of the ram sections + placement.
# Usage: extent_info ELF -> prints "TEXT_ADDR MAX_END" (hex, no 0x).
# LAUNCH2 fix (formal run 1): the parser must consume llvm-readelf -S TEXT
# output — run 1 decoded the raw ELF BYTES with a readelf-style regex, which
# never matches (fail-OPEN: .text at 0x0000, bogus extent PASS). Readelf
# output via pipe; a readelf failure now yields 0000 0000 = fail-closed.
extent_info() {
    "$RE" -S "$1" 2>/dev/null | python3 -c '
import re, sys
out = sys.stdin.read()
text_addr = None
max_end = 0
pat = re.compile(r"\[\s*\d+\]\s+(\.\S+)\s+(\S+)\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)\s+([0-9a-fA-F]+)")
for m in pat.finditer(out):
    name, typ = m.group(1), m.group(2)
    addr, size = int(m.group(3), 16), int(m.group(5), 16)
    if name == ".text":
        text_addr = addr
    if name in (".text", ".rodata", ".data", ".bss", ".noinit") and typ in ("PROGBITS", "NOBITS"):
        if addr >= 0x1000:            # skip zp (addr 0x90) and header noise
            max_end = max(max_end, addr + size)
print("%04x %04x" % (text_addr or 0, max_end))
'
}

# zp profile checks — sets ZP_OK (1/0), prints sizes.
zp_check() {   # zp_check ELF
    zc_sizes=$("$RE" -S "$1" 2>/dev/null | grep -E "\.zp\.(data|bss)" | awk '{printf "%s=%s ", $3, $7}')
    zc_rc31=$("$NM" "$1" 2>/dev/null | awk '$3=="__rc31"{print $1}')
    printf '%s __rc31=%s\n' "$zc_sizes" "$zc_rc31"
}

# ---- DFS ROM hash — recorded in the header and on EVERY run line ------------
if [ -f "$DFSROM" ]; then
    DFSSH=$(sha256sum "$DFSROM" | cut -d' ' -f1)
    case "$DFSSH" in
        "$DFSEXP"*) DFSHOK=1 ;;
        *)          DFSHOK=0 ;;
    esac
else
    DFSSH="MISSING"
    DFSHOK=0
fi

{
    echo "# M2 launcher summary (LAUNCH dispatch: runtime load-boundary checks) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP — m0-inventory general/dfs09.rom)"
    echo "# launcher tree (sha256):"
    sha256sum "$ROOT/tools/launcher/launcher.c" "$ROOT/tools/launcher/launcher.ld" \
        "$ROOT/tools/launcher/gen-launcher.sh" 2>/dev/null | sed 's/^/   /'
    echo "# payload sources (sha256):"
    sha256sum "$ROOT/tests/launcher/payload_ok.c" "$ROOT/tests/launcher/payload_big.c" \
        "$ROOT/tests/launcher/payload_mid.c" "$ROOT/tests/launcher/run-launcher.sh" 2>/dev/null | sed 's/^/   /'
    echo "# manifest: targets/model-b/manifest.txt (KEY=VALUE; generator-parsed)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ---- case data ---------------------------------------------------------------
case_name() {
    case "$1" in
        OK)  printf 'PLDOK1' ;;
        BIG) printf 'PLDBIG1' ;;
        MID) printf 'PLDMID1' ;;
        MIS) printf 'PLDMIS1' ;;
        *)   printf '' ;;
    esac
}
case_disc() { printf '%s/scratch/LNC%s1.ssd' "$EV" "$1"; }
case_rid() {
    case "$1" in
        OK)  printf 'bjj-lnc-ok' ;;
        BIG) printf 'bjj-lnc-big' ;;
        MID) printf 'bjj-lnc-mid' ;;
        MIS) printf 'bjj-lnc-mis' ;;
    esac
}

# ---- build helpers ------------------------------------------------------------
# build_payload PROG CFILE — payload through the NORMAL driver (platform
# link.ld, load/exec &1900 — the payload contract). Sets IMG, ELF.
# LAUNCH2 fix (formal run 1): canonical file names payload_<lc>.{s,o,img,map}
# (lc = lowercased PROG). Run 1 wrote $PROG.img while gen_case expected
# payload_$PROG.img and payload_path/synth_oversized expected payload_<lc>.img
# — three conventions, zero consumers found (smoke was manual commands; the
# runner was never run end-to-end until LAUNCH2).
build_payload() {   # build_payload PROG CFILE
    bprog=$1; bcfile=$2
    blc=$(printf '%s' "$bprog" | tr 'A-Z' 'a-z')
    bd="$OUT/$bprog"
    mkdir -p "$bd"
    if ! "$CC" "-O0" -fno-lto -S "$bcfile" -o "$bd/payload_$blc.s" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog asm listing"; IMG=""; return
    fi
    if ! "$CC" "-O0" -fno-lto -c "$bcfile" -o "$bd/payload_$blc.o" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog compile"; IMG=""; return
    fi
    if ! "$CC" "-O0" "$bd/payload_$blc.o" -o "$bd/payload_$blc.img" \
            -Wl,-Map="$bd/payload_$blc.map" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog link"; IMG=""; return
    fi
    IMG="$bd/payload_$blc.img"
    ELF="$bd/payload_$blc.img.elf"
    {
        echo "-- $bprog payload: image_bytes=$(stat -c %s "$bd/payload_$blc.img") disc_sha256=$(sha256sum "$bd/payload_$blc.img" | cut -d' ' -f1)"
        echo "-- zp region sizes (must be 0): $(zp_check "$ELF")"
    } >> "$SUM"
}

# build_payload_negative PROG — the OVERSIZED payload MUST FAIL to link
# (M1 build-time region refusal — the runtime refusal case uses the
# synthetic file instead; this re-confirms the build-time layer).
build_payload_negative() {   # build_payload_negative PROG
    bprog=$1
    bd="$OUT/$bprog"
    mkdir -p "$bd"
    if "$CC" "-O0" -fno-lto -c "$ROOT/tests/launcher/$bprog.c" -o "$bd/$bprog.o" >> "$bd/build.txt" 2>&1 \
       && "$CC" "-O0" "$bd/$bprog.o" -o "$bd/$bprog.img" >> "$bd/build.txt" 2>&1; then
        note "FAIL: $bprog OVERSIZED payload LINKED — the M1 build-time region refusal did NOT fire (expected: ld.lld region overflow report)"
        fail=1
        return
    fi
    sed 's/^/   /' "$bd/build.txt" | head -6 >> "$SUM"
    note "PASS: $bprog oversized payload refused at LINK time (M1 build-time region rule re-confirmed; lld report above) — the runtime refusal case uses the synthetic oversized file"
}

# synth_oversized — synthetic oversized disc file: payload_ok + zero padding
# to 0x6400 (> capacity 0x6300). Never loaded (refusal precedes the load);
# the LENGTH is the tested property.
synth_oversized() {
    so="$OUT/BIG/payload_big_syn.img"
    mkdir -p "$OUT/BIG"
    python3 - "$OUT/OK/payload_ok.img" "$so" 25600 <<'PYEOF'
import sys
src, dst, target = sys.argv[1], sys.argv[2], int(sys.argv[3])
data = open(src, 'rb').read()
assert len(data) < target, "payload_ok already >= target"
open(dst, 'wb').write(data + bytes(target - len(data)))
print(f"synthetic oversized: {target} bytes (0x{target:x}) > capacity 0x6300")
PYEOF
}

# gen_case CASE — run the generator for the case (baked header + trampoline).
gen_case() {   # gen_case CASE
    gc=$1
    gd="$OUT/$gc"
    gname=$(case_name "$gc")
    mkdir -p "$gd"
    case "$gc" in
        MIS) gargs="--payload-len 845" ;;   # baked length irrelevant (presence check fires first)
        BIG) gargs="--payload-img $gd/payload_big_syn.img" ;;
        # LAUNCH2 fix: canonical payload_<lc>.img via payload_path (run 1
        # expected payload_$PROG.img — a name nothing ever produced).
        *)   gargs="--payload-img $(payload_path "$gc")" ;;
    esac
    # shellcheck disable=SC2086
    sh "$ROOT/tools/launcher/gen-launcher.sh" --manifest "$ROOT/targets/model-b/manifest.txt" \
        $gargs --name "$gname" --outdir "$gd" --case "$gc" > "$gd/gen.txt" 2>&1
    grc=$?
    # LAUNCH2 fix: capture the generator's REAL exit status (run 1 read $?
    # AFTER `if !` — always 0, misleading FAIL lines).
    if [ "$grc" -ne 0 ]; then
        note "FAIL: gen_case $gc (generator rc=$grc; see $gd/gen.txt)"
        sed 's/^/   /' "$gd/gen.txt" >> "$SUM"
        fail=1
        return
    fi
    {
        echo "-- gen_case $gc: $(cat "$gd/gen.txt")"
        echo "-- baked header ($gd/launcher_baked.h):"
        sed 's/^/   /' "$gd/launcher_baked.h" >> "$SUM" 2>/dev/null || true
    } >> "$SUM"
}

# build_launcher CASE — compile launcher.c + generated trampoline, link with
# DIRECT ld.lld + tools/launcher/launcher.ld (build disclosure above). Sets
# IMG, ELF; asserts extent + placement + zp profile.
build_launcher() {   # build_launcher CASE
    lc=$1
    ld_dir="$OUT/$lc"
    gname=$(case_name "$lc")
    mkdir -p "$ld_dir"
    if ! "$CC" "-O0" -fno-lto -I"$ld_dir" -S "$ROOT/tools/launcher/launcher.c" -o "$ld_dir/launcher.s" >> "$ld_dir/build.txt" 2>&1; then
        note "FAIL: launcher[$lc] asm listing"; return
    fi
    if ! "$CC" "-O0" -fno-lto -I"$ld_dir" -c "$ROOT/tools/launcher/launcher.c" -o "$ld_dir/launcher.o" >> "$ld_dir/build.txt" 2>&1; then
        note "FAIL: launcher[$lc] compile"; return
    fi
    if ! "$CC" "-O0" -fno-lto -c "$ld_dir/launcher-tramp.S" -o "$ld_dir/launcher-tramp.o" >> "$ld_dir/build.txt" 2>&1; then
        note "FAIL: launcher[$lc] trampoline assemble"; return
    fi
    if ! "$TC/bin/ld.lld" --gc-sections --sort-section=alignment -u __bbc_crt0_init \
            "$ld_dir/launcher.o" "$ld_dir/launcher-tramp.o" -Map="$ld_dir/launcher.map" \
            -L"$TC/mos-platform/bbc/lib" -L"$TC/mos-platform/common/lib" \
            -l:crt0.o -lcrt0 -lcrt -lc -T"$ROOT/tools/launcher/launcher.ld" \
            -o "$ld_dir/launcher.img" >> "$ld_dir/build.txt" 2>&1; then
        note "FAIL: launcher[$lc] link (lld region report:)"; sed 's/^/   /' "$ld_dir/build.txt" | tail -6 >> "$SUM"
        fail=1
        return
    fi
    IMG="$ld_dir/launcher.img"
    ELF="$ld_dir/launcher.img.elf"
    {
        echo "-- launcher[$lc]: image_bytes=$(stat -c %s "$ld_dir/launcher.img") disc_sha256=$(sha256sum "$ld_dir/launcher.img" | cut -d' ' -f1)"
        echo "-- zp region sizes (must be 0): $(zp_check "$ELF")"
    } >> "$SUM"
    # placement + extent assertion
    ei=$(extent_info "$ELF")
    tex=$(echo "$ei" | cut -d' ' -f1)
    mend=$(echo "$ei" | cut -d' ' -f2)
    {
        echo "-- extent: .text at 0x$tex (declared base 0x$LAUNCH_BASE_HEX), max ram-section end 0x$mend (declared extent end 0x$LAUNCH_END_HEX exclusive)"
    } >> "$SUM"
    if [ "$tex" != "$LAUNCH_BASE_HEX" ]; then
        note "FAIL: launcher[$lc] placement: .text at 0x$tex, declared base 0x$LAUNCH_BASE_HEX"; fail=1
    fi
    if [ "$((16#$mend))" -gt "$((16#$LAUNCH_END_HEX))" ]; then
        note "FAIL: launcher[$lc] extent: sections end 0x$mend beyond declared extent end 0x$LAUNCH_END_HEX"; fail=1
    else
        note "PASS: launcher[$lc] extent 0x$LAUNCH_BASE_HEX-0x$(printf '%04x' "$((16#$mend - 1))") within declared [&$LAUNCH_BASE_HEX, &$LAUNCH_END_HEX) (margin $((16#$LAUNCH_END_HEX - 16#$mend)) bytes)"
    fi
    # wrapper-shape proofs (the landed bindings — re-proved on the launcher image)
    w=$(wrk "$ELF" osfile 3)
    echo "$w" | grep -q "ldx" && echo "$w" | grep -q "ldy" && echo "$w" | grep -q "jmp" && echo "$w" | grep -q "ffdd" || {
        note "FAIL: launcher[$lc] osfile wrapper missing ldx/ldy/jmp \$FFDD"; fail=1; }
    w=$(wrk "$ELF" launch_tramp 1)
    echo "$w" | grep -q "jmp" || { note "FAIL: launcher[$lc] launch_tramp missing JMP"; fail=1; }
    # ABI call-site proof: pointer arg in __rc2/__rc3 (the measured rule)
    n=$(grep -c 'jsr[[:space:]]*osfile$' "$ld_dir/launcher.s")
    [ "$n" -ge 2 ] || { note "FAIL: launcher[$lc] osfile call-site count $n < 2 (op 5 + op 255)"; fail=1; }
    n=$(grep -c 'jsr[[:space:]]*osbyte16$' "$ld_dir/launcher.s")
    [ "$n" -eq 3 ] || { note "FAIL: launcher[$lc] osbyte16 call-site count $n != 3 (&83/&84/&85)"; fail=1; }
    # NMOS + nop scans
    nmos_scan "$ELF"
    if [ -n "$FLAGGED" ]; then
        note "FAIL: launcher[$lc] NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
    else
        note "PASS: launcher[$lc] NMOS-clean (incl. generated trampoline + markers)"
    fi
    nops=$(nop_check "$ELF")
    if [ -n "$nops" ]; then
        note "FAIL: launcher[$lc] NOP-ENCODING FLAGGED:$nops"; fail=1
    fi
}

# mk_disc CASE [PAYLOAD_SPEC] — scratch disc (NEVER a recorded evidence disc)
mk_disc() {   # mk_disc CASE
    dc=$1
    gname=$(case_name "$dc")
    dd="$OUT/$dc"
    boot=$(printf '*BASIC\rMODE 7\r*RUN LAUNCH')
    # NOTE: the boot string contains CR — command substitution preserves it
    # (the 5c runner pattern); mkssd appends the final CR itself.
    if [ "$dc" = "MIS" ]; then
        python3 "$ROOT/tools/mkssd.py" build -o "$(case_disc "$dc")" -t "BEEBCC LNC" \
            --boot "$boot" "LAUNCH:0x$LAUNCH_BASE_HEX:0x$LAUNCH_BASE_HEX:$dd/launcher.img" \
            >> "$dd/mkssd.txt" 2>&1
    else
        python3 "$ROOT/tools/mkssd.py" build -o "$(case_disc "$dc")" -t "BEEBCC LNC" \
            --boot "$boot" "LAUNCH:0x$LAUNCH_BASE_HEX:0x$LAUNCH_BASE_HEX:$dd/launcher.img" \
            "$gname:0x1900:0x1900:$(payload_path "$dc")" \
            >> "$dd/mkssd.txt" 2>&1
    fi
    if [ $? -eq 0 ] && python3 "$ROOT/tools/mkssd.py" read "$(case_disc "$dc")" >> "$dd/mkssd.txt" 2>&1; then
        note "PASS: scratch disc $(case_disc "$dc") built + mkssd read-back (sha256=$(sha256sum "$(case_disc "$dc")" | cut -d' ' -f1))"
    else
        note "FAIL: mkssd disc $dc"; fail=1
    fi
}

payload_path() {
    case "$1" in
        BIG) printf '%s/BIG/payload_big_syn.img' "$OUT" ;;
        *)   printf '%s/%s/payload_%s.img' "$OUT" "$1" "$(echo "$1" | tr 'A-Z' 'a-z')" ;;
    esac
}

# ---- beebjit run helpers (5c pattern) -----------------------------------------
run_bjj() {   # run_bjj RID DISK TMO CYCLES
    rid=$1; disc=$2; tmo=$3; cyc=$4
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rid" "$tmo" "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$disc" -cycles "$cyc"
    RUN_RC=$?
    note "   $rid: beebjit exit $RUN_RC (DFS ROM sha256 $DFSSH)"
}

run_case() {   # run_case BASE DISK EXPECTED TMO CYCLES — fresh dir + bail-retry
    base=$1; disc=$2; RUN_EXPECTED=$3; tmo=$4; cyc=$5
    rid=$(fresh_rid "$base")
    RUN_FINAL="$EV/$rid"
    run_bjj "$rid" "$disc" "$tmo" "$cyc"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rid/stderr.txt"; then
        retry_rid=$(fresh_rid "${rid}-retry")
        note "BAIL $rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — recorded as FAILED run per §9; retrying into FRESH RUNDIR $retry_rid"
        sed 's/^/   /' "$EV/$rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$retry_rid"
        run_bjj "$retry_rid" "$disc" "$tmo" "$cyc"
    fi
    # Assertion basis (IMPL#5b run-2 finding): beebjit HOST log lines interleave
    # into the RAW stdout capture and can SPLIT guest tokens mid-stream. The raw
    # capture remains the recorded evidence (§9); token assertions run against a
    # copy with each host-log run INCLUDING its trailing newline removed.
    if [ -f "$RUN_FINAL/stdout.txt" ]; then
        python3 - "$RUN_FINAL/stdout.txt" "$RUN_FINAL/stdout-assert.txt" <<'PYEOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
data = open(src, 'rb').read()
data = re.sub(rb'(?:info|unimplemented):[a-z]+:[^\n]*\n?', b'', data)
open(dst, 'wb').write(data)
PYEOF
        SOA="$RUN_FINAL/stdout-assert.txt"
    else
        SOA="$RUN_FINAL/stdout.txt"
    fi
}

check_run() {   # check_run RUNDIR LABEL SPECS... — m1check byte-exact counting
    rund=$1; label=$2; shift 2
    cf="$rund/m1check.txt"
    mcap="$rund/stdout-assert.txt"
    [ -f "$mcap" ] || mcap="$rund/stdout.txt"
    python3 "$ROOT/tools/m1check.py" "$mcap" "$@" > "$cf" 2>&1
    crc=$?
    {
        echo "-- $label assertions ($rund):"
        sed 's/^/   /' "$cf"
    } >> "$SUM"
    if [ "$crc" -eq 0 ]; then
        note "PASS: $label stream assertions"
    else
        note "FAIL: $label stream assertions (exit $crc)"; fail=1
    fi
}

# ==============================================================================
# A. generator self-check + payloads
# ==============================================================================
echo >> "$SUM"
echo "== A. generator + payloads (tools/launcher/gen-launcher.sh; tests/launcher/payload_*.c) ==" >> "$SUM"

# A1. payloads
build_payload OK "$ROOT/tests/launcher/payload_ok.c"
if [ -n "${IMG:-}" ]; then
    nmos_scan "$ELF"
    [ -n "$FLAGGED" ] && { note "FAIL: payload_ok NMOS-SCAN FLAGGED:$FLAGGED"; fail=1; } || note "PASS: payload_ok NMOS-clean"
fi
build_payload MID "$ROOT/tests/launcher/payload_mid.c"
if [ -n "${IMG:-}" ]; then
    nmos_scan "$ELF"
    [ -n "$FLAGGED" ] && { note "FAIL: payload_mid NMOS-SCAN FLAGGED:$FLAGGED"; fail=1; } || note "PASS: payload_mid NMOS-clean"
fi
# A2. the oversized REAL payload must fail at link time (M1 build-time rule)
build_payload_negative payload_big
# A3. synthetic oversized disc file (the runtime refusal case input)
if [ -s "$OUT/OK/payload_ok.img" ]; then
    synth_oversized >> "$SUM" 2>&1 || { note "FAIL: synth_oversized"; fail=1; }
else
    note "FAIL: payload_ok missing — synthetic oversized file not built"; fail=1
fi

# ==============================================================================
# B. launcher builds (4 cases) + scans
# ==============================================================================
echo >> "$SUM"
echo "== B. launcher builds x4 (tools/launcher/launcher.c + generated baked constants/trampoline; direct ld.lld — see header disclosure) ==" >> "$SUM"
for c in OK BIG MID MIS; do
    gen_case "$c"
    build_launcher "$c"
done

# ==============================================================================
# C. discs (scratch only)
# ==============================================================================
echo >> "$SUM"
echo "== C. scratch discs (artifacts/launcher/scratch/ ONLY; recorded evidence discs NEVER written) ==" >> "$SUM"
for c in OK BIG MID MIS; do
    mk_disc "$c"
done

# ==============================================================================
# D. beebjit runs + assertions (§9 recorded via tools/m0run.sh; bail-retry)
# ==============================================================================
echo >> "$SUM"
echo "== D. beebjit runs (fresh RUNDIR on every path incl. bail-retry; DFS ROM hash per run) ==" >> "$SUM"
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE D: beebjit not found at build/upstream/beebjit/beebjit — on-target runs not performed (not passes)"
    unavail=1
else

# --- D-OK: the passing case (P2) ---
disc=$(case_disc OK)
if [ ! -s "$disc" ]; then
    note "FAIL D: $disc missing — run skipped (not a pass)"; fail=1
else
    run_case "$(case_rid OK)" "$disc" \
        "PASSING case: launcher checks pass, OSFILE op-255 load proceeds, payload runs (PAYLOAD-RUN S=37 PAYLOAD-DONE), clean return to the launcher (BEEBCC DONE) then to the MOS; NO refusal token; exit 0 expected" \
        60 20000000
    if [ "$RUN_RC" -eq 0 ]; then
        {
            echo "-- launcher measured values (bjj route):"
            grep -aoE '(OSHWM|HIMEM|MODE)=[0-9A-F]+' "$SOA" | sed 's/^/   /'
        } >> "$SUM"
        set --
        for t in 'BEEBCC LAUNCH v1' 'BEEBCC LNCH MEAS' 'BEEBCC LOAD OK' 'BEEBCC LOADED' 'PAYLOAD-RUN S=37' 'PAYLOAD-DONE' 'BEEBCC DONE'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        if grep -aq 'BEEBCC LOAD REFUSED' "$SOA"; then set -- "$@" 'BEEBCC LOAD REFUSED:1'; else set -- "$@" 'BEEBCC LOAD REFUSED:0'; fi
        check_run "$RUN_FINAL" "launcher-OK" "$@"
    else
        note "FAIL D: launcher-OK run failed (exit $RUN_RC — timeout/crash/missing output fail the run, §9)"; fail=1
    fi
fi

# --- D-BIG: oversized refusal (P1 core contract) ---
disc=$(case_disc BIG)
if [ ! -s "$disc" ]; then
    note "FAIL D: $disc missing — run skipped (not a pass)"; fail=1
else
    run_case "$(case_rid BIG)" "$disc" \
        "REFUSAL case (P1): synthetic oversized payload (0x6400 > capacity 0x6300) refused BEFORE any payload write — diagnostic 'BEEBCC LOAD REFUSED: exceeds HIMEM' present; NO load tokens (BEEBCC LOAD OK / LOADED / DONE) and NO payload markers (payload never written, never run); exit 0 expected" \
        60 20000000
    if [ "$RUN_RC" -eq 0 ]; then
        set --
        for t in 'BEEBCC LAUNCH v1' 'BEEBCC LNCH MEAS' 'BEEBCC LOAD REFUSED' 'REFUSED: exceeds HIMEM'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        for t in 'BEEBCC LOAD OK' 'BEEBCC LOADED' 'BEEBCC DONE' 'PAYLOAD'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        check_run "$RUN_FINAL" "launcher-BIG-refusal" "$@"
        # payload-absence hardening (stream-side): the refusal diagnostic is
        # the LAST guest token; nothing after it but MOS/BASIC output.
        last_lnch=$(grep -aon 'BEEBCC [A-Z]*' "$SOA" | tail -1 | cut -d: -f2-)
        note "   payload-absence evidence: last BEEBCC token = '${last_lnch:-none}'; PAYLOAD markers absent; the load trigger was never reached (no LOAD OK/LOADED)"
    else
        note "FAIL D: launcher-BIG run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# --- D-MID: launcher-extent refusal (placement protection) ---
disc=$(case_disc MID)
if [ ! -s "$disc" ]; then
    note "FAIL D: $disc missing — run skipped (not a pass)"; fail=1
else
    run_case "$(case_rid MID)" "$disc" \
        "REFUSAL case (placement): mid-sized payload fits HIMEM but overlaps the launcher's declared extent [&6400, &7C00) — refusal 'BEEBCC LOAD REFUSED: launcher extent'; payload NEVER written (the running launcher is protected mid-OSFILE-call); exit 0 expected" \
        60 20000000
    if [ "$RUN_RC" -eq 0 ]; then
        set --
        for t in 'BEEBCC LAUNCH v1' 'BEEBCC LNCH MEAS' 'BEEBCC LOAD REFUSED' 'REFUSED: launcher extent'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        for t in 'BEEBCC LOAD OK' 'BEEBCC LOADED' 'BEEBCC DONE' 'PAYLOAD'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        check_run "$RUN_FINAL" "launcher-MID-refusal" "$@"
    else
        note "FAIL D: launcher-MID run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

# --- D-MIS: missing-file refusal (P4a — measured op-5 plain-A=00 path) ---
disc=$(case_disc MIS)
if [ ! -s "$disc" ]; then
    note "FAIL D: $disc missing — run skipped (not a pass)"; fail=1
else
    run_case "$(case_rid MIS)" "$disc" \
        "REFUSAL case (P4a): baked payload name PLDMIS1 absent from the disc — OSFILE op-5 catalogue probe returns plain A=00 (MEASURED C5M path, no BRK) — refusal 'BEEBCC LOAD REFUSED: file missing'; the op-255 load is NEVER attempted (unmeasured op-255-missing path not relied on — D6); exit 0 expected" \
        60 20000000
    if [ "$RUN_RC" -eq 0 ]; then
        set --
        for t in 'BEEBCC LAUNCH v1' 'BEEBCC LNCH MEAS' 'BEEBCC LOAD REFUSED' 'REFUSED: file missing'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        for t in 'BEEBCC LOAD OK' 'BEEBCC LOADED' 'BEEBCC DONE' 'PAYLOAD' 'File not found'; do
            if grep -aq -- "$t" "$SOA"; then set -- "$@" "$t:1"; else set -- "$@" "$t:0"; fi
        done
        check_run "$RUN_FINAL" "launcher-MIS-refusal" "$@"
        # 'File not found' must be ABSENT: the op-5 probe answers presence
        # without a DFS error message; a message would indicate the load
        # path was reached (contract violation).
    else
        note "FAIL D: launcher-MIS run failed (exit $RUN_RC — §9)"; fail=1
    fi
fi

fi  # end D (beebjit available)

# ==============================================================================
# E. B-Em runs (P3 — both cases: OK + BIG; isolated home; responder-check first)
# ==============================================================================
echo >> "$SUM"
echo "== E. B-Em runs (P3: OK + BIG; isolated HOME=$BEMHOME; cfg model=3 + vdfsenable=false verified before/after; responder-check; fresh CMOS; cwd = clone root) ==" >> "$SUM"

bem_available=1
if [ ! -x "$BEM/b-em" ]; then
    note "UNAVAILABLE E: B-Em binary not found at $BEM/b-em — B-Em runs not performed (not passes)"
    bem_available=0
    unavail=1
elif [ ! -d "$BEMHOME/.config/b-em" ]; then
    note "UNAVAILABLE E: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — B-Em runs not performed (not passes)"
    bem_available=0
    unavail=1
elif [ ! -s "$BEMROM" ]; then
    note "UNAVAILABLE E: B-Em DFS ROM missing/empty ($BEMROM) — B-Em runs not performed (not passes)"
    bem_available=0
    unavail=1
fi

# cfg verification helper: model=3 + vdfsenable=false must both hold.
bem_cfg_verify() {   # bem_cfg_verify PHASE
    if grep -q '^model=3' "$BEMCFG" 2>/dev/null && grep -q '^vdfsenable=false' "$BEMCFG" 2>/dev/null; then
        note "   cfg verify $1: model=3 + vdfsenable=false OK"
        return 0
    fi
    note "   cfg verify $1: MISMATCH (model=3: $(grep -c '^model=3' "$BEMCFG" 2>/dev/null), vdfsenable=false: $(grep -c '^vdfsenable=false' "$BEMCFG" 2>/dev/null)) — attempting restore"
    sed -i 's/^model=.*/model=3/; s/^vdfsenable=.*/vdfsenable=false/' "$BEMCFG" 2>/dev/null
    if grep -q '^model=3' "$BEMCFG" && grep -q '^vdfsenable=false' "$BEMCFG"; then
        note "   cfg restore OK (post-restore verify passed)"
        return 0
    fi
    note "   cfg RESTORE FAILED — B-Em runs invalid as model-b evidence"; fail=1
    return 1
}

run_bem_case() {   # run_bem_case CASE RID_BASE DISK MARKER_SYM EXPECTED TOKENS...
    bc=$1; rbase=$2; bdisc=$3; msym=$4; RUN_EXPECTED=$5; shift 5
    case "$bdisc" in /*) ;; *) bdisc="$PWD/$bdisc";; esac
    # §9 pre-launch path validation: never consume emulator time on a missing/empty disc.
    if [ ! -s "$bdisc" ]; then
        note "FAIL E: $bc disc missing/empty ($bdisc) — B-Em run skipped (not a pass)"; fail=1; return
    fi
    bmarker=$("$NM" "$OUT/$bc/launcher.img.elf" 2>/dev/null | awk -v s="$msym" '$3==s{print $1}')
    if [ -z "$bmarker" ]; then
        note "FAIL E: $bc marker symbol $msym not found in launcher ELF — run not performed"; fail=1; return
    fi
    bcmds="$OUT/bem-$bc-cmds.txt"
case "$bcmds" in /*) ;; *) bcmds="$PWD/$bcmds";; esac
    {
        printf 'break %s\n' "$(printf '%X' "$((16#$bmarker))")"
        printf 'c\n'
        printf 'm 7C00\nm 7D00\nm 7E00\nm 7F00\n'
        printf 'bclear 0\nq\n'
    } > "$bcmds"
    battempt=1
    while [ "$battempt" -le 2 ]; do
        brid=$(fresh_rid "$rbase")
        # fresh CMOS per run (M1 pattern — deterministic boot)
        rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$brid" 60 "$BEM" -- \
            sh -c "printf 'exec $bcmds\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m3 -autoboot -disc $bdisc -debug -sp9"
        BEM_RC=$?
        cp "$BEMHOME/.config/b-em/b-emlog.txt" "$EV/$brid/b-emlog.txt" 2>/dev/null || true
        # responder-check (b-emlog: disc recognised as Acorn DFS format — vdfs
        # inert at vdfsenable=false per EMU#2; §7 guard bem-headless.md)
        bresp=$(grep -a -m1 -o 'format Acorn DFS' "$EV/$brid/b-emlog.txt" 2>/dev/null || true)
        note "   $brid: B-Em exit $BEM_RC (DFS ROM sha256 $(sha256sum "$BEMROM" | cut -d' ' -f1 | cut -c1-16)...; responder: ${bresp:-ABSENT}; marker $msym @ 0x$bmarker)"
        if [ "$BEM_RC" -eq 0 ]; then
            break
        fi
        note "FAIL E: $bc B-Em run exit $BEM_RC (§9: timeout/crash = FAILED run; dir kept)"
        fail=1
        battempt=$((battempt + 1))
        if [ "$battempt" -le 2 ]; then
            note "   retrying $bc into a FRESH RUNDIR (§9: failed run kept; retry recorded)"
        fi
    done
    [ "$BEM_RC" -ne 0 ] && return
    # stream verification (debugger dump reassembly; MODE 7 mask 0x7F).
    # LAUNCH2 run-2 verdict: streamcheck.py's parse_bem_dump regex BLEEDS
    # into the ASCII column when it starts with hex characters (every
    # "BEEBCC ..." display line): pairs BE/EB/CC consume without spaces,
    # split() yields 'BEEBCC' (6 chars), int() > 255 -> ValueError crash.
    # streamcheck.py is an EXISTING tools/ file — outside LAUNCH2's trees
    # (not editable here; defect recorded for the director). In-tree fix:
    # strict 16-pair assertion copy (the runner's established filtered-
    # assertion pattern — beebjit host-log interleaving handled the same
    # way); the RAW stdout.txt remains the recorded evidence. Note: the
    # first dump line (&7C00) is lost regardless — glued to the
    # break-disassembly line (M1 caveat); the reassembly base shifts to
    # &7C10; every launcher token starts >= &7C28 (verified in the run-2
    # captures), so assertions are unaffected.
    bam="$EV/$brid/bem-assert.txt"
    bam_note=$(python3 - "$EV/$brid/stdout.txt" "$bam" <<'PYEOF'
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
)
    note "   $bc assertion basis: $bam_note — $bam (strict 16-pair filter; raw stdout.txt kept; streamcheck.py ASCII-column defect = run-2 finding, director-recorded)"
    if python3 "$ROOT/tools/streamcheck.py" bem "$bam" --mask 0x7F "$@" > "$EV/$brid/streamcheck.txt" 2>&1; then
        note "PASS E: $bc B-Em stream assertions ($*)"
    else
        note "FAIL E: $bc B-Em stream assertions:"
        sed 's/^/   /' "$EV/$brid/streamcheck.txt" >> "$SUM"
        fail=1
    fi
}

if [ "$bem_available" -eq 1 ]; then
    # cfg-verify GUARD (LAUNCH2 defect 2): runs proceed ONLY if the "before"
    # verify passes (model=3 + vdfsenable=false, or successfully restored).
    # A failed verify skips the runs and records them honestly (not passes).
    if bem_cfg_verify "before"; then
        # E-OK: passing case — marker lnch_done_dump (all pass-path output
        # emitted). LAUNCH2 defect 1 fix: EXPECTED is the 5th POSITIONAL
        # argument of run_bem_case (line ~663); the old RUN_EXPECTED env-prefix
        # form landed the first TOKEN in the EXPECTED slot and dropped it.
        run_bem_case OK bem-lnc-ok "$(case_disc OK)" lnch_done_dump \
            "B-Em passing case: !Boot chain (*BASIC/MODE 7/*RUN LAUNCH) -> launcher checks pass -> payload runs -> clean return; stream tokens via MODE 7 display-RAM dumps; exit 0 expected" \
            "BEEBCC LAUNCH v1" "BEEBCC LOAD OK" "BEEBCC LOADED" "PAYLOAD-RUN S=37" "PAYLOAD-DONE" "BEEBCC DONE"
        # E-BIG: refusal case — marker lnch_refused_dump (diagnostic fully
        # emitted). Same positional-EXPECTED form.
        run_bem_case BIG bem-lnc-big "$(case_disc BIG)" lnch_refused_dump \
            "B-Em refusal case: oversized payload refused before any write - 'BEEBCC LOAD REFUSED: exceeds HIMEM' in the MODE 7 display-RAM dumps; payload tokens absent; exit 0 expected" \
            "BEEBCC LOAD REFUSED: exceeds HIMEM"
        bem_cfg_verify "after"
    else
        note "UNAVAILABLE E: cfg verify 'before' FAILED — B-Em runs NOT performed (not passes; §9)"
        unavail=1
    fi
fi

# ==============================================================================
# F. verdict
# ==============================================================================
echo >> "$SUM"
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    echo "RUNNER VERDICT: PASS — launcher built (4 cases, NMOS-clean, zp-clean, extent-declared); refusal cases (exceeds HIMEM / launcher extent / file missing) + passing case verified on beebjit; B-Em both cases verified." >> "$SUM"
    rc=0
elif [ "$fail" -ne 0 ]; then
    echo "RUNNER VERDICT: FAIL — see FAIL lines above." >> "$SUM"
    rc=1
else
    echo "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)." >> "$SUM"
    rc=1
fi
cat "$SUM"
exit "$rc"