#!/usr/bin/env python3
"""BeebCC M9-F07/F10 — run-manifest generator (manifest_schema 3, v1.0.40).

Derives the expected execution scope of a qualification run BEFORE
execution, from the DECLARED PLAN + immutable inputs ONLY:

  - the corpus JSON (case ids, batch plan, corpus version/id),
  - the runner's config matrix (--config id:opt:lto[:opt_eff:lto_eff]),
  - target/mode/engine/evidence-level/seed declarations,
  - declared input files (--linker, --fixture — hashed; a missing
    declared input is a fail-closed generator error, rc=2).

It NEVER reads observations.jsonl (or any run output): the expected
case×config matrix must NOT be constructed from the output it validates
(ADR 0020 rule 1 — the expectation must be independent of the
observation). The CLI deliberately offers no observation input.

Membership defaults to the full Cartesian product (executed cases ×
configs). Sparse (non-Cartesian) plans are declared with --only
CONFIG:CASE1,CASE2 (repeatable) — the schema does not assume a full
product; validation enforces the DECLARED membership exactly.

Usage:
  gen-run-manifest.py --corpus C --work W --plan NAME
      --config ID:OPT:LTO[:OPT_EFF:LTO_EFF] [--config ...]
      [--only CONFIG:CSV] [--batches N]
      --target T --mode M --engine E --engine-version V
      --evidence-level L --target-manifest PATH
      [--seed S] [--linker PATH] [--fixture PATH ...]
      [--out PATH]

Batch plan: corpus JSON "batches" (list of case-id lists) when present;
otherwise --batches N splits the executed cases contiguously in corpus
order. The plan is validated fail-closed: unique batch ids, non-empty,
disjoint, union == executed case set.

Exit: 0 = manifest written; 2 = plan/input inconsistency OR usage error
(never a partial manifest; messages on stderr — the D2 contract).
"""

import argparse
import hashlib
import json
import os
import sys

GENERATOR = {"name": "gen-run-manifest.py", "version": "2"}


def sha256_file(path):
    try:
        with open(path, "rb") as fh:
            return hashlib.sha256(fh.read()).hexdigest()
    except OSError as ex:
        raise SystemExit("gen-run-manifest: INPUT UNREADABLE %s: %s "
                         "(fail-closed — declared inputs must exist)"
                         % (path, ex))


