#!/usr/bin/env python3
"""Version-bump enforcement for BeebCC pull requests.

Branch governance (AGENTS.md, owner directive 2026-12-21): every merge bumps
BEEBCC_VERSION (driver/beebcc.py) + the Makefile VERSION mirror by exactly
+0.0.1 (minor/patch: fixes, docs, hygiene) or +0.1.0 (feature). Minor-vs-
patch classification stays a judgment call; this check enforces the
arithmetic and the mirror only.

Checks performed (head = PR branch checkout, main = base branch):
  1. Mirror consistency: head Makefile VERSION == head BEEBCC_VERSION.
  2. Bump arithmetic: head BEEBCC_VERSION == main + 0.0.1 (same
     MAJOR.MINOR, PATCH+1) OR main + 0.1.0 (same MAJOR, MINOR+1, PATCH=0).

Version specs may be filesystem paths (relative to --repo-root) or
'git-rev:path' refs resolved via `git show` (default for main).

Exit codes: 0 = pass, 1 = version-check failure, 2 = internal/usage error.
"""

import argparse
import os
import re
import subprocess
import sys

PY_VERSION_RE = re.compile(r'^BEEBCC_VERSION\s*=\s*["\'](\d+\.\d+\.\d+)["\']', re.M)
MK_VERSION_RE = re.compile(r'^VERSION\s*[?:]?=\s*(\d+\.\d+\.\d+)', re.M)

DEFAULTS = {
    'head_driver': 'driver/beebcc.py',
    'head_makefile': 'Makefile',
    'main_driver': 'origin/main:driver/beebcc.py',
}


def die(msg):
    print(f"ERROR: {msg}", file=sys.stderr)
    sys.exit(2)


def read_spec(root, spec):
    """Read text from a 'git-rev:path' spec (git show) or a file path."""
    if ':' in spec:
        rev, _, path = spec.partition(':')
        proc = subprocess.run(
            ['git', '-C', root, 'show', f'{rev}:{path}'],
            capture_output=True, text=True)
        if proc.returncode != 0:
            die(f"cannot read '{spec}' via git show: {proc.stderr.strip()}")
        return proc.stdout
    path = spec if os.path.isabs(spec) else os.path.join(root, spec)
    try:
        with open(path, encoding='utf-8') as fh:
            return fh.read()
    except OSError as exc:
        die(f"cannot read '{spec}': {exc}")


def parse_py_version(text, src):
    matches = PY_VERSION_RE.findall(text)
    if not matches:
        die(f"no BEEBCC_VERSION assignment found in {src}")
    if len(set(matches)) > 1:
        die(f"conflicting BEEBCC_VERSION definitions in {src}: "
            f"{sorted(set(matches))}")
    return matches[0]


def parse_mk_version(text, src):
    m = MK_VERSION_RE.search(text)
    if not m:
        die(f"no VERSION assignment found in {src}")
    return m.group(1)


def bump_kind(main_v, head_v):
    """Return 'patch' / 'minor' if head is exactly main +0.0.1 / +0.1.0."""
    major, minor, patch = map(int, main_v.split('.'))
    h_major, h_minor, h_patch = map(int, head_v.split('.'))
    if (h_major, h_minor) == (major, minor) and h_patch == patch + 1:
        return 'patch'
    if h_major == major and h_minor == minor + 1 and h_patch == 0:
        return 'minor'
    return None


def main():
    ap = argparse.ArgumentParser(
        description="Enforce the BEEBCC_VERSION bump rule on pull requests.")
    ap.add_argument('--repo-root', default='.',
                    help='repo checkout root (default: cwd)')
    ap.add_argument('--head-driver', default=DEFAULTS['head_driver'],
                    help='PR-branch driver/beebcc.py (path or git-rev:path)')
    ap.add_argument('--head-makefile', default=DEFAULTS['head_makefile'],
                    help='PR-branch Makefile (path or git-rev:path)')
    ap.add_argument('--main-driver', default=DEFAULTS['main_driver'],
                    help='base-branch driver/beebcc.py (path or git-rev:path)')
    args = ap.parse_args()
    root = args.repo_root

    head_drv = parse_py_version(read_spec(root, args.head_driver),
                                args.head_driver)
    head_mk = parse_mk_version(read_spec(root, args.head_makefile),
                               args.head_makefile)
    main_drv = parse_py_version(read_spec(root, args.main_driver),
                                args.main_driver)

    failures = []
    # Check 1: Makefile mirror consistency on the PR branch.
    if head_mk != head_drv:
        failures.append(
            f"Makefile VERSION mirror ({head_mk}) != BEEBCC_VERSION "
            f"({head_drv}) on the PR branch")
    # Check 2: bump arithmetic vs main.
    kind = bump_kind(main_drv, head_drv)
    if head_drv == main_drv:
        failures.append(
            f"no version bump: head BEEBCC_VERSION {head_drv} == main "
            f"{main_drv}; expected +0.0.1 or +0.1.0")
    elif kind is None:
        major, minor, patch = map(int, main_drv.split('.'))
        failures.append(
            f"invalid version bump: main {main_drv} -> head {head_drv} "
            f"(expected {major}.{minor}.{patch + 1} for +0.0.1 or "
            f"{major}.{minor + 1}.0 for +0.1.0)")

    if failures:
        for line in failures:
            print(f"FAIL: {line}")
        sys.exit(1)

    label = {'patch': '+0.0.1 (patch)', 'minor': '+0.1.0 (minor)'}[kind]
    print(f"PASS: version bump valid: main {main_drv} -> head {head_drv} "
          f"{label}; Makefile VERSION mirror consistent ({head_mk})")
    sys.exit(0)


if __name__ == '__main__':
    main()
