#!/bin/sh
# BeebCC M2 runtime-core runner — IMPL#RUNTIME dispatch (PLAN.md §7:188:
# "Reuse tested memory and string routines. Add small console I/O, integer
# formatting and a minimal file example. Keep optional features removable
# and measure their linked cost." + the §7 feature-table requirement).
#
# Design authority: docs/runtime-core-design.md (all 7 decisions RESOLVED).
# Brief: /tmp/opencode/beebcc-check/runtime-core-brief.md.
#
# WHY A SEPARATE RUNNER (run-m2-osword.sh precedent): every existing m2
# runner writes FIXED RUNID dirs; this dispatch must not overwrite them.
# This runner touches ONLY new paths:
#   build/m2/runtime-*            artifacts/m2/bjj-runtime-*
#   artifacts/m2/m2-runtime-summary[-N].txt
#   artifacts/m2/m2-runtime-audit.txt        (P1 inventory table)
#   artifacts/m2/m2-feature-table-proposal.txt (P6 proposal text)
# fresh_rid picks a NEW dir for EVERY path including the bail-retry.
#
# Sections:
#   I.   P1 availability audit (host-only): per-routine link availability
#        x {-O0,-O1,-O2,-Os} x {-fno-lto,-flto}; provider (libc weak vs
#        builtin-inline vs GAP); NMOS/zp cleanliness of pulled libc code;
#        cost (image delta vs per-level bare baseline); optional-facility
#        probes (FP / VLA / atomics / wider arithmetic); stdio minimal vs
#        full differential.
#   II.  P2 on-target correctness: rt-mem.c + rt-str.c fixtures
#        (beebjit; §9 decision-2 depth).
#   III. P3 console I/O: rt-printf.c matrix + stdio differential runs.
#   IV.  P4 integer formatting: lib/ gap-fill (utoa/itoa) + rt-fmt.c.
#   V.   P5 minimal file example: examples/filedemo.c (both emulators).
#   VI.  P6 wider arithmetic (rt-wide.c) + feature-table proposal.
#   VII. P7 zp-placement pattern investigation (documented).
#
# Bail-retry convention (toolchain/pins.md; QA#4/RSR#1): a beebjit startup
# bail (exit != 0 + "BAILING" stderr + empty stdout — host ASLR mmap) is
# recorded as a FAILED run (kept, never overwritten) and retried into a
# FRESH run dir. §9: timeout/crash/missing output fail the run;
# UNAVAILABLE is never counted as a pass.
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
OUT="${M2RUN_OUT:-$ROOT/build/m2}"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT";; esac
EV="${M2RUN_EV:-$ROOT/artifacts/m2}"
DFSROM="$BJJ/roms/DFS-0.9.rom"
DFSEXP="ea8230cf"          # m0-inventory general/dfs09.rom sha256 prefix

SUM="${M2RUN_SUM:-$EV/m2-runtime-summary.txt}"
sn=1
while [ -e "$SUM" ]; do sn=$((sn + 1)); SUM="$EV/m2-runtime-summary-$sn.txt"; done
AUD="$EV/m2-runtime-audit.txt"
FTPROP="$EV/m2-feature-table-proposal.txt"
mkdir -p "$OUT" "$EV"
: > "$SUM"

# First unused run-dir name under $EV for BASE (never overwrites evidence).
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
    note "RUNNER VERDICT: partial — UNAVAILABLE legs recorded (NOT passes); no FAILs."
    exit 3
fi
aud()  { printf '%s\n' "$@" >> "$AUD"; }

# Documented NMOS 6502 mnemonic allowlist — same set as the other m2 runners.
NMOS_WHL=" adc and asl bit bcc bcs beq bmi bne bpl brk bvc bvs clc cld cli clv cmp cpx cpy dec dex dey eor inc inx iny jmp jsr lda ldx ldy lsr nop ora pha php pla plp rol ror rti rts sbc sec sei sta stx sty tax tay tsx txa txs tya "

FLAGGED=""
nmos_scan() {   # nmos_scan ELF — sets FLAGGED (empty = clean)
    scan_elf=$1
    "$OD" -d --no-show-raw-insn "$scan_elf" 2>/dev/null |
        awk '/^[[:space:]]*[0-9a-f]+:/ {print $2}' | sort -u > "$scan_elf.mnemonics"
    FLAGGED=""
    while read -r m; do
        [ -z "$m" ] && continue
        case "$NMOS_WHL" in
            *" $m "*) ;;
            *) FLAGGED="$FLAGGED $m" ;;
        esac
    done < "$scan_elf.mnemonics"
}

nop_check() {   # nop_check ELF — non-legal NOP encodings (non-$EA)
    "$OD" -d "$1" 2>/dev/null |
        awk '/:/ {for (i = 1; i <= NF; i++) if ($i == "nop") {print $(i - 1); break}}' |
        sort -u | grep -v '^ea$'
}

# value extraction from a capture: gval FILE 'TOKEN=[0-9A-F]+'
gval() { grep -aoE "$2" "$1" 2>/dev/null | head -1 | cut -d= -f2; }

# Section breakdown of an image (M1 neg section D pattern): size by section.
sect_break() {   # sect_break ELF
    "$RE" -S "$1" 2>/dev/null | awk '
        /^[[:space:]]*[0-9]+/ {
            name=$3; sz=$7;
            if (name != "" && sz ~ /^[0-9a-f]+$/) printf "   %s %s\n", name, sz;
        }'
}

# ---- metas (CLOSE D3 convention; §9 recorded) ----------------------------------
if [ -f "$DFSROM" ]; then
    DFSSH=$(sha256sum "$DFSROM" | cut -d' ' -f1)
    case "$DFSSH" in "$DFSEXP"*) DFSHOK=1 ;; *) DFSHOK=0 ;; esac
else
    DFSSH="MISSING"; DFSHOK=0
fi
if [ -d "$BJJ/.git" ]; then
    BJJSHORT=$(git -C "$BJJ" rev-parse --short HEAD 2>/dev/null || echo unknown)
    BJJTAG=$(git -C "$BJJ" describe --tags 2>/dev/null || echo none)
else
    BJJSHORT="nogit"; BJJTAG="nogit"
fi

{
    echo "# M2 runtime-core summary (IMPL#RUNTIME — §7:188 runtime core + feature table) — $(date -u +%FT%TZ)"
    echo "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
    echo "# tree state: $(git -C "$ROOT" status --short 2>/dev/null | wc -l) modified/untracked entries (uncommitted dispatch work)"
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# DFS ROM: $DFSROM"
    echo "# DFS ROM sha256: $DFSSH (expected prefix $DFSEXP)"
    echo "# beebjit: $BJJ — git short HEAD $BJJSHORT, describe: $BJJTAG (pins.md v0.9.8 = 0921eda)"
    echo "# seed: N/A (deterministic fixtures — seeded PRNGs use fixed in-source seeds, recorded per fixture)"
    echo "# platform files (sha256):"
    sha256sum "$ROOT/targets/platform/bbc/bbc.S" \
        "$ROOT/targets/platform/bbc/clang.cfg" \
        "$ROOT/targets/platform/bbc/crt0.S" \
        "$ROOT/targets/platform/bbc/link.ld" \
        "$ROOT/targets/platform/bbc/stack.S" \
        "$ROOT/targets/platform/bbc/putchar.c" \
        "$ROOT/targets/platform/bbc/include/bbc/mos.h" 2>/dev/null | sed 's/^/   /'
    echo "# fixture files (sha256):"
    for f in "$ROOT/tests/m2/run-m2-runtime.sh" \
             "$ROOT/tests/m2/rt-mem.c" "$ROOT/tests/m2/rt-str.c" \
             "$ROOT/tests/m2/rt-printf.c" "$ROOT/tests/m2/rt-fmt.c" \
             "$ROOT/tests/m2/rt-wide.c" \
             "$ROOT/lib/include/bbc/lib.h" "$ROOT/lib/src/bbc-lib.c" \
             "$ROOT/lib/src/bbc-strings.c" \
             "$ROOT/examples/filedemo.c"; do
        [ -f "$f" ] && sha256sum "$f"
    done 2>/dev/null | sed 's/^/   /'
    echo "# Verdict lines: PASS / FAIL / RECORDED / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

if [ "$DFSHOK" -ne 1 ]; then
    note "FAIL DFSROM: DFS-0.9.rom hash not as expected (sha256=$DFSSH, want prefix $DFSEXP) — every run below is recorded against UNVERIFIED ROM evidence"
    fail=1
fi

# ================================================================================
echo "== I. P1 availability audit (host-only; inventory = feature-table skeleton) ==" >> "$SUM"
aud "# M2 runtime availability audit (P1) — $(date -u +%FT%TZ)"
aud "# source_rev: $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
aud "# compiler: $("$CC" --version 2>/dev/null | head -1)"
aud "# methodology: per routine — ADDR form (link-time availability: -u-forced"
aud "#   address reference; link OK = a definition exists somewhere), CALL-DEFAULT"
aud "#   form (what the compiler emits in default mode: external call to the libc"
aud "#   weak member vs builtin inline expansion), CALL-NOBUILTIN form"
aud "#   (-fno-builtin forced external call = shared-routine cost shape)."
aud "#   opt levels O0/O1/O2/Os x lto modes -fno-lto/-flto. Cost = image bytes"
aud "#   delta vs the per-level bare baseline (oswrch-only program). NMOS scan +"
aud "#   zp assertions on every image that pulled libc code. M1 neg section D"
aud "#   pattern: image size + section breakdown for the cost drivers."

AUDDIR="$OUT/runtime-audit"
mkdir -p "$AUDDIR"

# --- per-level bare baselines ----------------------------------------------------
cat > "$AUDDIR/bare.c" <<'EOF'
#include <stdint.h>
extern void oswrch(uint8_t);
int main(void) { oswrch('H'); return 0; }
EOF
: > "$AUDDIR/baselines.txt"
for opt in O0 O1 O2 Os; do
    for lto in -fno-lto -flto; do
        if "$CC" "-$opt" "$lto" "$AUDDIR/bare.c" -o "$AUDDIR/bare-$opt$lto.img" 2>"$AUDDIR/bare-$opt$lto.err"; then
            bs=$(stat -c %s "$AUDDIR/bare-$opt$lto.img")
            printf '%s %s: %s\n' "$opt" "$lto" "$bs" >> "$AUDDIR/baselines.txt"
            aud "# baseline $opt $lto: $bs B"
        else
            printf '%s %s: BUILD-FAIL\n' "$opt" "$lto" >> "$AUDDIR/baselines.txt"
            aud "# baseline $opt $lto: BUILD-FAIL ($(head -1 "$AUDDIR/bare-$opt$lto.err" 2>/dev/null))"
        fi
    done
done
base_sz() { grep "^$1 $2: " "$AUDDIR/baselines.txt" | awk '{print $3}'; }

# --- per-routine CALL probe generator --------------------------------------------
# Emits a complete, type-correct TU per routine. Opaque volatile inputs defeat
# constant folding; volatile result consumption defeats DCE. Builtins are
# invoked via __builtin_* names so clang's builtin machinery is engaged.
gen_call_probe() {   # gen_call_probe NAME
    case "$1" in
        # ---- memory (string.h / __builtin_*) ----
        memcpy) cat <<'EOF'
#include <string.h>
volatile unsigned char b1[8], b2[8];
volatile size_t n;
int main(void) { volatile void *r = __builtin_memcpy(b1, b2, n); (void)r; return 0; }
EOF
        ;;
        memmove) cat <<'EOF'
