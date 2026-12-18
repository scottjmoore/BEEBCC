#!/bin/sh
# BeebCC M4-1 leg runner — build interface + memory reports (D2/D3/D7).
#
# STANDALONE development evidence: /tmp/opencode/beebcc-check/ ONLY — no
# legs.conf edit, no suite wiring (that is M4-3, D6), no artifacts/ writes.
# Conventions: tests/m1|M2 runner pattern (set -u, note(), PASS/FAIL/
# UNAVAILABLE verdicts, fresh run dir, stdin isolation). §9: timeout/crash/
# missing = FAILED; skipped/unavailable are never passes.
#
# Legs (D2 MUST items + D3 + D7):
#   A. build forms: the two §3:59-60 invocations (mode 7 .ssd + mode 2 .bin)
#   B. artifact-set exactness (§3:65; disk metadata disk-build-only)
#   C. failure clarity: unsupported target/mode/extension/CPU/duplicates
#   D. stale-output probe (success -> failing rebuild, same -o)
#   E. report determinism golden (rebuild -> byte-identical JSON)
#   F. overflow diagnostics (lld-region rejection + driver-side ceiling)
#   G. passthrough: -S (real asm), -c, multi-TU link, -Werror/-D/-I, echo
#   H. doctor + bootstrap (D7)
#   I. report schema v1 field check (D3)
#
# Usage: sh tests/m4/run-m4-1.sh   (override run dir: M41_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
NM="$ROOT/build/toolchain/llvm-mos/bin/llvm-nm"
RE="$ROOT/build/toolchain/llvm-mos/bin/llvm-readelf"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${M41_RUN:-/tmp/opencode/beebcc-check/m41-dev-$STAMP}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM" >/dev/null; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

