#!/usr/bin/env python3
"""Version-bump enforcement for BeebCC pull requests.

Branch/version contract (owner directive 2026-12-24 + BEEBCC-
Development-Plan.md §2.1/§2.2 — supersedes the 2026-12-21 main-only
guidance; AGENTS.md reconciled to the same model):

  - each milestone has a persistent integration branch milestone/mN;
    intermediate PRs target that milestone and advance it by EXACTLY
    +0.0.1 (both mirrors),
  - the final milestone PR (milestone/mN -> main) is the promotion:
    EXACTLY +0.1.0 with patch reset to zero (dedicated release-
    preparation commit, owner acceptance required before merge),
  - an approved main maintenance/hotfix PR (non-milestone source ->
    main) advances by EXACTLY +0.0.1,
  - direct feature PRs to main are rejected (features land only via
    an accepted milestone).

Checks performed:
  1. Head mirrors: Makefile VERSION == BEEBCC_VERSION.
  2. Base mirrors: base Makefile VERSION == base BEEBCC_VERSION.
  3. Pair policy from --dest/--source (trusted configuration — branch
     names alone do not prove acceptance; the arithmetic policy is the
     CI-enforced half of the contract):
       dest main + source milestone/mN -> promotion (minor, patch 0)
       dest milestone/mN (any source)  -> intermediate (patch +1)
       dest main + other source        -> maintenance (patch +1)
       otherwise                       -> invalid pair (reject)
  4. Bump arithmetic vs the base driver version per the policy.

Version specs may be filesystem paths (relative to --repo-root) or
'git-rev:path' refs resolved via `git show`. --main-driver is retained
as an alias of --base-driver (Appendix C manual invocation; the
workflow passes the event's exact base SHA). Stale-target detection
(base SHA vs destination tip) lives in the workflow, not here.

Fixture tests: tests/ci/test-version-bump.sh.

Exit codes: 0 = pass, 1 = policy failure, 2 = internal/usage error
(unreadable or malformed values, invalid destination).
"""

import argparse
import os
import re
import subprocess
import sys

PY_VERSION_RE = re.compile(r'^BEEBCC_VERSION\s*=\s*["\'](\d+\.\d+\.\d+)["\']', re.M)
MK_VERSION_RE = re.compile(r'^VERSION\s*[?:]?=\s*(\d+\.\d+\.\d+)\s*$', re.M)
MILESTONE_RE = re.compile(r'^milestone/m\d+$')

DEFAULTS = {
    'head_driver': 'driver/beebcc.py',
    'head_makefile': 'Makefile',
    'base_driver': 'origin/main:driver/beebcc.py',
    'base_makefile': 'origin/main:Makefile',
    'dest': 'main',
    'source': '',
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


def split_version(v):
    return tuple(map(int, v.split('.')))


def pair_policy(dest, source):
    """Trusted-configuration policy: what bump kind this PR pair may
    carry. Returns 'promotion' / 'intermediate' / 'maintenance' / None
    (invalid pair). Intermediate PRs are work-branch -> milestone; a
    milestone -> milestone pair is NOT a permitted source/destination
    pair (§2.2: validate the permitted pair)."""
    if dest == 'main':
        if source and MILESTONE_RE.match(source):
            return 'promotion'
        return 'maintenance'
    if MILESTONE_RE.match(dest or ''):
        if source and MILESTONE_RE.match(source):
            return None
        return 'intermediate'
    return None


def expected_version(base_v, kind):
    major, minor, patch = split_version(base_v)
    if kind == 'promotion':
        return f"{major}.{minor + 1}.0"
    return f"{major}.{minor}.{patch + 1}"


def main():
    ap = argparse.ArgumentParser(
        description="Enforce the BEEBCC_VERSION branch-pair bump policy "
                    "(plan §2.2).")
    ap.add_argument('--repo-root', default='.',
                    help='repo checkout root (default: cwd)')
    ap.add_argument('--head-driver', default=DEFAULTS['head_driver'],
                    help='PR-head driver/beebcc.py (path or git-rev:path)')
    ap.add_argument('--head-makefile', default=DEFAULTS['head_makefile'],
                    help='PR-head Makefile (path or git-rev:path)')
    ap.add_argument('--base-driver', '--main-driver', default=DEFAULTS['base_driver'],
                    dest='base_driver',
                    help='base-branch (destination tip / event base SHA) '
                         'driver/beebcc.py — --main-driver kept as alias')
    ap.add_argument('--base-makefile', default=DEFAULTS['base_makefile'],
                    help='base-branch Makefile (path or git-rev:path)')
    ap.add_argument('--dest', default=DEFAULTS['dest'],
                    help='PR destination branch (main or milestone/mN)')
    ap.add_argument('--source', default=DEFAULTS['source'],
                    help='PR source branch')
    args = ap.parse_args()
    root = args.repo_root

    head_drv = parse_py_version(read_spec(root, args.head_driver),
                                args.head_driver)
    head_mk = parse_mk_version(read_spec(root, args.head_makefile),
                               args.head_makefile)
    base_drv = parse_py_version(read_spec(root, args.base_driver),
                                args.base_driver)
    base_mk = parse_mk_version(read_spec(root, args.base_makefile),
                               args.base_makefile)

    failures = []
    # Check 1: head mirror consistency.
    if head_mk != head_drv:
        failures.append(
            f"Makefile VERSION mirror ({head_mk}) != BEEBCC_VERSION "
            f"({head_drv}) on the PR head")
    # Check 2: base mirror consistency (the base must have been coherent
    # when it landed; a mismatch means a malformed/unreliable base).
    if base_mk != base_drv:
        failures.append(
            f"base Makefile VERSION mirror ({base_mk}) != base "
            f"BEEBCC_VERSION ({base_drv})")
    # Check 3+4: pair policy + arithmetic.
    kind = pair_policy(args.dest, args.source)
    if kind is None:
        failures.append(
            f"invalid PR pair: source {args.source!r} -> destination "
            f"{args.dest!r} (expected: work->milestone/mN intermediate, "
            f"milestone/mN->main promotion, or approved maintenance->main)")
    else:
        exp = expected_version(base_drv, kind)
        if head_drv == base_drv:
            failures.append(
                f"no version bump: head BEEBCC_VERSION {head_drv} == base "
                f"{base_drv}; expected {exp} ({kind})")
        elif head_drv != exp:
            failures.append(
                f"invalid version bump: base {base_drv} -> head {head_drv} "
                f"(pair {args.source!r}->{args.dest!r}, policy {kind}: "
                f"expected {exp})")

    if failures:
        for line in failures:
            print(f"FAIL: {line}")
        sys.exit(1)

    print(f"PASS: version bump valid: base {base_drv} -> head {head_drv} "
          f"({kind}: {args.source!r} -> {args.dest!r}); mirrors consistent "
          f"at both ends (head {head_mk}, base {base_mk})")
    sys.exit(0)


if __name__ == '__main__':
    main()