#!/usr/bin/env python3
"""BeebCC M9.1 — clean-replay checker (recorded command + fresh output dir).

Compares two observation streams on STABLE fields (everything except run
identity, cwd and dirty-tree count). Deterministic builds make steps,
cycles and binary hashes stable too — any drift is a real regression
signal, not noise.

M9 corrective F05 (v1.0.27): evidence is VALIDATED BEFORE comparison
(tests/qual/replay-validate.py — required-field set codified from the
obs.py emitter + PLAN §3.3, 21 stable fields + identity). Rejects
(rc=2, pre-declared diagnostics — never a crash/traceback): empty /
whitespace-only streams; missing mandatory fields; invalid field
types; unsupported schemas; duplicate (case, config) records;
stream-level identity inconsistencies (run / manifest); cross-stream
execution-identity incompatibility; and — with --manifest —
incompleteness against the declared run manifest. Two equally-broken
sets never establish a successful replay. Replay IDENTITY (same bytes
= same evidence) is distinct from test SUCCESS (verdict): a faithful
replay of a FAILED run is IDENTICAL rc=0 by design.

Usage: replay-check.py --of OLD/observations.jsonl --new NEW/observations.jsonl
                       [--manifest MANIFEST.json]
Exit: 0 = IDENTICAL, 1 = DRIFT (fields listed), 2 = usage/parse/evidence
validation failure (REJECT).
"""

import argparse
import importlib.util
import os
import sys

STABLE = [
    "case", "config", "opt_requested", "lto_requested", "opt_effective",
    "lto_effective", "expected_ascii", "observed_ascii", "verdict",
    "adapter_status", "file_size_bytes", "steps", "cycles",
    "fixture_sha256", "bin_sha256", "manifest_sha256", "linker_sha256",
    "revision", "completion", "limit_steps", "oracle_version",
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
        old, errs = rv.validate_stream(args.of, 1, rv.S1_REQUIRED)
        if errs:
            return _reject(errs)
        new, errs = rv.validate_stream(args.new, 1, rv.S1_REQUIRED)
        if errs:
            return _reject(errs)
        errs = rv.cross_identity_errors(old, new, rv.S1_CROSS_IDENTITY)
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
    print("IDENTICAL — %d records × %d stable fields" % (len(old), len(STABLE)))
    if args.manifest:
        print("REPLAY: completeness verified against manifest")
    else:
        print("REPLAY-WARN: COMPLETENESS: UNVERIFIED (no --manifest)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))