#!/bin/sh
# BeebCC M5-4 ADFS leg runner — builder unit tests + beebjit container
# acceptance + B-Em native .adl read-back.
#
# Suite invariants (tests/m2 precedent): guest runs stdin </dev/null;
# rc >= 128 = FAIL; exit 0 (all pass) / 1 (failure) / 3 (unavailable);
# fresh evidence per run; AUD append; exact-PID kills via tools/m0run.sh;
# DISPLAY=:1 for B-Em (GUI-resident: timeout kill rc=124 is the expected
# exit for that leg — verdict comes from b-emlog.txt evidence).
#
# Legs:
#  I   builder: golden sha256 + determinism + S/M/L matrix + read-back +
#      physical conformance (ARM table, skew 9/7) + negative fixtures.
#  II  beebjit -master: .adl container acceptance (no bail, rc 0).
#      Boot read-back on beebjit v0.9.8 Master+ADFS = UNAVAILABLE
#      (emulator-side: real MasterWelcome.adl equally silent under the
#      same invocation; Model B DFS control passes — evidence in report).
#  III B-Em -m10 (BBC Master 128): native .adl load (sdf-geo.c:421 →
#      ADFS-L geometry) + resident run, log evidence.
set -u
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FIX="$ROOT/tests/m5/adfs"
OUT="${M54_OUT:-$ROOT/build/m5-4}"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT";; esac
EV="${M54_EV:-$ROOT/artifacts/m5-4}"
BJJ="$ROOT/build/upstream/beebjit"
BEM="${BEEBCC_BEM:-}"
# Absolute-path normalization (2026-12-20 suite fix): runners pass $BEM as the
# m0run CWD tree AND reference $BEM/b-em inside the command string — a relative
# BEEBCC_BEM becomes unresolvable after cd (exit 127 = §9 FAIL).
if [ -n "$BEM" ]; then BEM=$(cd "$BEM" 2>/dev/null && pwd || printf '%s' "$BEM"); fi
BEMSRC="${BEEBCC_BEM_HOME:-/tmp/opencode/bem-home}"
BEMHOME="${BEEBCC_BEM_HOME_M54:-/tmp/opencode/bem-home-m54}"
if [ -n "$BEMHOME" ] && [ -d "$BEMHOME" ]; then BEMHOME=$(cd "$BEMHOME" && pwd); fi
MKADFS="$ROOT/tools/mkadfs.py"
FIXTURE="$FIX/fixture-hello.txt"
GOLDEN="$FIX/golden-sha256.txt"
CYCLES=100000000
mkdir -p "$OUT" "$EV"
SUM="$EV/m5-4-summary.txt"
AUD="$EV/m5-4-audit.txt"
: > "$SUM"
fail=0
unavail=0
note() { echo "$@" | tee -a "$SUM"; }
rcguard() { # rcguard <rc> <what>: rc>=128 = FAIL (suite invariant)
    if [ "$1" -ge 128 ]; then
        note "FAIL: $2 exited $1 (>=128)"
        fail=1
        return 1
    fi
    return 0
}
verdict() {
    note "M5-4 VERDICT: $1"
    echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) $1" >> "$AUD"
    if [ "$fail" -ne 0 ]; then exit 1; fi
    if [ "$unavail" -ne 0 ]; then exit 3; fi
    exit 0
}

note "# M5-4 ADFS leg — $(date -u +%Y-%m-%dT%H:%M:%SZ) — rev $(git -C "$ROOT" rev-parse --short HEAD)"

# ---------------- Section I: builder unit tests ----------------
note "SECTION I: builder unit tests"
GOLD_ADL=$(awk '$2=="t1.adl"{print $1}' "$GOLDEN")
GOLD_K9=$(awk '$2=="phys-t0s0-k9.bin"{print $1}' "$GOLDEN")
GOLD_K7=$(awk '$2=="phys-t0s0-k7.bin"{print $1}' "$GOLDEN")
SPEC="HELLO:0x1900:0x1900:$FIXTURE"
# Boot chain (owner directive 2026-12-17): EXPLICIT ADFS selection — do
# not rely on the emulator default (observed DFS -> disc error). *FX2,1
# *FX3,5 = RS423 capture route required for MOS 3.20 terminal capture on
# beebjit -master (M5-1 E1 precedent: main.c patches only "OS 1.2" ROMs).
BOOT=$(printf '*FX2,1\r*FX3,5\r*ADFS\r*CAT')
note "   filing-system state: boot chain issues *ADFS explicitly (owner directive; FS recorded in evidence)"
python3 "$MKADFS" build -o "$OUT/t1.adl" -f L -t "BEEBCC M54" --boot "$BOOT" "$SPEC" > "$OUT/build1.log" 2>&1
rcguard $? "build L" || note "   (build log: $(tail -1 "$OUT/build1.log"))"
SHA1=$(sha256sum "$OUT/t1.adl" | awk '{print $1}')
if [ "$SHA1" = "$GOLD_ADL" ]; then
    note "   I1 golden L sha256 OK ($SHA1)"
