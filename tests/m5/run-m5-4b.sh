#!/bin/sh
# BeebCC M5-4b leg runner — driver ADFS packaging integration (docs/m5-plan.md
# D2 + D10 owner standing directive: master128 packaging DEFAULTS to ADFS
# .adl output — L format 655,360 B via tools/mkadfs.py; DFS .ssd only on
# explicit request; canonical spelling -mfs=adfs|dfs).
#
# STANDALONE development evidence: /tmp/opencode/beebcc-check/ ONLY — no
# legs.conf edit, no suite wiring (M5-5, D7), no artifacts/ writes. CLI +
# builder-only: NO emulator legs (the builder is golden-tested in
# tests/m5/run-m5-4.sh; beebjit v0.9.8 does NOT execute ADFS !Boot — M5-4a
# recorded gap; ADFS BOOT verification = B-Em + owner hardware per D10).
# Owner beebjit flags (-0/-disc0, -master, -terminal, -headless, -cycles)
# belong to the runner legs, not this packaging test.
# Conventions: tests/m5/run-m5-1.sh (set -u, note(), PASS/FAIL/UNAVAILABLE,
# fresh run dir, stdin isolation). §9: skipped/unavailable are never passes.
#
# Legs:
#   A. master128 DEFAULT ADFS: -o FILE.adl -> .adl 655,360 B + byte-identical
#      -gw.img companion + full artifact set; meta boot_chain issues *ADFS
#      explicitly (owner directive); determinism (rebuild byte-identical)
#   B. explicit DFS: -mfs=dfs -o FILE.ssd -> 102,400 B .ssd; meta shape
#      unchanged (no format key — additive discipline)
#   C. -mshadow + ADFS combination (report provenance.shadow_api=true)
#   D. negatives: -mfs/extension mismatches, model-b ADFS rejection
#      (manifest filing_system=dfs), bad/duplicate/-mfs-without-= spelling,
#      -mfs with .bin — all nonzero + explained
#   E. report rows: disc_image=655,360 + provenance.target=master128
#      (memory-report.py unchanged — the disc row is format-generic)
#   F. overflow on .adl: lld rejection + stale-output discipline (previous
#      .adl artifacts removed; only memory-report.json promoted)
#   G. model-b regression: .ssd OK (M4 surface), .adl rejected
#
# Usage: sh tests/m5/run-m5-4b.sh   (override run dir: M54B_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M54B_RUN:-/tmp/opencode/beebcc-check/m54b-dev-$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }
jf() { python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."):
    r = r[int(k)] if isinstance(r, list) else r[k]
print(r)' "$1" "$2" 2>/dev/null; }
HELLO="$ROOT/tests/m1/hello.c"
OVERFLOW="$ROOT/tests/m0/overflow-ram.c"

{
    echo "# M5-4b leg summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; builder: tools/mkadfs.py (M5-4a, golden-tested)"
    echo "# Run dir: $RUN (dev evidence — /tmp only, no suite wiring)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"

# ---- A. master128 DEFAULT ADFS -----------------------------------------------------
note
note "== A. master128 default ADFS packaging (-o FILE.adl; D10 owner standing directive) =="
mkdir -p "$RUN/a"
if bc -mtarget=master128 -mmode=7 -O0 "$HELLO" -o "$RUN/a/hello.adl"; then
    ok=1
    sz=$(stat -c %s "$RUN/a/hello.adl" 2>/dev/null || echo 0)
    [ "$sz" = "655360" ] || { ok=0; badl "A: hello.adl size $sz != 655360 (L format)"; }
    cmp -s "$RUN/a/hello.adl" "$RUN/a/hello-gw.img" \
        || { ok=0; badl "A: hello-gw.img not byte-identical to hello.adl"; }
    for f in hello.adl hello-gw.img hello.img hello.elf hello.map \
             hello.meta.json memory-report.json; do
        [ -s "$RUN/a/$f" ] || { ok=0; badl "A: missing $RUN/a/$f"; }
    done
    [ "$(jf "$RUN/a/hello.meta.json" format)" = "L" ] \
        || { ok=0; badl "A: meta format != L"; }
    case "$(jf "$RUN/a/hello.meta.json" boot_chain)" in
        "*ADFS"*"*RUN HELLO"*) ;;
        *) ok=0; badl "A: meta boot_chain does not issue *ADFS explicitly" ;;
    esac
    [ "$ok" -eq 1 ] && pass "A1: master128 default .adl — 655,360 B L format, gw companion byte-identical, full artifact set, *ADFS boot chain"
