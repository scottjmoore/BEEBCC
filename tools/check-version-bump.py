#!/usr/bin/env python3
"""Version-bump enforcement for BeebCC pull requests.

Branch/version contract (owner directive 2026-12-24 + BEEBCC-
Development-Plan.md §2.1/§2.2 — supersedes the 2026-12-21 main-only
guidance; AGENTS.md reconciled to the same model):

  - each milestone has a persistent integration branch milestone/mN;
    work branches (work/mN/...) target their MATCHING milestone ONLY;
    every intermediate PR advances the destination by EXACTLY +0.0.1
    (both mirrors);
  - only the EXPECTED milestone (the milestone currently being
    integrated — trusted destination information, NOT author branch
    naming) may promote milestone/mN -> main: EXACTLY +0.1.0 with
    patch reset to zero (M9->1.1.0 ... M17->1.9.0 under the current
    numbering; dedicated release-preparation commit, owner acceptance
    required before merge);
  - direct feature PRs to main are PROHIBITED (any source that is not
    the expected milestone promotion or the approved maintenance
    route is rejected — including an empty source);
  - maintenance/hotfix exceptions require BOTH the recognised
    work/hotfix-* routing AND the explicit --allow-maintenance flag
    (the workflow passes it only on the approved maintenance route —
    e.g. an approved label; owner review is the approval record);
  - both version mirrors must agree at both ends; stale-target
    detection lives in the workflow.

Checks performed:
   1. Head mirrors: Makefile VERSION == BEEBCC_VERSION.
   2. Base mirrors: base Makefile VERSION == base BEEBCC_VERSION.
   3. Pair policy from TRUSTED destination information (--dest,
      --source, --expected-milestone, --allow-maintenance):
        dest main + source == expected milestone   -> promotion
        dest main + work/hotfix-* + --allow-maintenance -> maintenance
        dest main + anything else                  -> REJECT
        dest milestone/mN + work/mN/... (matching) -> intermediate
        otherwise                                  -> invalid pair
   4. Bump arithmetic vs the base driver version per the policy.

A PR must not be able to silently redefine the policy against which
it is judged: the checker/workflow/fixture suite are TRUSTED config —
the workflow rejects any PR that modifies them (immutability step),
so governance changes ride the separate approved landing route with
local fixture evidence (tests/ci/test-version-bump.sh; plan §2.2
manual-equivalent rule).

Version specs may be filesystem paths (relative to --repo-root) or
'git-rev:path' refs resolved via `git show`. --main-driver is retained
as an alias of --base-driver (Appendix C manual invocation; the
workflow passes the event's exact base SHA).

Fixture tests: tests/ci/test-version-bump.sh.
Regression: tests/qual/regression-m9f04-pair-policy.sh.

Exit codes: 0 = pass, 1 = policy failure, 2 = internal/usage error
(unreadable or malformed values, malformed trusted destination info).
"""

import argparse
import os
import re
import subprocess
import sys

PY_VERSION_RE = re.compile(r'^BEEBCC_VERSION\s*=\s*["\'](\d+\.\d+\.\d+)["\']', re.M)
MK_VERSION_RE = re.compile(r'^VERSION\s*[?:]?=\s*(\d+\.\d+\.\d+)\s*$', re.M)
MILESTONE_RE = re.compile(r'^milestone/m([1-9][0-9]*)$')
WORK_BRANCH_RE = re.compile(r'^work/m([1-9][0-9]*)/[A-Za-z0-9._-]+$')
HOTFIX_RE = re.compile(r'^work/hotfix-[A-Za-z0-9._-]+$')

DEFAULTS = {
    'head_driver': 'driver/beebcc.py',
    'head_makefile': 'Makefile',
    'base_driver': 'origin/main:driver/beebcc.py',
    'base_makefile': 'origin/main:Makefile',
    'dest': 'main',
    'source': '',
    'expected_milestone': '',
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


def pair_policy(dest, source, expected, allow_maintenance):
    """Owner-mandated pair policy (M9-F04), enforced from TRUSTED
    destination information — not author classification / arbitrary
    source naming. Returns (kind, reason): kind is 'promotion' /
    'intermediate' / 'maintenance' or None (reject, with reason).

    - work branches (work/mN/...) target their MATCHING milestone
      only; every intermediate is +0.0.1.
    - only the EXPECTED milestone may promote to main (+0.1.0
      patch-zero); a promotion pair without trusted expected-
      milestone information cannot be verified and is rejected.
    - direct feature PRs to main are prohibited (any other source,
      including an empty source).
    - maintenance/hotfix requires the recognised work/hotfix-*
      routing AND the explicit --allow-maintenance approval flag.
    - milestone -> milestone and malformed names are invalid pairs."""
    dm = MILESTONE_RE.match(dest or '')
    if dest == 'main':
        sm = MILESTONE_RE.match(source or '')
        if sm:
            if not expected:
                return None, (f"promotion pair {source!r} -> main requires "
                              f"trusted --expected-milestone (the milestone "
                              f"currently being integrated)")
            if source != expected:
                return None, (f"only the expected milestone may promote: "
                              f"source {source!r} != expected "
                              f"{expected!r}")
            return 'promotion', f"expected milestone {source!r} promotes"
        if HOTFIX_RE.match(source or ''):
            if allow_maintenance:
                return 'maintenance', (f"recognised hotfix routing "
                                       f"{source!r} with explicit approval")
            return None, (f"maintenance route {source!r} -> main requires "
                          f"explicit approval (--allow-maintenance)")
        return None, (f"direct feature PRs to main are prohibited "
                      f"(source {source!r}); features land only via an "
                      f"accepted milestone")
    if dm:
        wm = WORK_BRANCH_RE.match(source or '')
        if wm and wm.group(1) == dm.group(1):
            return 'intermediate', (f"work branch {source!r} targets its "
                                    f"matching milestone {dest!r}")
        if wm:
            return None, (f"work branches target their matching milestone "
                          f"only: {source!r} does not match {dest!r}")
        return None, (f"invalid PR pair: source {source!r} -> destination "
                      f"{dest!r} (intermediate requires work/mN/... matching "
                      f"{dest!r})")
    return None, (f"invalid destination {dest!r} (main or milestone/mN)")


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
    ap.add_argument('--expected-milestone',
                    default=DEFAULTS['expected_milestone'],
                    help='TRUSTED expected milestone (milestone/mN) — the '
                         'milestone currently being integrated; only it may '
                         'promote to main (workflow-pinned)')
    ap.add_argument('--allow-maintenance', action='store_true',
                    help='explicit approval of the maintenance/hotfix route '
                         '(workflow passes only on the approved route)')
    args = ap.parse_args()
    root = args.repo_root

    expected = args.expected_milestone
    if expected and not MILESTONE_RE.match(expected):
        die(f"malformed --expected-milestone {expected!r} "
            f"(expected milestone/mN)")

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
    kind, reason = pair_policy(args.dest, args.source, expected,
                               args.allow_maintenance)
    if kind is None:
        failures.append(f"PR pair rejected: {reason}")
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
          f"({kind}: {args.source!r} -> {args.dest!r}; {reason}); mirrors "
          f"consistent at both ends (head {head_mk}, base {base_mk})")
    sys.exit(0)


if __name__ == '__main__':
    main()