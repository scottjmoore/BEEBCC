#!/usr/bin/env python3
"""BeebCC M9.2 — clean-replay checker for schema-2 observation streams.

Same discipline as tests/qual/replay-check.py (M9.1) but for the M9.2
record shape: STABLE fields compared across two streams; schema != 2
records are rejected (the M9.1 checker's field list does not apply to
schema 2 — a separate checker is required, not a vacuous field diff).

Usage: replay-check-eval.py --of OLD/observations.jsonl --new NEW/observations.jsonl
Exit: 0 = IDENTICAL, 1 = DRIFT (fields listed), 2 = usage/parse problem.
"""

import argparse
import json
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


def load(path):
    recs = []
    with open(path) as fh:
        for line in fh:
            line = line.strip()
            if line:
                rec = json.loads(line)
                if rec.get("schema") != SCHEMA:
                    print("REPLAY-ERROR: record schema %r != %d"
                          % (rec.get("schema"), SCHEMA))
                    sys.exit(2)
                recs.append(rec)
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
    print("IDENTICAL — %d records × %d stable fields"
          % (len(old), len(STABLE)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))