# beebcc invocation with stdin isolation (suite invariant) + output capture
bc() { python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-stdout.txt" \
        2> "$RUN/.last-stderr.txt"; }
# json field probe: <file> <dotted.path> (list indices allowed)
jf() { python3 -c '
import json, sys
r = json.load(open(sys.argv[1]))
for k in sys.argv[2].split("."):
    r = r[int(k)] if isinstance(r, list) else r[k]
print(r)' "$1" "$2" 2>/dev/null; }

{
    echo "# M4-1 leg summary — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; report: tools/memory-report.py"
    echo "# Run dir: $RUN (dev evidence — /tmp only, no suite wiring)"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE. Any FAIL => exit 1."
} >> "$SUM"

note "== git/toolchain state =="
note "   HEAD $(git -C "$ROOT" rev-parse HEAD) dirty=$(git -C "$ROOT" status --porcelain | wc -l)"

# ---- A. build forms (§3:59-60) ------------------------------------------------
note
note "== A. build forms: mode 7 .ssd + mode 2 .bin =="
# SEPARATE dirs per form: memory-report.json is a FIXED name beside the
# artifact (D3) — two builds sharing one dir would overwrite each other's
# report (the collision itself is spec-inherent, not a driver defect).
mkdir -p "$RUN/a1" "$RUN/a2"
if bc -mtarget=model-b -mmode=7 -O0 "$ROOT/tests/m1/hello.c" \
        -o "$RUN/a1/hello.ssd"; then
    pass "A1: mode 7 .ssd build exit 0"
else
    badl "A1: mode 7 .ssd build failed"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
if bc -mtarget=model-b -mmode=2 -O0 "$ROOT/tests/m1/hello.c" \
        -o "$RUN/a2/sprite.bin"; then
    pass "A2: mode 2 .bin build exit 0"
else
    badl "A2: mode 2 .bin build failed"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi

# ---- B. artifact-set exactness (§3:65) -----------------------------------------
note
note "== B. artifact sets =="
ok=1
for f in hello.ssd hello.img hello.elf hello.map hello.meta.json \
        memory-report.json; do
    [ -s "$RUN/a1/$f" ] || { ok=0; badl "B1: missing $RUN/a1/$f"; }
done
[ -e "$RUN/a2/sprite.meta.json" ] \
    && { ok=0; badl "B2: .bin build must NOT write disk metadata"; }
for f in sprite.bin sprite.elf sprite.map memory-report.json; do
    [ -s "$RUN/a2/$f" ] || { ok=0; badl "B3: missing $RUN/a2/$f"; }
done
stale=$(ls -A "$RUN/a1" "$RUN/a2" | grep -c '^\.beebcc-.*\.stage$')
[ "$stale" -eq 0 ] || { ok=0; badl "B4: staging directory left behind"; }
"$NM" "$RUN/a1/hello.elf" 2>/dev/null | grep -qE ' main$' \
    && pass "B5: ELF is symbol-bearing" \
    || { ok=0; badl "B5: ELF lacks symbols"; }
[ "$(jf "$RUN/a1/memory-report.json" sizes.file_size_bytes.disc_image)" != "None" ] \
    && pass "B6: .ssd report measures the disc image size (non-null)" \
    || { ok=0; badl "B6: disc_image size null in .ssd report"; }
[ "$(jf "$RUN/a2/memory-report.json" sizes.file_size_bytes.disc_image)" = "None" ] \
    && pass "B7: .bin report disc_image null (no disc)" \
    || { ok=0; badl "B7: .bin report has a disc_image size"; }
[ "$ok" -eq 1 ] && note "   artifact sets: exact (§3:65)"

# ---- C. failure clarity ----------------------------------------------------------
note
note "== C. unsupported inputs: explained + nonzero =="
ccheck() { # <label> <expect-substring> <args...>
    lab=$1; exp=$2; shift 2
    if bc "$@"; then
        badl "C $lab: expected nonzero exit, got 0"
    elif grep -q "$exp" "$RUN/.last-stderr.txt"; then
        pass "C $lab: nonzero + explained"
    else
        badl "C $lab: nonzero but no '$exp' explanation"
        sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
    fi
}
# M5-1 D2 FLIP (post-M4-evidence edit, recorded in docs/progress.md):
# target=master128 was a REJECTION case in M4 ("planned for M5"); M5-1
# flips it to SUPPORTED (docs/m5-plan.md D2). The M4 recorded evidence
# preserves the old expectation as history. This forward-looking guard
# asserts the flip holds (master128 builds cleanly) rather than deleting
# coverage; full master128 acceptance is run-m5-1.sh (M5-1).
if bc -mtarget=master128 "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"; then
    pass "C master128 SUPPORTED (M5-1 D2 flip; was M4 rejection)"
else
    badl "C master128 should be supported post-M5-1"
    sed 's/^/   /' "$RUN/.last-stderr.txt" >> "$SUM"
fi
ccheck "target=bogus" "not a supported target" -mtarget=bogus "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "mode=8" "0..7" -mtarget=model-b -mmode=8 "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "extension .elf" "not supported" -mtarget=model-b "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.elf"
ccheck "cpu override -mcpu" "derived from the target" -mtarget=model-b -mcpu=none "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "target override -target" "derived from the target" -mtarget=model-b -target=x "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "duplicate -mtarget" "duplicate" -mtarget=model-b -mtarget=model-b "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"
ccheck "no -o" "never guesses" -mtarget=model-b "$ROOT/tests/m1/hello.c"
ccheck "no inputs" "no input files" -mtarget=model-b -o "$RUN/c/x.ssd"
ccheck "user -Wl,-Map" "reserves" -mtarget=model-b "-Wl,-Map=x.map" "$ROOT/tests/m1/hello.c" -o "$RUN/c/x.ssd"

# ---- D. stale-output probe ---------------------------------------------------------
note
note "== D. stale-output probe: success -> failing rebuild, same -o =="
# The $RUN/a1/hello.ssd build (A1) is the previous success. Rebuild the
# SAME -o with an oversized payload (lld region rejection, tests/m0
# fixture, read-only use per tests/m1/run-neg.sh precedent).
if bc -mtarget=model-b -mmode=7 -O0 "$ROOT/tests/m0/overflow-ram.c" \
        -o "$RUN/a1/hello.ssd"; then
    badl "D1: overflow build unexpectedly succeeded"
else
    pass "D1: overflow rebuild exit nonzero"
fi
gone=1
for f in hello.ssd hello.img hello.elf hello.map hello.meta.json; do
    [ ! -e "$RUN/a1/$f" ] || { gone=0; badl "D2: stale $f survived the failed rebuild"; }
done
[ -s "$RUN/a1/memory-report.json" ] || { gone=0; badl "D3: no memory-report.json after overflow"; }
[ "$(ls -A "$RUN/a1" | grep -c '^\.beebcc-.*\.stage$')" -eq 0 ] \
    || { gone=0; badl "D4: staging left behind"; }
if [ "$gone" -eq 1 ]; then
    st=$(jf "$RUN/a1/memory-report.json" checks.status)
    [ "$st" = "OVERFLOW" ] && pass "D: previous success fully removed; report status=$st" \
        || badl "D: report status=$st (expected OVERFLOW)"
fi
note "   dir after failed rebuild: $(ls -A "$RUN/a1" | tr '\n' ' ')"

# ---- E. report determinism golden ----------------------------------------------------
note
note "== E. determinism golden: identical rebuild -> byte-identical report =="
if bc -mtarget=model-b -mmode=7 -O0 "$ROOT/tests/m1/hello.c" \
        -o "$RUN/a1/hello.ssd" \
    && cp "$RUN/a1/memory-report.json" "$RUN/.golden1.json" \
    && bc -mtarget=model-b -mmode=7 -O0 "$ROOT/tests/m1/hello.c" \
        -o "$RUN/a1/hello.ssd"; then
    if cmp -s "$RUN/.golden1.json" "$RUN/a1/memory-report.json"; then
        pass "E: same-source rebuild -> byte-identical memory-report.json"
    else
        badl "E: rebuild drifted (cmp)"
    fi
else
    badl "E: golden rebuild(s) failed"
fi

# ---- F. overflow diagnostics (§6:153) -------------------------------------------------
note
note "== F. overflow diagnostics =="
# F1: lld-region rejection (26,000 B loaded > 25,344 B capacity):
mkdir -p "$RUN/f"
if bc -mtarget=model-b -mmode=7 -O0 "$ROOT/tests/m0/overflow-ram.c" \
        -o "$RUN/f/over.ssd"; then
    badl "F1: overflow build unexpectedly succeeded"
else
    st=$(jf "$RUN/f/memory-report.json" checks.status)
    ex=$(jf "$RUN/f/memory-report.json" overflow.excess_bytes)
    fi_s=$(jf "$RUN/f/memory-report.json" overflow.failing_interval.start)
    fi_e=$(jf "$RUN/f/memory-report.json" overflow.failing_interval.end)
    nc=$(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1]))["overflow"]["contributors"]))' "$RUN/f/memory-report.json" 2>/dev/null)
    if [ "$st" = "OVERFLOW" ] && [ -n "$ex" ] && [ -n "$fi_s" ] \
            && [ -n "$fi_e" ] && [ "${nc:-0}" -ge 3 ]; then
        pass "F1: lld-region overflow — status=$st interval $fi_s..$fi_e excess=$ex contributors=$nc"
    else
        badl "F1: overflow fields incomplete (status=$st ex=$ex iv=$fi_s..$fi_e nc=$nc)"
    fi
    if ls "$RUN/f" | grep -q '^over\.ssd$'; then
        badl "F1b: stale over.ssd promoted on overflow"
    else
        pass "F1b: no artifacts promoted on overflow"
    fi
