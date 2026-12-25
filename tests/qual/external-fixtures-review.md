# External fixture review — M9.4b (plan §5 M9.4 item 5)

Date: 2026-12-25. Branch work/m9/04b-reducer (base milestone/m9 @ 7308287).
Scope: licence + pin + target-assumption + required-runtime review of the
external generators the plan names (Csmith, applicable GCC torture tests,
LLVM fixtures). **Nothing was vendored or installed** — vendoring any
external generator is an OUTSTANDING OWNER ITEM (licence/pin review below
is the input to that decision, per the M9.4 brief: "do NOT install
unpinned/unlicensed material into the repo").

Method: live verification against the canonical upstream sources (not
assumption). Fetches of 2026-12-25 recorded below.

## 1. GCC testsuite (gcc.c-torture and friends)

**Licence: GPLv3+ — VERIFIED, not assumed.**

- `gcc-mirror/gcc` root `COPYING3` = GNU General Public License **Version
  3, 29 June 2007** (fetched raw; the repo-root `COPYING` is the historic
  GPLv2 text — the operative v3 text is `COPYING3`).
- Testsuite file headers carry the suite licence explicitly: e.g.
  `gcc/testsuite/lib/gcc-dg.exp` — "under the terms of the GNU General
  Public License ... either version 3 of the License, or (at your option)
  any later version" (= **GPLv3+**).
- **The GCC Runtime Library Exception does NOT cover the testsuite.**
  `COPYING.RUNTIME` (fetched; v3.1, 31 March 2009) is "an additional
  permission under section 7 of GPLv3" that applies only to files bearing
  the notice that they are governed by GPLv3 + the Exception (GCC headers
  and runtime libraries — libgcc et al). Test-suite files carry no such
  notice; they are plain GPLv3+.
- Consequence for vendoring: GPLv3+ obligations (source availability,
  licence propagation for derivatives) apply to any vendored subset. The
  runtime exception is NOT a path around that.
- Runtime requirement: the suite driver is **DejaGnu** (testsuite README;
  gcc.gnu.org/pub/gcc/infrastructure). BeebCC's runners do not use
  DejaGnu; a subset would need its own harness (BeebCC evaluator-oracle
  discipline) or DejaGnu adoption (heavy).
- Target assumptions: the torture tests are written for the HOST compiler
  semantics (int width, shift behaviour, etc.). On a 16-bit-int target,
  host-derived expectations do not transfer; only cases whose expected
  result is target-derivable (or oracle-checked) are applicable.

## 2. Csmith

**Licence: BSD 2-clause ("BSD License") — VERIFIED.**

- Canonical repo `csmith-project/csmith` (the brief's "Csmith" = this
  project; note: there is NO `LICENSE` file — 404s on master/main for
  LICENSE/LICENSE.txt/LICENSE.md; the licence lives in **`COPYING`**,
  fetched 2026-12-25).
- Text: "Copyright (c) **2007-2018 The University of Utah**. Copyright
  (c) Csmith CONTRIBUTORS." + the two-condition BSD text (source
  redistribution retains the notice; binary redistribution reproduces it).
- **Date discrepancy recorded**: the M9.4 recon/brief quoted "Utah
  2007-2017"; the verified `COPYING` says **2007-2018**. The upstream text
  is authoritative; the brief's range is stale. (Verification, not
  assumption — this is exactly why the check was ordered.)
- Target assumptions (plan item 5): Csmith generates C99 programs and
  checks them with the compiler's own UBSan-style differential runs
  (-O0 vs -O2 host builds). **Csmith's host checksum alone is INSUFFICIENT
  on a 16-bit-int target** (recorded): the differential checks compare
  host builds of the generated program, not target-width expectations.
  On BeebCC's profile (16-bit int/short, 32-bit long, 16-bit pointers,
  freestanding, no host lib), generated programs must be re-oracle'd
  through an INDEPENDENT target-width expectation (the M9.2/M9.3
  evaluator approach) before any check counts. "Limit generated subsets
  to those with reliable independent expectations" (plan item 5) is the
  binding constraint.
