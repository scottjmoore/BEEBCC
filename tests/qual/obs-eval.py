#!/usr/bin/env python3
"""BeebCC M9.2 — observation-record writer (PLAN §3.3 fields; schema 2).

Emits ONE JSON record per (corpus case × configuration). Schema 2 (this
work package): per-case records carry the frozen-corpus identity
(id/category/expr/type/value/rule) plus expected/observed hex slices.
Schema 1 (M9.1 pilot) records are a frozen separate stream — no in-place
migration; parsers here REJECT records whose schema != 2 (§3.2: a new
schema needs a version and a parser that rejects unrecognised records).

Inputs (per configuration directory):
  meta.json        runner-written: requested flags, argv, cwd, adapter rc,
                   after-main address, hashes
  adapter.json     CPU adapter result (status/captured/steps/cycles)
  memory-report.json  driver sidecar (sizes/provenance/checks)
  build.log        driver output (effective flags parsed from the echoed
                   clang command line)

Usage:
  obs-eval.py --cfg-dir DIR --config NAME --run-id ID --rev SHA
              --dirty N --limit N --root DIR
  obs-eval.py --batches DIR1,DIR2,... --config NAME ...   (M9.3a-ii:
              batch-split corpus — each DIR has the four inputs above;
              per-batch frames E...! are stripped and concatenated into
              the full observed frame; every record is attributed to its
              own batch (M9-F10: batch_id + per-batch fixture/bin/sizes))

Output: one JSON object per line on stdout (executed cases per config).
Exit codes: 0 always (record assembly; verdicts are data).
"""

import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import evaluator  # independent expected values — never from the fixture

SCHEMA = 2


