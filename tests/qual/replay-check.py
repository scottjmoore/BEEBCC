#!/usr/bin/env python3
"""BeebCC M9.1 — clean-replay checker (recorded command + fresh output dir).

Compares two observation streams on STABLE fields (everything except run
identity, cwd and dirty-tree count). Deterministic builds make steps,
cycles and binary hashes stable too — any drift is a real regression
signal, not noise.

Usage: replay-check.py --of OLD/observations.jsonl --new NEW/observations.jsonl
Exit: 0 = IDENTICAL, 1 = DRIFT (fields listed), 2 = usage/parse problem.
"""

import argparse
import json
import sys

STABLE = [
    "case", "config", "opt_requested", "lto_requested", "opt_effective",
    "lto_effective", "expected_ascii", "observed_ascii", "verdict",
    "adapter_status", "file_size_bytes", "steps", "cycles",
    "fixture_sha256", "bin_sha256", "manifest_sha256", "linker_sha256",
    "revision", "completion", "limit_steps", "oracle_version",
]


def load(path):
    recs = []
    with open(path) as fh:
        for line in fh:
            line = line.strip()
            if line:
                recs.append(json.loads(line))
    return recs


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--of", required=True)
    ap.add_argument("--new", required=True)
    args = ap.parse_args(argv)

    try:
        old, new = load(args.of), load(args.new)
    except (OSError, ValueError) as e:
        print("REPLAY-ERROR: %s" % e)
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
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))