else
    note "FAIL I1: golden mismatch: $SHA1 != $GOLD_ADL"; fail=1
fi
python3 "$MKADFS" build -o "$OUT/t2.adl" -f L -t "BEEBCC M54" --boot "$BOOT" "$SPEC" >/dev/null 2>&1
rcguard $? "rebuild"
SHA2=$(sha256sum "$OUT/t2.adl" | awk '{print $1}')
if [ "$SHA1" = "$SHA2" ]; then
    note "   I1b determinism OK (two builds identical)"
else
    note "FAIL I1b: nondeterministic build"; fail=1
fi
python3 "$MKADFS" read "$OUT/t1.adl" -f L > "$OUT/read1.log" 2>&1
rcguard $? "read L"
if grep -q "READ VERDICT: OK" "$OUT/read1.log"; then
    note "   I2 structural read-back OK"
else
    note "FAIL I2: $(tail -2 "$OUT/read1.log" | tr '\n' ' ')"; fail=1
fi
for f in S M; do
    python3 "$MKADFS" build -o "$OUT/t-$f.adl" -f "$f" -t T "$SPEC" >/dev/null 2>&1
    rcguard $? "build $f"
    python3 "$MKADFS" read "$OUT/t-$f.adl" -f "$f" > "$OUT/read-$f.log" 2>&1
    rcguard $? "read $f"
    grep -q "READ VERDICT: OK" "$OUT/read-$f.log" || { note "FAIL I3: $f read"; fail=1; }
done
SIZE_S=$(stat -c %s "$OUT/t-S.adl"); SIZE_M=$(stat -c %s "$OUT/t-M.adl")
if [ "$SIZE_S" = "163840" ] && [ "$SIZE_M" = "327680" ] && [ "$(stat -c %s "$OUT/t1.adl")" = "655360" ]; then
    note "   I3 format matrix OK (S=163840 M=327680 L=655360)"
else
    note "FAIL I3: sizes S=$SIZE_S M=$SIZE_M L=$(stat -c %s "$OUT/t1.adl")"; fail=1
fi
python3 "$MKADFS" phys "$OUT/t1.adl" --track 0 --side 0 --skew 9 > "$OUT/phys-k9.bin" 2>/dev/null
rcguard $? "phys k9"
python3 "$MKADFS" phys "$OUT/t1.adl" --track 0 --side 0 --skew 7 > "$OUT/phys-k7.bin" 2>/dev/null
rcguard $? "phys k7"
if [ "$(sha256sum "$OUT/phys-k9.bin" | awk '{print $1}')" = "$GOLD_K9" ]; then
    note "   I4a physical golden skew9 OK"
else
    note "FAIL I4a: phys skew9 sha mismatch"; fail=1
fi
if [ "$(sha256sum "$OUT/phys-k7.bin" | awk '{print $1}')" = "$GOLD_K7" ]; then
    note "   I4b physical golden skew7 OK"
else
    note "FAIL I4b: phys skew7 sha mismatch"; fail=1
fi
python3 "$FIX/phys_check.py" "$OUT/phys-k9.bin" 9 0 0 "$OUT/t1.adl" > "$OUT/phys9.log" 2>&1
rcguard $? "phys_check k9"
python3 "$FIX/phys_check.py" "$OUT/phys-k7.bin" 7 0 0 "$OUT/t1.adl" > "$OUT/phys7.log" 2>&1
rcguard $? "phys_check k7"
grep -q "PHYS VERDICT: OK" "$OUT/phys9.log" && grep -q "PHYS VERDICT: OK" "$OUT/phys7.log" \
    && note "   I4c ARM-table conformance + data fidelity OK (skew 9 and 7)" \
    || { note "FAIL I4c: $(tail -1 "$OUT/phys9.log") $(tail -1 "$OUT/phys7.log")"; fail=1; }
# Negative fixtures — deliberate failures must FAIL (preserve failing cases).
python3 "$MKADFS" build -o "$OUT/neg-name.adl" --boot "$BOOT" TOOLONGNAME:0:-:tests/m5/adfs/fixture-hello.txt >/dev/null 2>&1
[ $? -ne 0 ] && note "   I5a negative: >10-char name rejected" || { note "FAIL I5a: long name accepted"; fail=1; }
python3 "$MKADFS" build -o "$OUT/neg-full.adl" -f S $(for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48; do printf 'F%s:0:-:%s ' "$i" "$FIXTURE"; done) >/dev/null 2>&1
[ $? -ne 0 ] && note "   I5b negative: disc-full rejected" || { note "FAIL I5b: overflow accepted"; fail=1; }

# ---------------- Section II: beebjit container acceptance ----------------
note "SECTION II: beebjit -master .adl container acceptance"
if [ ! -x "$BJJ/beebjit" ]; then
    note "UNAVAILABLE V-bjj: beebjit not found at $BJJ/beebjit — leg not performed (not passes)"
    unavail=1
