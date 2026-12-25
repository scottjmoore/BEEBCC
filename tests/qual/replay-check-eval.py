#!/usr/bin/env python3
"""BeebCC M9.2 — clean-replay checker for schema-2 observation streams.

Same discipline as tests/qual/replay-check.py (M9.1) but for the M9.2
record shape: STABLE fields compared across two streams; schema != 2
records are rejected (the M9.1 checker's field list does not apply to
schema 2 — a separate checker is required, not a vacuous field diff).

M9 corrective F05 (v1.0.27): evidence is VALIDATED BEFORE comparison
(tests/qual/replay-validate.py — required-field set codified from the
obs-eval.py emitter + PLAN §3.3, the 30-field set = 29 stable + seed,
plus identity). Rejects (rc=2, pre-declared diagnostics — never a
crash/traceback): empty / whitespace-only streams; missing mandatory
fields; invalid field types; unsupported schemas; duplicate (case,
config) records; stream-level identity inconsistencies (run /
manifest / corpus_version); cross-stream generator/execution identity
incompatibility; and — with --manifest — incompleteness against the
declared run manifest. Two equally-broken sets never establish a
successful replay. Replay IDENTITY is distinct from test SUCCESS: a
faithful replay of a FAILED run is IDENTICAL rc=0 by design.

Usage: replay-check-eval.py --of OLD/observations.jsonl --new NEW/observations.jsonl
                            [--manifest MANIFEST.json]
Exit: 0 = IDENTICAL, 1 = DRIFT (fields listed), 2 = usage/parse/evidence
validation failure (REJECT).
"""

import argparse
import importlib.util
import os
import sys

SCHEMA = 2

STABLE = [
    "case", "category", "expr_c", "config", "corpus_version", "rule",
    "case_type", "case_value", "expected_hex", "observed_hex", "verdict",
    "opt_requested", "lto_requested", "opt_effective", "lto_effective",
    "adapter_status", "file_size_bytes", "steps", "cycles",
    "fixture_sha256", "corpus_sha256", "bin_sha256", "manifest_sha256",
    "linker_sha256", "revision", "completion", "limit_steps",
    "oracle_version", "frame_len",
    # M9.4: seed is a stable field for seeded corpora (N/A elsewhere —
    # .get() yields the same value on both sides; no drift for old runs)
    "seed",
]

_spec = importlib.util.spec_from_file_location(
    "replay_validate",
    os.path.join(os.path.dirname(os.path.abspath(__file__)),
                 "replay-validate.py"))
rv = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rv)


def _reject(errors):
    for e in errors:
        print("REPLAY-ERROR: %s" % e)
    print("REPLAY: REJECT — evidence invalid (%d diagnostic(s)); "
          "comparison not performed" % len(errors))
    return 2


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--of", required=True)
    ap.add_argument("--new", required=True)
    ap.add_argument("--manifest", default=None,
                    help="declared run manifest (independent expectation "
                         "of record_count + cases); without it, evidence "
                         "completeness is UNVERIFIED (loudly marked)")
    args = ap.parse_args(argv)

    try:
        old, errs = rv.validate_stream(args.of, SCHEMA, rv.S2_REQUIRED)
        if errs:
            return _reject(errs)
        new, errs = rv.validate_stream(args.new, SCHEMA, rv.S2_REQUIRED)
        if errs:
            return _reject(errs)
        errs = rv.cross_identity_errors(old, new, rv.S2_CROSS_IDENTITY)
        if errs:
            return _reject(errs)
        if args.manifest:
            man, merrs = rv.load_manifest(args.manifest)
            if merrs:
                return _reject(merrs)
            merrs = (rv.manifest_errors(man, old, "old")
                     + rv.manifest_errors(man, new, "new"))
            if merrs:
                return _reject(merrs)
    except Exception as ex:            # last resort: never a traceback
        print("REPLAY-ERROR: UNEXPECTED-ERROR:%s: %s"
              % (type(ex).__name__, ex))
        return 2

    if len(old) != len(new):
        print("DRIFT — record count %d vs %d" % (len(old), len(new)))
        return 1

    diffs = []
    for i, (a, b) in enumerate(zip(old, new)):
        for k in STABLE:
            if a.get(k) != b.get(k):
                diffs.append("rec%d.%s: %r != %r" % (i, k, a.get(k), b.get(k)))
    if diffs:
        print("DRIFT — %d field difference(s):" % len(diffs))
        for d in diffs[:20]:
            print("  " + d)
        return 1
    print("IDENTICAL — %d records × %d stable fields"
          % (len(old), len(STABLE)))
    if args.manifest:
        print("REPLAY: completeness verified against manifest")
    else:
        print("REPLAY-WARN: COMPLETENESS: UNVERIFIED (no --manifest)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))