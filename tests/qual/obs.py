#!/usr/bin/env python3
"""BeebCC M9.1 — observation-record writer (PLAN §3.3 fields, Appendix B).

Emits ONE JSON record per (case × configuration) — the M9.1 pilot has
3 cases × 6 configurations = 18 records. Records are appended to the
machine-readable observation stream by tests/qual/run-qual.sh.

Inputs (per configuration directory):
  widths.bin          raw image (hashed)
  widths.elf          linked ELF (__after_main address checked by runner)
  build.log           driver output (effective flags parsed from the
                      echoed clang command line)
  memory-report.json  sizes / provenance / checks (driver sidecar)
  adapter.json        CPU adapter result (status/captured/steps/cycles)
  meta.json           runner-written: requested flags, argv, cwd,
                      adapter rc, after-main address, fixture path

Usage:
  obs.py --cfg-dir DIR --run-id ID --rev SHA --dirty N --limit N --root DIR

Output: one JSON object per line on stdout (3 lines per configuration).
Exit codes: 0 always (record assembly; verdicts are data, not control
flow here — run-qual.sh aggregates).
"""

import argparse
import hashlib
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import oracle  # independent expected values — never from the fixture


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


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


def case_slice(frame, i):
    """Case i occupies frame bytes 1+4i .. 5+4i (Q <digits> ... !)."""
    return frame[1 + 4 * i:5 + 4 * i]


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--cfg-dir", required=True)
    ap.add_argument("--config", required=True, help="configuration name")
    ap.add_argument("--run-id", required=True)
    ap.add_argument("--rev", required=True)
    ap.add_argument("--dirty", required=True)
    ap.add_argument("--limit", type=int, required=True)
    ap.add_argument("--root", required=True)
    args = ap.parse_args(argv)

    cfg = args.cfg_dir
    with open(os.path.join(cfg, "meta.json")) as fh:
        meta = json.load(fh)
    with open(os.path.join(cfg, "adapter.json")) as fh:
        adapter = json.load(fh)
    with open(os.path.join(cfg, "memory-report.json")) as fh:
        report = json.load(fh)

    opt_eff, lto_eff = effective_flags(
        os.path.join(cfg, "build.log"))
    sizes = report.get("sizes", {})
    prov = report.get("provenance", {})
    tool = prov.get("toolchain", {})
    manifest = prov.get("target_manifest", {})
    frame = oracle.expected_frame()

    captured = adapter.get("captured_hex", "")
    try:
        observed = bytes.fromhex(captured)
    except ValueError:
        observed = b""
    adapter_ok = (meta.get("adapter_rc") == 0
                  and adapter.get("status") == "COMPLETE"
                  and len(observed) == len(frame))

    for i, (name, expected_hex, derivation) in enumerate(oracle.CASES):
        exp_slice = case_slice(frame, i)
        obs_slice = (observed[1 + 4 * i:5 + 4 * i].decode("ascii", "replace")
                     if len(observed) == len(frame) else "")
        if adapter_ok and obs_slice == expected_hex:
            verdict = "PASS"
        else:
            verdict = "FAIL"
        rec = {
            "schema": 1,
            "work": "M9.1",
            "run": args.run_id,
            "case": name,
            "config": args.config,
            "derivation": derivation,
            "target": "model-b",
            "mode": 7,
            "opt_requested": meta.get("opt_requested"),
            "lto_requested": meta.get("lto_requested"),
            "opt_effective": opt_eff,
            "lto_effective": lto_eff,
            "whole_program": meta.get("whole_program", True),
            "evidence_level": "C",
            "engine": "py65",
            "engine_version": "1.2.0",
            "revision": args.rev,
            "dirty": args.dirty,
            "fixture_sha256": meta.get("fixture_sha256"),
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
            "seed": "N/A",
            "oracle_version": oracle.ORACLE_VERSION,
            "expected_ascii": expected_hex,
            "observed_ascii": obs_slice,
            "frame_ascii": frame,
            "adapter_status": adapter.get("status"),
            "steps": adapter.get("steps"),
            "cycles": adapter.get("cycles"),
            "rc": meta.get("adapter_rc"),
            "verdict": verdict,
        }
        print(json.dumps(rec))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))