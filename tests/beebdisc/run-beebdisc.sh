#!/bin/sh
# tests/beebdisc/run-beebdisc.sh — beebdisc Phase 1 leg runner (decision
# 0008, owner directive 2026-12-18): standalone DFS/ADFS disc package/
# management tool (tools/beebdisc.py) driving tools/mkssd.py + mkadfs.py.
#
# Conventions: tests/m5/run-m5-4b.sh (set -u, note(), PASS/FAIL, fresh run
# dir, stdin isolation). §9: a timeout/crash/missing output fails the run;
# nothing is masked. Emulator boot execution is OUT OF SCOPE for this leg
# (builder-level leg — the m1-build precedent: "discs built + dual-verified"
# = builder read-back + independent catalogue reader, no emulator); boot
# OPTION + catalogue structure are verified structurally below.
#
# Legs:
#   A. blank sizes per kind/geometry: SSD 40 (102,400) + 80 (204,800),
#      DSD 40 (204,800) + 80 (409,600), ADFS S/M/L (163,840/327,680/
#      655,360) + builder read-back each
#   B. DFS package: multi-file + binary asset + !BOOT; info round-trip
#      (load/exec/length/sector per file); boot option 3; incremental
#      re-package preserves entries
#   C. ADFS package (L + S): info round-trip; bootopt 3; mkadfs read
#   D. 80-track geometry: 508-sector file REJECTED on 40-track (disc full),
#      ACCEPTED on 80-track; info sector count
#   E. .inf validation: 32-bit top-16 rejection (clear error), legacy
#      4-digit accept (zero-extend), missing-inf default (load/exec 0)
#   F. title + opt4 round-trip (DFS + ADFS; ADFS sector-1 checksum
#      recomputed — mkadfs read still OK)
#   G. DSD: side 1 preserved byte-identically across package; both sides
#      read back OK; dsd80 blank size
#   H. list: tokenised BASIC listing (hand-crafted token stream) +
#      negative on a non-BASIC file
#
# Usage: sh tests/beebdisc/run-beebdisc.sh   (override: BEEBDISC_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
BD="$ROOT/tools/beebdisc.py"
MKSSD="$ROOT/tools/mkssd.py"
MKADFS="$ROOT/tools/mkadfs.py"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${BEEBDISC_RUN:-/tmp/opencode/beebdisc-check/beebdisc-dev-$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }

bd() { python3 "$BD" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }

# extract one side from a DSD image: <dsd> <side> <out>
dsdside() {
    python3 - "$1" "$2" "$3" <<'EOF'
import sys
tb = 2560
dsd = open(sys.argv[1], "rb").read()
s = int(sys.argv[2])
tracks = len(dsd) // 2 // tb
out = bytearray()
for t in range(tracks):
    off = (2 * t + s) * tb
    out += dsd[off:off + tb]
open(sys.argv[3], "wb").write(out)
EOF
}