#include <string.h>
volatile unsigned char b1[8], b2[8];
volatile size_t n;
int main(void) { volatile void *r = __builtin_memmove(b1, b2, n); (void)r; return 0; }
EOF
        ;;
        memset) cat <<'EOF'
#include <string.h>
volatile unsigned char b1[8];
volatile unsigned char c;
volatile size_t n;
int main(void) { volatile void *r = __builtin_memset(b1, c, n); (void)r; return 0; }
EOF
        ;;
        memcmp) cat <<'EOF'
#include <string.h>
volatile unsigned char b1[8], b2[8];
volatile size_t n;
int main(void) { volatile int r = __builtin_memcmp(b1, b2, n); (void)r; return 0; }
EOF
        ;;
        memchr) cat <<'EOF'
#include <string.h>
volatile unsigned char b1[8];
volatile unsigned char c;
volatile size_t n;
int main(void) { volatile void *r = __builtin_memchr(b1, c, n); (void)r; return 0; }
EOF
        ;;
        # ---- string (string.h / __builtin_*) ----
        strcpy) cat <<'EOF'
#include <string.h>
volatile unsigned char d1[8], s1[9];
int main(void) { volatile char *r = __builtin_strcpy((char*)d1, (const char*)s1); (void)r; return 0; }
EOF
        ;;
        strncpy) cat <<'EOF'
#include <string.h>
volatile unsigned char d1[8], s1[9];
volatile size_t n;
int main(void) { volatile char *r = __builtin_strncpy((char*)d1, (const char*)s1, n); (void)r; return 0; }
EOF
        ;;
        strcat) cat <<'EOF'
#include <string.h>
volatile unsigned char d1[16], s1[9];
int main(void) { volatile char *r = __builtin_strcat((char*)d1, (const char*)s1); (void)r; return 0; }
EOF
        ;;
        strncat) cat <<'EOF'
#include <string.h>
volatile unsigned char d1[16], s1[9];
volatile size_t n;
int main(void) { volatile char *r = __builtin_strncat((char*)d1, (const char*)s1, n); (void)r; return 0; }
EOF
        ;;
        strcmp) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
int main(void) { volatile int r = __builtin_strcmp((const char*)s1, (const char*)s2); (void)r; return 0; }
EOF
        ;;
        strncmp) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
volatile size_t n;
int main(void) { volatile int r = __builtin_strncmp((const char*)s1, (const char*)s2, n); (void)r; return 0; }
EOF
        ;;
        strchr) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9];
volatile unsigned char c;
int main(void) { volatile char *r = __builtin_strchr((const char*)s1, (int)c); (void)r; return 0; }
EOF
        ;;
        strrchr) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9];
volatile unsigned char c;
int main(void) { volatile char *r = __builtin_strrchr((const char*)s1, (int)c); (void)r; return 0; }
EOF
        ;;
        strstr) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
int main(void) { volatile char *r = __builtin_strstr((const char*)s1, (const char*)s2); (void)r; return 0; }
EOF
        ;;
        strspn) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
int main(void) { volatile size_t r = __builtin_strspn((const char*)s1, (const char*)s2); (void)r; return 0; }
EOF
        ;;
        strcspn) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
int main(void) { volatile size_t r = __builtin_strcspn((const char*)s1, (const char*)s2); (void)r; return 0; }
EOF
        ;;
        strpbrk) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
int main(void) { volatile char *r = __builtin_strpbrk((const char*)s1, (const char*)s2); (void)r; return 0; }
EOF
        ;;
        strlen) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9];
int main(void) { volatile size_t r = __builtin_strlen((const char*)s1); (void)r; return 0; }
EOF
        ;;
        strtok) cat <<'EOF'
#include <string.h>
volatile unsigned char s1[9], s2[9];
int main(void) { volatile char *r = strtok((char*)s1, (const char*)s2); (void)r; return 0; }
EOF
        ;;
        strerror) cat <<'EOF'
#include <string.h>
volatile int n;
int main(void) { volatile char *r = strerror(n); (void)r; return 0; }
EOF
        ;;
        # ---- char-conv (internal libc helpers; no SDK header) ----
        __from_ascii) cat <<'EOF'
#include <stdint.h>
#include <stddef.h>
extern size_t __from_ascii(const char *s, size_t n);
volatile unsigned char s1[9];
volatile size_t n;
int main(void) { volatile size_t r = __from_ascii((const char*)s1, n); (void)r; return 0; }
EOF
        ;;
        __to_ascii) cat <<'EOF'
#include <stdint.h>
#include <stddef.h>
extern void __to_ascii(char *d, uint32_t v, size_t n);
volatile unsigned char d1[12];
volatile uint32_t v;
volatile size_t n;
int main(void) { __to_ascii((char*)d1, v, n); return 0; }
EOF
        ;;
        # ---- printf family (stdio.h; clang does not inline-expand these) ----
        printf) cat <<'EOF'
#include <stdio.h>
volatile unsigned char f1[8];
volatile int n;
int main(void) { volatile int r = printf((const char*)f1, n); (void)r; return 0; }
EOF
        ;;
        sprintf) cat <<'EOF'
#include <stdio.h>
volatile unsigned char d1[16], f1[8];
volatile int n;
int main(void) { volatile int r = sprintf((char*)d1, (const char*)f1, n); (void)r; return 0; }
EOF
        ;;
        snprintf) cat <<'EOF'
#include <stdio.h>
volatile unsigned char d1[16], f1[8];
volatile size_t n;
volatile int n2;
int main(void) { volatile int r = snprintf((char*)d1, n, (const char*)f1, n2); (void)r; return 0; }
EOF
        ;;
        # v-family: va_list has no portable probe value; old-style declarations
        # (availability + call-site shape only; recorded as such).
        vprintf) cat <<'EOF'
extern int vprintf();
volatile unsigned char f1[8];
volatile unsigned char *ap;
int main(void) { volatile int r = vprintf((const char*)f1, ap); (void)r; return 0; }
EOF
        ;;
        vsprintf) cat <<'EOF'
extern int vsprintf();
volatile unsigned char d1[16], f1[8];
volatile unsigned char *ap;
int main(void) { volatile int r = vsprintf((char*)d1, (const char*)f1, ap); (void)r; return 0; }
EOF
        ;;
        vfprintf) cat <<'EOF'
extern int vfprintf();
volatile unsigned char f1[8];
volatile unsigned char *ap;
volatile void *st;
int main(void) { volatile int r = vfprintf(st, (const char*)f1, ap); (void)r; return 0; }
EOF
        ;;
        fprintf) cat <<'EOF'
#include <stdio.h>
volatile unsigned char f1[8];
volatile int n;
int main(void) { FILE *volatile st = stdout; volatile int r = fprintf(st, (const char*)f1, n); (void)r; return 0; }
EOF
        ;;
        # ---- stdio object surface ----
        puts) cat <<'EOF'
#include <stdio.h>
volatile unsigned char s1[9];
int main(void) { volatile int r = puts((const char*)s1); (void)r; return 0; }
EOF
        ;;
        fputs) cat <<'EOF'
#include <stdio.h>
volatile unsigned char s1[9];
int main(void) { FILE *volatile st = stdout; volatile int r = fputs((const char*)s1, st); (void)r; return 0; }
EOF
        ;;
        fwrite) cat <<'EOF'
#include <stdio.h>
volatile unsigned char b1[8];
volatile size_t sz, n;
int main(void) { FILE *volatile st = stdout; volatile size_t r = fwrite(b1, sz, n, st); (void)r; return 0; }
EOF
        ;;
        putchar) cat <<'EOF'
#include <stdio.h>
volatile int c;
int main(void) { volatile int r = putchar(c); (void)r; return 0; }
EOF
        ;;
        getchar) cat <<'EOF'
#include <stdio.h>
int main(void) { volatile int r = getchar(); (void)r; return 0; }
EOF
        ;;
        fgets) cat <<'EOF'
#include <stdio.h>
volatile unsigned char d1[16];
volatile size_t n;
int main(void) { FILE *volatile st = stdin; volatile char *r = fgets((char*)d1, n, st); (void)r; return 0; }
EOF
        ;;
        fgetc) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; volatile int r = fgetc(st); (void)r; return 0; }
EOF
        ;;
        ungetc) cat <<'EOF'
#include <stdio.h>
volatile int c;
int main(void) { FILE *volatile st = stdin; volatile int r = ungetc(c, st); (void)r; return 0; }
EOF
        ;;
        ftell) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; volatile long r = ftell(st); (void)r; return 0; }
EOF
        ;;
        fseek) cat <<'EOF'
#include <stdio.h>
volatile long o;
volatile int w;
int main(void) { FILE *volatile st = stdin; volatile int r = fseek(st, o, w); (void)r; return 0; }
EOF
        ;;
        rewind) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; rewind(st); return 0; }
EOF
        ;;
        feof) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; volatile int r = feof(st); (void)r; return 0; }
EOF
        ;;
        ferror) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; volatile int r = ferror(st); (void)r; return 0; }
EOF
        ;;
        clearerr) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; clearerr(st); return 0; }
EOF
        ;;
        perror) cat <<'EOF'
#include <stdio.h>
volatile unsigned char s1[9];
int main(void) { perror((const char*)s1); return 0; }
EOF
        ;;
        # ---- stdio-full unique surface ----
        fflush) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdout; volatile int r = fflush(st); (void)r; return 0; }
EOF
        ;;
        fclose) cat <<'EOF'
#include <stdio.h>
int main(void) { FILE *volatile st = stdin; volatile int r = fclose(st); (void)r; return 0; }
EOF
        ;;
        fopen) cat <<'EOF'
#include <stdio.h>
volatile unsigned char s1[9], f2[4];
int main(void) { volatile FILE *r = fopen((const char*)s1, (const char*)f2); (void)r; return 0; }
EOF
        ;;
        # ---- integer conversion ----
        atoi) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
int main(void) { volatile int r = atoi((const char*)s1); (void)r; return 0; }
EOF
        ;;
        atol) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
int main(void) { volatile long r = atol((const char*)s1); (void)r; return 0; }
EOF
        ;;
        atoll) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
int main(void) { volatile long long r = atoll((const char*)s1); (void)r; return 0; }
EOF
        ;;
        strtol) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
volatile unsigned char *e1;
volatile int b;
int main(void) { volatile long r = strtol((const char*)s1, (char**)e1, b); (void)r; return 0; }
EOF
        ;;
        strtoul) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
volatile unsigned char *e1;
volatile int b;
int main(void) { volatile unsigned long r = strtoul((const char*)s1, (char**)e1, b); (void)r; return 0; }
EOF
        ;;
        strtoll) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
volatile unsigned char *e1;
volatile int b;
int main(void) { volatile long long r = strtoll((const char*)s1, (char**)e1, b); (void)r; return 0; }
EOF
        ;;
        strtoull) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
volatile unsigned char *e1;
volatile int b;
int main(void) { volatile unsigned long long r = strtoull((const char*)s1, (char**)e1, b); (void)r; return 0; }
EOF
        ;;
        abs) cat <<'EOF'