def parse_configs(specs):
    cfgs, seen = [], set()
    for spec in specs:
        parts = spec.split(":")
        if len(parts) not in (3, 5) or not all(parts):
            raise SystemExit("gen-run-manifest: bad --config %r "
                             "(want ID:OPT:LTO[:OPT_EFF:LTO_EFF])" % spec)
        cid = parts[0]
        if cid in seen:
            raise SystemExit("gen-run-manifest: duplicate --config id %s"
                             % cid)
        seen.add(cid)
        cfgs.append({
            "id": cid, "opt_requested": parts[1], "lto_requested": parts[2],
            "opt_effective": parts[3] if len(parts) == 5 else parts[1],
            "lto_effective": parts[4] if len(parts) == 5 else parts[2],
        })
    return cfgs


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--corpus", required=True)
    ap.add_argument("--work", required=True)
    ap.add_argument("--plan", required=True)
    ap.add_argument("--config", action="append", required=True)
    ap.add_argument("--only", action="append", default=[],
                    help="CONFIG:CASE1,CASE2 — declared sparse membership "
                         "for one config (repeatable)")
    ap.add_argument("--batches", type=int, default=None,
                    help="contiguous split count when the corpus declares "
                         "no batch plan")
    ap.add_argument("--target", required=True)
    ap.add_argument("--mode", type=int, required=True)
    ap.add_argument("--engine", required=True)
    ap.add_argument("--engine-version", required=True)
    ap.add_argument("--evidence-level", required=True)
    ap.add_argument("--seed", default="N/A")
    ap.add_argument("--linker", default=None)
    ap.add_argument("--target-manifest", required=True,
                    help="target manifest file (hashed as "
                         "inputs.target_manifest_sha256 — MANDATORY: "
                         "PR-J D-1 makes the binding part of the current "
                         "production contract; the generator never emits "
                         "a schema-3 manifest without it)")
    ap.add_argument("--fixture", action="append", default=[])
    ap.add_argument("--out", default=None)
    args = ap.parse_args(argv)

    try:
        with open(args.corpus) as fh:
            corpus = json.load(fh)
    except (OSError, ValueError) as ex:
        raise SystemExit("gen-run-manifest: corpus unreadable: %s" % ex)
    if not isinstance(corpus.get("cases"), list) or \
            not corpus.get("corpus_version"):
        raise SystemExit("gen-run-manifest: corpus lacks cases/"
                         "corpus_version")
    executed = [c["id"] for c in corpus["cases"]
                if isinstance(c, dict) and c.get("executed", True)]
    if not executed:
        raise SystemExit("gen-run-manifest: corpus has no executed cases")
    exec_set = set(executed)

    # batch plan: corpus-declared, or --batches contiguous split
    batches = corpus.get("batches")
    if batches is not None:
        if not isinstance(batches, list) or not batches:
            raise SystemExit("gen-run-manifest: corpus batches malformed")
        plan = [{"id": "batch-%d" % (i + 1), "cases": list(b)}
                for i, b in enumerate(batches)]
    elif args.batches:
        n = args.batches
        size = -(-len(executed) // n)          # ceil division
        chunks = [executed[i:i + size] for i in range(0, len(executed),
                                                      size)]
        if len(chunks) != n:
            raise SystemExit("gen-run-manifest: cannot split %d executed "
                             "cases into %d non-empty batches"
                             % (len(executed), n))
        plan = [{"id": "batch-%d" % (i + 1), "cases": list(ch)}
                for i, ch in enumerate(chunks)]
    else:
        raise SystemExit("gen-run-manifest: corpus declares no batch plan "
                         "and --batches N was not given")

    # fail-closed plan validation
    ids = [b["id"] for b in plan]
    if len(ids) != len(set(ids)):
        raise SystemExit("gen-run-manifest: duplicate batch ids")
    seen_case = set()
    for b in plan:
        if not b["cases"]:
            raise SystemExit("gen-run-manifest: empty batch %s" % b["id"])
        for c in b["cases"]:
            if c not in exec_set:
                raise SystemExit("gen-run-manifest: batch %s case %r not "
                                 "an executed corpus case" % (b["id"], c))
            if c in seen_case:
                raise SystemExit("gen-run-manifest: case %r in multiple "
                                 "batches" % c)
            seen_case.add(c)
    if seen_case != exec_set:
        raise SystemExit("gen-run-manifest: batch union %s != executed "
                         "cases %s" % (sorted(seen_case), sorted(exec_set)))

    cfgs = parse_configs(args.config)
    membership = {c["id"]: list(executed) for c in cfgs}
    for spec in args.only:
        parts = spec.split(":", 1)
        if len(parts) != 2 or not parts[0] or not parts[1]:
            raise SystemExit("gen-run-manifest: bad --only %r "
                             "(want CONFIG:CASE1,CASE2)" % spec)
        cid, csv = parts
        if cid not in membership:
            raise SystemExit("gen-run-manifest: --only unknown config %s"
                             % cid)
        cases = [x for x in csv.split(",") if x]
        if not cases or not set(cases) <= exec_set:
            raise SystemExit("gen-run-manifest: --only %s cases not a "
                             "non-empty subset of executed cases" % cid)
        membership[cid] = cases

    inputs = {}
    if args.linker:
        inputs["linker_sha256"] = sha256_file(args.linker)
    if args.target_manifest:
        inputs["target_manifest_sha256"] = sha256_file(args.target_manifest)
    fixtures = {}
    fixture_paths = []
    for f in args.fixture:
        fixture_paths.append(f)
        fixtures[os.path.basename(f)] = sha256_file(f)
    if fixtures:
        inputs["fixtures"] = fixtures
    # M9-F10: bind each batch to its fixture. Fixtures are declared in
    # batch order by the runners; a multi-batch plan requires exactly
    # one fixture per batch (a single fixture for many batches cannot
    # be attributed). Fail-closed, rc=2.
    if len(plan) > 1 and len(fixture_paths) != len(plan):
        raise SystemExit("gen-run-manifest: %d batches but %d --fixture "
                         "paths — per-batch fixture attribution requires "
                         "exactly one fixture per batch"
                         % (len(plan), len(fixture_paths)))
    if len(plan) == 1 and len(fixture_paths) > 1:
        raise SystemExit("gen-run-manifest: single batch but %d --fixture "
                         "paths" % len(fixture_paths))
    for i, b in enumerate(plan):
        if fixture_paths:
            fp = fixture_paths[i] if len(plan) > 1 else fixture_paths[0]
            b["fixture"] = os.path.basename(fp)
            b["fixture_sha256"] = fixtures[os.path.basename(fp)]

    man = {
        "manifest_schema": 3,
        "work": args.work,
        "plan": args.plan,
        "corpus": {"id": corpus.get("corpus_id")
                   or os.path.splitext(os.path.basename(args.corpus))[0],
                   "version": str(corpus["corpus_version"]),
                   "sha256": sha256_file(args.corpus)},
        "target": args.target,
        "mode": args.mode,
        "engine": args.engine,
        "engine_version": args.engine_version,
        "evidence_level": args.evidence_level,
        "seed": args.seed,
        "generator": GENERATOR,
        "configs": cfgs,
        "cases": executed,
        "membership": membership,
        "batches": plan,
        "batch_count": len(plan),
        "record_count": sum(len(v) for v in membership.values()),
        "inputs": inputs,
    }
    text = json.dumps(man, sort_keys=True, indent=1)
    if args.out:
        with open(args.out, "w") as fh:
            fh.write(text + "\n")
    else:
        print(text)
    return 0


if __name__ == "__main__":
    # D2: plan/input inconsistency exits 2 (the declared contract; runners
    # treat any nonzero as fatal). SystemExit(str) raised by the die paths
    # carries its message; argparse errors (already rc=2) pass through.
    try:
        sys.exit(main(sys.argv[1:]))
    except SystemExit as ex:
        if isinstance(ex.code, str):
            print(ex.code, file=sys.stderr)
            sys.exit(2)
        raise