else
    badl "A1: master128 .adl build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
# A2: determinism — rebuild into the same -o -> byte-identical .adl
cp "$RUN/a/hello.adl" "$RUN/.golden.adl" 2>/dev/null
if bc -mtarget=master128 -mmode=7 -O0 "$HELLO" -o "$RUN/a/hello.adl" \
    && cmp -s "$RUN/.golden.adl" "$RUN/a/hello.adl"; then
    pass "A2: master128 .adl rebuild -> byte-identical (deterministic builder)"
else
    badl "A2: .adl rebuild drifted or failed"
fi

# ---- B. explicit DFS ----------------------------------------------------------------
note
note "== B. explicit DFS (-mfs=dfs -o FILE.ssd) =="
mkdir -p "$RUN/b"
if bc -mtarget=master128 -mmode=7 -O0 -mfs=dfs "$HELLO" -o "$RUN/b/hello.ssd"; then
    ok=1
    sz=$(stat -c %s "$RUN/b/hello.ssd" 2>/dev/null || echo 0)
    [ "$sz" = "102400" ] || { ok=0; badl "B: hello.ssd size $sz != 102400"; }
    for f in hello.ssd hello.img hello.elf hello.map hello.meta.json \
             memory-report.json; do
        [ -s "$RUN/b/$f" ] || { ok=0; badl "B: missing $RUN/b/$f"; }
    done
    # DFS meta shape UNCHANGED (no format key — additive discipline)
    python3 -c '
import json, sys
m = json.load(open(sys.argv[1]))
assert "format" not in m, "DFS meta gained a format key"
assert m["title"] == "BEEBCC"
' "$RUN/b/hello.meta.json" 2>/dev/null \
        || { ok=0; badl "B: DFS meta shape changed"; }
    [ "$ok" -eq 1 ] && pass "B1: -mfs=dfs explicit -> .ssd 102,400 B, artifact set, meta shape unchanged"
else
    badl "B1: -mfs=dfs .ssd build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- C. -mshadow + ADFS -------------------------------------------------------------
note
note "== C. -mshadow + ADFS combination =="
mkdir -p "$RUN/c"
if bc -mtarget=master128 -mmode=2 -mshadow -O0 "$HELLO" -o "$RUN/c/m2.adl"; then
    if [ "$(jf "$RUN/c/memory-report.json" provenance.shadow_api)" = "True" ] \
        && [ -s "$RUN/c/m2.adl" ]; then
        pass "C1: -mshadow + .adl — shadow_api=true recorded, ADFS disc built"
    else
        badl "C1: -mshadow .adl build OK but shadow_api/disc missing"
    fi
else
    badl "C1: -mshadow .adl build failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- D. negatives -------------------------------------------------------------------
note
note "== D. negatives: -mfs spelling + mismatches + model-b ADFS non-native (0007) =="
mkdir -p "$RUN/d"
ccheck() { # <label> <expect-substring> <args...> — nonzero + explained
    lab=$1; exp=$2; shift 2
    if bc "$@"; then
        badl "D $lab: expected nonzero exit, got 0"
    elif grep -q "$exp" "$RUN/.last-stderr.txt"; then
        pass "D $lab: nonzero + explained"
    else
        badl "D $lab: nonzero but no '$exp' explanation"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
}
ccheck "-mfs=adfs with .ssd" "contradicts" \
    -mtarget=master128 -mmode=7 -O0 -mfs=adfs "$HELLO" -o "$RUN/d/x.ssd"
ccheck "-mfs=dfs with .adl" "contradicts" \
    -mtarget=master128 -mmode=7 -O0 -mfs=dfs "$HELLO" -o "$RUN/d/x.adl"
# 0007 (owner 2026-12-18): model-b + .adl is now VALID — the old
# "cannot package ADFS" rejection is GONE (disc format is
# target-independent). Builds + carries the non-native note on stdout.
if bc -mtarget=model-b -mmode=7 -O0 "$HELLO" -o "$RUN/d/x.adl"; then
    grep -q "non-native" "$RUN/.last-stdout.txt" \
        && pass "D model-b + .adl: builds + non-native note (0007)" \
        || { badl "D model-b + .adl: built but no non-native note"; sed 's/^/   /' "$RUN/.last-stdout.txt" >> "$SUM"; }