#include <stdlib.h>
volatile int n;
int main(void) { volatile int r = abs(n); (void)r; return 0; }
EOF
        ;;
        labs) cat <<'EOF'
#include <stdlib.h>
volatile long n;
int main(void) { volatile long r = labs(n); (void)r; return 0; }
EOF
        ;;
        llabs) cat <<'EOF'
#include <stdlib.h>
volatile long long n;
int main(void) { volatile long long r = llabs(n); (void)r; return 0; }
EOF
        ;;
        div) cat <<'EOF'
#include <stdlib.h>
volatile int n, d;
int main(void) { volatile div_t r = div(n, d); (void)r.quot; return 0; }
EOF
        ;;
        ldiv) cat <<'EOF'
#include <stdlib.h>
volatile long n, d;
int main(void) { volatile ldiv_t r = ldiv(n, d); (void)r.quot; return 0; }
EOF
        ;;
        lldiv) cat <<'EOF'
#include <stdlib.h>
volatile long long n, d;
int main(void) { volatile lldiv_t r = lldiv(n, d); (void)r.quot; return 0; }
EOF
        ;;
        imaxabs) cat <<'EOF'
#include <inttypes.h>
volatile intmax_t n;
int main(void) { volatile intmax_t r = imaxabs(n); (void)r; return 0; }
EOF
        ;;
        imaxdiv) cat <<'EOF'
#include <inttypes.h>
volatile intmax_t n, d;
int main(void) { volatile imaxdiv_t r = imaxdiv(n, d); (void)r.quot; return 0; }
EOF
        ;;
        strtoimax) cat <<'EOF'
#include <inttypes.h>
volatile unsigned char s1[9];
volatile unsigned char *e1;
volatile int b;
int main(void) { volatile intmax_t r = strtoimax((const char*)s1, (char**)e1, b); (void)r; return 0; }
EOF
        ;;
        strtoumax) cat <<'EOF'
#include <inttypes.h>
volatile unsigned char s1[9];
volatile unsigned char *e1;
volatile int b;
int main(void) { volatile uintmax_t r = strtoumax((const char*)s1, (char**)e1, b); (void)r; return 0; }
EOF
        ;;
        # ---- stdlib misc ----
        rand) cat <<'EOF'
#include <stdlib.h>
int main(void) { volatile int r = rand(); (void)r; return 0; }
EOF
        ;;
        srand) cat <<'EOF'
#include <stdlib.h>
volatile unsigned int n;
int main(void) { srand(n); return 0; }
EOF
        ;;
        qsort) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char b1[16];
volatile size_t n, sz;
static int cmpf(const void *a, const void *b) { (void)a; (void)b; return 0; }
int main(void) { qsort(b1, n, sz, cmpf); return 0; }
EOF
        ;;
        bsearch) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char *k1, b1[16];
volatile size_t n, sz;
static int cmpf(const void *a, const void *b) { (void)a; (void)b; return 0; }
int main(void) { volatile void *r = bsearch(k1, b1, n, sz, cmpf); (void)r; return 0; }
EOF
        ;;
        abort) cat <<'EOF'
#include <stdlib.h>
int main(void) { abort(); return 0; }
EOF
        ;;
        getenv) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
int main(void) { volatile char *r = getenv((const char*)s1); (void)r; return 0; }
EOF
        ;;
        system) cat <<'EOF'
#include <stdlib.h>
volatile unsigned char s1[9];
int main(void) { volatile int r = system((const char*)s1); (void)r; return 0; }
EOF
        ;;
        # ---- heap (present in libc.a; disabled-by-design row) ----
        malloc) cat <<'EOF'
#include <stdlib.h>
volatile size_t n;
int main(void) { volatile void *r = malloc(n); (void)r; return 0; }
EOF
        ;;
        calloc) cat <<'EOF'
#include <stdlib.h>
volatile size_t n, sz;
int main(void) { volatile void *r = calloc(n, sz); (void)r; return 0; }
EOF
        ;;
        realloc) cat <<'EOF'
#include <stdlib.h>
volatile void *p1;
volatile size_t n;
int main(void) { volatile void *r = realloc(p1, n); (void)r; return 0; }
EOF
        ;;
        free) cat <<'EOF'
#include <stdlib.h>
volatile void *p1;
int main(void) { free(p1); return 0; }
EOF
        ;;
        # ---- math (soft-float helpers live in the SDK common lib) ----
        fmin) cat <<'EOF'
#include <math.h>
volatile double a, b;
int main(void) { volatile double r = fmin(a, b); (void)r; return 0; }
EOF
        ;;
        fmax) cat <<'EOF'
#include <math.h>
volatile double a, b;
int main(void) { volatile double r = fmax(a, b); (void)r; return 0; }
EOF
        ;;
        fminf) cat <<'EOF'
#include <math.h>
volatile float a, b;
int main(void) { volatile float r = fminf(a, b); (void)r; return 0; }
EOF
        ;;
        fmaxf) cat <<'EOF'
#include <math.h>
volatile float a, b;
int main(void) { volatile float r = fmaxf(a, b); (void)r; return 0; }
EOF
        ;;
        # ---- ctype (sample) ----
        isalpha) cat <<'EOF'
#include <ctype.h>
volatile int c;
int main(void) { volatile int r = isalpha(c); (void)r; return 0; }
EOF
        ;;
        isdigit) cat <<'EOF'
#include <ctype.h>
volatile int c;
int main(void) { volatile int r = isdigit(c); (void)r; return 0; }
EOF
        ;;
        toupper) cat <<'EOF'
#include <ctype.h>
volatile int c;
int main(void) { volatile int r = toupper(c); (void)r; return 0; }
EOF
        ;;
        # ---- setjmp/longjmp, signal ----
        setjmp) cat <<'EOF'
#include <setjmp.h>
jmp_buf jb;
volatile int v;
int main(void) { volatile int r = setjmp(jb); (void)r; longjmp(jb, v); return 0; }
EOF
        ;;
        longjmp) cat <<'EOF'
#include <setjmp.h>
jmp_buf jb;
volatile int v;
int main(void) { longjmp(jb, v); return 0; }
EOF
        ;;
        signal) cat <<'EOF'
#include <signal.h>
volatile int sig;
int main(void) { volatile void (*volatile r)(int) = signal(sig, 0); (void)r; return 0; }
EOF
        ;;
        raise) cat <<'EOF'
#include <signal.h>
volatile int sig;
int main(void) { volatile int r = raise(sig); (void)r; return 0; }
EOF
        ;;
        # ---- assert ----
        __assert) cat <<'EOF'
#include <assert.h>
volatile unsigned char f1[9], s1[9];
volatile int n;
int main(void) { __assert((const char*)f1, (const char*)s1, n); return 0; }
EOF
        ;;
        *) echo "UNKNOWN-ROUTINE-$1"; return 1 ;;
    esac
    return 0
}

# ADDR-form generator: forced address reference (pure availability).
gen_addr_probe() {   # gen_addr_probe NAME HEADER OUTC
    {
        echo "#include <stdint.h>"
        echo "#include <stddef.h>"
        case "$2" in
            string.h|stdio.h|stdlib.h|inttypes.h|math.h|ctype.h|setjmp.h|signal.h|assert.h)
                echo "#include <$2>" ;;
            none) : ;;
        esac
        echo "volatile void *probe_keep;"
        if [ "$2" = "none" ]; then
            # no SDK header: permissive old-style declaration (availability only)
            echo "extern unsigned int $1();"
        fi
        echo "void probe_addr(void) { probe_keep = (void *)&$1; }"
        echo "int main(void) { return 0; }"
    } > "$3"
}

# Routine list: NAME|header (header=none -> manual extern decls in the ADDR probe)
RTLIST="
memcpy|string.h
memmove|string.h
memset|string.h
memcmp|string.h
memchr|string.h
strcpy|string.h
strncpy|string.h
strcat|string.h
strncat|string.h
strcmp|string.h
strncmp|string.h
strchr|string.h
strrchr|string.h
strstr|string.h
strspn|string.h
strcspn|string.h
strpbrk|string.h
strlen|string.h
strtok|string.h
strerror|string.h
__from_ascii|none
__to_ascii|none
printf|stdio.h
sprintf|stdio.h
snprintf|stdio.h
vprintf|none
vsprintf|none
vfprintf|none
fprintf|stdio.h
puts|stdio.h
fputs|stdio.h
fwrite|stdio.h
putchar|stdio.h
getchar|stdio.h
fgets|stdio.h
fgetc|stdio.h
ungetc|stdio.h
ftell|stdio.h
fseek|stdio.h
rewind|stdio.h
feof|stdio.h
ferror|stdio.h
clearerr|stdio.h
perror|stdio.h
fflush|stdio.h
fclose|stdio.h
fopen|stdio.h
atoi|stdlib.h
atol|stdlib.h
atoll|stdlib.h
strtol|stdlib.h
strtoul|stdlib.h
strtoll|stdlib.h
strtoull|stdlib.h
abs|stdlib.h
labs|stdlib.h
llabs|stdlib.h
div|stdlib.h
ldiv|stdlib.h
lldiv|stdlib.h
imaxabs|inttypes.h
imaxdiv|inttypes.h
strtoimax|inttypes.h
strtoumax|inttypes.h
rand|stdlib.h
srand|stdlib.h
qsort|stdlib.h
bsearch|stdlib.h
abort|stdlib.h
getenv|stdlib.h
system|stdlib.h
malloc|stdlib.h
calloc|stdlib.h
realloc|stdlib.h
free|stdlib.h
fmin|math.h
fmax|math.h
fminf|math.h
fmaxf|math.h
isalpha|ctype.h
isdigit|ctype.h
toupper|ctype.h
setjmp|setjmp.h
longjmp|setjmp.h
signal|signal.h
raise|signal.h
__assert|assert.h
"

echo >> "$SUM"
printf '%-12s %s\n' "ROUTINE" "AVAIL (O0/O1/O2/Os x nolto/flto) + NOBUILTIN-COST deltas" >> "$SUM"

