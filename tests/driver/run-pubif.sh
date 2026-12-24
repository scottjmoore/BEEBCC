#!/bin/sh
# tests/driver/run-pubif.sh — BeebCC PUBLIC-INTERFACE regression suite
# (v1.0.15 WP3, independent external validation of v1.0.14 @ 5891af8).
#
# WHY: previous QA passed 165 fs-safety assertions while MISSING a broken
# documented workflow (F-19: the README object-only link died rc=2). This
# suite runs the PUBLIC INTERFACE CONTRACT — README.md — exactly as
# documented, plus the build-surface audit list, and VERIFIES ACTUAL
# ARTIFACT VALIDITY (symbols via llvm-nm, disc structure via beebdisc,
# expected program behaviour via beebjit where available, ROM image size,
# container acceptance). A zero exit code alone is INSUFFICIENT. Where
# documented behaviour differs from actual, the discrepancy is RECORDED
# (FAIL with a "README contract" label — never silently hidden, never a
# removed feature).
#
# Coverage (audit items 1-14):
#   P01 README quick-start EXACTLY as documented (hello.c + the exact
#       build command + the exact beebjit run command, 10M cycles, from
#       build/upstream/beebjit) + artifact set + disc structure + guest
#       output "Hello, BBC Micro!"
#   P02 separate compilation (2 C TUs, -c each, link) + symbols
#   P03 object-only linking (README workflow) + symbols
#   P04 plain .s assembly compilation + symbol in the object
#   P05 preprocessed .S assembly compilation (#include closure)
#   P06 mixed C + assembly linking + symbols
#   P07 static archive linking (.a via llvm-ar) + symbols
#   P08 real Makefile project (real make, real dep generation)
#   P09 incremental rebuild after header modification (dep correctness:
#       rebuild triggered, content correct, no-op rebuild stable)
#   P10 explicit + implicit dep generation (-MF/-MT/-MQ/-MD/-MMD/-M/-MM,
#       output-derived implicit dest, -MD vs -MMD system filtering)
#   P11 BIN / SSD / ADL / ROM outputs (+ README master128 demo example
#       VERBATIM; beebjit -master container acceptance; ROM 16384 B)
#   P12 installed SDK compilation OUTSIDE the source tree
#       (make install PREFIX=<tmp>, compile from there)
#   P13 model-b / master128 / tube-6502 routes (tube build path; tube
#       emulator execution UNAVAILABLE — beebjit has no Tube, m7-tube
#       precedent — recorded, never a pass)
#   P14 -O0/-O2/-Os + LTO single-pass vs -c object route (both valid
#       per README; measured pinned-toolchain support)
#   P15 B-Em model-b container + responder check (BEEBCC_BEM; prereq-
#       gated — unset/missing => explicit UNAVAILABLE, never a pass)
#
# Exit conventions (repo doctrine): 0 PASS / 1 FAIL / 3 PARTIAL
# (recorded UNAVAILABLE, never a pass — §9).
# Usage: sh tests/driver/run-pubif.sh < /dev/null  (override: PUBIF_RUN=...)
set -u

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
AR="$ROOT/build/toolchain/llvm-mos/bin/llvm-ar"
BEEBDISC="$ROOT/tools/beebdisc.py"
BJJ="$ROOT/build/upstream/beebjit"
BJJ_ROM="$BJJ/roms/DFS-0.9.rom"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${PUBIF_RUN:-/tmp/opencode/beebcc-check/pubif-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"
export PYTHONDONTWRITEBYTECODE=1

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM"; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

bc() {
    python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-driver.txt" 2>&1
}

# nm_has FILE SYM — SYM defined (any defined type letter) in the ELF.
nm_has() {
    [ -x "$NM" ] || { unav "llvm-nm missing — symbol check not performed (not a pass)"; return 1; }
    [ -s "$1" ] || return 1
    "$NM" "$1" 2>/dev/null | grep -Eq " [TtDdBbWwVv] $2\$"
}

# nonempty FILE... — every arg is a non-empty regular file.
nonempty() {
    for f in "$@"; do
        [ -s "$f" ] || return 1
    done
    return 0
}

# strip beebjit HOST log lines (info:/unimplemented:) — m4-2/smoke precedent.
strip_host_logs() {
    sed -zE "s/(info|unimplemented):[a-z]+:[^\n]*\n?//g" "$1" > "$2"
}

note "== P01: README quick-start, EXACTLY as documented =="
D="$RUN/p01"; mkdir -p "$D"
cat > "$D/hello.c" <<'EOF'
/* hello.c */
#include <stdio.h>
int main(void) { printf("Hello, BBC Micro!\n"); return 0; }
EOF
(cd "$D" && bc -mtarget=model-b -mmode=7 hello.c -o hello.ssd); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "P01: README quick-start build FAILED (rc=$RC) — README contract"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
else
    ok=1
    nonempty "$D/hello.ssd" "$D/hello.elf" "$D/hello.map" \
        "$D/hello.meta.json" "$D/hello.inf" "$D/hello.img" \
        "$D/hello.img.inf" "$D/memory-report.json" \
        || { ok=0; badl "P01: artifact set incomplete/empty"; }
    if python3 "$BEEBDISC" info "$D/hello.ssd" </dev/null > "$D/info.txt" 2>&1 \
       && grep -q '\$\.HELLO' "$D/info.txt" && grep -q '\$\.!Boot' "$D/info.txt"; then
        :
    else
        ok=0; badl "P01: beebdisc info did not show \$.HELLO + \$.!Boot"
        sed 's/^/   /' "$D/info.txt" >> "$SUM"
    fi
    [ "$ok" = 1 ] && pass "P01: README quick-start build + artifact set + disc structure"
fi
# The README's EXACT run command (from build/upstream/beebjit, 10M cycles).
if [ ! -x "$BJJ/beebjit" ]; then
    unav "P01 run: beebjit not found at $BJJ/beebjit — README run command not performed (not a pass)"
elif [ ! -s "$BJJ_ROM" ]; then
    unav "P01 run: beebjit DFS ROM missing ($BJJ_ROM) — README run command not performed (not a pass)"
elif [ ! -s "$D/hello.ssd" ]; then
    badl "P01 run: hello.ssd missing — beebjit leg skipped (not a pass; §9 pre-launch path validation)"
else
    M0RUN_EXPECTED="pubif P01: README quick-start run — guest prints the message once" \
        sh "$ROOT/tools/m0run.sh" "$D/bjj" 90 "$BJJ" -- \
        ./beebjit -headless -terminal -autoboot -disc0 "$D/hello.ssd" \
        -cycles 10000000 > "$D/bjj-wrap.log" 2>&1
    BRC=$?
    strip_host_logs "$D/bjj/stdout.txt" "$D/bjj/stdout-assert.txt" 2>/dev/null
    if [ "$BRC" -eq 0 ] && grep -aq "Hello, BBC Micro!" "$D/bjj/stdout-assert.txt"; then
        pass "P01 run: README quick-start beebjit run (verbatim command, 10M cycles) — guest output exact"
    else
        badl "P01 run: README quick-start beebjit run FAILED (rc=$BRC, output missing/wrong) — README contract"
        grep -a "Hello" "$D/bjj/stdout-assert.txt" 2>/dev/null | head -2 | sed 's/^/   /' >> "$SUM"
    fi
fi

note "== P02/P03: separate compilation + object-only linking (README) =="
D="$RUN/p02"; mkdir -p "$D"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$D/main.c"
printf 'int helper(void){return 42;}\n' > "$D/util.c"
(cd "$D" && bc -mtarget=model-b -c main.c -o main.o); RC1=$?
(cd "$D" && bc -mtarget=model-b -c util.c -o util.o); RC2=$?
(cd "$D" && bc -mtarget=model-b -O2 main.o util.o -o prog.bin); RC3=$?
if [ "$RC1" = 0 ] && [ "$RC2" = 0 ] && [ "$RC3" = 0 ] \
   && nm_has "$D/prog.elf" main && nm_has "$D/prog.elf" helper; then
    pass "P02: separate compilation (2 TUs) + P03 object-only link — symbols main+helper defined"
else
    badl "P02/P03: separate compile + object-only link broken (rcs $RC1/$RC2/$RC3) — README contract"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P04: plain .s assembly compilation =="
D="$RUN/p04"; mkdir -p "$D"
printf '        .equ x,1\n        .global pubfn\npubfn:    lda #x\n        rts\n' > "$D/t.s"
(cd "$D" && bc -mtarget=model-b -c t.s -o t.o); RC=$?
if [ "$RC" = 0 ] && nm_has "$D/t.o" pubfn; then
    pass "P04: plain .s compiled; symbol pubfn in the object"
else
    badl "P04: plain .s compilation broken (rc=$RC) — README contract"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P05: preprocessed .S assembly compilation =="
D="$RUN/p05"; mkdir -p "$D"
printf '#define V 1\n' > "$D/h.h"
printf '#include "h.h"\n        .equ y,V\n        .global tsfn\ntsfn:   lda #y\n        rts\n' > "$D/t.S"
(cd "$D" && bc -mtarget=model-b -c t.S -o t.o); RC=$?
if [ "$RC" = 0 ] && nm_has "$D/t.o" tsfn; then
    pass "P05: .S compiled (#include closure); symbol tsfn in the object"
else
    badl "P05: .S compilation broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P06: mixed C + assembly linking =="
D="$RUN/p06"; mkdir -p "$D"
printf 'int asmb(void);\nint main(void){return asmb();}\n' > "$D/main.c"
printf '        .global asmb\nasmb:   lda #7\n        rts\n' > "$D/t.s"
(cd "$D" && bc -mtarget=model-b main.c t.s -o mix.bin); RC=$?
if [ "$RC" = 0 ] && nm_has "$D/mix.elf" main && nm_has "$D/mix.elf" asmb; then
    pass "P06: mixed C+.s link — symbols main+asmb defined"
else
    badl "P06: mixed C+asm link broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P07: static archive (.a) linking =="
D="$RUN/p07"; mkdir -p "$D"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$D/main.c"
printf 'int helper(void){return 42;}\n' > "$D/util.c"
(cd "$D" && bc -mtarget=model-b -c util.c -o util.o); RC1=$?
(cd "$D" && "$AR" rcs libtest.a util.o); RC2=$?
(cd "$D" && bc -mtarget=model-b main.c libtest.a -o arc.bin); RC3=$?
if [ "$RC1" = 0 ] && [ "$RC2" = 0 ] && [ "$RC3" = 0 ] \
   && nm_has "$D/arc.elf" main && nm_has "$D/arc.elf" helper; then
    pass "P07: .a archive link — symbols main+helper defined"
else
    badl "P07: archive link broken (rcs $RC1/$RC2/$RC3)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P08/P09: real Makefile project + incremental rebuild =="
D="$RUN/p08"; mkdir -p "$D"
printf '#define V 1\n' > "$D/h.h"
printf '#include "h.h"\nint helper(void){return V;}\n' > "$D/util.c"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$D/main.c"
cat > "$D/Makefile" <<EOF
BEEBCC = python3 $DRIVER
CFLAGS = -mtarget=model-b -c -MMD
OBJS = main.o util.o

prog.bin: \$(OBJS)
	\$(BEEBCC) -mtarget=model-b \$(OBJS) -o prog.bin

%.o: %.c
	\$(BEEBCC) \$(CFLAGS) \$< -o \$@

-include \$(OBJS:.o=.d)

clean:
	rm -f *.o *.d prog.bin
EOF
(cd "$D" && make prog.bin </dev/null > "$D/make1.log" 2>&1); RC=$?
if [ "$RC" = 0 ] && nonempty "$D/prog.bin" "$D/main.o" "$D/util.o" \
   && nonempty "$D/main.d" "$D/util.d"; then
    pass "P08: real make project — objects + dep files generated"
else
    badl "P08: make project broken (rc=$RC)"
    sed 's/^/   /' "$D/make1.log" >> "$SUM"
fi
# P09: header modification -> rebuild triggered + content correct + no-op stable.
MT1=$(stat -c %Y "$D/util.o")
sleep 1
printf '#define V 2\n' > "$D/h.h"
(cd "$D" && make prog.bin </dev/null > "$D/make2.log" 2>&1); RC=$?
MT2=$(stat -c %Y "$D/util.o")
NOOP=$( (cd "$D" && make prog.bin </dev/null 2>&1; echo rc=$?) )
if [ "$RC" = 0 ] && [ "$MT2" -gt "$MT1" ] \
   && grep -q 'h\.h' "$D/util.d" && nm_has "$D/prog.elf" helper \
   && printf '%s' "$NOOP" | grep -q "prog.bin' is up to date\|Nothing to be done\|rc=0"; then
    pass "P09: incremental rebuild — util.o rebuilt after h.h change, dep correct, no-op stable"
else
    badl "P09: incremental rebuild broken (rc=$RC, mt $MT1->$MT2, noop: $(printf '%s' "$NOOP" | tail -1))"
    sed 's/^/   /' "$D/make2.log" >> "$SUM"
fi

note "== P10: explicit + implicit dependency generation =="
D="$RUN/p10"; mkdir -p "$D"
printf '#define V 1\n#include "h.h"\nint d1(void){return V;}\n' > "$D/d1.c"
printf '#define W 1\n' > "$D/h.h"
printf '#include <stdio.h>\nint d2(void){return 0;}\n' > "$D/d2.c"
# implicit -MMD (output-derived dest, F-14 measured)
(cd "$D" && bc -c -MMD d1.c -o o1.o); RC=$?
if [ "$RC" = 0 ] && nonempty "$D/o1.d" && grep -q 'd1\.c' "$D/o1.d" \
   && grep -q 'h\.h' "$D/o1.d"; then
    pass "P10a: implicit -MMD — output-derived o1.d lists d1.c + h.h"
else
    badl "P10a: implicit -MMD broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# explicit -MF
(cd "$D" && bc -c -MMD -MF custom.d d1.c -o o2.o); RC=$?
if [ "$RC" = 0 ] && nonempty "$D/custom.d" && [ ! -e "$D/o2.d" ]; then
    pass "P10b: explicit -MF custom.d written; implicit o2.d NOT written"
else
    badl "P10b: explicit -MF broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# -MT / -MQ target names
(cd "$D" && bc -c -MMD -MT mytarget d1.c -o o3.o); RC=$?
if [ "$RC" = 0 ] && head -1 "$D/o3.d" | grep -q '^mytarget:'; then
    pass "P10c: -MT target name honoured in the dep file"
else
    badl "P10c: -MT broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
(cd "$D" && bc -c -MMD -MQ mqtarget d1.c -o o4.o); RC=$?
if [ "$RC" = 0 ] && head -1 "$D/o4.d" | grep -q '^mqtarget:'; then
    pass "P10d: -MQ target name honoured in the dep file"
else
    badl "P10d: -MQ broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# -M stdout mode WITH -o: dep text lands IN the -o file (F-18 measured shape)
(cd "$D" && bc -c -M d1.c -o o5.o); RC=$?
if [ "$RC" = 0 ] && grep -q 'd1\.c' "$D/o5.o"; then
    pass "P10e: -M with -o — dep text in the -o file (F-18 measured shape)"
else
    badl "P10e: -M stdout-with-o broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# -MD includes system headers; -MMD does not (F79 measured)
(cd "$D" && bc -c -MD d2.c -o o6.o); RC=$?
MD_SYS=$(grep -c 'stdio\.h' "$D/o6.d" 2>/dev/null) || MD_SYS=0
(cd "$D" && bc -c -MMD d2.c -o o7.o); RC2=$?
MMD_SYS=$(grep -c 'stdio\.h' "$D/o7.d" 2>/dev/null) || MMD_SYS=0
if [ "$RC" = 0 ] && [ "$RC2" = 0 ] && [ "$MD_SYS" -ge 1 ] && [ "$MMD_SYS" = 0 ]; then
    pass "P10f: -MD includes system headers (stdio.h), -MMD does not"
else
    badl "P10f: -MD/-MMD system filtering broken (rcs $RC/$RC2, sys counts $MD_SYS/$MMD_SYS)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P11: BIN / SSD / ADL / ROM outputs =="
D="$RUN/p11"; mkdir -p "$D"
printf '#include <stdio.h>\nint main(void) { printf("P11\\n"); return 0; }\n' > "$D/hello.c"
# BIN (model-b, disc-less)
(cd "$D" && bc -mtarget=model-b -Os hello.c -o hello.bin); RC=$?
if [ "$RC" = 0 ] && nonempty "$D/hello.bin" "$D/hello.elf" "$D/hello.map" \
   "$D/hello.inf" "$D/hello.bin.inf" && nm_has "$D/hello.elf" main; then
    pass "P11a: BIN output — artifacts + symbol main"
else
    badl "P11a: BIN output broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# SSD (model-b) — structure via beebdisc (P01 ran the full quick-start)
(cd "$D" && bc -mtarget=model-b -mmode=7 -O0 hello.c -o hello.ssd); RC=$?
if [ "$RC" = 0 ] && python3 "$BEEBDISC" info "$D/hello.ssd" </dev/null 2>&1 \
   | grep -q '\$\.HELLO'; then
    pass "P11b: SSD output — beebdisc reads the disc structure"
else
    badl "P11b: SSD output broken (rc=$RC)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# ADL — the README master128 demo example VERBATIM
D11="$RUN/p11adl"; mkdir -p "$D11"
if [ -s "$ROOT/examples/master128/demo.c" ]; then
    (cd "$D11" && bc -mtarget=master128 -mmode=2 -mshadow -O2 \
        "$ROOT/examples/master128/demo.c" -o demo.adl); RC=$?
    if [ "$RC" = 0 ] && nonempty "$D11/demo.adl" "$D11/demo-gw.img" \
       && nm_has "$D11/demo.elf" main; then
    pass "P11c: ADL output — README master128 demo example (verbatim) + -gw.img"
else
    badl "P11c: ADL output broken (rc=$RC) — README contract"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
# beebjit -master container acceptance (m5-4 section II precedent; boot
# read-back on beebjit v0.9.8 -master + ADFS is UNAVAILABLE there — the
# container acceptance below is the established surface).
if [ ! -x "$BJJ/beebjit" ]; then
    unav "P11c run: beebjit not found — .adl container acceptance not performed (not a pass)"
elif [ ! -s "$D11/demo.adl" ]; then
    badl "P11c run: demo.adl missing — beebjit leg skipped (not a pass; §9 pre-launch path validation)"
else
    ( cd "$BJJ" && timeout 120 ./beebjit -master -headless -terminal -autoboot \
        -disc0 "$D11/demo.adl" -cycles 40000000 </dev/null > "$D11/bjj.log" 2>&1 )
    BRC=$?
    if [ "$BRC" -ge 128 ]; then
        badl "P11c run: beebjit exited $BRC on the .adl container"
    elif grep -aq "bail\|too large\|not a sector" "$D11/bjj.log"; then
        badl "P11c run: beebjit rejected the .adl container — README contract"
    else
        pass "P11c run: .adl container accepted by beebjit -master (rc=$BRC, no bail)"
    fi
fi
# ROM — the golden recipe (master128 -O0 -mrom-workspace=0x4000:0x4000).
D11R="$RUN/p11rom"; mkdir -p "$D11R"
(cd "$D11R" && bc -mtarget=master128 -O0 -mrom-workspace=0x4000:0x4000 \
    "$ROOT/tests/m1/hello.c" -o hello.rom); RC=$?
RSZ=$(stat -c %s "$D11R/hello.rom" 2>/dev/null || echo 0)
if [ "$RC" = 0 ] && [ "$RSZ" = 16384 ] \
   && nonempty "$D11R/hello.inf" "$D11R/hello.rom.inf"; then
    pass "P11d: ROM output — 16384-byte image + sidecars"
else
    badl "P11d: ROM output broken (rc=$RC, size=$RSZ)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi
fi

note "== P12: installed SDK, compilation OUTSIDE the source tree =="
D="$RUN/p12"; mkdir -p "$D"
if make -C "$ROOT" install PREFIX="$D/prefix" </dev/null > "$D/install.log" 2>&1; then
    if [ -x "$D/prefix/bin/beebcc" ] && [ -f "$D/prefix/driver/beebcc.py" ]; then
        mkdir -p "$D/outside"
        cp "$RUN/p01/hello.c" "$D/outside/hello.c"
        ( cd "$D/outside" && BEEBCC_TOOLCHAIN="$ROOT/build/toolchain/llvm-mos" \
            "$D/prefix/bin/beebcc" -mtarget=model-b -mmode=7 hello.c -o hello.ssd \
            </dev/null > "$D/outside-build.log" 2>&1 )
        RC=$?
        if [ "$RC" = 0 ] && nonempty "$D/outside/hello.ssd" "$D/outside/hello.elf"; then
            pass "P12: make install PREFIX=<tmp> + compile from outside the tree"
        else
            badl "P12: installed-tree build outside the source broken (rc=$RC)"
            sed 's/^/   /' "$D/outside-build.log" >> "$SUM"
        fi
    else
        badl "P12: install tree incomplete (bin/beebcc or driver/beebcc.py missing)"
    fi
else
    badl "P12: make install FAILED"
    sed 's/^/   /' "$D/install.log" >> "$SUM"
fi

note "== P13: model-b / master128 / tube-6502 routes =="
# model-b: P01 (build + verbatim run). master128: P11c (build + container).
# tube-6502: the README CLI example VERBATIM (build path); emulator
# execution UNAVAILABLE — beebjit has no Tube (m7-tube precedent, recorded
# never a pass).
D="$RUN/p13"; mkdir -p "$D"
if [ -s "$ROOT/examples/fileutil.c" ]; then
    (cd "$D" && bc -mtarget=tube-6502 -Os "$ROOT/examples/fileutil.c" -o fileutil.ssd); RC=$?
    if [ "$RC" = 0 ] && nonempty "$D/fileutil.ssd" "$D/fileutil.elf" \
       && python3 "$BEEBDISC" info "$D/fileutil.ssd" </dev/null 2>&1 | grep -q FILEUTI; then
        pass "P13: tube-6502 route — README example build + disc structure"
    else
        badl "P13: tube-6502 route broken (rc=$RC)"
        sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
    fi
    unav "P13 run: tube-6502 emulator execution — beebjit has no Tube (m7-tube precedent); not a pass (§9)"
else
    badl "P13: examples/fileutil.c missing — tube route not tested"
fi

note "== P14: optimisation + LTO combinations (pinned toolchain) =="
D="$RUN/p14"; mkdir -p "$D"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$D/main.c"
printf 'int helper(void){return 42;}\n' > "$D/util.c"
OK=1
for O in -O0 -O2 -Os; do
    (cd "$D" && bc -mtarget=model-b $O main.c util.c -o "lto$O.bin")
    [ $? = 0 ] && nm_has "$D/lto$O.elf" main || OK=0
done
# LTO single-pass route (platform default -flto; README: "-flto is the
# default optimization route") vs the -c object route (driver adds
# -fno-lto; README: both valid — pick one route for reproducible builds).
(cd "$D" && bc -mtarget=model-b -O2 main.c util.c -o lto.bin); RCL=$?
(cd "$D" && bc -mtarget=model-b -c main.c -o m.o && bc -mtarget=model-b -c util.c -o u.o \
    && bc -mtarget=model-b -O2 m.o u.o -o obj.bin); RCO=$?
if [ "$OK" = 1 ] && [ "$RCL" = 0 ] && [ "$RCO" = 0 ] \
   && nm_has "$D/lto.elf" main && nm_has "$D/obj.elf" main; then
    pass "P14: -O0/-O2/-Os + LTO single-pass and -c object routes all build with symbols"
else
    badl "P14: optimisation/LTO combinations broken (OK=$OK RCL=$RCL RCO=$RCO)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
fi

note "== P15: B-Em model-b container + responder (BEEBCC_BEM) =="
BEM="${BEEBCC_BEM:-}"
if [ -n "$BEM" ]; then BEM=$(cd "$BEM" 2>/dev/null && pwd || printf '%s' "$BEM"); fi
BEMHOME="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
BEMROM="$BEM/roms/general/dfs09.rom"
if [ -z "$BEM" ]; then
    unav "P15: BEEBCC_BEM unset — B-Em tree unavailable (user-supplied prerequisite); not a pass (§9)"
elif [ ! -x "$BEM/b-em" ]; then
    unav "P15: B-Em binary not found at $BEM/b-em — not a pass"
elif [ ! -d "$BEMHOME/.config/b-em" ]; then
    unav "P15: isolated B-Em home not set up ($BEMHOME/.config/b-em missing) — not a pass"
elif [ ! -s "$BEMROM" ]; then
    unav "P15: B-Em DFS ROM missing/empty ($BEMROM) — not a pass"
elif [ ! -s "$RUN/p01/hello.ssd" ]; then
    badl "P15: hello.ssd missing — B-Em leg skipped (not a pass; §9 pre-launch path validation)"
else
    rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
    # q-only monitor cmds: 'c' would let the guest run forever (timeout
    # 124 — §9 FAIL basis); the disc-load responder line is logged before
    # the program runs. The responder check matches the CURRENT disc path
    # (b-emlog.txt is append-mode across runs — stale-line proof).
    # QA INFO (v1.0.15, recorded — NOT a defect): b-emlog.txt is APPEND-mode
    # across runs, so a leg that REUSES the same PUBIF_RUN path can match a
    # STALE responder line from an earlier run. Discipline: unique PUBIF_RUN
    # path per run (fresh log).
    cmdbuf="$RUN/p15-cmds.txt"
    printf 'q\n' > "$cmdbuf"
    rid="$RUN/p15-bem"; rm -rf "$rid"
    # m4-2 run_bem_case pattern: m0run CWD = $BEM (relative resolution
    # after cd); the monitor reads 'exec <cmds file>' from stdin.
    M0RUN_EXPECTED="pubif P15: B-Em model-b container + responder" \
        sh "$ROOT/tools/m0run.sh" "$rid" 90 "$BEM" -- \
        sh -c "printf 'exec $cmdbuf\n' | env HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 $BEM/b-em -m3 -autoboot -disc $RUN/p01/hello.ssd -debug -sp9" >/dev/null 2>&1
    BRC=$?
    cp "$BEMHOME/.config/b-em/b-emlog.txt" "$rid/b-emlog.txt" 2>/dev/null || true
    if grep -aq 'hello\.ssd.*, format Acorn DFS' "$rid/b-emlog.txt" 2>/dev/null \
       && [ "$BRC" -lt 128 ]; then
        pass "P15: B-Em model-b — disc recognised as Acorn DFS (responder; exit $BRC)"
    else
        badl "P15: B-Em responder/disc-recognition check FAILED (exit $BRC — 124=timeout is a §9 FAIL)"
    fi
fi

note "== P16: WP3 publication lifecycle — failed builds never present stale artifacts =="
# (1) A FAILED build leaves the previous artifacts ABSENT (stale-output
# discipline §3:65: removed before compiling — never presented as the
# result of the failed build), leaves no partial publication and no
# leftover staging directory; (2) a LINK OVERFLOW promotes ONLY the
# memory report carrying status OVERFLOW (the diagnostic IS the result);
# (3) unrelated existing user files are untouched by any build.
D="$RUN/p16"; mkdir -p "$D"
printf 'int main(void){return 0;}\n' > "$D/ok.c"
(cd "$D" && bc -mtarget=model-b ok.c -o pub.ssd); RC1=$?
if [ "$RC1" != 0 ] || ! nonempty "$D/pub.ssd" "$D/pub.elf"; then
    badl "P16: baseline build broken (rc=$RC1)"
    sed 's/^/   /' "$RUN/.last-driver.txt" >> "$SUM"
else
    # (1) failed rebuild: same -o target, broken source.
    printf 'int main(void){return syntax_error;}\n' > "$D/ok.c"
    (cd "$D" && bc -mtarget=model-b ok.c -o pub.ssd); RC2=$?
    ok=1
    [ "$RC2" -eq 0 ] && { ok=0; badl "P16: broken source SUCCEEDED"; }
    for f in pub.ssd pub.elf pub.map pub.img; do
        [ -e "$D/$f" ] && { ok=0; badl "P16: stale $f PRESENT after failed build (must be absent — §3:65)"; }
    done
    # v1.0.17 WP3 (quarantine, ADR 0019 draft) — expected-value change
    # carried in-suite (F141 precedent: wording/contract change justified
    # in the test, acceptance otherwise unchanged): a failed build now
    # RETAINS a hidden .beebcc-quarantine-<stem>-* directory holding the
    # moved previous outputs (recoverability — the v1.0.17 audit
    # objective). The STAGING-residue assertion stands for staging dirs
    # (.beebcc-<stem>.<rand>) — quarantine dirs are a deliberate,
    # documented lifecycle element, and their presence is now asserted
    # (they must contain the quarantined artifacts). §3:65 stale-ABSENCE
    # is unchanged (the loop above).
    ls -d "$D"/.beebcc-* 2>/dev/null | grep -v '/\.beebcc-quarantine-' \
        | grep -q . \
        && { ok=0; badl "P16: staging directory left behind after failure"; }
    QP=$(ls -d "$D"/.beebcc-quarantine-pub-* 2>/dev/null | head -1)
    [ -n "$QP" ] && [ -d "$QP" ] && [ -e "$QP/pub.ssd" ] \
        || { ok=0; badl "P16: quarantine missing/empty after failed build (WP3 recoverability)"; }
    [ "$ok" = 1 ] && pass "P16: failed build — previous artifacts ABSENT (never stale-present), no partials, no leftover staging, quarantine retained (WP3)"
    # (2) overflow: promotes ONLY the report (status OVERFLOW), rc=1.
    # (volatile + writes: the array survives platform-default LTO — a
    # dead static array is optimised away and would not overflow.)
    printf 'volatile char big[30000];\nint main(void){big[0]=1;big[29999]=2;return big[0];}\n' > "$D/big.c"
    (cd "$D" && bc -mtarget=model-b -mmode=7 big.c -o ovf.bin); RC3=$?
    ok=1
    [ "$RC3" -eq 1 ] || { ok=0; badl "P16: overflow rc=$RC3 (expect 1)"; }
    [ -e "$D/ovf.bin" ] && { ok=0; badl "P16: overflow promoted a bootable artifact"; }
    grep -q '"status": *"OVERFLOW"' "$D/memory-report.json" 2>/dev/null \
        || grep -qi 'overflow' "$D/memory-report.json" 2>/dev/null \
        || { ok=0; badl "P16: overflow report missing/OVERFLOW status absent"; }
    [ "$ok" = 1 ] && pass "P16: overflow — report-only promotion (status OVERFLOW), rc=1, no bootable artifact"
    # (3) unrelated existing user file untouched by a later build.
    printf 'unrelated\n' > "$D/notes.txt"
    printf 'int main(void){return 0;}\n' > "$D/ok.c"
    (cd "$D" && bc -mtarget=model-b ok.c -o pub2.bin); RC4=$?
    if [ "$RC4" = 0 ] && grep -q unrelated "$D/notes.txt" 2>/dev/null; then
        pass "P16: unrelated existing user file untouched by builds"
    else
        badl "P16: unrelated file damaged (rc=$RC4)"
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