else
    badl "D model-b + .adl: build failed (0007: should succeed)"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bc -mtarget=model-b -mmode=7 -O0 -mfs=adfs "$HELLO" -o "$RUN/d/x.adl"; then
    grep -q "non-native" "$RUN/.last-stdout.txt" \
        && pass "D model-b + -mfs=adfs: builds + non-native note (0007)" \
        || { badl "D model-b + -mfs=adfs: no non-native note"; sed 's/^/   /' "$RUN/.last-stdout.txt" >> "$SUM"; }
else
    badl "D model-b + -mfs=adfs: build failed (0007: should succeed)"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
ccheck "-mfs=bogus" "must be 'adfs' or 'dfs'" \
    -mtarget=master128 -mmode=7 -O0 -mfs=bogus "$HELLO" -o "$RUN/d/x.adl"
ccheck "-mfs without =" "canonical spelling" \
    -mtarget=master128 -mmode=7 -O0 -mfs -mfs=dfs "$HELLO" -o "$RUN/d/x.ssd"
ccheck "duplicate -mfs" "duplicate" \
    -mtarget=master128 -mmode=7 -O0 -mfs=dfs -mfs=dfs "$HELLO" -o "$RUN/d/x.ssd"
ccheck "-mfs with .bin" "raw link" \
    -mtarget=master128 -mmode=7 -O0 -mfs=adfs "$HELLO" -o "$RUN/d/x.bin"

# ---- E. report rows ------------------------------------------------------------------
note
note "== E. report rows: disc_image generic (memory-report.py unchanged) =="
if [ "$(jf "$RUN/a/memory-report.json" provenance.target)" = "master128" ] \
    && [ "$(jf "$RUN/a/memory-report.json" sizes.file_size_bytes.disc_image)" = "655360" ]; then
    pass "E1: master128 .adl report — target=master128, disc_image=655360 (row reused unchanged)"
else
    badl "E1: report rows wrong (target=$(jf "$RUN/a/memory-report.json" provenance.target) disc=$(jf "$RUN/a/memory-report.json" sizes.file_size_bytes.disc_image))"
fi

# ---- F. overflow + stale-output discipline on .adl ------------------------------------
note
note "== F. overflow rejected on .adl; stale outputs removed (PLAN §6:153) =="
mkdir -p "$RUN/f"
bc -mtarget=master128 -mmode=7 -O0 "$HELLO" -o "$RUN/f/hello.adl"
if bc -mtarget=master128 -mmode=7 -O0 "$OVERFLOW" -o "$RUN/f/hello.adl"; then
    badl "F: overflow build unexpectedly succeeded"
else
    st=$(jf "$RUN/f/memory-report.json" checks.status)
    ex=$(jf "$RUN/f/memory-report.json" overflow.excess_bytes)
    stale=""
    for f in hello.adl hello-gw.img hello.img hello.elf hello.map hello.meta.json; do
        [ -e "$RUN/f/$f" ] && stale="$stale $f"
    done
    if [ "$st" != "OVERFLOW" ] || [ -z "$ex" ]; then
        badl "F1: overflow fields incomplete (status=$st ex=$ex)"
    elif [ -n "$stale" ]; then
        badl "F1: stale artifacts survived a failed build:$stale"
    else
        pass "F1: master128 .adl overflow rejected — status=$st excess=$ex, previous artifacts removed"
    fi
fi

# ---- G. model-b regression -------------------------------------------------------------
note
note "== G. model-b regression (M4 surface unchanged) =="
mkdir -p "$RUN/g"
if bc -mtarget=model-b -mmode=7 -O0 "$HELLO" -o "$RUN/g/hello.ssd"; then
    pass "G1: model-b .ssd build OK (M4 surface unchanged)"
else
    badl "G1: model-b regression failed"; sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- verdict --------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — master128 packaging defaults to ADFS (.adl L 655,360 B + gw companion); -mfs=adfs|dfs canonical spelling validated; DFS explicit-only; negatives explained; model-b unchanged."
    rc=0
elif [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — see FAIL lines above."
    rc=1
else
    note "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)."
    rc=1
fi
cat "$SUM"
exit "$rc"