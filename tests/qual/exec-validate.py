#!/usr/bin/env python3
"""BeebCC M9-F02 (Fix-B) — SHARED execution-contract validator.

Single source for the qualification runners' execution verdict (owner
contract, M9 corrective Fix-B): an execution counts as VALID only when
ALL of the following hold. Runners MUST capture the adapter return code
IMMEDIATELY (`rc=$?` as the very next statement) and pass it here — the
rc is NEVER reconstructed from JSON status.

  1. adapter evidence exists and is non-empty
  2. evidence parses as JSON (an object)
  3. schema + mandatory fields valid (status: string, captured_hex:
     valid even-length hex string; declared failure vocabulary only)
  4. adapter process returned success (the ACTUAL captured rc == 0)
  5. status is COMPLETE — every declared failure status (BRK /
     ILLEGAL opcode / UNRECOGNISED call / VECTOR-FETCH / STEP-LIMIT)
     is consumed, not just one class
  6. expected termination point reached (COMPLETE means PC reached the
     recorded __after_main boundary — the adapter only emits it there)
  7. no timeout, crash, illegal instruction or unexpected BRK (items
     4-5 consume the adapter's declared failure classes in full)
  8. observed frame complete (with --expected-len: observed byte length
     == expected; with --wrapped: E...!/45...21 framing intact)
  9. no configuration/batch silently omitted (batch mode: every batch
     produces valid evidence; a failed/missing batch FAILS the run)

Modes:
  A  --rc N --adapter-json PATH [--expected-len N] [--wrapped]
     one adapter execution (CPU runners: run-qual, run-qual-eval,
     run-corpus, run-optlevels, run-sweeps, run-reducer)
  B  --batches D1,D2,... --rcs R1,R2,... [--expected-len N] [--wrapped]
     batch-split runners (run-corpus600, run-random): per-batch evidence
     contract + concatenated total length. The concatenated frame is
     each batch's E/!-stripped captured_hex joined inside one E...!
     wrapper (obs-eval.py --batches discipline).
  C  --capture-file PATH --expected-frame-str STR [--count N]
     raw emulator capture (run-machine.sh, level E): file exists, is
     non-empty, and the expected frame occurs exactly --count times
     (default 1).

Output: on success one "EXEC-VALID" line on stdout; on failure one or
more pre-declared diagnostics "EXEC-DIAG: <CLASS>..." on stdout.
Exit codes: 0 = valid, 1 = invalid (execution contract violated),
2 = usage error. Never a pass on any violation (§3.4: FAIL; unavailable
is never a pass — a missing/empty/unparsable adapter artifact is
EVIDENCE-MISSING/EVIDENCE-MALFORMED, i.e. FAIL, not PARTIAL).

Declared adapter failure vocabulary (adapter-py65.py docstring):
  BRK executed at &PC / UNRECOGNISED call at &PC /
  ILLEGAL opcode &OP at &PC / ILLEGAL (image does not fit) /
  VECTOR-FETCH at &PC / STEP-LIMIT exhausted (N) — completion missing
"""

import argparse
import json
import re
import sys

# Mandatory fields every adapter record must carry (adapter-py65.py
# emits exactly these four; status/captured_hex are load-bearing).
MANDATORY = ("status", "captured_hex")

# Declared adapter statuses: COMPLETE + the failure-class prefixes the
# adapter documents. Anything else is UNDECLARED (schema violation —
# fail closed, never guess).
DECLARED_PREFIXES = (
    "BRK executed at &",
    "UNRECOGNISED call at &",
    "ILLEGAL",
    "VECTOR-FETCH at &",
    "STEP-LIMIT exhausted (",
)

WRAP_LO, WRAP_HI = "45", "21"          # 'E' ... '!' framing (batch runners)


def _fail(diags, cls, detail=""):
    diags.append("EXEC-DIAG: %s%s" % (cls, (" " + detail) if detail else ""))
    return False


