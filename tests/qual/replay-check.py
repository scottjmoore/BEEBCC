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
replay of a FAILED run is IDENTICAL rc=0 by design — and is labelled
as reproducibility of the FAILURE, never a successful qualification.

M9 corrective F07 (v1.0.35): manifests are VERSIONED. Legacy v1
({"record_count", "cases"}) is accepted under the compat policy but
establishes ONLY record-count + case-set completeness (labelled
LEGACY-V1); v2 declares the FULL execution scope (case×config
membership, per-config requested + effective opt/LTO settings, batch
plan, target/engine/seed/corpus identities, immutable inputs) and is
validated on BOTH sides. The three concepts — structural validity,
execution-scope completeness, replay identity — are reported
SEPARATELY: identical evidence can still be incomplete. Comparison is
key-aligned on (case, config) — record identities compared
consistently, membership order-insensitive (documented policy).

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


def _reject(errors, concept="evidence"):
    for e in errors:
        print("REPLAY-ERROR: %s" % e)
    print("REPLAY: REJECT — %s invalid (%d diagnostic(s)); "
          "comparison not performed" % (concept, len(errors)))
    return 2


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--of", required=True)
    ap.add_argument("--new", required=True)
    ap.add_argument("--manifest", default=None,
                    help="declared run manifest (manifest_schema 2: full "
                         "execution scope — case×config membership, "
                         "settings, batches, identities; legacy v1: "
                         "record-count + cases only, labelled LEGACY-V1); "
                         "without it, completeness is UNVERIFIED (loudly "
                         "marked — diagnostic only, not a release gate)")
    args = ap.parse_args(argv)

    try:
        old, errs = rv.validate_stream(args.of, 1, rv.S1_REQUIRED)
        if errs:
            return _reject(errs, "evidence structure (concept 1)")
        new, errs = rv.validate_stream(args.new, 1, rv.S1_REQUIRED)
        if errs:
            return _reject(errs, "evidence structure (concept 1)")
        errs = rv.cross_identity_errors(old, new, rv.S1_CROSS_IDENTITY)
        if errs:
            return _reject(errs, "cross-stream identity (concept 1)")
        scope_state = None
        if args.manifest:
            man, merrs = rv.load_manifest(args.manifest)
            if merrs:
                return _reject(merrs, "manifest structure (concept 2)")
            if man.get("manifest_schema") in (2, 3):
                merrs = rv.manifest_scope_errors(
                    man, [("old", old), ("new", new)])
                # v3 establishes provenance bindings; v2 is legacy scope
                # only (no linker/work/batch-attribution bindings).
                scope_state = "VERIFIED" if man.get("manifest_schema") == 3 \
                    else "LEGACY-V2"
            else:
                merrs = (rv.manifest_errors(man, old, "old")
                         + rv.manifest_errors(man, new, "new"))
                scope_state = "LEGACY-V1"
            if merrs:
                return _reject(merrs, "execution scope (concept 2)")
    except Exception as ex:            # last resort: never a traceback
        print("REPLAY-ERROR: UNEXPECTED-ERROR:%s: %s"
              % (type(ex).__name__, ex))
        return 2

    diffs, ident = rv.key_aligned_diffs(old, new, STABLE)
    if diffs is None:
        print("DRIFT — %s" % ident)
        return 1
    if diffs:
        print("DRIFT — %d field difference(s):" % len(diffs))
        for d in diffs[:20]:
            print("  " + d)
        return 1
    print("IDENTICAL — %d records × %d stable fields" % (len(old), len(STABLE)))
    # M9-F07: the three concepts, reported separately
    print("REPLAY-CONCEPT-1-STRUCTURE: VALID — old %d / new %d records "
          "(required fields, types, stream identity)"
          % (len(old), len(new)))
    if args.manifest:
        if scope_state == "VERIFIED":
            print("REPLAY-CONCEPT-2-SCOPE: VERIFIED — manifest v3 plan "
                  "%s: both sides satisfy the declared case×config "
                  "membership, config settings, batch plan, per-batch "
                  "fixture attribution and provenance bindings "
                  "(expected %d records/side)"
                  % (man["plan"], man["record_count"]))
        elif scope_state == "LEGACY-V2":
            print("REPLAY-CONCEPT-2-SCOPE: LEGACY-V2 — manifest v2 scope "
                  "checked (membership/settings/identities) but "
                  "provenance bindings (linker/work/per-batch fixture) "
                  "NOT enforced (pre-F10); not a complete-replay gate")
        else:
            print("REPLAY-CONCEPT-2-SCOPE: LEGACY-V1 — record-count + "
                  "case-set only; execution scope NOT verified (compat: "
                  "v1 predates manifest_schema)")
    else:
        print("REPLAY-CONCEPT-2-SCOPE: UNVERIFIED — no --manifest "
              "(standalone diagnostic comparison; cannot satisfy a "
              "complete-replay release gate)")
    print("REPLAY-CONCEPT-3-IDENTITY: IDENTICAL — key-aligned "
          "(case,config) comparison of stable fields")
    nf = rv.failed_verdict_count(old) + rv.failed_verdict_count(new)
    if nf:
        print("REPLAY-NOTE: %d FAIL verdict record(s) across sides — a "
              "faithful replay of a FAILED run establishes reproducibility "
              "of the FAILURE; it is not a successful qualification "
              "(verdicts are data)" % nf)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))