{
    echo "# beebdisc leg summary — $(date -u +%FT%TZ)"
    echo "# Tool: tools/beebdisc.py; builders: tools/mkssd.py + tools/mkadfs.py"
    echo "# Run dir: $RUN"
    echo "# Verdict lines: PASS / FAIL. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD 2>/dev/null || echo unknown) \
dirty=$(git -C "$ROOT" status --porcelain 2>/dev/null | wc -l)"

# ---- fixtures ----------------------------------------------------------------
SRC="$RUN/src"
mkdir -p "$SRC"
printf 'HELLO WORLD' > "$SRC/prog1"
printf '$.MAIN 00001900 00001900 Locked CRC=AB7A' > "$SRC/prog1.inf"
printf 'legacy' > "$SRC/legacy"
printf '$.LEG 1900 1900' > "$SRC/legacy.inf"          # legacy 4-digit
head -c 600 /dev/zero > "$SRC/ASSET"                  # binary, no .inf
printf '*BASIC\r*RUN MAIN\r' > "$SRC/!BOOT"           # 17 bytes
head -c 130000 /dev/zero > "$SRC/BIG"                 # 508 sectors
printf '\000\000\000\000\004\000\012\000\361\015\004\000\024\000\340\015' \
    > "$SRC/LISTME"                                   # 4-B HDR + 2 lines
cp "$SRC/prog1" "$SRC/bad"
printf '$.BAD 12340000 00000000' > "$SRC/bad.inf"     # top-16 violation

# ---- A. blank sizes ------------------------------------------------------------
note
note "== A. blank sizes per kind/geometry =="
mkdir -p "$RUN/a"
a_check() { # <label> <image> <expected-size> <read-cmd...>
    lab=$1; img=$2; exp=$3; shift 3
    sz=$(stat -c %s "$img" 2>/dev/null || echo 0)
    if [ "$sz" != "$exp" ]; then
        badl "A $lab: size $sz != $exp"; return
    fi
    if "$@" > "$RUN/a/.read.txt" 2>&1 && \
       grep -q "READ VERDICT: OK" "$RUN/a/.read.txt"; then
        pass "A $lab: $sz B + builder read-back OK"
    else
        badl "A $lab: read-back failed"; sed 's/^/   /' "$RUN/a/.read.txt" >> "$SUM"
    fi
}
bd blank -o "$RUN/a/t40.ssd" -t TEST || badl "A: ssd40 blank failed"
a_check "ssd40" "$RUN/a/t40.ssd" 102400 \
    python3 "$MKSSD" read "$RUN/a/t40.ssd" --tracks 40
bd blank -o "$RUN/a/t80.ssd" -t TEST --tracks 80 || badl "A: ssd80 blank failed"
a_check "ssd80" "$RUN/a/t80.ssd" 204800 \
    python3 "$MKSSD" read "$RUN/a/t80.ssd" --tracks 80
bd blank -o "$RUN/a/t.dsd" -t TEST || badl "A: dsd40 blank failed"
# DSD read-back: size + both sides via the extractor + mkssd read
[ "$(stat -c %s "$RUN/a/t.dsd" 2>/dev/null || echo 0)" = "204800" ] \
    || badl "A dsd40: size != 204800"
if dsdside "$RUN/a/t.dsd" 0 "$RUN/a/t.dsd.s0" && \
   dsdside "$RUN/a/t.dsd" 1 "$RUN/a/t.dsd.s1" && \
   python3 "$MKSSD" read "$RUN/a/t.dsd.s0" --tracks 40 > "$RUN/a/.r0" 2>&1 && \
   python3 "$MKSSD" read "$RUN/a/t.dsd.s1" --tracks 40 > "$RUN/a/.r1" 2>&1 && \
   grep -q "READ VERDICT: OK" "$RUN/a/.r0" && grep -q "READ VERDICT: OK" "$RUN/a/.r1"; then
    pass "A dsd40: 204,800 B + both sides read-back OK"
else
    badl "A dsd40: size/read-back failed"
fi
bd blank -o "$RUN/a/t80.dsd" -t TEST --tracks 80 || badl "A: dsd80 blank failed"
[ "$(stat -c %s "$RUN/a/t80.dsd" 2>/dev/null || echo 0)" = "409600" ] \
    && pass "A dsd80: 409,600 B" || badl "A dsd80: wrong size"
for f in S M L; do
    case $f in S) exp=163840 ;; M) exp=327680 ;; L) exp=655360 ;; esac
    bd blank -o "$RUN/a/t-$f.adl" -t TEST -f "$f" || { badl "A: adl$f blank failed"; continue; }
    a_check "adl$f" "$RUN/a/t-$f.adl" "$exp" \
        python3 "$MKADFS" read "$RUN/a/t-$f.adl" -f "$f"
done

