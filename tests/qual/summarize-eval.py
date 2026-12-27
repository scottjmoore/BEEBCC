#!/usr/bin/env python3
"""BeebCC M9.2 — summary + aggregate verdict writer (§3.3/§3.4; schema 2).

Reads the observation stream (schema 2 ONLY — other schemas rejected),
negative-control results and (optionally) the replay result; writes the
human summary and the single verdict line.

M9-F09 (v1.0.39): fail-closed completeness validation via the shared
tests/qual/evidence-validate.py contract BEFORE any verdict: structural
validation, run/revision identity, semantic consistency (a PASS string
alone is insufficient), execution-scope completeness against the
pre-execution --manifest (required), and negative-control completeness
(every expected NC exactly once, all DETECTED; SKIPPED only under a
declared quota stop). Empty/duplicate/missing/unexpected evidence is
FAIL, never PASS. Quota stops (extra unrun>0 or quota-stop set) are
PARTIAL in partial-scope mode, distinguishable from evidence loss.

Verdict precedence (§3.4): FAIL > PARTIAL > PASS.
  FAIL    (exit 1) — validation error, any comparison FAIL, any
            negative control NOT detected/NOT run, any replay DRIFT.
  PARTIAL (exit 3) — declared quota stop with no failed checks.
  PASS    (exit 0) — every required check completed and validated.
"""

import argparse
import importlib.util
import os
import sys
from datetime import datetime, timezone

_here = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "evidence_validate", os.path.join(_here, "evidence-validate.py"))
ev = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ev)