fi
# F2: driver-side mode-ceiling overflow (MODE 2 ceiling &3000):
mkdir -p "$RUN/f2"
if bc -mtarget=model-b -mmode=2 -O0 "$ROOT/tests/m4/oversize-mode2.c" \
        -o "$RUN/f2/over.bin"; then
    badl "F2: mode-2 ceiling overflow unexpectedly succeeded"
else
    st=$(jf "$RUN/f2/memory-report.json" checks.status)
    ex=$(jf "$RUN/f2/memory-report.json" overflow.excess_bytes)
    if [ "$st" = "OVERFLOW" ] && [ -n "$ex" ]; then
        pass "F2: mode-2 ceiling overflow — status=$st excess=$ex"
    else
        badl "F2: ceiling overflow fields incomplete (status=$st ex=$ex)"
    fi
    for f in over.bin over.elf over.map; do
        [ ! -e "$RUN/f2/$f" ] || badl "F2b: stale $f promoted on ceiling overflow"
    done
    note "   dir after ceiling overflow: $(ls -A "$RUN/f2" | tr '\n' ' ')"
fi

# ---- G. passthrough (-S/-c/multi-TU/-Werror/echo) ---------------------------------------
note
note "== G. passthrough =="
mkdir -p "$RUN/g"
if bc -mtarget=model-b -S "$ROOT/tests/m1/hello.c" -o "$RUN/g/hello.s"; then
    if grep -q '; ModuleID' "$RUN/g/hello.s"; then
        badl "G1: -S emitted LLVM IR (platform -flto default — driver must add -fno-lto)"
    elif grep -qE '\b(jsr|sta|lda)\b' "$RUN/g/hello.s"; then
        pass "G1: -S emits real 6502 assembly"
    else
        badl "G1: -S output unrecognized"
    fi