# ---- B. DFS package + info round-trip ------------------------------------------
note
note "== B. DFS package (multi-file + binary + !BOOT) + info round-trip =="
mkdir -p "$RUN/b"
bd blank -o "$RUN/b/t.ssd" -t TEST || badl "B: blank failed"
if bd package "$RUN/b/t.ssd" "$SRC/prog1" "$SRC/legacy" "$SRC/ASSET" "$SRC/!BOOT"; then
    ok=1
    bd info "$RUN/b/t.ssd" || ok=0
    INFO="$RUN/b/info.txt"
    cp "$RUN/.last-stdout.txt" "$INFO" 2>/dev/null
    grep -qF 'Disk title: TEST  (1)  Disk size: &190 - 100K' "$INFO" \
        || { ok=0; badl "B: title/size line wrong"; }
    grep -qF 'Boot Option: 3 (EXEC)   File count: 4' "$INFO" \
        || { ok=0; badl "B: boot option not 3 (EXEC) / file count wrong"; }
    # info round-trip: load/exec/length/sector per file as packaged
    grep -qF '$.MAIN      L  001900 001900 00000B 001' "$INFO" \
        || { ok=0; badl "B: \$.MAIN row (32-bit inf, Locked, len 11, 1 sect)"; }
    grep -qF '$.LEG          001900 001900 000006 001' "$INFO" \
        || { ok=0; badl "B: \$.LEG row (legacy 4-digit -> 0x1900)"; }
    grep -qF '$.ASSET        000000 000000 000258 003' "$INFO" \
        || { ok=0; badl "B: \$.ASSET row (no inf -> load/exec 0, 600 B, 3 sect)"; }
    grep -qF '$.!Boot        000000 03FFFF 000011 001' "$INFO" \
        || { ok=0; badl "B: !Boot row (builder boot convention)"; }
    [ "$ok" -eq 1 ] && pass "B1: package 4 files + info round-trip (load/exec/length/sector) + opt 3"
    python3 "$MKSSD" read "$RUN/b/t.ssd" --tracks 40 > "$RUN/b/read.txt" 2>&1 \
        && grep -q "READ VERDICT: OK" "$RUN/b/read.txt" \
        && pass "B2: mkssd read-back OK" \
        || { badl "B2: mkssd read-back failed"; sed 's/^/   /' "$RUN/b/read.txt" >> "$SUM"; }
    # incremental re-package: entries preserved + new file appended
    if bd package "$RUN/b/t.ssd" "$SRC/LISTME" && bd info "$RUN/b/t.ssd"; then
        grep -qF 'File count: 5' "$RUN/.last-stdout.txt" \
            && grep -qF '$.!Boot        000000 03FFFF 000011 001' "$RUN/.last-stdout.txt" \
            && pass "B3: incremental package preserves entries (count 5, !Boot intact)" \
            || badl "B3: incremental package lost entries"
    else
        badl "B3: incremental package failed"
    fi
else
    badl "B1: DFS package failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- C. ADFS package ------------------------------------------------------------
note
note "== C. ADFS package (L + S) + info round-trip =="
mkdir -p "$RUN/c"
for f in L S; do
    case $f in L) exp_sz=655360 ;; S) exp_sz=163840 ;; esac
    bd blank -o "$RUN/c/t-$f.adl" -t TEST -f "$f" || { badl "C$f: blank failed"; continue; }
    if bd package "$RUN/c/t-$f.adl" "$SRC/prog1" "$SRC/legacy" "$SRC/ASSET" "$SRC/!BOOT" \
       && bd info "$RUN/c/t-$f.adl"; then
        ok=1
        INFO="$RUN/c/info-$f.txt"
        cp "$RUN/.last-stdout.txt" "$INFO" 2>/dev/null
        grep -qF 'Boot Option: 3   File count: 4' "$INFO" \
            || { ok=0; badl "C$f: bootopt not 3 / count wrong"; }
        grep -qF '!Boot       L  00000000 FFFFFFFF 000011 001' "$INFO" \
            || { ok=0; badl "C$f: !Boot row (builder convention)"; }
        grep -qF '$.MAIN      L  00001900 00001900 00000B 001' "$INFO" \
            || { ok=0; badl "C$f: \$.MAIN round-trip"; }
        grep -qF '$.LEG       L  00001900 00001900 000006 001' "$INFO" \
            || { ok=0; badl "C$f: \$.LEG legacy round-trip"; }
        grep -qF 'ASSET       L  00000000 00000000 000258 003' "$INFO" \
            || { ok=0; badl "C$f: ASSET default row"; }
        python3 "$MKADFS" read "$RUN/c/t-$f.adl" -f "$f" > "$RUN/c/read-$f.txt" 2>&1 \
            && grep -q "READ VERDICT: OK" "$RUN/c/read-$f.txt" \
            || { ok=0; badl "C$f: mkadfs read-back failed"; }
        [ "$ok" -eq 1 ] && pass "C$f: ADFS-$f package + info round-trip + read-back"
    else
        badl "C$f: package/info failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
done

# ---- D. 80-track geometry --------------------------------------------------------
note
note "== D. 80-track geometry (508-sector file: 40-track rejected, 80-track accepted) =="
mkdir -p "$RUN/d"
if bd package "$RUN/a/t40.ssd" "$SRC/BIG"; then
    badl "D1: 508-sector file accepted on 40-track disc"
