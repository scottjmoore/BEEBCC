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
faithful replay of a FAILED run is IDENTICAL rc=0 by design — and is
labelled as reproducibility of the FAILURE, never a successful
qualification.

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
    "fixture_sha256", "batch_fixture_sha256", "batch_bin_sha256",
    "batch_id", "corpus_sha256", "bin_sha256", "manifest_sha256",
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
    ap.add_argument("--corpus", default=None,
                    help="corpus JSON (PR-J D-6: requires --manifest; "
                          "binds both sides to the authoritative corpus + "
                          "oracle re-derivation + canonical frame length)")
    args = ap.parse_args(argv)
    if args.corpus and not args.manifest:
        print("REPLAY-ERROR: --corpus requires --manifest (the corpus sha "
              "binding is declared by the manifest)")
        return 2

    try:
        old, errs = rv.validate_stream(args.of, SCHEMA, rv.S2_REQUIRED)
        if errs:
            return _reject(errs, "evidence structure (concept 1)")
        new, errs = rv.validate_stream(args.new, SCHEMA, rv.S2_REQUIRED)
        if errs:
            return _reject(errs, "evidence structure (concept 1)")
        errs = rv.cross_identity_errors(old, new, rv.S2_CROSS_IDENTITY)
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
            # PR-J D-6/D-2 adjacent: corpus + oracle binding (both
            # sides) when a corpus is declared — never a silent skip.
            corpus_state = "NOT-APPLICABLE (v1 manifest predates corpus identity)"
            if args.corpus and man.get("manifest_schema") in (2, 3):
                cerrs = rv.corpus_binding_errors(old + new, man,
                                                 args.corpus, SCHEMA)
                if cerrs:
                    return _reject(cerrs, "corpus binding")
                corpus_state = "VERIFIED — corpus sha + case/type/value/" \
                               "expected re-derivation + canonical frame " \
                               "length on BOTH sides (%s)" % args.corpus
        else:
            corpus_state = "NOT-RUN (no --corpus) — semantic/corpus " \
                           "binding UNVERIFIED (explicit limitation)"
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
    print("IDENTICAL — %d records × %d stable fields"
          % (len(old), len(STABLE)))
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
    print("REPLAY-CORPUS-BINDING: %s" % corpus_state)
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