- Required runtime: Csmith's own runtime header (csmith.h) + a C99
  freestanding subset; the generator is a host Python/C build (pin =
  upstream commit; NOT pinned here — nothing installed).

## 3. LLVM fixtures (llvm-test-suite / llvm unittests)

**Licence: Apache-2.0 WITH LLVM-exception — VERIFIED.**

- `llvm/llvm-project` `LICENSE.txt` (fetched via GitHub license API,
  2026-12-25): "The LLVM Project is under the Apache License v2.0 with
  LLVM Exceptions" + the Apache v2.0 text + the LLVM trailing-conditions
  clause (no endorsement by the LLVM Team/UIUC names).
- The pinned platform toolchain is llvm-mos (build/toolchain/llvm-mos,
  SDK tag v23.4.0 per driver pins). **Outstanding note for the
  researcher**: `llvm-mos/llvm-mos` reports GitHub license `NOASSERTION`
  and the local pin ships no license file at toolchain top level — the
  distribution inherits upstream LLVM's Apache-2.0-with-exception, but
  the pin's own licence statement should be recorded by the researcher
  (docs/hardware/ territory) before any llvm-mos artefact redistribution.
- Target assumptions: LLVM test fixtures assume host semantics; same
  16-bit-int caveat as above. Applicable subsets = those with independent
  target-derivable expectations.

## 4. Summary + disposition

| Fixture | Licence (verified) | Runtime need | 16-bit-int target fit | Vendoring |
|---|---|---|---|---|
| GCC testsuite | GPLv3+ (runtime exception does NOT cover tests) | DejaGnu (heavy) or custom harness | host-assumption tests; subset re-oracle required | outstanding owner item |
| Csmith | BSD 2-clause, Utah 2007-2018 (+ CONTRIBUTORS) | csmith.h runtime; host build | host checksum INSUFFICIENT; independent target oracle required | outstanding owner item |
| LLVM fixtures | Apache-2.0 WITH LLVM-exception | llvm test infra | host-assumption tests; subset re-oracle required | outstanding owner item |
| llvm-mos pin | NOASSERTION (researcher note) | — | — | n/a (already pinned) |

Disposition: the M9.4a/M9.4b in-repo generator (gen_random.py v1 +
evaluator oracle) already satisfies the plan's binding constraint
(independent target-width expectations, validated intermediates,
reject/ledger policy). External fixtures add coverage ONLY after:
(1) owner sign-off on vendoring (licence obligations above), (2) a pin
(commit SHA + licence file recorded), (3) a target-oracle mapping for
the generated subset. None of (1)-(3) is done; nothing installed.

## 5. Verification provenance (fetch log, 2026-12-25)

- gcc-mirror/gcc: COPYING3 (GPLv3 header), COPYING (historic GPLv2),
  COPYING.RUNTIME (v3.1 §7 additional permission), gcc/testsuite/README
  (DejaGnu), gcc/testsuite/lib/gcc-dg.exp (GPLv3+ header),
  gcc/testsuite/gcc.c-torture/execute/20000112-1.c (no per-file header —
  inherits suite licence).
- csmith-project/csmith: COPYING (BSD 2-clause; Utah 2007-2018);
  LICENSE* paths 404 (recorded).
- llvm/llvm-project: LICENSE.txt via GitHub license API (Apache-2.0
  WITH LLVM Exceptions + Apache v2.0 text).
- llvm-mos/llvm-mos: GitHub API license = NOASSERTION (recorded for the
  researcher).
- Fetch method: SearXNG metasearch (localhost:8081) for discovery;
  raw.githubusercontent.com / api.github.com for texts. gcc.gnu.org
  direct fetch returned 404 (server-side) — mirror used instead; the
  mirror is the canonical git history (gcc-mirror/gcc).