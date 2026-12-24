#!/bin/sh
# BeebCC §14.3 — rebuilt reference artifacts + AUTOMATIC digest-length check.
#
# Rebuilds the four golden artifacts (BEEBCC-Development-Plan.md §14.3
# table) from tests/m1/hello.c with the repository driver, each in an
# ISOLATED fresh directory, and verifies sha256 against the recorded
# values.
#
# AUTOMATIC digest-length check (§14.3 erratum): every recorded golden
# digest MUST be exactly 64 lowercase hex characters BEFORE comparison.
# A 63-character transcription once rode into docs/progress.md (v1.0.18
# entry, rom digest ending 524200e85d; the true digest ends 5242200e85d —
# verified by independent rebuild 2026-12-24, see the dated erratum in
# docs/progress.md). The historical line is preserved; this registry
# carries the verified digests and this check rejects any future
# short/long/malformed digest.
#
# Verdict: GOLDEN VERDICT: PASS / FAIL. Exit 0 / 1.
set -u
export PYTHONDONTWRITEBYTECODE=1

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd) || exit 2
DRIVER="$ROOT/driver/beebcc.py"
SRC="$ROOT/tests/m1/hello.c"

RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$$"
OUT="$ROOT/build/qual-goldens/$RUN_ID"
if [ -d "$OUT" ] && [ -n "$(ls -A "$OUT" 2>/dev/null)" ]; then
    echo "check-goldens: REFUSED destructive reuse of $OUT" >&2; exit 2
fi
mkdir -p "$OUT" || exit 2

# name | extension | recipe options | recorded sha256 (must be 64 hex)
GOLDENS="
hello.bin|bin|-mtarget=model-b -mmode=7|04e77de0391f0959f6dfa6412857d25f0b1c458921f3168c10817e2a91bc8906
hello.ssd|ssd|-mtarget=model-b -mmode=7|14cf8f9a9c7310f4ae2ae673bf64dfca69413509593dd13570ba778bfcf1b40f
hello.adl|adl|-mtarget=master128 -mmode=7|1f39fed728a8e8b7dad2e501a1d6c2affa70a521470b1d7661efa6b37acd79fa
hello.rom|rom|-mtarget=master128 -mrom-workspace=0x4000:0x4000|1822e3acf97dd1d91cbe9135e7a04322c307886c684ab43441e6a5242200e85d
"

fail=0
LOG="$OUT/check-goldens.log"
{
    echo "# BeebCC §14.3 golden rebuild — run $RUN_ID — $(date -u +%FT%TZ)"
    echo "# source: tests/m1/hello.c @ $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown); -O0; isolated fresh dir per build"
} > "$LOG"

report() { echo "$1" | tee -a "$LOG"; }

GOLDEN_FILE="$OUT/goldens.txt"
printf '%s\n' "$GOLDENS" > "$GOLDEN_FILE"

while IFS='|' read -r name ext opts digest; do
    [ -n "$name" ] || continue

    # AUTOMATIC length check: 64 lowercase hex chars — reject before compare
    if [ ${#digest} -ne 64 ] || ! echo "$digest" | grep -q '^[0-9a-f]\{64\}$'; then
        report "FAIL $name: recorded digest is not 64 lowercase hex chars (len=${#digest}) — §14.3 erratum guard"
        fail=1
        continue
    fi

    d="$OUT/$name"
    mkdir -p "$d" || { report "FAIL $name: mkdir"; fail=1; continue; }
    cp "$SRC" "$d/hello.c" || { report "FAIL $name: copy"; fail=1; continue; }
    # shellcheck disable=SC2086
    ( cd "$d" && python3 "$DRIVER" $opts -O0 hello.c -o "hello.$ext" ) \
        > "$d/build.log" 2>&1
    if [ $? -ne 0 ] || [ ! -s "$d/hello.$ext" ]; then
        report "FAIL $name: build (see $d/build.log)"
        fail=1
        continue
    fi
    got=$(sha256sum "$d/hello.$ext" | cut -d' ' -f1)
    if [ "$got" = "$digest" ]; then
        report "PASS $name: $got"
    else
        report "FAIL $name: DRIFT — got $got want $digest"
        fail=1
    fi
done < "$GOLDEN_FILE"

if [ $fail -ne 0 ]; then
    report "GOLDEN VERDICT: FAIL — see FAIL lines above"
    exit 1
fi
report "GOLDEN VERDICT: PASS — 4/4 rebuilt digests exact; length check 4/4 (64 hex)"
exit 0