def effective_flags(build_log):
    """Parse the echoed clang command line for the flags actually used."""
    opt = lto = None
    try:
        with open(build_log, "r", errors="replace") as fh:
            for line in fh:
                if "mos-bbc-clang" not in line or " -M " in line:
                    continue
                m = re.search(r" -O([0-9szoz]) ", line)
                if m:
                    opt = "-O" + m.group(1)
                if re.search(r" -flto( |$)", line):
                    lto = "-flto"
                elif re.search(r" -fno-lto( |$)", line):
                    lto = "-fno-lto"
    except OSError:
        pass
    return opt, lto


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--cfg-dir", default=None)
    ap.add_argument("--batches", default=None,
                    help="comma-separated per-batch cfg dirs (M9.3a-ii "
                         "batch-split corpus; mutually exclusive with "
                         "--cfg-dir)")
    ap.add_argument("--config", required=True)
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--rev", required=True)
    ap.add_argument("--dirty", required=True)
    ap.add_argument("--limit", type=int, required=True)
    ap.add_argument("--root", required=True)
    ap.add_argument("--work", default="M9.2",
                    help="work-package tag for the record (M9.2/M9.3)")
    ap.add_argument("--corpus", default=None,
                    help="corpus JSON path (default: evaluator's corpus30)")
    ap.add_argument("--seed", default="N/A",
                    help="generation seed for the record (M9.4: seeded "
                         "random corpora; default N/A = not seeded)")
    args = ap.parse_args(argv)
    if bool(args.cfg_dir) == bool(args.batches):
        print("obs-eval: exactly one of --cfg-dir / --batches required",
              file=sys.stderr)
        return 2

    # M9-F10: per-batch attribution. Every record is attributed to the
    # batch that actually built and executed it (fixture, bin, sizes,
    # steps/cycles, effective flags) — never inherited from batch 1.
    # Single mode is the one-batch special case.
    if args.batches:
        batch_dirs = [d for d in args.batches.split(",") if d]
        metas, adapters, reports, logs = [], [], [], []
        try:
            for d in batch_dirs:
                with open(os.path.join(d, "meta.json")) as fh:
                    metas.append(json.load(fh))
                with open(os.path.join(d, "adapter.json")) as fh:
                    adapters.append(json.load(fh))
                with open(os.path.join(d, "memory-report.json")) as fh:
                    reports.append(json.load(fh))
                logs.append(os.path.join(d, "build.log"))
        except (OSError, ValueError) as ex:
            print("obs-eval: batch input unreadable: %s" % ex,
                  file=sys.stderr)
            return 2
        parts = []
        for a in adapters:
            h = a.get("captured_hex", "")
            if len(h) < 4 or h[0:2] != "45" or h[-2:] != "21":
                parts = []
                break
            parts.append(h[2:-2])
        captured = ("45" + "".join(parts) + "21") if parts else ""
        adapter = {
            "status": "COMPLETE" if all(a.get("status") == "COMPLETE"
                                        for a in adapters)
            else next(a.get("status", "?") for a in adapters
                      if a.get("status") != "COMPLETE"),
            "steps": sum(a.get("steps") or 0 for a in adapters),
            "cycles": sum(a.get("cycles") or 0 for a in adapters),
            "captured_hex": captured,
        }
        meta = dict(metas[0])
        meta["batch_count"] = len(batch_dirs)
        batch_effs = [effective_flags(lg) for lg in logs]
    else:
        cfg = args.cfg_dir
        try:
            with open(os.path.join(cfg, "meta.json")) as fh:
                meta = json.load(fh)
            with open(os.path.join(cfg, "adapter.json")) as fh:
                adapter = json.load(fh)
            with open(os.path.join(cfg, "memory-report.json")) as fh:
                report0 = json.load(fh)
        except (OSError, ValueError) as ex:
            print("obs-eval: input unreadable: %s" % ex, file=sys.stderr)
            return 2
        metas, adapters, reports = [meta], [adapter], [report0]
        logs = [os.path.join(cfg, "build.log")]
        batch_effs = [effective_flags(logs[0])]
        meta = dict(meta)
        meta.setdefault("batch_count", 1)

    corpus = evaluator.load_corpus(args.corpus) if args.corpus \
        else evaluator.load_corpus()
    frame = evaluator.expected_frame(corpus)
    if args.batches:
        plan = corpus.get("batches")
        if not isinstance(plan, list) or len(plan) != len(batch_dirs):
            print("obs-eval: corpus batch plan does not match %d "
                  "--batches dirs (fail-closed, no attribution guess)"
                  % len(batch_dirs), file=sys.stderr)
            return 2
        case_batch = {}
        for bi, ids in enumerate(plan):
            for cid in ids:
                if cid in case_batch:
                    print("obs-eval: case %r in multiple batches" % cid,
                          file=sys.stderr)
                    return 2
                case_batch[cid] = bi
        executed_ids = {c["id"] for c in corpus["cases"]
                        if c.get("executed", True)}
        if set(case_batch) != executed_ids:
            print("obs-eval: batch plan != executed cases", file=sys.stderr)
            return 2
    else:
        case_batch = {}
    try:
        observed = bytes.fromhex(adapter.get("captured_hex", ""))
    except ValueError:
        observed = b""
    rc_ok = meta.get("adapter_rc")
    if args.batches:
        rc_ok = 0 if all(m.get("adapter_rc") == 0 for m in metas) else 1
    adapter_ok = (rc_ok == 0
                  and adapter.get("status") == "COMPLETE"
                  and len(observed) == len(frame))

    slices = []
    off = 1
    for case in corpus["cases"]:
        if not case.get("executed", True):
            continue
        w = evaluator.ty(case["type"]).width // 8
        slices.append((case, off, off + 2 * w))
        off += 2 * w

    for case, start, end in slices:
        bi = case_batch.get(case["id"], 0)
        bmeta, badapter, breport = metas[bi], adapters[bi], reports[bi]
        bsizes = breport.get("sizes", {})
        bprov = breport.get("provenance", {})
        btool = bprov.get("toolchain", {})
        bmanifest = bprov.get("target_manifest", {})
        opt_eff, lto_eff = batch_effs[bi]
        exp_slice = frame[start:end]
        obs_slice = (observed[start:end].decode("ascii", "replace")
                     if len(observed) == len(frame) else "")
        verdict = "PASS" if (adapter_ok and obs_slice == exp_slice) else "FAIL"
        rec = {
            "schema": SCHEMA,
            "work": args.work,
            "run": args.run_id,
            "case": case["id"],
            "category": case["category"],
            "expr_c": case["expr_c"],
            "config": args.config,
            "corpus_version": corpus["corpus_version"],
            "rule": case["rule"],
            "target": "model-b",
            "mode": 7,
            "opt_requested": bmeta.get("opt_requested"),
            "lto_requested": bmeta.get("lto_requested"),
            "opt_effective": opt_eff,
            "lto_effective": lto_eff,
            "whole_program": bmeta.get("whole_program", True),
            "batch_count": meta.get("batch_count", 1),
            "batch_id": "batch-%d" % (bi + 1),
            "evidence_level": "C",
            "engine": "py65",
            "engine_version": "1.2.0",
            "revision": args.rev,
            "dirty": args.dirty,
            "fixture_sha256": bmeta.get("fixture_sha256"),
            "batch_fixture_sha256": bmeta.get("fixture_sha256"),
            "corpus_sha256": bmeta.get("corpus_sha256"),
            "bin_sha256": bmeta.get("bin_sha256"),
            "batch_bin_sha256": bmeta.get("bin_sha256"),
            "build_argv": bmeta.get("build_argv"),
            "cwd": bmeta.get("cwd"),
            "manifest_sha256": bmanifest.get("sha256"),
            "linker_script": "targets/platform/bbc/link.ld",
            "linker_sha256": bmeta.get("linker_sha256"),
            "toolchain_clang": btool.get("clang"),
            "llvm_mos_revision": btool.get("llvm_mos_revision"),
            "sdk": btool.get("sdk"),
            "file_size_bytes": (bsizes.get("file_size_bytes") or {}).get(
                "raw_image"),
            "runtime_footprint_bytes": bsizes.get("runtime_footprint_bytes"),
            "reserved_stack_bytes": (bsizes.get("reserved_stack") or {}).get(
                "bytes"),
            "link_status": (breport.get("checks") or {}).get("status"),
            "completion": "__after_main@" + str(bmeta.get("after_main")),
            "after_main_occurrences": bmeta.get("after_main_count"),
            "limit_steps": args.limit,
            "seed": args.seed,
            "oracle_version": evaluator.EVALUATOR_VERSION,
            "case_type": case["type"],
            "case_value": case["value"],
            "expected_hex": exp_slice,
            "observed_hex": obs_slice,
            "frame_len": len(frame),
            "adapter_status": badapter.get("status"),
            "steps": badapter.get("steps"),
            "cycles": badapter.get("cycles"),
            "rc": bmeta.get("adapter_rc"),
            "verdict": verdict,
        }
        print(json.dumps(rec))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))