elif grep -q "disc full" "$RUN/.last-stderr.txt"; then
    pass "D1: 40-track disc-full rejection (explained)"
else
    badl "D1: 40-track rejection unexplained"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bd package "$RUN/a/t80.ssd" "$SRC/BIG" && bd info "$RUN/a/t80.ssd"; then
    grep -qF '$.BIG          000000 000000 01FBD0 1FC' "$RUN/.last-stdout.txt" \
        && pass "D2: 80-track package (508 sectors = &1FC, 130,000 B = &1FBD0) + info row" \
        || { badl "D2: 80-track info row wrong"; sed 's/^/   /' "$RUN/.last-stdout.txt" >> "$SUM"; }
    python3 "$MKSSD" read "$RUN/a/t80.ssd" --tracks 80 > "$RUN/d/read.txt" 2>&1 \
        && grep -q "READ VERDICT: OK" "$RUN/d/read.txt" \
        || { badl "D2: 80-track read-back failed"; }
else
    badl "D2: 80-track package failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- E. .inf validation -----------------------------------------------------------
note
note "== E. .inf validation (32-bit top-16 rejection; legacy accept; missing-inf default) =="
mkdir -p "$RUN/e"
bd blank -o "$RUN/e/t.ssd" -t TEST || badl "E: blank failed"
if bd package "$RUN/e/t.ssd" "$SRC/bad"; then
    badl "E1: top-16-violating .inf accepted"
elif grep -q "top 16 bits" "$RUN/.last-stderr.txt"; then
    pass "E1: 32-bit top-16 rejection (clear error)"
else
    badl "E1: rejection unexplained"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
# legacy 4-digit accept + missing-inf default (round-tripped through leg B;
# re-verified here standalone on a fresh disc)
if bd package "$RUN/e/t.ssd" "$SRC/legacy" "$SRC/ASSET" && bd info "$RUN/e/t.ssd"; then
    INFO="$RUN/e/info.txt"
    cp "$RUN/.last-stdout.txt" "$INFO" 2>/dev/null
    grep -qF '$.LEG          001900 001900 000006 001' "$INFO" \
        && grep -qF '$.ASSET        000000 000000 000258 003' "$INFO" \
        && pass "E2: legacy 4-digit zero-extended + missing-inf default 0/0" \
        || badl "E2: legacy/default row wrong"
else
    badl "E2: package/info failed"
fi

# ---- F. title + opt4 ----------------------------------------------------------------
note
note "== F. title + opt4 (DFS + ADFS; ADFS checksum recomputed) =="
mkdir -p "$RUN/f"
cp "$RUN/b/t.ssd" "$RUN/f/t.ssd" 2>/dev/null
if bd title "$RUN/f/t.ssd" NEWTITLE && bd opt4 "$RUN/f/t.ssd" 0 && bd info "$RUN/f/t.ssd"; then
    grep -qF 'Disk title: NEWTITLE' "$RUN/.last-stdout.txt" \
        && grep -qF 'Boot Option: 0 (None)' "$RUN/.last-stdout.txt" \
        && pass "F1: DFS title + opt4 round-trip" \
        || badl "F1: DFS title/opt4 row wrong"
    python3 "$MKSSD" read "$RUN/f/t.ssd" --tracks 40 > "$RUN/f/read.txt" 2>&1 \
        && grep -q "READ VERDICT: OK" "$RUN/f/read.txt" \
        || { badl "F1: DFS read-back after patch failed"; }
else
    badl "F1: DFS title/opt4 failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
cp "$RUN/c/t-L.adl" "$RUN/f/t.adl" 2>/dev/null
if bd title "$RUN/f/t.adl" NEWTITLE && bd opt4 "$RUN/f/t.adl" 1 && bd info "$RUN/f/t.adl"; then
    grep -qF 'Disk title: NEWTITLE' "$RUN/.last-stdout.txt" \
        && grep -qF 'Boot Option: 1' "$RUN/.last-stdout.txt" \
        && pass "F2: ADFS title + opt4 round-trip" \
        || badl "F2: ADFS title/opt4 row wrong"
    python3 "$MKADFS" read "$RUN/f/t.adl" -f L > "$RUN/f/read.txt" 2>&1 \
        && grep -q "READ VERDICT: OK" "$RUN/f/read.txt" \
        || { badl "F2: ADFS read-back after patch failed (checksum?)"; \
             sed 's/^/   /' "$RUN/f/read.txt" >> "$SUM"; }