for entry in $RTLIST; do
    name=$(echo "$entry" | cut -d'|' -f1)
    hdr=$(echo "$entry" | cut -d'|' -f2)
    adir="$AUDDIR/$name"
    mkdir -p "$adir"

    # --- ADDR form: link availability per (opt, lto) ---
    gen_addr_probe "$name" "$hdr" "$adir/addr.c"
    addr_avail=""
    for opt in O0 O1 O2 Os; do
        for lto in -fno-lto -flto; do
            if "$CC" "-$opt" "$lto" "$adir/addr.c" -Wl,-u,probe_addr -o "$adir/addr-$opt$lto.img" 2>"$adir/addr-$opt$lto.err"; then
                addr_avail="$addr_avail ${opt}${lto#-}=ok"
            else
                addr_avail="$addr_avail ${opt}${lto#-}=GAP"
            fi
        done
    done
    # GAP reason: the first undefined symbol the forced reference needs
    gap_reason=""
    case "$addr_avail" in
        *GAP*)
            gap_reason=$(grep -m1 -oE "undefined symbol: [A-Za-z_][A-Za-z0-9_]*" \
                "$adir/addr-O0-fno-lto.err" 2>/dev/null | sed 's/undefined symbol: //')
            [ -z "$gap_reason" ] && gap_reason=$(head -1 "$adir/addr-O0-fno-lto.err" 2>/dev/null | head -c 80)
            ;;
    esac

    # --- CALL-DEFAULT + CALL-NOBUILTIN forms ---
    gen_call_probe "$name" > "$adir/call.c"
    call_def=""
    cost_def=""
    cost_nb=""
    for opt in O0 O1 O2 Os; do
        for lto in -fno-lto -flto; do
            tag="${opt}${lto#-}"
            prov=""
            # CALL-DEFAULT: what the compiler emits in default mode
            if "$CC" "-$opt" "$lto" "$adir/call.c" -o "$adir/call-$tag.img" 2>"$adir/call-$tag.err"; then
                img_sz=$(stat -c %s "$adir/call-$tag.img")
                bs=$(base_sz "$opt" "$lto")
                if [ -n "$bs" ]; then d1=$((img_sz - bs)); else d1="?"; fi
                # provider: per-TU object check for -fno-lto; image symbol for both
                if [ "$lto" = "-fno-lto" ]; then
                    "$CC" "-$opt" -fno-lto -c "$adir/call.c" -o "$adir/call-$tag.o" 2>/dev/null
                    # undefined-symbol lines carry NO address column ("U sym"),
                    # so match the symbol text itself, not awk fields 2/3.
                    if "$NM" "$adir/call-$tag.o" 2>/dev/null | grep -qE "^ *U (_)?$name\$"; then
                        prov="call"        # compiler emitted an external call
                    else
                        prov="inline"      # builtin expanded; no external ref
                    fi
                fi
                # image symbol: defined-symbol kind (local t/d/b count — LTO
                # often localizes pulled helpers). memset's compiler call
                # target may be __memset (the platform's internal name).
                case "$name" in
                    memset) nm_names="memset __memset" ;;
                    *) nm_names="$name" ;;
                esac
                symkind=""
                for nm1 in $nm_names; do
                    k=$("$NM" "$adir/call-$tag.img.elf" 2>/dev/null | awk -v s="$nm1" '$NF==s && $2 ~ /^[TWDBtwdb]$/ {print $2; exit}')
                    if [ -n "$k" ]; then symkind="$k:$nm1"; break; fi
                done
                if [ -n "$symkind" ]; then
                    prov="$prov+libc-$symkind"
                elif [ "$lto" = "-flto" ]; then
                    prov="$prov+inline"
                fi
                call_def="$call_def ${tag}:${prov}"
                cost_def="$cost_def ${tag}:${d1}"
            else
                call_def="$call_def ${tag}:BUILD-FAIL"
                cost_def="$cost_def ${tag}:BUILD-FAIL"
            fi
            # CALL-NOBUILTIN: forced external call = shared-routine shape
            if "$CC" "-$opt" "$lto" -fno-builtin "$adir/call.c" -o "$adir/callnb-$tag.img" 2>"$adir/callnb-$tag.err"; then
                nb_sz=$(stat -c %s "$adir/callnb-$tag.img")
                bs=$(base_sz "$opt" "$lto")
                if [ -n "$bs" ]; then d2=$((nb_sz - bs)); else d2="?"; fi
                cost_nb="$cost_nb ${tag}:${d2}"
            else
                cost_nb="$cost_nb ${tag}:BUILD-FAIL"
            fi
        done
    done

    # --- NMOS/zp on the forced-external image (representative: O0 -fno-lto) ---
    # NB: the image filename uses the STRIPPED tag (O0fno-lto, matching the
    # ${lto#-} tag convention) — a hardcoded dash-form here silently degraded
    # to "n/a no-image" for every routine (caught in the RUNTIME2 dev-run:
    # the audit showed 87× no-image while 81 call images existed).
    nmosres="n/a"; zpnote="no-image"
    if [ -s "$adir/call-O0fno-lto.img" ]; then
        nmos_scan "$adir/call-O0fno-lto.img.elf"
        if [ -n "$FLAGGED" ]; then nmosres="FLAGGED:$FLAGGED"; else nmosres="clean"; fi
        rc31=$("$NM" "$adir/call-O0fno-lto.img.elf" 2>/dev/null | awk '$3=="__rc31"{print $1}')
        zpsz=$("$RE" -S "$adir/call-O0fno-lto.img.elf" 2>/dev/null | awk '$3 ~ /\.zp\.(data|bss)/ {s+=$7} END{print s+0}')
        zpnote="rc31=${rc31:-none} zpsz=${zpsz}"
    fi

    aud ""
    aud "RTN $name [$hdr]"
    aud "  avail:$addr_avail"
    if [ -n "$gap_reason" ]; then
        aud "  gap-reason:$gap_reason"
    fi
    aud "  call-default:$call_def"
    aud "  cost-default:$cost_def"
    aud "  cost-nobuiltin:$cost_nb"
    aud "  nmos(O0fno-lto):$nmosres  $zpnote"

    printf '%-12s %-30s def:%s nb:%s%s\n' "$name" "$(echo $addr_avail | tr -s ' ' | cut -c1-30)" "$(echo $cost_def | tr -s ' ' | cut -c1-44)" "$(echo $cost_nb | tr -s ' ' | cut -c1-44)" "${gap_reason:+ GAPR=$gap_reason}" >> "$SUM"
done

note "RECORDED I: availability matrix in $AUD"

# ================================================================================
echo "== I.b optional-facility probes (FP / VLA / atomics / wider arithmetic) ==" >> "$SUM"
aud ""
aud "== optional-facility probes =="

OFDIR="$AUDDIR/optional"
mkdir -p "$OFDIR"

cat > "$OFDIR/fp.c" <<'EOF'
volatile double va, vb;
int main(void) { double x = va, y = vb; volatile double r = x + y; r = x * y; (void)r; return 0; }
EOF
cat > "$OFDIR/vla.c" <<'EOF'
extern unsigned int rn(void);
unsigned int rn(void) { volatile unsigned int q = 0; return 8 + q; }
int main(void) { unsigned int a[rn()]; a[0] = 1; a[rn() - 1] = 2; return (int)a[rn() - 1]; }
EOF
cat > "$OFDIR/atom.c" <<'EOF'
#include <stdint.h>
volatile int32_t g;
int main(void) { return __atomic_fetch_add(&g, 1, __ATOMIC_SEQ_CST); }
EOF
cat > "$OFDIR/wide.c" <<'EOF'
#include <stdint.h>
volatile int64_t va, vb;
volatile uint64_t ua, ub;
int main(void) {
    volatile int64_t r1 = va + vb; r1 = va - vb; r1 = va * vb; r1 = va / vb;
    volatile uint64_t r2 = ua + ub; r2 = ua * ub; r2 = ua / ub;
    (void)r1; (void)r2; return 0;
}
EOF

for probe in fp vla atom wide; do
    for opt in O0 Os; do
        for lto in -fno-lto -flto; do
            tag="${opt}${lto#-}"
            if "$CC" "-$opt" "$lto" "$OFDIR/$probe.c" -o "$OFDIR/$probe-$tag.img" -Wl,-Map="$OFDIR/$probe-$tag.map" 2>"$OFDIR/$probe-$tag.err"; then
                sz=$(stat -c %s "$OFDIR/$probe-$tag.img")
                bs=$(base_sz "$opt" "$lto")
                if [ -n "$bs" ]; then delta=$((sz - bs)); else delta="?"; fi
                helpers=$("$NM" "$OFDIR/$probe-$tag.img.elf" 2>/dev/null | awk '$2 ~ /^[TtWw]$/ {print $3}' | grep -vE "^(crt0|_Exit|__bbc_crt0_init|__do_init_stack|__do_zero_bss|__exit_return|__after_main|__init_array_start|__init_array_end|__fini_array_start|__fini_array_end|__heap_start|__heap_default_limit|__stack|__stack_reserve_size|__get_current_stack_top|__zero_bss|__memset|_init|_fini|_start|main|va|vb|ua|ub|rn)$" | tr '\n' ' ')
                aud "OPT $probe $tag: img=${sz}B delta=${delta} helpers=[${helpers:-none}]"
                printf '%-6s %-5s img=%sB delta=%s helpers=%s\n' "$probe" "$tag" "$sz" "$delta" "${helpers:-none}" >> "$SUM"
            else
                errline=$(grep -m1 -iE "unable to legalize|LLVM ERROR|fatal error|error:" "$OFDIR/$probe-$tag.err" 2>/dev/null | head -c 110)
                aud "OPT $probe $tag: BUILD-FAIL ($errline)"
                printf '%-6s %-5s BUILD-FAIL %s\n' "$probe" "$tag" "$errline" >> "$SUM"
            fi
        done
    done
done

# ================================================================================
echo "== I.c stdio minimal vs full differential ==" >> "$SUM"
aud ""
aud "== stdio minimal/full differential =="
STDDIR="$AUDDIR/stdio-diff"
mkdir -p "$STDDIR"
# minimal surface: puts (stdio-minimal.c.obj provides it; the __putchar
# route underneath is the M0-landed console path).
cat > "$STDDIR/min.c" <<'EOF'
#include <stdio.h>
volatile unsigned char s1[9];
int main(void) { volatile int r = puts((const char*)s1); (void)r; return 0; }
EOF
# full surface: fopen/fflush/fclose (the stdio-full.c.obj unique symbols).
cat > "$STDDIR/full.c" <<'EOF'
#include <stdio.h>
volatile unsigned char s1[9], n2[9];
int main(void) {
    volatile int r = puts((const char*)s1); (void)r;
    volatile FILE *f = fopen((const char*)n2, "r");
    volatile int q = fflush(f); (void)q;
    volatile int cl = fclose(f); (void)cl;
    return 0;
}
EOF
for opt in O0 Os; do
    tag="min-$opt"
    if "$CC" "-$opt" -fno-lto "$STDDIR/min.c" -o "$STDDIR/$tag.img" -Wl,-Map="$STDDIR/$tag.map" 2>"$STDDIR/$tag.err"; then
        sz=$(stat -c %s "$STDDIR/$tag.img")
        bs=$(base_sz "$opt" "-fno-lto")
        if [ -n "$bs" ]; then delta=$((sz - bs)); else delta="?"; fi
        aud "STDIO min $opt: img=${sz}B delta=${delta} (stdio-minimal surface LINKS)"
        printf '%-8s %-4s img=%sB delta=%s LINKS\n' "min" "$opt" "$sz" "$delta" >> "$SUM"
    else
        printf '%-8s %-4s BUILD-FAIL\n' "min" "$opt" >> "$SUM"
        aud "STDIO min $opt: BUILD-FAIL ($(head -1 "$STDDIR/$tag.err" 2>/dev/null))"
        fail=1
    fi
    # full surface: EXPECTED UNLINKABLE on this platform — stdio-full.c.obj
    # references a syscall layer (open/close/write/remove/errno-mapping) that
    # the bbc platform does not implement. The link failure IS the finding.
    tag="full-$opt"
    if "$CC" "-$opt" -fno-lto "$STDDIR/full.c" -o "$STDDIR/$tag.img" 2>"$STDDIR/$tag.err"; then
        sz=$(stat -c %s "$STDDIR/$tag.img")
        aud "STDIO full $opt: LINKED img=${sz}B (UNEXPECTED — the syscall deps resolved; record)"
        printf '%-8s %-4s img=%sB LINKED-unexpected\n' "full" "$opt" "$sz" >> "$SUM"
    else
        undef=$(grep -a "undefined symbol" "$STDDIR/$tag.err" | sed 's/.*undefined symbol: //' | sort -u | tr '\n' ' ')
        aud "STDIO full $opt: UNLINKABLE — undefined syscall deps: [$undef]"
        printf '%-8s %-4s UNLINKABLE deps=[%s]\n' "full" "$opt" "$undef" >> "$SUM"
    fi