else
    badl "G1: -S failed"
fi
if bc -mtarget=model-b -c "$ROOT/tests/m1/hello.c" -o "$RUN/g/hello.o"; then
    "$RE" -h "$RUN/g/hello.o" >/dev/null 2>&1 \
        && pass "G2: -c emits an ELF object" || badl "G2: -c output not ELF"
else
    badl "G2: -c failed"
fi
if bc -mtarget=model-b -O0 "$ROOT/tests/m4/multitu-main.c" \
        "$ROOT/tests/m4/multitu-add.c" -o "$RUN/g/mt.bin"; then
    pass "G3: multi-TU link"
else
    badl "G3: multi-TU link failed"
fi
if bc -mtarget=model-b -O0 -Werror -I "$ROOT/lib/include" -D PROBE=1 \
        "$ROOT/tests/m1/hello.c" -o "$RUN/g/w.bin"; then
    pass "G4: -Werror/-I/-D passthrough"
else
    badl "G4: -Werror/-I/-D passthrough failed"
fi
grep -q '^+ ' "$RUN/.last-stdout.txt" \
    && pass "G5: command echo on by default (§3:54)" \
    || badl "G5: no command echo observed"

# ---- H. doctor + bootstrap (D7) ----------------------------------------------------------
note
note "== H. D7 repo commands =="
drc=0
make -C "$ROOT" doctor > "$RUN/.doctor.txt" 2>&1 || drc=$?
if grep -q 'DOCTOR VERDICT:' "$RUN/.doctor.txt" && [ "$drc" -le 1 ]; then
    note "   $(grep 'DOCTOR VERDICT:' "$RUN/.doctor.txt") (rc=$drc; $(grep -c '^OK' "$RUN/.doctor.txt") OK, $(grep -c '^UNAVAILABLE' "$RUN/.doctor.txt") UNAVAILABLE, $(grep -c '^FAIL' "$RUN/.doctor.txt") FAIL)"
    pass "H1: make doctor reports explicit results (§3:78)"
else
    badl "H1: make doctor missing verdict or rc>1"
    sed 's/^/   /' "$RUN/.doctor.txt" >> "$SUM"
fi
if make -n -C "$ROOT" bootstrap 2>/dev/null | grep -q 'toolchain/bootstrap.sh'; then
    pass "H2: make bootstrap delegates to toolchain/bootstrap.sh (dry run)"