else
    badl "F2: ADFS title/opt4 failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- G. DSD ---------------------------------------------------------------------------
note
note "== G. DSD (side 1 preserved across package; both sides readable) =="
mkdir -p "$RUN/g"
cp "$RUN/a/t.dsd" "$RUN/g/t.dsd" 2>/dev/null
dsdside "$RUN/g/t.dsd" 1 "$RUN/g/side1-before.bin"
if bd package "$RUN/g/t.dsd" "$SRC/prog1" && bd info "$RUN/g/t.dsd"; then
    dsdside "$RUN/g/t.dsd" 1 "$RUN/g/side1-after.bin"
    if cmp -s "$RUN/g/side1-before.bin" "$RUN/g/side1-after.bin"; then
        grep -qF '$.MAIN      L  001900 001900 00000B 001' "$RUN/.last-stdout.txt" \
            && pass "G1: DSD package side 0; side 1 byte-identical" \
            || badl "G1: DSD side-0 info row wrong"
    else
        badl "G1: DSD side 1 changed by package"
    fi
    dsdside "$RUN/g/t.dsd" 0 "$RUN/g/s0.bin" && dsdside "$RUN/g/t.dsd" 1 "$RUN/g/s1.bin"
    python3 "$MKSSD" read "$RUN/g/s0.bin" --tracks 40 > "$RUN/g/r0.txt" 2>&1 \
        && python3 "$MKSSD" read "$RUN/g/s1.bin" --tracks 40 > "$RUN/g/r1.txt" 2>&1 \
        && grep -q "READ VERDICT: OK" "$RUN/g/r0.txt" \
        && grep -q "READ VERDICT: OK" "$RUN/g/r1.txt" \
        && pass "G2: DSD both sides read-back OK" \
        || badl "G2: DSD side read-back failed"
else
    badl "G1: DSD package/info failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- H. list ----------------------------------------------------------------------------
note
note "== H. list (tokenised BASIC) + negative =="
mkdir -p "$RUN/h"
bd blank -o "$RUN/h/t.ssd" -t TEST || badl "H: blank failed"
if bd package "$RUN/h/t.ssd" "$SRC/LISTME" "$SRC/ASSET" && \
   bd list "$RUN/h/t.ssd" LISTME; then
    # NOTE: bd's internal redirections own the streams — read .last-stdout.txt
    cp "$RUN/.last-stdout.txt" "$RUN/h/list.txt"
    grep -q "10 PRINT" "$RUN/h/list.txt" && grep -q "20 END" "$RUN/h/list.txt" \
        && pass "H1: tokenised BASIC listing (10 PRINT / 20 END)" \
        || { badl "H1: listing content wrong"; sed 's/^/   /' "$RUN/h/list.txt" >> "$SUM"; }
else
    badl "H1: package/list failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bd list "$RUN/h/t.ssd" ASSET; then
    badl "H2: non-BASIC file listed without error"
elif grep -q "does not look like" "$RUN/.last-stderr.txt"; then
    pass "H2: non-BASIC file rejected (clear error)"
else
    badl "H2: rejection unexplained"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- negative: package onto missing image ----------------------------------------------
if bd package "$RUN/h/missing.ssd" "$SRC/prog1"; then
    badl "N1: package onto missing image succeeded"
elif grep -q "not found" "$RUN/.last-stderr.txt"; then
    pass "N1: package onto missing image rejected (explained)"
else
    badl "N1: rejection unexplained"
fi

# ---- verdict ----------------------------------------------------------------------------
note
note "emulator boot execution: NOT part of this leg's scope (builder-level"
note "structural verification; m1-build precedent — boot OPTION + catalogue"
note "structure verified above, execution not claimed)."
if [ "$fail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — beebdisc Phase 1: blank sizes (SSD 40/80, DSD 40/80, ADFS S/M/L), package+info round-trip (DFS+ADFS), 80-track geometry, .inf 32-bit/legacy/default validation, title/opt4, DSD side preservation, list."
    rc=0
else
    note "RUNNER VERDICT: FAIL — see FAIL lines above."
    rc=1
fi
cat "$SUM"
exit "$rc"