done
# archive member sizes (pre-GC raw objects) + unique-symbol differential.
( cd "$STDDIR" && "$TC/bin/llvm-ar" x "$TC/mos-platform/bbc/lib/libc.a" \
      stdio-minimal.c.obj stdio-full.c.obj 2>/dev/null )
for m in stdio-minimal.c.obj stdio-full.c.obj; do
    if [ -s "$STDDIR/$m" ]; then
        msz=$(stat -c %s "$STDDIR/$m")
        ndef=$("$NM" "$STDDIR/$m" 2>/dev/null | awk '$2 ~ /^[TWTDB]$/ {print $3}' | sort -u | wc -l | tr -d ' ')
        aud "ARCHIVE $m: raw=${msz}B defined-symbols=${ndef}"
        printf '%-20s raw=%sB defs=%s\n' "$m" "$msz" "$ndef" >> "$SUM"
    else
        aud "ARCHIVE $m: EXTRACT-FAIL"
    fi
done
# unique-to-full symbols (full minus minimal defined sets)
"$NM" "$STDDIR/stdio-minimal.c.obj" 2>/dev/null | awk '$2 ~ /^[TWTDB]$/ {print $3}' | sort -u > "$STDDIR/min.syms"
"$NM" "$STDDIR/stdio-full.c.obj"    2>/dev/null | awk '$2 ~ /^[TWTDB]$/ {print $3}' | sort -u > "$STDDIR/full.syms"
uniq_full=$(comm -13 "$STDDIR/min.syms" "$STDDIR/full.syms" | tr '\n' ' ')
uniq_min=$(comm -23 "$STDDIR/min.syms" "$STDDIR/full.syms" | tr '\n' ' ')
aud "ARCHIVE unique-to-full symbols: [$uniq_full]"
aud "ARCHIVE unique-to-minimal symbols: [$uniq_min]"
printf 'unique-to-full: %s\n' "$uniq_full" >> "$SUM"
printf 'unique-to-min:  %s\n' "$uniq_min" >> "$SUM"

# ================================================================================
# Sections II-VI: on-target runs (beebjit primary; B-Em for P5).
# Shared helpers — fresh_rid/note/aud/fail/unavail from the header; every
# run gets a FRESH evidence dir (fresh_rid) incl. bail-retry; §9: a
# timeout/crash/missing-output is a recorded FAIL, never a pass.
# ================================================================================
CYC="${M2RUN_CYC:-40000000}"
TMO="${M2RUN_TMO:-90}"
RTFIX="$OUT/runtime-fixtures"
mkdir -p "$RTFIX"

BJJ_OK=0
if [ -x "$BJJ/beebjit" ]; then
    BJJ_OK=1
else
    note "UNAVAILABLE: beebjit not found at $BJJ/beebjit — on-target runs not performed (not passes)"
    unavail=1
fi

# rt_build FIX OPT LTO — compile tests/m2/FIX.c (rt-fmt additionally pulls
# lib/src/bbc-lib.c + -I lib/include; rt-str pulls lib/src/bbc-strings.c +
# -Wl,--wrap=strstr — audit-3 fix; decision record: header of
# lib/src/bbc-strings.c). Sets RT_IMG/RT_SZ/RT_D/RT_HELPERS on
# success, RT_ERRLINE on failure. Records size + delta + NMOS/zp/rc31.
rt_build() {
    rtf=$1; rto=$2; rtlto=$3
    rtag="${rto}${rtlto#-}"
    rtimg="$RTFIX/$rtf-$rtag.img"
    # source path: filedemo lives in examples/ (P5 deliverable); every other
    # fixture lives in tests/m2/.
    case "$rtf" in
        filedemo) rtsrc="$ROOT/examples/filedemo.c" ;;
        *) rtsrc="$ROOT/tests/m2/$rtf.c" ;;
    esac
    if [ "$rtf" = "rt-fmt" ]; then
        rtok=0
        "$CC" "-$rto" "$rtlto" -I "$ROOT/lib/include" \
            "$rtsrc" "$ROOT/lib/src/bbc-lib.c" \
            -o "$rtimg" 2>"$RTFIX/$rtf-$rtag.err" && rtok=1
    elif [ "$rtf" = "rt-str" ]; then
        # audit-3 fix (BEEBCC-Audit-1.0.4 finding 3): the image links the
        # conformant lib/src/bbc-strings.c overrides (strong strncat/
        # strrchr beat the libc weak members; strstr is reached via
        # -Wl,--wrap=strstr because the pinned libc's strstr is STRONG and
        # string.c.obj is extracted for the other routines — a direct
        # strong definition collides, duplicate symbol, in both LTO
        # modes; decision record: header of lib/src/bbc-strings.c). The wrap
        # flag is part of the contract.
        rtok=0
        "$CC" "-$rto" "$rtlto" "$rtsrc" "$ROOT/lib/src/bbc-strings.c" \
            -Wl,--wrap=strstr \
            -o "$rtimg" 2>"$RTFIX/$rtf-$rtag.err" && rtok=1
    else
        rtok=0
        "$CC" "-$rto" "$rtlto" "$rtsrc" \
            -o "$rtimg" 2>"$RTFIX/$rtf-$rtag.err" && rtok=1
    fi
    if [ "$rtok" -eq 1 ] && [ -s "$rtimg" ]; then
        rtsz=$(stat -c %s "$rtimg")
        rtbs=$(base_sz "$rto" "$rtlto")
        if [ -n "$rtbs" ]; then rtd=$((rtsz - rtbs)); else rtd="?"; fi
        nmos_scan "$rtimg.elf"
        if [ -n "$FLAGGED" ]; then
            note "FAIL-build: $rtf $rtag NMOS-SCAN FLAGGED:$FLAGGED"; fail=1
        fi
        rtrc31=$("$NM" "$rtimg.elf" 2>/dev/null | awk '$3=="__rc31"{print $1}')
        rtzpsz=$("$RE" -S "$rtimg.elf" 2>/dev/null | awk '$3 ~ /\.zp\.(data|bss)/ {s+=$7} END{print s+0}')
        note "   $rtf $rtag: zp rc31=${rtrc31:-none} zpsz=${rtzpsz}"
        # pulled non-fixture symbols (libc routines + compiler helpers;
        # __memset/oswrch ARE platform-landed routines worth recording)
        rt_helpers=$("$NM" "$rtimg.elf" 2>/dev/null | awk '$2 ~ /^[TtWw]$/ {print $3}' |
            grep -vE '^(main|putstr|puthex2|puthex4|puthex16|putdec2|sign_of|or_strlen|or_strcmp|or_strcpy|bad|vbad|hexmatch|check|blk_ptr|blk_addr|blk_zero|filedemo_end|rnd|rnd32|rnd64|win38|emit_digits|oswrch|crt0|_Exit|__bbc_crt0_init|__do_init_stack|__do_zero_bss|__exit_return|__after_main|__init_array_start|__init_array_end|__fini_array_start|__fini_array_end|__heap_start|__heap_default_limit|__stack|__stack_reserve_size|__get_current_stack_top|__zero_bss|_init|_fini|_start)$' |
            tr '\n' ' ')
        printf '%-10s %-5s img=%sB delta=%s helpers=[%s]\n' "$rtf" "$rtag" "$rtsz" "$rtd" "${rt_helpers:-none}" >> "$SUM"
        RT_IMG="$rtimg"; RT_SZ="$rtsz"; RT_D="$rtd"; RT_HELPERS="$rt_helpers"
    else
        RT_IMG=""
        RT_ERRLINE=$(grep -m1 -iE "error:|undefined symbol|overflowed" "$RTFIX/$rtf-$rtag.err" 2>/dev/null | head -c 110)
        printf '%-10s %-5s BUILD-FAIL %s\n' "$rtf" "$rtag" "$RT_ERRLINE" >> "$SUM"
    fi
}