def _validate_one(rc, path, diags, expected_len=None, wrapped=False):
    """Items 1-7 (+8 with expected_len/wrapped). Returns ok bool."""
    ok = True
    # 1. evidence exists and is non-empty
    try:
        with open(path, "r", errors="replace") as fh:
            text = fh.read()
    except OSError:
        return _fail(diags, "EVIDENCE-MISSING", path)
    if not text.strip():
        return _fail(diags, "EVIDENCE-MISSING", "%s (empty)" % path)
    # 2. parses as JSON object
    try:
        d = json.loads(text)
    except ValueError:
        return _fail(diags, "EVIDENCE-MALFORMED", path)
    if not isinstance(d, dict):
        return _fail(diags, "EVIDENCE-SCHEMA", "%s (not an object)" % path)
    # 3. schema + mandatory fields + declared vocabulary
    for k in MANDATORY:
        if k not in d:
            ok = _fail(diags, "EVIDENCE-SCHEMA", "%s missing field %s"
                       % (path, k)) and ok
    if not ok:
        return False
    status = d["status"]
    captured = d["captured_hex"]
    if not isinstance(status, str):
        return _fail(diags, "EVIDENCE-SCHEMA", "%s status not a string" % path)
    if status != "COMPLETE" and not any(
            status.startswith(p) for p in DECLARED_PREFIXES):
        return _fail(diags, "STATUS-UNDECLARED", "%s %r" % (path, status))
    if not isinstance(captured, str) or len(captured) % 2 != 0 \
            or not re.fullmatch(r"(?:[0-9a-fA-F]{2})*", captured):
        return _fail(diags, "EVIDENCE-SCHEMA",
                     "%s captured_hex not valid hex" % path)
    # 4. ACTUAL adapter rc (captured immediately by the runner)
    if rc != 0:
        ok = _fail(diags, "ADAPTER-RC", "%s rc=%d" % (path, rc)) and ok
    # 5-6. status COMPLETE (consumes EVERY declared failure class)
    if status != "COMPLETE":
        ok = _fail(diags, "STATUS-NOT-COMPLETE", "%s %s" % (path, status)) and ok
    # 8. frame complete
    observed_len = len(captured) // 2
    if expected_len is not None and observed_len != expected_len:
        ok = _fail(diags, "FRAME-LENGTH",
                   "%s observed %d expected %d"
                   % (path, observed_len, expected_len)) and ok
    if wrapped and (not captured.startswith(WRAP_LO)
                    or not captured.endswith(WRAP_HI)):
        ok = _fail(diags, "FRAME-UNWRAPPED", "%s" % path) and ok
    return ok


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--rc", type=int, default=None,
                    help="adapter process rc — capture IMMEDIATELY ($?)")
    ap.add_argument("--adapter-json", default=None)
    ap.add_argument("--batches", default=None,
                    help="comma-separated per-batch cfg dirs (mode B)")
    ap.add_argument("--rcs", default=None,
                    help="comma-separated per-batch adapter rcs (mode B)")
    ap.add_argument("--capture-file", default=None, help="mode C")
    ap.add_argument("--expected-frame-str", default=None,
                    help="expected frame as a literal string (mode C)")
    ap.add_argument("--expected-len", type=int, default=None,
                    help="expected observed frame length in bytes")
    ap.add_argument("--wrapped", action="store_true",
                    help="require E...!/45...21 framing")
    ap.add_argument("--count", type=int, default=1,
                    help="mode C: expected frame occurrence count")
    args = ap.parse_args(argv)

    diags = []

    if args.capture_file is not None:
        # ---- mode C: raw emulator capture ----
        if args.expected_frame_str is None:
            print("exec-validate: --capture-file requires "
                  "--expected-frame-str", file=sys.stderr)
            return 2
        frame = args.expected_frame_str.encode("ascii")
        try:
            with open(args.capture_file, "rb") as fh:
                data = fh.read()
        except OSError:
            _fail(diags, "CAPTURE-MISSING", args.capture_file)
            print("\n".join(diags))
            return 1
        if not data:
            _fail(diags, "CAPTURE-MISSING",
                  "%s (empty)" % args.capture_file)
            print("\n".join(diags))
            return 1
        n = data.count(frame)
        if n != args.count:
            _fail(diags, "CAPTURE-FRAME-COUNT",
                  "%s found %d expected %d"
                  % (args.capture_file, n, args.count))
            print("\n".join(diags))
            return 1
        print("EXEC-VALID capture %s (frame %d bytes x%d)"
              % (args.capture_file, len(frame), args.count))
        return 0

    # ---- modes A/B need the rc list ----
    if args.batches:
        if args.rcs is None:
            print("exec-validate: --batches requires --rcs", file=sys.stderr)
            return 2
        dirs = [d for d in args.batches.split(",") if d]
        rcs = [int(r) for r in args.rcs.split(",") if r != ""]
        if len(dirs) != len(rcs):
            print("exec-validate: --batches/--rcs length mismatch (%d/%d)"
                  % (len(dirs), len(rcs)), file=sys.stderr)
            return 2
        ok = True
        for d, r in zip(dirs, rcs):
            path = d.rstrip("/") + "/adapter.json"
            if not _validate_one(r, path, diags):
                ok = False
        # batch completeness (item 12): concatenated total length
        if ok and args.expected_len is not None:
            parts = []
            for d in dirs:
                try:
                    with open(d.rstrip("/") + "/adapter.json") as fh:
                        h = json.load(fh).get("captured_hex", "")
                except (OSError, ValueError):
                    parts = []
                    break
                if not (isinstance(h, str) and len(h) >= 4
                        and h[:2] == WRAP_LO and h[-2:] == WRAP_HI):
                    parts = []
                    break
                parts.append(h[2:-2])
            total = (2 + sum(len(p) // 2 for p in parts)) if parts else -1
            if total != args.expected_len:
                _fail(diags, "BATCH-TOTAL-LENGTH",
                      "concatenated %d expected %d"
                      % (total, args.expected_len))
                ok = False
        if not ok:
            print("\n".join(diags))
            return 1
        print("EXEC-VALID batches %d (total %d bytes)"
              % (len(dirs), args.expected_len
                 if args.expected_len is not None else -1))
        return 0

    # ---- mode A: single execution ----
    if args.rc is None or args.adapter_json is None:
        print("exec-validate: mode A requires --rc and --adapter-json "
              "(or --batches/--rcs, or --capture-file)", file=sys.stderr)
        return 2
    _validate_one(args.rc, args.adapter_json, diags,
                  expected_len=args.expected_len, wrapped=args.wrapped)
    if diags:
        print("\n".join(diags))
        return 1
    print("EXEC-VALID rc=0 status=COMPLETE %s" % args.adapter_json)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))