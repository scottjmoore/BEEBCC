#!/usr/bin/env python3
"""BeebCC M9.2 — summary + aggregate verdict writer (§3.3/§3.4; schema 2).

Reads the observation stream (schema 2 ONLY — other schemas rejected),
negative-control results and (optionally) the replay result; writes the
human summary and the single verdict line.

Verdict precedence (§3.4): FAIL > PARTIAL > PASS.
  FAIL    (exit 1) — any comparison FAIL, any negative control NOT
            detected/NOT run, any replay DRIFT, schema violation.
  PARTIAL (exit 3) — a required route unavailable with no failed checks.
  PASS    (exit 0) — every required check completed.

Unique counts reported separately (§3.3): programs=1, expressions=30
(29 executed + 1 evaluator-only), configs, attempted executions,
comparisons, checks, negative controls, ledger cases.
"""

import argparse
import json
import sys
from datetime import datetime, timezone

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
    ap.add_argument("--replay-file", default="")
    ap.add_argument("--ledger-count", type=int, default=0)
    ap.add_argument("--work", default="M9.2",
                    help="work-package tag for the summary header")
    ap.add_argument("--verdict-prefix", default="QUAL-EVAL",
                    help="verdict line prefix (e.g. QUAL-CORPUS)")
    ap.add_argument("--extra", action="append", default=[],
                    help="published count KEY=VALUE (M9.4: completed/"
                         "rejected/unrun); repeatable")
    args = ap.parse_args(argv)
    extra = {}
    for kv in args.extra:
        if "=" not in kv:
            print("SUMMARY-ERROR: --extra %r not KEY=VALUE" % kv)
            return 2
        k, v = kv.split("=", 1)
        extra[k] = v

    recs = []
    with open(args.obs) as fh:
        for line in fh:
            line = line.strip()
            if line:
                rec = json.loads(line)
                if rec.get("schema") != SCHEMA:
                    print("SUMMARY-ERROR: record schema %r != %d (M9.2 "
                          "stream)" % (rec.get("schema"), SCHEMA))
                    return 1
                recs.append(rec)

    comparisons = [r for r in recs if r.get("case") != "BUILD"]
    build_fails = [r for r in recs if r.get("case") == "BUILD"]
    fail_recs = [r for r in recs if r.get("verdict") == "FAIL"]
    unavail_recs = [r for r in recs
                    if r.get("verdict") not in ("PASS", "FAIL")
                    and r.get("case") != "BUILD"]

    nc_lines = [l.rstrip("\n") for l in open(args.negctl) if l.strip()]
    nc_bad = [l for l in nc_lines if "NOT-DETECTED" in l or "NOT-RUN" in l]
    nc_ok = [l for l in nc_lines if ": DETECTED" in l]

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
    print("# contract + pre-declared diagnostics: tests/qual/README.md (M9.2)")
    for l in nc_lines:
        print("# " + l)
    print("# REPLAY: %s" % replay_state)
    for k in sorted(extra):
        print("# extra: %s=%s" % (k, extra[k]))
    for r in fail_recs[:10]:
        print("# FAIL record: case=%s config=%s expected=%s observed=%s adapter=%s"
              % (r.get("case"), r.get("config"), r.get("expected_hex"),
                 r.get("observed_hex"), r.get("adapter_status")))
    print("# unique: programs=1 expressions=%d configs=%d attempted-configs=%d "
          "comparisons=%d checks=%d negative-controls=%d/%d ledger-cases=%d"
          % (expressions, configs, configs, ncmp, ncmp,
             len(nc_ok), len(nc_lines), args.ledger_count))

    if fail_recs or build_fails or nc_bad or replay_bad:
        print("%s VERDICT: FAIL — comparisons %d/%d PASS; negative "
              "controls %d/%d detected; replay: %s"
              % (args.verdict_prefix, npass, ncmp, len(nc_ok), len(nc_lines),
                 replay_state))
        return 1
    if unavail_recs:
        print("%s VERDICT: PARTIAL — unavailable routes recorded (NOT "
              "passes): %s"
              % (args.verdict_prefix,
                 ", ".join(sorted({str(r.get("verdict"))
                                   for r in unavail_recs}))))
        return 3
    # M9.4: a quota stop leaves cases UNRUN — the run is incomplete by
    # design, nothing failed: PARTIAL, never a pass (§3.4).
    if extra.get("unrun", "0") not in ("0", ""):
        print("%s VERDICT: PARTIAL — quota stop: unrun=%s (completed=%s, "
              "rejected=%s); incomplete by design, NOT a pass"
              % (args.verdict_prefix, extra.get("unrun"),
                 extra.get("completed", "?"), extra.get("rejected", "?")))
        return 3
    print("%s VERDICT: PASS — %d/%d comparisons PASS (%d configs × %d "
          "executed expressions); negative controls %d/%d detected; "
          "replay: %s"
          % (args.verdict_prefix, npass, ncmp, configs, expressions,
             len(nc_ok), len(nc_lines), replay_state))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))