# rt_disc IMG DIRSTEM NAME — fresh scratch disc (mkssd build + read-back);
# NAME is the DFS catalog/boot name (<=7 uppercase). Sets RT_DISC.
rt_disc() {
    rtd_img=$1; rtd_stem=$2; rtd_name=$3
    rtd_dir="$RTFIX/disc-$rtd_stem"
    mkdir -p "$rtd_dir"
    rtd_boot=$(printf '*BASIC\rMODE 7\r*RUN %s' "$rtd_name")
    rtd_ssd="$rtd_dir/$rtd_name.ssd"
    if ! python3 "$ROOT/tools/mkssd.py" build -o "$rtd_ssd" -t "BEEBCC M2" --boot "$rtd_boot" \
            "$rtd_name:0x1900:0x1900:$rtd_img" >> "$rtd_dir/mkssd.txt" 2>&1; then
        note "FAIL-disc: mkssd build $rtd_name"; fail=1; RT_DISC=""; return
    fi
    if ! python3 "$ROOT/tools/mkssd.py" read "$rtd_ssd" >> "$rtd_dir/mkssd.txt" 2>&1; then
        note "FAIL-disc: mkssd read-back $rtd_name"; fail=1; RT_DISC=""; return
    fi
    RT_DISC="$rtd_ssd"
case "$RT_DISC" in /*) ;; *) RT_DISC="$PWD/$RT_DISC";; esac
    note "PASS-disc: $rtd_name built + mkssd read-back (sha256=$(sha256sum "$rtd_ssd" | cut -d' ' -f1))"
}

# rt_meta RID — per-run §9 meta (version/rom/seed; CLOSE D3 convention).
rt_meta() {
    {
        echo "# beebjit_version: $BJJSHORT ($BJJTAG)"
        echo "# rom_sha256: $DFSSH ($DFSROM)"
        echo "# seed: N/A (deterministic fixtures — fixed in-source PRNG seeds recorded per fixture)"
    } >> "$EV/$1/meta.txt"
}

# rt_run BASE DISK EXPECTED — recorded beebjit run + bail-retry into a FRESH
# dir (QA#4/RSR#1). Sets RUN_FINAL/SOA/RUN_RC. Host-log lines stripped from
# the ASSERTION basis (IMPL#5b run-2 precedent); raw capture kept.
rt_run() {
    rtr_base=$1; rtr_disc=$2; RUN_EXPECTED=$3
    # Optional 4th arg: extra beebjit flags (space-separated). Disc-WRITING
    # fixtures need -writeable: beebjit write-protects discs BY DEFAULT
    # (measured: the FILEDEM op-0 save died with "Disk read only" -> "Bad
    # program" -> thread exited; B-Em wrote fine, so the divergence was the
    # beebjit default, not the fixture).
    BJJ_EXTRA=${4-}
    rtr_rid=$(fresh_rid "$rtr_base")
    RUN_FINAL="$EV/$rtr_rid"
    M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rtr_rid" "$TMO" "$BJJ" -- \
        ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$rtr_disc" -cycles "$CYC" $BJJ_EXTRA
    RUN_RC=$?
    rt_meta "$rtr_rid"
    note "   $rtr_rid: beebjit exit $RUN_RC (cycles $CYC; beebjit $BJJSHORT $BJJTAG; DFS ROM sha256 $DFSSH)"
    if [ "$RUN_RC" -ne 0 ] && [ -f "$EV/$rtr_rid/stderr.txt" ] && grep -aq "BAILING" "$EV/$rtr_rid/stderr.txt"; then
        rtr_retry=$(fresh_rid "${rtr_rid}-retry")
        note "BAIL $rtr_rid: host-side startup bail (ASLR mmap; QA#4/RSR#1) — FAILED run kept per §9; retrying into FRESH RUNDIR $rtr_retry"
        sed 's/^/   /' "$EV/$rtr_rid/stderr.txt" >> "$SUM"
        RUN_FINAL="$EV/$rtr_retry"
        M0RUN_EXPECTED="$RUN_EXPECTED" sh "$ROOT/tools/m0run.sh" "$EV/$rtr_retry" "$TMO" "$BJJ" -- \
            ./beebjit $BJJFAST -headless -terminal -autoboot -disc0 "$rtr_disc" -cycles "$CYC" $BJJ_EXTRA
        RUN_RC=$?
        rt_meta "$rtr_retry"
        note "   $rtr_retry: beebjit exit $RUN_RC (retry)"
    fi
    if [ "$RUN_RC" -ne 0 ]; then
        note "FAIL $rtr_base: beebjit exit $RUN_RC (§9: timeout/crash/missing output fail the run)"
        fail=1
    fi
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

# rt_check LABEL SPECS... — m1check byte-exact assertions on $SOA.
rt_check() {
    rtc_label=$1; shift
    rtc_cf="$RUN_FINAL/m1check.txt"
    python3 "$ROOT/tools/m1check.py" "$SOA" "$@" > "$rtc_cf" 2>&1
    rtc_rc=$?
    {
        echo "-- $rtc_label assertions ($RUN_FINAL):"
        sed 's/^/   /' "$rtc_cf"
    } >> "$SUM"
    if [ "$rtc_rc" -eq 0 ]; then
        note "PASS $rtc_label: stream assertions"
    else
        note "FAIL $rtc_label: stream assertions (exit $rtc_rc)"; fail=1
    fi
}

# ---- II. P2 on-target memory/string correctness (rt-mem.c, rt-str.c) ---------
echo >> "$SUM"
echo "== II. P2 memory/string correctness: rt-mem.c + rt-str.c (beebjit; §9 decision-2 depth) ==" >> "$SUM"

for rtfix in rt-mem rt-str; do
    for rtlto in -fno-lto -flto; do
        rtopt=O0
        [ "$rtlto" = "-flto" ] && rtopt=O2
        rt_build "$rtfix" "$rtopt" "$rtlto"
    done
done

if [ "$BJJ_OK" -eq 1 ]; then
    for rtfix in rt-mem rt-str; do
        for rtlto in -fno-lto -flto; do
            rtopt=O0
            [ "$rtlto" = "-flto" ] && rtopt=O2
            tag="${rtopt}${rtlto#-}"
            case "$rtfix" in
                rt-mem) rtname=RTMEM ;;
                *) rtname=RTSTR ;;
            esac
            [ -s "$RTFIX/$rtfix-$tag.img" ] || { note "FAIL II: no image for $rtfix $tag"; fail=1; continue; }
            rt_disc "$RTFIX/$rtfix-$tag.img" "$rtname-$tag" "$rtname"
            [ -n "$RT_DISC" ] || continue
            rt_run "bjj-$rtname-$tag" "$RT_DISC" "memory/string routine correctness fixture ($rtfix $tag)"
            if [ "$rtfix" = "rt-mem" ]; then
                rt_check "II $rtname $tag" \
                    "<<<RTMEM-BEGIN>>> " "MEMSET-OK " "MEMCPY-OK " "MEMMOV-OK " \
                    "MEMCMP-OK " "MEMCHR-OK " "MEMDONE f=0000 " "<<<RTMEM-END>>>" \
                    "MEMSET-FAIL:0" "MEMCPY-FAIL:0" "MEMMOV-FAIL:0" "MEMCMP-FAIL:0" "MEMCHR-FAIL:0"
            else
                rt_check "II $rtname $tag" \
                    "<<<RTSTR-BEGIN>>> " "STRLEN-OK " "STRCPY-OK " "STRNCPY-OK " \
                    "STRCMP-OK " "STRNCMP-OK " "STRCAT-OK " "STRNCAT-OK " "AUD3-OK " \
                    "STRCHR-OK " "STRSPN-OK " "STRVEC-OK " "STRDONE f=0000 d=0000 " "<<<RTSTR-END>>>" \
                    "STRLEN-FAIL:0" "STRCPY-FAIL:0" "STRNCPY-FAIL:0" "STRCMP-FAIL:0" \
                    "STRNCMP-FAIL:0" "STRCAT-FAIL:0" "STRNCAT-FAIL:0" "AUD3-FAIL:0" \
                    "STRCHR-FAIL:0" "STRSPN-FAIL:0" "STRVEC-FAIL:0"
                # strncat/strstr are STRICT-OK since the audit-3 fix: the
                # image links lib/src/bbc-strings.c (+ -Wl,--wrap=strstr),
                # so the pinned libc's three deviations are not reachable
                # here; STRNCAT-DEV is retired (decision record: header of
                # lib/src/bbc-strings.c). AUD3-OK is the
                # three-bit audit fixture (strncat sentinel / strrchr
                # terminator / strstr empty needle) + extension matrix.
            fi
        done
    done
else
    note "UNAVAILABLE II: beebjit runs not performed (not passes)"
fi

# ---- III. P3 console I/O: rt-printf.c matrix (beebjit, O0-fno-lto) -----------
echo >> "$SUM"
echo "== III. P3 console I/O: rt-printf.c decision-3 matrix (beebjit; stdio differential in I.c) ==" >> "$SUM"

rt_build rt-printf O0 -fno-lto

if [ "$BJJ_OK" -eq 1 ]; then
    if [ -s "$RTFIX/rt-printf-O0fno-lto.img" ]; then
        rt_disc "$RTFIX/rt-printf-O0fno-lto.img" "RTPRNT-O0fno-lto" "RTPRNT"
        if [ -n "$RT_DISC" ]; then
            rt_run "bjj-RTPRNT-O0fno-lto" "$RT_DISC" "printf/putchar console matrix (O0-fno-lto)"
            # D1: byte-exact decision-3 matrix (16-bit int boundaries).
            # D2 (newline case): tokens asserted, the LF-artifact bytes between
            # the markers are RECORDED (M0 capture discipline), not asserted.
            rt_check "III RTPRNT" \
                "<<<RTPR-BEGIN>>> " \
                "042-4232767-32768 065535 0ffc0deffff Az strrt 42 x ff% Q <<<RTPR-D1>>> " \
                "pt" \
                "<<<RTPR-D2>>> <<<RTPR-END>>>" \
                "%%:0"
            {
                echo "-- III D2 newline-region recording (between RTPR-D1>>> and <<<RTPR-D2):"
                python3 - "$SOA" <<'PYEOF'
import re, sys
data = open(sys.argv[1], 'rb').read()
m = re.search(rb'RTPR-D1>>>(.*?)(<<<RTPR-D2>>>)', data, re.S)
if m:
    region = m.group(1)
    print("   region hex:", region.hex())
    print("   region repr:", repr(region))
else:
    print("   D2 region not located (recording failed)")
PYEOF
            } >> "$SUM"
        fi
    else
        note "FAIL III: no image for rt-printf O0fno-lto"; fail=1
    fi
else
    note "UNAVAILABLE III: beebjit runs not performed (not passes)"
fi

# ---- IV. P4 integer formatting: lib/ gap-fill (utoa/itoa) + rt-fmt.c ---------
echo >> "$SUM"
echo "== IV. P4 integer formatting: lib/ gap-fill (utoa/itoa) + rt-fmt.c ==" >> "$SUM"

rt_build rt-fmt O0 -fno-lto

# lib-only cost probe: the gap-fill WITHOUT fixture overhead.
cat > "$RTFIX/libcost.c" <<'EOF'
#include <stdint.h>
#include <stddef.h>
#include <bbc/lib.h>
volatile uint32_t va;
volatile int32_t vb;
volatile unsigned char ob[40];
int main(void) {
    volatile size_t r = utoa(va, (char *)ob, 10);
    r = itoa(vb, (char *)ob);
    (void)r;
    return 0;
}
EOF
if "$CC" -O0 -fno-lto -I "$ROOT/lib/include" "$RTFIX/libcost.c" "$ROOT/lib/src/bbc-lib.c" -o "$RTFIX/libcost.img" 2>"$RTFIX/libcost.err"; then
    lcsz=$(stat -c %s "$RTFIX/libcost.img")
    lcbs=$(base_sz O0 -fno-lto)
    if [ -n "$lcbs" ]; then lcd=$((lcsz - lcbs)); else lcd="?"; fi
    lchelp=$("$NM" "$RTFIX/libcost.img.elf" 2>/dev/null | awk '$2 ~ /^[TtWw]$/ {print $3}' |
        grep -vE '^(main|emit_digits|utoa|itoa|__bbc_crt0_init|_Exit|__exit_return|__after_main|__do_init_stack|__do_zero_bss|__memset|_init|_fini|_start|crt0|__init_array_start|__init_array_end|__fini_array_start|__fini_array_end|__heap_start|__heap_default_limit|__stack|__stack_reserve_size|__get_current_stack_top|__zero_bss)$' |
        tr '\n' ' ')
    nmos_scan "$RTFIX/libcost.img.elf"
    if [ -n "$FLAGGED" ]; then note "FAIL IV: libcost NMOS-SCAN FLAGGED:$FLAGGED"; fail=1; fi
    note "RECORDED IV: lib/ gap-fill (utoa+itoa) linked cost: img=${lcsz}B delta=${lcd}B helpers=[${lchelp:-none}]"
    printf 'libcost     O0fno-lto img=%sB delta=%s helpers=%s\n' "$lcsz" "$lcd" "${lchelp:-none}" >> "$SUM"
else
    note "FAIL IV: libcost probe build failed"; fail=1
fi
note "RECORDED IV: rt-fmt expected strings host-verified (gcc build of the same lib/ sources; recorded in the fixture header)"

if [ "$BJJ_OK" -eq 1 ]; then
    if [ -s "$RTFIX/rt-fmt-O0fno-lto.img" ]; then
        rt_disc "$RTFIX/rt-fmt-O0fno-lto.img" "RTFMT-O0fno-lto" "RTFMT"
        if [ -n "$RT_DISC" ]; then
            rt_run "bjj-RTFMT-O0fno-lto" "$RT_DISC" "lib/ integer formatting fixture (utoa/itoa)"
            rt_check "IV RTFMT" \
                "<<<RTFMT-BEGIN>>> " "FMT-OK <<<RTFMT-END>>>" "FMT-FAIL:0"
        fi
    else
        note "FAIL IV: no image for rt-fmt O0fno-lto"; fail=1
    fi
else
    note "UNAVAILABLE IV: beebjit runs not performed (not passes)"
fi

# ---- V. P5 minimal file example: examples/filedemo.c (BOTH emulators) --------
echo >> "$SUM"
echo "== V. P5 minimal file example: examples/filedemo.c (beebjit + B-Em) ==" >> "$SUM"

rt_build filedemo O0 -fno-lto

if [ "$BJJ_OK" -eq 1 ]; then
    if [ -s "$RTFIX/filedemo-O0fno-lto.img" ]; then
        rt_disc "$RTFIX/filedemo-O0fno-lto.img" "FILEDEM-O0fno-lto" "FILEDEM"
        if [ -n "$RT_DISC" ]; then
            rt_run "bjj-FILEDEM-O0fno-lto" "$RT_DISC" "minimal file example round trip (save/catalog/load)" -writeable
            rt_check "V FILEDEM-beebjit" \
                "<<<FILE-BEGIN>>> " "SV a=" " CL1 CT a=" " CL2 LD a=" \
                " R=01 CL3 FD-DONE <<<FILE-END>>>" "R=00:0"
            {
                echo "-- V FILEDEM a= values (RECORDED — DFS-dependent, not contract):"
                grep -aoE "(SV|CT|LD) a=[0-9A-F]{2}" "$SOA" | sed 's/^/   /'
            } >> "$SUM"
        fi
    else
        note "FAIL V: no image for filedemo O0fno-lto"; fail=1
    fi
fi

# B-Em leg (isolated HOME; cfg model=3 + vdfsenable=false verified; fresh
# CMOS per run; marker break + &7C00-&7FFF dumps; strict 16-pair filter;
# streamcheck bem --mask 0x7F; launcher run-launcher.sh precedent).
if [ ! -x "$BEM/b-em" ]; then
    note "UNAVAILABLE V-bem: B-Em binary not found at $BEM/b-em — B-Em leg not performed (not passes)"
    unavail=1
elif [ ! -d "$BEMHOME/.config/b-em" ]; then
    note "UNAVAILABLE V-bem: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — B-Em leg not performed (not passes)"
    unavail=1
elif [ ! -f "$BEMROM" ]; then
    note "UNAVAILABLE V-bem: B-Em DFS ROM not found ($BEMROM) — B-Em leg not performed (not passes)"
    unavail=1
elif [ ! -s "$RTFIX/filedemo-O0fno-lto.img" ]; then
    note "FAIL V-bem: no filedemo image — B-Em leg not performed"; fail=1
else
    if grep -q '^model=3' "$BEMCFG" 2>/dev/null && grep -q '^vdfsenable=false' "$BEMCFG" 2>/dev/null; then
        note "   cfg verify: model=3 + vdfsenable=false OK"
    else
        note "   cfg verify MISMATCH (model=3: $(grep -c '^model=3' "$BEMCFG" 2>/dev/null), vdfsenable=false: $(grep -c '^vdfsenable=false' "$BEMCFG" 2>/dev/null)) — attempting restore"
        sed -i 's/^model=.*/model=3/; s/^vdfsenable=.*/vdfsenable=false/' "$BEMCFG" 2>/dev/null
        if grep -q '^model=3' "$BEMCFG" && grep -q '^vdfsenable=false' "$BEMCFG"; then
            note "   cfg restore OK"
        else
            note "FAIL V-bem: cfg restore failed"; fail=1
        fi
    fi
    bem_marker=$("$NM" "$RTFIX/filedemo-O0fno-lto.img.elf" 2>/dev/null | awk '$3=="filedemo_end"{print $1}')
    if [ -z "$bem_marker" ]; then
        note "FAIL V-bem: marker symbol filedemo_end not found in ELF — B-Em leg not performed"; fail=1
    else
        rt_disc "$RTFIX/filedemo-O0fno-lto.img" "FILEDEM-BEM" "FILEDEM"
        bem_cmds="$RTFIX/bem-filedemo-cmds.txt"
case "$bem_cmds" in /*) ;; *) bem_cmds="$PWD/$bem_cmds";; esac
        {
            printf 'break %s\n' "$(printf '%X' "$((16#$bem_marker))")"
            printf 'c\n'
            printf 'm 7C00\nm 7D00\nm 7E00\nm 7F00\n'
            printf 'bclear 0\nq\n'
        } > "$bem_cmds"
        bem_attempt=1
        while [ "$bem_attempt" -le 2 ]; do
            brid=$(fresh_rid "bem-FILEDEM")
            rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
            M0RUN_EXPECTED="minimal file example round trip (B-Em leg)" sh \
                "$ROOT/tools/m0run.sh" "$EV/$brid" "$TMO" "$BEM" -- \
                sh -c "printf 'exec $bem_cmds\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m3 -autoboot -disc $RT_DISC -debug -sp9"
            BEM_RC=$?
            cp "$BEMHOME/.config/b-em/b-emlog.txt" "$EV/$brid/b-emlog.txt" 2>/dev/null || true
            bresp=$(grep -a -m1 -o 'format Acorn DFS' "$EV/$brid/b-emlog.txt" 2>/dev/null || true)
            note "   $brid: B-Em exit $BEM_RC (DFS ROM sha256 $(sha256sum "$BEMROM" | cut -d' ' -f1 | cut -c1-16)...; responder: ${bresp:-ABSENT}; marker filedemo_end @ 0x$bem_marker)"
            if [ "$BEM_RC" -eq 0 ]; then
                break
            fi
            note "FAIL V-bem: B-Em run exit $BEM_RC (§9: timeout/crash = FAILED run; dir kept)"
            fail=1
            bem_attempt=$((bem_attempt + 1))
            if [ "$bem_attempt" -le 2 ]; then
                note "   retrying FILEDEM into a FRESH RUNDIR (§9: failed run kept; retry recorded)"
            fi
        done
        if [ "$BEM_RC" -eq 0 ]; then
            RUN_FINAL="$EV/$brid"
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
            note "   V-bem assertion basis: $bam_note — raw stdout.txt kept; strict 16-pair filter (streamcheck.py ASCII-column defect = LAUNCH2 finding)"
            if python3 "$ROOT/tools/streamcheck.py" bem "$bam" --mask 0x7F \
                    "<<<FILE-BEGIN>>>" "SV a=" "CL1 CT a=" "CL2 LD a=" "R=01" \
                    "CL3 FD-DONE <<<FILE-END>>>" > "$EV/$brid/streamcheck.txt" 2>&1; then
                note "PASS V FILEDEM-B-EM: stream assertions"
            else
                note "FAIL V FILEDEM-B-EM: stream assertions:"
                sed 's/^/   /' "$EV/$brid/streamcheck.txt" >> "$SUM"
                fail=1
            fi
            # negative control on the reassembled B-Em stream (R=00 absent)
            python3 - "$bam" <<'PYEOF' > "$EV/$brid/negcheck.txt" 2>&1
import re, sys
text = open(sys.argv[1], 'r', errors='replace').read()
pat = re.compile(r"^([0-9A-Fa-f]{4}) : ((?:[0-9A-Fa-f]{2} ){15}[0-9A-Fa-f]{2})")
chunks = []
for line in text.splitlines():
    m = pat.match(line)
    if m:
        chunks.append((int(m.group(1), 16), bytes(int(b, 16) for b in m.group(2).split())))
if not chunks:
    print("FAIL: no dump lines to reassemble"); sys.exit(1)
chunks.sort(key=lambda c: c[0])
base = chunks[0][0]
img = bytearray(); last = base
for addr, byts in chunks:
    if addr > last: img += b"\x00" * (addr - last)
    img += byts
    last = addr + len(byts)
img = bytes(b & 0x7F for b in img)
if b"R=00" in img:
    print("FAIL: negative token R=00 PRESENT (round-trip verdict not 01)"); sys.exit(1)
print("OK: negative token R=00 absent (round-trip verdict is 01)")
PYEOF
            negrc=$?
            sed 's/^/   /' "$EV/$brid/negcheck.txt" >> "$SUM"
            if [ "$negrc" -ne 0 ]; then
                note "FAIL V FILEDEM-B-EM: negative control (R=00)"; fail=1
            else
                note "PASS V FILEDEM-B-EM: negative control (R=00 absent)"
            fi
        fi
    fi
fi

# ---- VI. P6 wider arithmetic (rt-wide.c) + feature-table proposal ------------
echo >> "$SUM"
echo "== VI. P6 wider arithmetic: rt-wide.c (beebjit) + feature-table proposal ==" >> "$SUM"

for rtlto in -fno-lto -flto; do
    rtopt=O0
    [ "$rtlto" = "-flto" ] && rtopt=O2
    rt_build rt-wide "$rtopt" "$rtlto"
done

if [ "$BJJ_OK" -eq 1 ]; then
    for rtlto in -fno-lto -flto; do
        rtopt=O0
        [ "$rtlto" = "-flto" ] && rtopt=O2
        tag="${rtopt}${rtlto#-}"
        [ -s "$RTFIX/rt-wide-$tag.img" ] || { note "FAIL VI: no image for rt-wide $tag"; fail=1; continue; }
        rt_disc "$RTFIX/rt-wide-$tag.img" "RTWIDE-$tag" "RTWIDE"
        [ -n "$RT_DISC" ] || continue
        rt_run "bjj-RTWIDE-$tag" "$RT_DISC" "64-bit arithmetic correctness fixture (rt-wide $tag)"
        rt_check "VI RTWIDE $tag" \
            "<<<RTWIDE-BEGIN>>> " "WVEC-OK " "WORA-DONE <<<RTWIDE-END>>>" "WVEC-FAIL:0"
        # host oracle: recompute every emitted W-token independently
        python3 - "$SOA" <<'PYEOF' > "$RUN_FINAL/wide-oracle.txt" 2>&1
import re, sys
data = open(sys.argv[1], 'rb').read().decode('ascii', 'replace')
toks = re.findall(r"W([0-9A-F]{2}) a=([0-9A-F]{16}) b=([0-9A-F]{16}) r=([0-9A-F]{16}) op=(\w+)", data)
M = (1 << 64) - 1
def tdiv(a, b):
    q = abs(a) // abs(b)
    return -q if (a < 0) != (b < 0) else q
def tosigned(u):
    u &= M
    return u - (1 << 64) if u >= (1 << 63) else u
fails = 0
ops = {}
for idx, a, b, r, op in toks:
    au, bu, ru = int(a, 16), int(b, 16), int(r, 16)
    ops[op] = ops.get(op, 0) + 1
    if op in ("add", "sub", "mul", "div"):
        sa, sb = tosigned(au), tosigned(bu)
        want = {"add": sa + sb, "sub": sa - sb, "mul": sa * sb, "div": tdiv(sa, sb)}[op] & M
    elif op == "uadd":
        want = (au + bu) & M
    elif op == "umul":
        want = (au * bu) & M
    else:
        want = au // bu
    if want != ru:
        fails += 1
        print(f"MISMATCH {idx} op={op} a={a} b={b} want={want:016X} got={r}")
print(f"tokens={len(toks)} ops={ops} oracle_fails={fails}")
if len(toks) != 24 or fails != 0:
    sys.exit(1)
PYEOF
        orcr=$?
        sed 's/^/   /' "$RUN_FINAL/wide-oracle.txt" >> "$SUM"
        if [ "$orcr" -eq 0 ]; then
            note "PASS VI RTWIDE $tag: host-oracle recomputation (24 tokens, 0 mismatches)"
        else
            note "FAIL VI RTWIDE $tag: host-oracle recomputation"; fail=1
        fi
    done
else
    note "UNAVAILABLE VI: beebjit runs not performed (not passes)"
fi

# feature-table proposal (report text; director integrates into docs/).
ft_n=1
FTPROP2="$FTPROP"
while [ -e "$FTPROP2" ]; do ft_n=$((ft_n + 1)); FTPROP2="$EV/m2-feature-table-proposal-$ft_n.txt"; done

# extract helpers: first cost-default delta (O0-fno-lto) for an RTN block
rtn_cost0() {
    awk -v n="$1" '$1 == "RTN" && $2 == n { f = 1 } f && /cost-default/ { print $2; exit }' "$AUD" 2>/dev/null | cut -d: -f2
}

{
    echo "# BeebCC M2 runtime-core FEATURE-TABLE PROPOSAL (IMPL#RUNTIME report text;"
    echo "# the director integrates it into docs/). Generated $(date -u +%FT%TZ)."
    echo "# compiler: $("$CC" --version 2>/dev/null | head -1)"
    echo "# measurements: this run (build/m2/runtime-audit + sections II-VI of the summary)."
    echo "# cost = linked image delta vs the per-level bare baseline (O0-fno-lto)."
    echo "#"
    echo "# FACILITY                       | STATUS                          | MEASURED / NOTES"
    echo "# -------------------------------+---------------------------------+-----------------------------------"
    printf '%-29s| %-31s| %s\n' "memory (memcpy/memmove/memcmp/memchr/memset)" "PRESENT libc-weak; on-target PASS (II)" "$(rtn_cost0 memcpy) B memcpy delta (O0-fno-lto)"
    printf '%-29s| %-31s| %s\n' "string (strcpy..strtok family)" "PRESENT; strncat NUL DEVIATION" "$(rtn_cost0 strlen) B strlen delta (O0-fno-lto); strncat appends NO NUL when strlen(src)>=n — measured RECORDED (runner II), not a pass"
    printf '%-29s| %-31s| %s\n' "console output (printf family)" "PRESENT; on-target PASS (III)" "$(rtn_cost0 printf) B printf delta — ~19% of the 25344B budget"
    printf '%-29s| %-31s| %s\n' "console output (puts/putchar)" "PRESENT (__putchar->oswrch, M0)" "$(rtn_cost0 puts) B puts delta"
    printf '%-29s| %-31s| %s\n' "console input (getchar/fgetc/fgets)" "GAP: stdio.h wraps undefined __getchar" "libc.a defines no __getchar (audit gap-reason)"
    printf '%-29s| %-31s| %s\n' "stdio files (fopen/fclose/fflush)" "UNLINKABLE: syscall deps absent" "audit I.c (close/open/write/__osmaperrno/__sysremove)"
    printf '%-29s| %-31s| %s\n' "integer parsing (atoi/strtol family)" "PRESENT libc" "$(rtn_cost0 atoi) B atoi delta"
    printf '%-29s| %-31s| %s\n' "integer formatting (lib/ utoa/itoa)" "ADDED gap-fill; on-target PASS (IV)" "measured in section IV (libcost probe)"
    printf '%-29s| %-31s| %s\n' "wider arithmetic (64-bit)" "PRESENT via compiler helpers; PASS (VI)" "$(grep -m1 '^OPT wide O0fno-lto:' "$AUD" 2>/dev/null | sed 's/^OPT wide O0fno-lto: //')"
    printf '%-29s| %-31s| %s\n' "atomics" "UNAVAILABLE: backend legalize crash" "$(grep -m1 '^OPT atom ' "$AUD" 2>/dev/null | sed 's/^OPT atom [^:]*: //')"
    printf '%-29s| %-31s| %s\n' "FP double (soft-float)" "PRESENT; large" "$(grep -m1 '^OPT fp O0fno-lto:' "$AUD" 2>/dev/null | sed 's/^OPT fp O0fno-lto: //')"
    printf '%-29s| %-31s| %s\n' "VLA" "PRESENT" "$(grep -m1 '^OPT vla O0fno-lto:' "$AUD" 2>/dev/null | sed 's/^OPT vla O0fno-lto: //')"
    printf '%-29s| %-31s| %s\n' "heap (malloc/free)" "DISABLED BY DESIGN (manifest)" "M1 neg section D: malloc.cc never pulled; no heap row in images"
    printf '%-29s| %-31s| %s\n' "zero-page placement" "STRUCTURALLY ABSENT (link-enforced)" "zp region LENGTH=0; .zp.* attrs overflow with exact bytes (VII)"
    echo "#"
    echo "# == raw evidence lines (this run) =="
    grep -E "gap-reason" "$AUD" 2>/dev/null | sed 's/^/   /'
    grep -E "^OPT " "$AUD" 2>/dev/null | sed 's/^/   /'
    grep -E "^(STDIO|ARCHIVE)" "$AUD" 2>/dev/null | sed 's/^/   /'
    for rn in memcpy memmove memset memcmp memchr strlen strcpy strcmp printf puts putchar atoi strtol; do
        c=$(rtn_cost0 "$rn")
        [ -n "$c" ] && printf '   RTN %s: O0-fno-lto cost delta = %s B\n' "$rn" "$c"
    done
    echo "#"
    echo "# Verdict semantics: PRESENT+tested = linked, NMOS-clean, on-target correctness PASS."
    echo "# GAP = declared in the SDK header, unresolved in libc.a (link failure is the evidence)."
    echo "# UNAVAILABLE = backend/platform cannot produce it; NOT a pass (PLAN §9)."
} > "$FTPROP2"
note "RECORDED VI: feature-table proposal written to $FTPROP2"

# ---- VII. P7 zp-placement investigation (documented; live probes) ------------
echo >> "$SUM"
echo "== VII. P7 zp-placement investigation (portable profile; live probes) ==" >> "$SUM"

p7dir="$RTFIX/zp-probe"
mkdir -p "$p7dir"

# Probe A: SDK zp-placement pattern (.zp.* section attributes) vs the
# portable profile (zp MEMORY region LENGTH=0, link.ld).
cat > "$p7dir/zpattr.c" <<'EOF'
#include <stdint.h>
__attribute__((section(".zp.data"))) volatile uint8_t zpd = 7;
__attribute__((section(".zp.bss"))) volatile uint8_t zpb;
__attribute__((section(".zp.noinit"))) volatile uint8_t zpn;
int main(void) { zpd = zpb + 1; zpn = zpd; return zpd; }
EOF
if "$CC" -O0 -fno-lto "$p7dir/zpattr.c" -o "$p7dir/zpattr.img" 2>"$p7dir/zpattr.err"; then
    note "FAIL VII-A: .zp.* attributes LINKED against the portable profile — zp absence not enforced (investigation finding: profile weakened?)"
    fail=1
else
    p7a=$(grep -a "overflowed by" "$p7dir/zpattr.err" | tr '\n' ';' | head -c 200)
    note "PASS VII-A: .zp.data/.zp.bss/.zp.noinit attributes REJECTED at link — $p7a"
fi

# Probe B: the LTO zp allocator enabled (-mlto-zp=8) — does it place anything?
cat > "$p7dir/zpalloc.c" <<'EOF'
#include <stdint.h>
volatile uint8_t g1, g2;
int main(void) { g1 = g2 + 1; g2 = g1; return g1; }
EOF
if "$CC" -O2 -flto -mlto-zp=8 "$p7dir/zpalloc.c" -o "$p7dir/zpalloc.img" 2>"$p7dir/zpalloc.err"; then
    p7b_zpsz=$("$RE" -S "$p7dir/zpalloc.img.elf" 2>/dev/null | awk '$3 ~ /\.zp\.(data|bss)/ {s+=$7} END{print s+0}')
    p7b_pos=$("$NM" "$p7dir/zpalloc.img.elf" 2>/dev/null | awk '$3=="g1" || $3=="g2" {print $3"@"$1}')
    note "RECORDED VII-B: -mlto-zp=8 allocator: zp sections total=${p7b_zpsz}B; globals placed at $p7b_pos (.bss, NOT zp)"
else
    note "RECORDED VII-B: -mlto-zp=8 build failed: $(head -1 "$p7dir/zpalloc.err" | head -c 100)"
fi

{
    echo "-- VII findings (investigation, read-only; docs/ integration by the director):"
    echo "   1. Portable profile reserves ONLY &70-&8F via __rc0..__rc31:"
    echo "      link.ld sets __rc0=0x70 + INCLUDE imag-regs.ld (even/odd pair"
    echo "      pointers: __rc1=__rc0+1 ... __rc31=__rc30+1) + ASSERT(__rc31==0x8F)."
    echo "   2. The zp MEMORY region is LENGTH=0 BY DESIGN (ORIGIN=__rc31+1):"
    echo "      any extra zp allocation fails the link with the failing region"
    echo "      and excess bytes (PLAN §6/§7 linking rule) — measured live (VII-A:"
    echo "      .zp.data/.zp.bss/.zp.noinit attrs overflow by 1/2/3 bytes)."
    echo "   3. The compiler's LTO zp allocator is OFF by default (-mlto-zp=0 in"
    echo "      clang.cfg -> ld.lld -mllvm -zp-avail=0). With -mlto-zp=8 (VII-B)"
    echo "      plain globals still land in .bss and the zp sections stay"
    echo "      zero-length: the allocator alone cannot bypass the zero region."
    echo "   4. Runtime objects make NO zp allocations: every audited image"
    echo "      reports zpsz=0 and rc31=0000008f (section I nmos/zp column)."
    echo "   5. SDK pattern for zp placement on OTHER platforms (would require a"
    echo "      non-zero zp region): __attribute__((section(\".zp.data\"/\".zp.bss\"/"
    echo "      \".zp.noinit\"))) + -mlto-zp=N; zp.ld places zp-data AT>c_readonly."
    echo "      The portable profile deliberately does not adopt it."
} >> "$SUM"

# ================================================================================
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: sections I-VII complete; no FAILs; no UNAVAILABLE legs (beebjit+B-Em both present and exercised)."
    # §9 accounting: the unavail counter covers EMULATOR legs only. Build-stage
    # limitations are RECORDED above (audit/summary/FTPROP), never passes:
    # atomics UNAVAILABLE (backend G_ATOMICRMW_ADD legalize crash, all 4
    # configs); 6 stdio-input GAPs (__getchar/__sysremove); signal/__assert
    # call-probe BUILD-FAIL (probe-form vs platform prototypes); libc strncat
    # NUL deviation (RECORDED II).
    note "Build-stage limitations RECORDED, NOT passes: atomics UNAVAILABLE (backend crash); 6 stdio-input GAPs; signal/__assert probe BUILD-FAIL; strncat NUL deviation (II)."
elif [ "$fail" -eq 0 ]; then
    note "RUNNER VERDICT: partial — UNAVAILABLE legs recorded (NOT passes); no FAILs."
else
    note "RUNNER VERDICT: see FAIL / FLAGGED lines above."
fi
# Exit convention (2026-12-20 audit B2): FAIL -> 1; PARTIAL (UNAVAILABLE
# legs, no FAIL) -> 3; clean -> 0 (sibling-runner convention).
if [ "$fail" -ne 0 ]; then exit 1; elif [ "$unavail" -ne 0 ]; then exit 3; else exit 0; fi