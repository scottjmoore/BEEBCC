#!/usr/bin/env python3
"""tools/mkrelease.py — release manifest (M8 WP3, docs/m8-plan.md; PLAN §12
"versioned tools, headers, libraries, checksums, source revisions").

Emits a sha256 checksum manifest of the tracked source surface with a
header recording the version, git commit (+ dirty state), the toolchain
pins and the date. Basis: `git ls-files` — EXACTLY the tracked files;
build/, artifacts/, references/ are untracked/ignored and never listed.
Offline, stdlib only (hard rule 5 / §11.4).

Version + pin strings are NOT duplicated here: the version constant and
the pin reader are imported from driver/beebcc.py (the single sources;
the Makefile VERSION is a build-side mirror — tests/m8/run-m8-release.sh
asserts the chain agrees).

Usage:
  python3 tools/mkrelease.py                # manifest to stdout
  python3 tools/mkrelease.py --out FILE     # write manifest to FILE
  python3 tools/mkrelease.py --check FILE   # verify FILE against the tree

--check semantics: every listed file's sha256 must match, AND the listed
set must EQUAL the current tracked set (tracked-but-unlisted = ADDED;
listed-but-untracked = REMOVED). Exit: 0 = clean, 1 = any mismatch/
added/removed, 2 = usage/tool error. The body is sha256sum-compatible
("<sha256>  <path>"), so `sha256sum -c` also works from the repo root;
only the '#' header lines carry the volatile date.
"""

import datetime
import hashlib
import importlib.util
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def die(msg, rc=2):
    print(f"mkrelease: error: {msg}", file=sys.stderr)
    sys.exit(rc)


def load_driver():
    """Import driver/beebcc.py for BEEBCC_VERSION + read_pins (single
    sources — M8 WP3: no divergent copies of version/pin strings)."""
    path = os.path.join(ROOT, "driver", "beebcc.py")
    spec = importlib.util.spec_from_file_location("beebcc_driver", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def git(*args):
    p = subprocess.run(["git", "-C", ROOT] + list(args),
                       capture_output=True, text=True)
    if p.returncode != 0:
        die(f"git {' '.join(args)} failed: "
            f"{p.stderr.strip() or p.stdout.strip()}")
    return p.stdout


def tracked_files():
    """git ls-files basis, sorted for determinism (§12 reproducibility)."""
    return sorted(x for x in git("ls-files", "-z").split("\0") if x)


def sha256_file(path):
    h = hashlib.sha256()
    try:
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 20), b""):
                h.update(chunk)
    except OSError as e:
        die(f"tracked file not readable: {path} ({e})")
    return h.hexdigest()


def emit(out=None):
    drv = load_driver()
    pins = drv.read_pins(ROOT)
    if pins is None:
        die("toolchain/pins.md unreadable — the manifest must record the "
            "pin strings (single source); refusing a mirror fallback "
            "(§3:78: never silent)")
    files = tracked_files()
    head = git("rev-parse", "HEAD").strip()
    dirty = len([x for x in git("status", "--porcelain").splitlines()
                 if x.strip()])
    date = datetime.datetime.now(datetime.timezone.utc).strftime(
        "%Y-%m-%dT%H:%M:%SZ")
    lines = [
        "# beebcc release manifest — PLAN §12 (versioned tools, headers, "
        "libraries, checksums, source revisions)",
        f"# version: {drv.BEEBCC_VERSION}",
        f"# commit: {head} ({'clean' if dirty == 0 else f'dirty: {dirty}'})",
        f"# pins: llvm-mos {pins['compiler_commit']}; "
        f"SDK {pins['sdk_tag']} {pins['sdk_commit']}",
        f"# date: {date}",
        f"# files: {len(files)} (git ls-files basis — exactly the tracked "
        f"files; build/, artifacts/, references/ are untracked and never "
        f"listed; distributed surface driver/ tools/ targets/ lib/ "
        f"examples/ is a subset)",
        "# format: sha256sum-compatible '<sha256>  <path>' (sha256sum -c "
        "works from the repo root); only this header carries volatile "
        "fields",
    ]
    for p in files:
        lines.append(f"{sha256_file(os.path.join(ROOT, p))}  {p}")
    text = "\n".join(lines) + "\n"
    if out is None:
        sys.stdout.write(text)
    else:
        with open(out, "w", encoding="utf-8") as fh:
            fh.write(text)
        shown = os.path.relpath(out, ROOT)
        if shown.startswith(".."):
            shown = out          # outside the repo: print as given
        print(f"mkrelease: wrote {shown} "
              f"({len(files)} files, version {drv.BEEBCC_VERSION}, "
              f"commit {head[:8]} {'clean' if dirty == 0 else f'dirty {dirty}'})")


def check(path):
    try:
        with open(path, encoding="utf-8") as fh:
            raw = fh.read().splitlines()
    except OSError as e:
        die(f"manifest not readable: {path} ({e})")
    listed = {}
    for line in raw:
        if not line.strip() or line.startswith("#"):
            continue
        m = re.match(r"^([0-9a-f]{64})\s+(.+)$", line)
        if not m:
            die(f"malformed manifest line (expected '<sha256>  <path>'): "
                f"{line!r}")
        listed[m.group(2)] = m.group(1)
    if not listed:
        die(f"manifest lists no files: {path}")
    tracked = set(tracked_files())
    mism = add = rem = 0
    for p, want in sorted(listed.items()):
        if p not in tracked:
            print(f"REMOVED: {p} — listed but not tracked (git ls-files)")
            rem += 1
            continue
        got = sha256_file(os.path.join(ROOT, p))
        if got != want:
            print(f"MISMATCH: {p} — recorded {want[:12]}... actual "
                  f"{got[:12]}...")
            mism += 1
    for p in sorted(tracked - set(listed)):
        print(f"ADDED: {p} — tracked but unlisted (manifest stale)")
        add += 1
    bad = mism + add + rem
    print(f"MANIFEST VERDICT: {'PASS' if bad == 0 else 'FAIL'} "
          f"({len(listed)} listed, {len(tracked)} tracked; "
          f"mismatches={mism} added={add} removed={rem})")
    sys.exit(0 if bad == 0 else 1)


def main():
    argv = sys.argv[1:]
    if len(argv) == 2 and argv[0] == "--out":
        emit(argv[1])
    elif len(argv) == 2 and argv[0] == "--check":
        check(argv[1])
    elif not argv:
        emit()
    else:
        die("usage: mkrelease.py [--out FILE | --check FILE] "
            "(default: manifest to stdout)")


if __name__ == "__main__":
    main()
