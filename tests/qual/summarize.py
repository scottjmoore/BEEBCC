#!/usr/bin/env python3
"""BeebCC M9.1 — summary + aggregate verdict writer (§3.3/§3.4).

Reads the observation stream, negative-control results and (optionally)
the replay result; writes the human summary and the single verdict line.

M9-F09 (v1.0.39): fail-closed completeness validation via the shared
tests/qual/evidence-validate.py contract BEFORE any verdict: structural
validation, run/revision identity, semantic consistency, negative-
control completeness, and — when --manifest is given — execution-scope
completeness. Without --manifest the pilot's completeness is
UNVERIFIED (labelled; PR-F adds the pilot manifest). Empty/duplicate/
missing/unexpected evidence is FAIL, never PASS.

Verdict precedence (§3.4): FAIL > PARTIAL > PASS.
  FAIL    (exit 1) — validation error, any comparison FAIL, any
            negative control NOT detected/NOT run, any replay DRIFT.
  PARTIAL (exit 3) — a declared quota stop with no failed checks.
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
    ap.add_argument("--manifest", default="")
    ap.add_argument("--expected-negctl", default="NC1,NC2,NC3,NC4,NC5,NC6,NC7")
    ap.add_argument("--replay-file", default="")
    args = ap.parse_args(argv)

    def fail_validation(errors, kind):
        for e in errors:
            print("SUMMARY-ERROR: %s" % e)
        print("QUAL VERDICT: FAIL — %s validation failed (%d diagnostic(s)); "
              "no PASS on incomplete/invalid evidence"
              % (kind, len(errors)))
        return 1

    recs, build_recs, errors = ev.validate_summary_stream(
        args.obs, 1, ev.rv.S1_REQUIRED, args.run_id, args.rev)
    if errors:
        return fail_validation(errors, "evidence")
    man = None
    if args.manifest:
        man, merrs = ev.load_manifest_checked(args.manifest)
        if merrs:
            return fail_validation(merrs, "manifest")
        scope_errors = ev.validate_manifest_scope(man, recs)
        if scope_errors:
            return fail_validation(scope_errors, "manifest-scope")
    expected_nc = [x for x in args.expected_negctl.split(",") if x]
    detected, _skipped, nc_errors = ev.validate_negctl(
        args.negctl, expected_nc)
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
    # D-3 (PR-K): ONE counting definition across all summarizers
    # (summarize-eval.py F-QA2 included):
    #   programs           = compiled program instances = batch_count x
    #                        distinct executed configs (one fixture per
    #                        batch; batch_count from the manifest, 1 for
    #                        legacy/no manifest — the M9.1 pilot compiled
    #                        one fixture per config, never a bare 1);
    #   configs            = executed configs (distinct observed);
    #   attempted-configs  = configs DECLARED by the manifest (v2/v3),
    #                        else the observed count (distinguishable
    #                        from executed under a quota stop);
    #   expressions        = distinct executed cases; comparisons = total.
    # Historical records are never rewritten (annotate, don't edit).
    batch_count = 1
    if isinstance(man, dict):
        bc = man.get("batch_count")
        if isinstance(bc, int) and not isinstance(bc, bool) and bc >= 1:
            batch_count = bc
    programs = batch_count * len({r.get("config") for r in recs
                                  if r.get("config")})
    expressions = len({r.get("case") for r in comparisons})
    configs = len({r.get("config") for r in recs if r.get("config")})
    declared = man.get("configs") if isinstance(man, dict) else None
    attempted = len(declared) if isinstance(declared, list) and declared \
        else configs
    npass = sum(1 for r in comparisons if r.get("verdict") == "PASS")
    ncmp = len(comparisons)
    print("# BeebCC M9.1 qual summary — run %s — %s"
          % (args.run_id, datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")))
    print("# revision %s (dirty=%s) — step limit %d" % (args.rev, args.dirty, args.limit))
    print("# evidence: %s — build products: %s" % (args.ev_dir, args.build_dir))
    print("# completeness: %s" % ("manifest %s" % args.manifest
          if args.manifest else "UNVERIFIED (no --manifest; pilot manifest "
                                 "integration outstanding — PR-F)"))
    print("# contract + pre-declared diagnostics: tests/qual/README.md")
    try:
        for l in open(args.negctl):
            if l.strip():
                print("# " + l.rstrip("\n"))
    except OSError:
        pass
    print("# REPLAY: %s" % replay_state)
    for r in fail_recs[:10]:
        print("# FAIL record: case=%s config=%s diagnostic=%s"
              % (r.get("case"), r.get("config"),
                 r.get("diagnostic") or (
                     "expected=%s observed=%s adapter=%s"
                     % (r.get("expected_ascii"), r.get("observed_ascii"),
                        r.get("adapter_status")))))
    print("# unique: programs=%d expressions=%d configs=%d "
          "attempted-configs=%d comparisons=%d checks=%d "
          "negative-controls=%d/%d"
          % (programs, expressions, configs, attempted, ncmp, ncmp,
             len(detected), len(expected_nc)))
    if fail_recs or build_recs or replay_bad:
        print("QUAL VERDICT: FAIL — comparisons %d/%d PASS; negative controls "
              "%d/%d detected; replay: %s"
              % (npass, ncmp, len(detected), len(expected_nc), replay_state))
        return 1
    print("QUAL VERDICT: PASS — %d/%d comparisons PASS (%d configs × %d expressions); "
          "negative controls %d/%d detected; replay: %s"
          % (npass, ncmp, configs, expressions, len(detected),
             len(expected_nc), replay_state))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