else
    badl "H2: make bootstrap does not delegate"
fi

# ---- I. report schema v1 fields (D3) -------------------------------------------------------
note
note "== I. report schema v1 fields =="
python3 - "$RUN/a1/memory-report.json" <<'PYEOF' >> "$SUM" 2>&1
import json, sys
r = json.load(open(sys.argv[1]))
errs = []
def want(cond, msg):
    if not cond:
        errs.append(msg)
want(r.get("schema") == 1, "schema != 1")
p = r["provenance"]
want(isinstance(p["source_revision"], str) and len(p["source_revision"]) == 40,
     "source_revision not a 40-hex sha")
want(isinstance(p["source_dirty"], bool), "source_dirty not bool")
want("24.0.0git" in (p["toolchain"].get("clang") or ""), "clang version absent")
want(len(p["target_manifest"]["sha256"]) == 64, "manifest sha256 not 64-hex")
want(p["mode"] == 7, "mode != 7")
want(isinstance(p["flags"], list), "flags not list")
c = r["capacity"]
want(c["mode_ceiling"] == "0x7c00", "ceiling " + str(c["mode_ceiling"]))
want(c["capacity_bytes"] == 25344, "capacity " + str(c["capacity_bytes"]))
want(c["load_base"] == "0x1900", "load_base " + str(c["load_base"]))
s = r["sizes"]
want(isinstance(s["file_size_bytes"]["raw_image"], int), "raw_image not int")
want(isinstance(s["runtime_footprint_bytes"], int), "footprint not int")
want(s["zero_page"]["endpoints_ok"] is True, "zp endpoints not OK")
want(s["zero_page"]["pair_layout"]["contiguous_0x70_0x8F"] is True,
     "zp pair layout not contiguous")
want(s["simultaneous_copies"]["data_lma_equals_vma"] is True,
     "data LMA != VMA (second copy?)")
want(s["heap"] == "disabled", "heap " + str(s["heap"]))
st = s.get("reserved_stack")
want(bool(st) and st["bytes"] == 2048, "reserved stack " + str(st))
want(r["checks"]["status"] == "FITS", "status != FITS")
want(r["overflow"] is None, "overflow not null on FITS")
# no volatile timestamps anywhere (byte-stability golden requirement):
# EXACT key match on the volatile-name set + "timestamp" substring —
# a naive substring scan would false-positive on "runtime" (contains
# "time"), which is a size concept, not a timestamp.
VOLATILE_KEYS = {"timestamp", "date", "datetime", "time", "mtime",
                 "ctime", "created", "generated_at"}
def walk(o, path=""):
    if isinstance(o, dict):
        for k, v in o.items():
            kl = k.lower()
            want(kl not in VOLATILE_KEYS and "timestamp" not in kl,
                 "volatile field " + path + "/" + k)
            walk(v, path + "/" + k)
    elif isinstance(o, list):
        for i, v in enumerate(o):
            walk(v, path + "[" + str(i) + "]")
walk(r)
if errs:
    print("SCHEMA: FAIL")
    for e in errs:
        print("   " + e)
    sys.exit(1)
print("SCHEMA: PASS — D3 fields present, no volatile timestamps")
PYEOF
if grep -q 'SCHEMA: PASS' "$SUM"; then
    pass "I: schema v1 fields + byte-stability (no timestamps)"
else
    badl "I: schema check failed (see above)"
fi

# ---- verdict -------------------------------------------------------------------------------
note
if [ "$fail" -eq 0 ] && [ "$unavail" -eq 0 ]; then
    note "RUNNER VERDICT: PASS — D2 build surface, D3 reports, D7 commands verified."
    rc=0
elif [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL — see FAIL lines above."
    rc=1
else
    note "RUNNER VERDICT: PARTIAL — UNAVAILABLE sections present (not passes)."
    rc=1
fi
exit "$rc"