elif [ ! -s "$OUT/t1.adl" ]; then
    note "FAIL II: t1.adl missing/empty — beebjit leg skipped (not a pass; §9 pre-launch path validation)"
    fail=1
else
    ( cd "$BJJ" && timeout 120 ./beebjit -master -headless -terminal -autoboot \
        -disc0 "$OUT/t1.adl" -cycles "$CYCLES" </dev/null > "$OUT/bjj.log" 2>&1 )
    BJJ_RC=$?
    if [ "$BJJ_RC" -ge 128 ]; then
        note "FAIL II: beebjit exited $BJJ_RC"; fail=1
    elif grep -aq "bail\|too large\|not a sector" "$OUT/bjj.log"; then
        note "FAIL II: beebjit rejected the .adl container"; fail=1
    else
        note "   II1 .adl container accepted by beebjit -master (rc=$BJJ_RC, no bail; FS state: boot chain issues *ADFS explicitly)"
        note "   II2 boot read-back UNAVAILABLE on beebjit v0.9.8 -master + ADFS (evidence chain:"
        note "       !Boot non-execution proven via -mutable write-back (*DELETE fixture: disc"
        note "       UNCHANGED after 40M cycles); real MasterWelcome.adl equally silent; Model B"
        note "       DFS control + M5-1 E1 (-master + DFS disc + *FX boot chain) PASS same"
        note "       invocation — emulator-side Master+ADFS boot gap, NOT a builder defect;"
        note "       cross-ref /tmp/opencode/beebcc-check/m5-1-report-text-only-*.txt."
        note "       Owner directive honored: *ADFS issued explicitly in the boot chain."
        unavail=1
    fi
fi

# ---------------- Section III: B-Em native .adl leg ----------------
note "SECTION III: B-Em -m10 (BBC Master 128) native .adl read-back"
if [ ! -x "$BEM/b-em" ]; then
    note "UNAVAILABLE V-bem: B-Em binary not found at $BEM/b-em — leg not performed (not passes)"
    unavail=1
elif [ ! -f "$BEMSRC/.config/b-em/b-em.cfg" ]; then
    note "UNAVAILABLE V-bem: B-Em home cfg not provisioned ($BEMSRC/.config/b-em/b-em.cfg missing) — leg not performed (not passes)"
    unavail=1
elif [ ! -s "$OUT/t1.adl" ]; then
    note "FAIL III: t1.adl missing/empty — B-Em leg skipped (not a pass; §9 pre-launch path validation)"
    fail=1
else
    mkdir -p "$BEMHOME/.config/b-em"
    sed 's/^model=3$/model=10/' "$BEMSRC/.config/b-em/b-em.cfg" > "$BEMHOME/.config/b-em/b-em.cfg"
    rm -f "$BEMHOME/.config/b-em/cmos"*.bin 2>/dev/null || true
    RID="$EV/bem-t1-$$"
    mkdir -p "$RID"
    sh "$ROOT/tools/m0run.sh" "$RID" 90 "$BEM" -- sh -c \
        "HOME=$BEMHOME XDG_CONFIG_HOME=$BEMHOME/.config DISPLAY=:1 ./b-em -m10 -autoboot -disc $OUT/t1.adl" \
        > "$RID/m0run-outer.log" 2>&1   # 2026-12-20 audit E5: was
        # "$RID/stdout.txt" — the SAME file m0run writes the guest capture
        # into (double-redirect collision).
    BEM_RC=$?
    cp "$BEMHOME/.config/b-em/b-emlog.txt" "$RID/b-emlog.txt" 2>/dev/null || true
    LOG="$RID/b-emlog.txt"
    if [ "$BEM_RC" -ge 128 ] && [ "$BEM_RC" -ne 124 ]; then
        note "FAIL III: B-Em exited $BEM_RC"; fail=1
    elif grep -aq "format ADFS-L" "$LOG" 2>/dev/null && grep -aq "model #10" "$LOG"; then
        note "   III1 B-Em loaded builder .adl natively: $(grep -a -m1 'format ADFS-L' "$LOG" | sed 's/.*Loaded/Loaded/')"
        note "   III2 Master 128 (model #10) resident run, timeout kill rc=$BEM_RC (124 = expected for GUI-resident B-Em; verdict from log evidence); FS state: romsetup=master loads slots 9-15 from mos320.rom (ADFS = slot 13, string-verified 'Advanced DFS 1.50'); boot chain issues *ADFS explicitly (owner directive)"
        note "   III3 boot screen content not capturable headless — M5-5 demo leg owns screen evidence (limitation recorded)"
    else
        note "FAIL III: no ADFS-L load evidence in $LOG (rc=$BEM_RC)"; fail=1
    fi
fi

if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    verdict "PASS"
elif [ "$fail" -eq 0 ]; then
    verdict "PARTIAL (pass with recorded unavailability)"
else
    verdict "FAIL"
fi
