#!/bin/sh
# tests/driver/run-inf.sh — owner-directive .inf sidecar + disc-less runner.
#
# Covers:
#   A. -o FILE.bin is first-class and disc-less: no mkssd/mkadfs/beebdisc
#      invocation; FILE.inf and the mmb consumable FILE.bin.inf exist;
#      beebdisc read_inf parses them; CRC-16/CCITT-FALSE recomputation
#      matches the exact file bytes; beebdisc package round-trips the
#      payload with load/exec and read-back.
#   B. disc builds emit sidecars alongside the artifacts but the .ssd
#      and .adl bytes remain identical to the pre-change golden hashes.
#   C. -o FILE.rom is disc-less; its sidecar uses the driver's actual
#      &8000+header-end payload placement (workspace-independent).
#
# Exit conventions (repo doctrine): 0 PASS / 1 FAIL / 3 PARTIAL
# (recorded UNAVAILABLE, never a pass). Builder-only: no emulator legs.
# Usage: sh tests/driver/run-inf.sh < /dev/null  (override: INF_RUN=...)
set -u
ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
BEEBDISC="$ROOT/tools/beebdisc.py"
MKSSD="$ROOT/tools/mkssd.py"
MKROM="$ROOT/tools/mkrom.py"
GOLDEN="$ROOT/tests/driver/inf-golden-sha256.txt"
HELLO="$ROOT/tests/m1/hello.c"
LANGROM="$ROOT/tests/rom/lang-hello.c"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${INF_RUN:-/tmp/opencode/beebcc-check/inf-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"

fail=0
unavail=0
# Verdicts go to BOTH stdout and summary.txt (repo convention: the m3
# suite classifier + runner consumers parse stdout; the >/dev/null form
# made this runner silent — caught on director review 2026-12-20).
note() { printf '%s\n' "$@" | tee -a "$SUM"; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

bc() {
    python3 "$DRIVER" "$@" < /dev/null > "$RUN/.last-driver.txt" 2>&1
}
bd() {
    python3 "$BEEBDISC" "$@" < /dev/null > "$RUN/.last-beebdisc.txt" 2>&1
}

no_disc_tools() {
    # $1 = build log. The disc-less requirement is about invocation, not
    # merely user intent: a successful build containing any disc-builder
    # command line fails this check.
    if grep -Eiq 'mkssd|mkadfs|beebdisc' "$1"; then
        badl "$2: disc tool invoked on disc-less path"
        grep -Ein 'mkssd|mkadfs|beebdisc' "$1" | sed 's/^/   /' >> "$SUM"
        return 1
    fi
    pass "$2: no disc tool invoked"
    return 0
}

check_inf() {
    # $1 .inf path, $2 described file, $3 expected Filename,
    # $4 expected load hex, $5 expected exec hex.
    python3 - "$ROOT/tools/beebdisc.py" "$1" "$2" "$3" "$4" "$5" <<'PY'
import importlib.util
import sys

bd_path, inf_path, described, want_name, want_load, want_exec = sys.argv[1:7]
spec = importlib.util.spec_from_file_location("beebdisc", bd_path)
bd = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bd)
got = bd.read_inf(inf_path)
if got is None:
    raise SystemExit(f"{inf_path}: read_inf returned None")
name, load, exe, locked, crc = got
with open(described, "rb") as fh:
    data = fh.read()
calc = 0xFFFF
for byte in data:
    calc ^= byte << 8
    for _ in range(8):
        calc = ((calc << 1) ^ 0x1021) & 0xFFFF if calc & 0x8000 \
            else (calc << 1) & 0xFFFF
if name != want_name:
    raise SystemExit(f"{inf_path}: Filename {name!r} != {want_name!r}")
if load != int(want_load, 16):
    raise SystemExit(f"{inf_path}: load {load:#010x} != {want_load}")
if exe != int(want_exec, 16):
    raise SystemExit(f"{inf_path}: exec {exe:#010x} != {want_exec}")
if locked:
    raise SystemExit(f"{inf_path}: unexpected Locked flag")
if crc != f"{calc:04X}":
    raise SystemExit(f"{inf_path}: CRC {crc} != recomputed {calc:04X}")
PY
}

{
    echo "# .inf / disc-less runner — $(date -u +%FT%TZ)"
    echo "# Driver: driver/beebcc.py; consumer: tools/beebdisc.py"
    echo "# Run dir: $RUN"
    echo "# Verdict lines: PASS / FAIL / UNAVAILABLE."
} >> "$SUM"

if [ ! -x "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang" ]; then
    unav "pinned toolchain not bootstrapped — all build legs unavailable"
    note "RUNNER VERDICT: PARTIAL (exit 3)"
    exit 3
fi

# ---- A. disc-less .bin + mmb round trip ---------------------------------------
note
note "== A. -o FILE.bin: disc-less, sidecars, CRC, beebdisc round trip =="
mkdir -p "$RUN/a"
if bc -mtarget=model-b -mmode=7 -Os "$HELLO" -o "$RUN/a/hello.bin" \
    > "$RUN/a/build.log" 2>&1; then
    ok=1
    pass "A1: disc-less .bin build succeeded"
    no_disc_tools "$RUN/a/build.log" "A1" || ok=0
    for f in hello.bin hello.inf hello.bin.inf; do
        [ -s "$RUN/a/$f" ] || { ok=0; badl "A1: missing/empty $f"; }
    done
    if [ "$ok" = 1 ]; then
        check_inf "$RUN/a/hello.inf" "$RUN/a/hello.bin" HELLO 1900 1900 \
            && pass "A2: hello.inf parsed; CRC-16/CCITT-FALSE truthful; load=exec=&1900" \
            || badl "A2: hello.inf parse/CRC/identity check failed"
        cmp -s "$RUN/a/hello.inf" "$RUN/a/hello.bin.inf" \
            && pass "A3: mmb-consumable hello.bin.inf matches FILE.inf twin" \
            || badl "A3: hello.bin.inf twin mismatch"
    fi
    if bd blank -o "$RUN/a/pkg.ssd" -t PKG && \
       bd package "$RUN/a/pkg.ssd" "$RUN/a/hello.bin" && \
       bd info "$RUN/a/pkg.ssd" && \
       grep -qF '$.HELLO        001900 001900 00006E 001' "$RUN/.last-beebdisc.txt" && \
       python3 "$MKSSD" read "$RUN/a/pkg.ssd" --tracks 40 \
           > "$RUN/a/read.txt" 2>&1 && \
       grep -q "READ VERDICT: OK" "$RUN/a/read.txt"; then
        pass "A4: beebdisc package consumed sidecar; info + mkssd read-back OK"
    else
        badl "A4: beebdisc package/info/read-back failed"
        sed 's/^/   /' "$RUN/.last-beebdisc.txt" >> "$SUM"
    fi
else
    badl "A1: disc-less .bin build failed"
    sed 's/^/   /' "$RUN/a/build.log" >> "$SUM"
fi
if bc -mtarget=model-b -mmode=7 -Os -mload-base=0x2000 "$HELLO" \
      -o "$RUN/a/override.bin" > "$RUN/a/override.log" 2>&1; then
    no_disc_tools "$RUN/a/override.log" "A5" || true
    check_inf "$RUN/a/override.inf" "$RUN/a/override.bin" OVERRIDE 2000 2000 \
        && pass "A5: -mload-base=0x2000 flows into sidecar load/exec" \
        || badl "A5: -mload-base sidecar identity wrong"
else
    badl "A5: -mload-base .bin build failed"
    sed 's/^/   /' "$RUN/a/override.log" >> "$SUM"
fi

# ---- B. disc sidecars alongside; disc bytes unchanged --------------------------
note
note "== B. disc builds: sidecars alongside, disc bytes byte-identical =="
mkdir -p "$RUN/b"
if bc -mtarget=model-b -mmode=7 -O0 "$HELLO" \
      -o "$RUN/b/hello-O0-ssd.ssd" > "$RUN/b/ssd.log" 2>&1 && \
   bc -mtarget=master128 -mmode=7 -O0 "$HELLO" \
      -o "$RUN/b/hello-O0-adl.adl" > "$RUN/b/adl.log" 2>&1; then
    ok=1
    pass "B1: DFS + ADFS builds succeeded with sidecars"
    for f in hello-O0-ssd.ssd hello-O0-ssd.inf hello-O0-ssd.img.inf \
             hello-O0-adl.adl hello-O0-adl.inf hello-O0-adl.img.inf; do
        [ -s "$RUN/b/$f" ] || { ok=0; badl "B1: missing/empty $f"; }
    done
    if [ "$ok" = 1 ]; then
        check_inf "$RUN/b/hello-O0-ssd.img.inf" "$RUN/b/hello-O0-ssd.img" \
            HELLO-O 1900 1900 \
            && pass "B2: DFS payload sidecar parsed; CRC truthful; load=exec=&1900" \
            || badl "B2: DFS sidecar check failed"
        check_inf "$RUN/b/hello-O0-adl.img.inf" "$RUN/b/hello-O0-adl.img" \
            HELLO-O0-A 0E00 0E00 \
            && pass "B3: ADFS payload sidecar parsed; CRC truthful; load=exec=&E00" \
            || badl "B3: ADFS sidecar check failed"
    fi
    if (cd "$RUN/b" && grep -v '^#' "$GOLDEN" | sha256sum -c - \
            > "$RUN/b/golden.txt" 2>&1); then
        pass "B4: pre-change golden disc hashes unchanged (SSD + ADFS)"
    else
        badl "B4: disc bytes differ from pre-change golden"
        sed 's/^/   /' "$RUN/b/golden.txt" >> "$SUM"
    fi
else
    badl "B1: disc build failed"
    sed 's/^/   /' "$RUN/b/ssd.log" "$RUN/b/adl.log" >> "$SUM"
fi

# ---- C. disc-less .rom + placement sidecar -------------------------------------
note
note "== C. -o FILE.rom: disc-less, sidecar at actual payload placement =="
mkdir -p "$RUN/c"
if bc -mtarget=master128 -O0 "$LANGROM" -o "$RUN/c/lang.rom" \
      > "$RUN/c/build.log" 2>&1; then
    ok=1
    pass "C1: disc-less .rom build succeeded"
    no_disc_tools "$RUN/c/build.log" "C1" || ok=0
    for f in lang.rom lang.inf lang.rom.inf; do
        [ -s "$RUN/c/$f" ] || { ok=0; badl "C1: missing/empty $f"; }
    done
    off=$(python3 "$MKROM" offset -t LANG 2>/dev/null || echo 0)
    exp=$(printf '%08X' $((0x8000 + off)))
    if [ "$ok" = 1 ]; then
        check_inf "$RUN/c/lang.inf" "$RUN/c/lang.rom" LANG "$exp" "$exp" \
            && pass "C2: ROM sidecar parsed; CRC truthful; load=exec actual payload &$(printf '%04X' $((0x8000 + off)))" \
            || badl "C2: ROM sidecar check failed"
        cmp -s "$RUN/c/lang.inf" "$RUN/c/lang.rom.inf" \
            && pass "C3: mmb-consumable lang.rom.inf matches FILE.inf twin" \
            || badl "C3: lang.rom.inf twin mismatch"
    fi
else
    badl "C1: disc-less .rom build failed"
    sed 's/^/   /' "$RUN/c/build.log" >> "$SUM"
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