SCHEMA = 2


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--obs", required=True)
    ap.add_argument("--negctl", required=True)
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--rev", required=True)
    ap.add_argument("--dirty", required=True)
    ap.add_argument("--limit", type=int, required=True)
    ap.add_argument("--ev-dir", required=True)
    ap.add_argument("--build-dir", required=True)
    ap.add_argument("--manifest", required=True,
                    help="pre-execution plan manifest (required: no "
                         "manifest, no completeness claim)")
    ap.add_argument("--corpus", default=None,
                    help="corpus JSON (PR-J D-6: binds every record to "
                         "the authoritative corpus + oracle re-derivation "
                         "of expected_hex and the canonical frame length; "
                         "without it the semantic/corpus binding is "
                         "explicitly NOT verified and the summary says so)")
    ap.add_argument("--expected-negctl", default="NC1,NC2,NC3,NC4,NC5,NC6,NC7")
    ap.add_argument("--replay-file", default="")
    ap.add_argument("--ledger-count", type=int, default=0)
    ap.add_argument("--work", default="M9.2")
    ap.add_argument("--verdict-prefix", default="QUAL-EVAL")
    ap.add_argument("--extra", action="append", default=[])
    args = ap.parse_args(argv)
    extra = {}
    for kv in args.extra:
        if "=" not in kv:
            print("SUMMARY-ERROR: --extra %r not KEY=VALUE" % kv)
            return 2
        k, v = kv.split("=", 1)
        extra[k] = v
    quota_stop = bool(extra.get("unrun", "0") not in ("0", "")
                      or extra.get("quota-stop", "none") not in ("", "none"))

    def fail_validation(errors, kind):
        for e in errors:
            print("SUMMARY-ERROR: %s" % e)
        print("%s VERDICT: FAIL — %s validation failed (%d diagnostic(s)); "
              "no PASS on incomplete/invalid evidence"
              % (args.verdict_prefix, kind, len(errors)))
        return 1

    recs, build_recs, errors = ev.validate_summary_stream(
        args.obs, SCHEMA, ev.rv.S2_REQUIRED, args.run_id, args.rev)
    # Declared quota stop before ANY execution: an empty stream is the
    # published unrun state (PARTIAL), not evidence loss. Any other
    # error, or a quota stop with build failures, remains FAIL.
    if quota_stop and len(errors) == 1 and errors[0].startswith(
            "EMPTY-EVIDENCE") and not build_recs:
        recs, errors = [], []
    if errors:
        return fail_validation(errors, "evidence")
    man, merrs = ev.load_manifest_checked(args.manifest)
    if merrs:
        return fail_validation(merrs, "manifest")
    scope_errors = ev.validate_manifest_scope(man, recs, partial=quota_stop)
    if scope_errors:
        return fail_validation(scope_errors, "manifest-scope")
    # PR-J D-6/D-2 adjacent: corpus + oracle binding when a corpus is
    # declared (never a silent skip — the summary states the state).
    if args.corpus:
        cerrs = ev.validate_corpus_binding(man, recs, args.corpus)
        if cerrs:
            return fail_validation(cerrs, "corpus-binding")
    expected_nc = [x for x in args.expected_negctl.split(",") if x]
    detected, skipped, nc_errors = ev.validate_negctl(
        args.negctl, expected_nc, quota_stop=quota_stop)
    if nc_errors:
        return fail_validation(nc_errors, "negative-controls")

    comparisons = recs
    fail_recs = [r for r in recs if r.get("verdict") == "FAIL"]
    replay_state = "not-run (separate recorded invocation: see replay-command.txt)"
    replay_bad = False
    if args.replay_file:
        try:
            content = open(args.replay_file).read().strip()
        except OSError:
            content = "REPLAY-ERROR (result file unreadable)"
        replay_state = content
        replay_bad = not content.startswith("IDENTICAL")

    expressions = len({r.get("case") for r in comparisons})
    configs = len({r.get("config") for r in recs if r.get("config")})
    npass = sum(1 for r in comparisons if r.get("verdict") == "PASS")
    ncmp = len(comparisons)
    print("# BeebCC %s qual summary — run %s — %s"
          % (args.work, args.run_id,
             datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")))
    print("# revision %s (dirty=%s) — step limit %d" % (args.rev, args.dirty, args.limit))
    print("# evidence: %s — build products: %s" % (args.ev_dir, args.build_dir))
    print("# completeness: manifest %s plan %s expected %d records "
          "(partial-scope=%s)" % (args.manifest, man.get("plan"),
                                  man.get("record_count"), quota_stop))
    print("# contract + pre-declared diagnostics: tests/qual/README.md (M9.2)")
    if args.corpus:
        print("# corpus-binding: VERIFIED — corpus file hash == manifest "
              "corpus.sha256; case/type/value/expected_hex bound to the "
              "corpus + oracle re-derivation; frame_len == canonical "
              "corpus-derived length (%s)" % args.corpus)
    else:
        print("# corpus-binding: NOT-RUN (no --corpus) — corpus/semantic "
              "binding UNVERIFIED (explicit limitation; encoding, counter "
              "and frame-uniformity checks still applied)")
    try:
        for l in open(args.negctl):
            if l.strip():
                print("# " + l.rstrip("\n"))
    except OSError:
        pass
    print("# REPLAY: %s" % replay_state)
    for k in sorted(extra):
        print("# extra: %s=%s" % (k, extra[k]))
    for r in fail_recs[:10]:
        print("# FAIL record: case=%s config=%s expected=%s observed=%s adapter=%s"
              % (r.get("case"), r.get("config"), r.get("expected_hex"),
                 r.get("observed_hex"), r.get("adapter_status")))
    # F-QA2 + D-3 (PR-K): ONE counting definition across all summarizers:
    # programs = compiled program instances = manifest batch_count x
    # distinct executed configs (one fixture per batch; schema-1/legacy
    # manifests predate batch_count and fall back to 1). configs =
    # executed (distinct observed); attempted-configs = configs DECLARED
    # by the manifest (v2/v3), else the observed count (they diverge
    # only under a quota stop). expressions = distinct executed cases;
    # comparisons = total. Historical records are never rewritten.
    # QA-PRK finding (LOW): mirror summarize.py's defensive guard — a
    # malformed legacy v1 batch_count (non-int / bool / <1, e.g. "x" or
    # 0) falls back to 1 batch instead of crashing (%d TypeError) or
    # publishing a nonsensical programs=0. v2/v3 loaders already pin
    # batch_count to int == len(batches) >= 1, so this changes nothing
    # on the production path.
    _bc = man.get("batch_count")
    _batch_count = _bc if (isinstance(_bc, int) and not isinstance(_bc, bool)
                           and _bc >= 1) else 1
    programs = _batch_count * configs
    declared = man.get("configs")
    attempted = len(declared) if isinstance(declared, list) and declared \
        else configs
    print("# unique: programs=%d expressions=%d configs=%d attempted-configs=%d "
          "comparisons=%d checks=%d negative-controls=%d/%d ledger-cases=%d"
          % (programs, expressions, configs, attempted, ncmp, ncmp,
             len(detected), len(expected_nc), args.ledger_count))

    if fail_recs or build_recs or replay_bad:
        print("%s VERDICT: FAIL — comparisons %d/%d PASS; negative "
              "controls %d/%d detected; replay: %s"
              % (args.verdict_prefix, npass, ncmp, len(detected),
                 len(expected_nc), replay_state))
        return 1
    if quota_stop:
        print("%s VERDICT: PARTIAL — quota stop: unrun=%s (completed=%s, "
              "rejected=%s); incomplete by design, NOT a pass"
              % (args.verdict_prefix, extra.get("unrun"),
                 extra.get("completed", "?"), extra.get("rejected", "?")))
        return 3
    print("%s VERDICT: PASS — %d/%d comparisons PASS (%d configs × %d "
          "executed expressions); negative controls %d/%d detected; "
          "replay: %s"
          % (args.verdict_prefix, npass, ncmp, configs, expressions,
             len(detected), len(expected_nc), replay_state))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
