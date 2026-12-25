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
              the full observed frame; size/provenance fields come from
              batch 1 (batch_count + per-batch sizes recorded))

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

    if args.batches:
        batch_dirs = [d for d in args.batches.split(",") if d]
        metas, adapters, reports, logs = [], [], [], []
        for d in batch_dirs:
            with open(os.path.join(d, "meta.json")) as fh:
                metas.append(json.load(fh))
            with open(os.path.join(d, "adapter.json")) as fh:
                adapters.append(json.load(fh))
            with open(os.path.join(d, "memory-report.json")) as fh:
                reports.append(json.load(fh))
            logs.append(os.path.join(d, "build.log"))
        meta = dict(metas[0])
        meta["batch_count"] = len(batch_dirs)
        meta["bin_sha256"] = "+".join(m.get("bin_sha256") or "" for m
                                      in metas)
        # concatenate batch frames: strip each batch's leading E and
        # trailing !, join the case hex, wrap the global E ... !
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
        report = reports[0]
        report = dict(report)
        sizes = report.get("sizes", {})
        sizes = dict(sizes)
        sizes["batch_file_sizes"] = [
            (r.get("sizes", {}).get("file_size_bytes") or {}).get(
                "raw_image") for r in reports]
        report["sizes"] = sizes
        opt_eff, lto_eff = effective_flags(logs[0])
        for lg in logs[1:]:
            o2, l2 = effective_flags(lg)
            if (o2, l2) != (opt_eff, lto_eff):
                opt_eff, lto_eff = "MIXED", "MIXED"
    else:
        cfg = args.cfg_dir
        with open(os.path.join(cfg, "meta.json")) as fh:
            meta = json.load(fh)
        with open(os.path.join(cfg, "adapter.json")) as fh:
            adapter = json.load(fh)
        with open(os.path.join(cfg, "memory-report.json")) as fh:
            report = json.load(fh)
        opt_eff, lto_eff = effective_flags(os.path.join(cfg, "build.log"))
    sizes = report.get("sizes", {})
    prov = report.get("provenance", {})
    tool = prov.get("toolchain", {})
    manifest = prov.get("target_manifest", {})

    corpus = evaluator.load_corpus(args.corpus) if args.corpus \
        else evaluator.load_corpus()
    frame = evaluator.expected_frame(corpus)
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

    # per-case hex slices: walk the frame layout (E + cases + !)
    slices = []          # (case, start, end) offsets into the frame
    off = 1
    for case in corpus["cases"]:
        if not case.get("executed", True):
            continue
        w = evaluator.ty(case["type"]).width // 8
        slices.append((case, off, off + 2 * w))
        off += 2 * w

    for case, start, end in slices:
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
            "opt_requested": meta.get("opt_requested"),
            "lto_requested": meta.get("lto_requested"),
            "opt_effective": opt_eff,
            "lto_effective": lto_eff,
            "whole_program": meta.get("whole_program", True),
            "batch_count": meta.get("batch_count", 1),
            "evidence_level": "C",
            "engine": "py65",
            "engine_version": "1.2.0",
            "revision": args.rev,
            "dirty": args.dirty,
            "fixture_sha256": meta.get("fixture_sha256"),
            "corpus_sha256": meta.get("corpus_sha256"),
            "bin_sha256": meta.get("bin_sha256"),
            "build_argv": meta.get("build_argv"),
            "cwd": meta.get("cwd"),
            "manifest_sha256": manifest.get("sha256"),
            "linker_script": "targets/platform/bbc/link.ld",
            "linker_sha256": meta.get("linker_sha256"),
            "toolchain_clang": tool.get("clang"),
            "llvm_mos_revision": tool.get("llvm_mos_revision"),
            "sdk": tool.get("sdk"),
            "file_size_bytes": (sizes.get("file_size_bytes") or {}).get(
                "raw_image"),
            "runtime_footprint_bytes": sizes.get("runtime_footprint_bytes"),
            "reserved_stack_bytes": (sizes.get("reserved_stack") or {}).get(
                "bytes"),
            "link_status": (report.get("checks") or {}).get("status"),
            "completion": "__after_main@" + str(meta.get("after_main")),
            "after_main_occurrences": meta.get("after_main_count"),
            "limit_steps": args.limit,
            "seed": args.seed,
            "oracle_version": evaluator.EVALUATOR_VERSION,
            "case_type": case["type"],
            "case_value": case["value"],
            "expected_hex": exp_slice,
            "observed_hex": obs_slice,
            "frame_len": len(frame),
            "adapter_status": adapter.get("status"),
            "steps": adapter.get("steps"),
            "cycles": adapter.get("cycles"),
            "rc": rc_ok,
            "verdict": verdict,
        }
        print(json.dumps(rec))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))