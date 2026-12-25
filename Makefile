# BeebCC repository commands — PLAN.md §3:67-78; D7 RESOLVED
# (docs/m4-plan.md). M4-1 materializes `doctor` + `bootstrap`; M4-3 adds
# `smoke` + `test` + `install` (D7: "Implement commands as their
# milestones arrive", §3:78): smoke = driver build + example run through the
# established emulator runner (tools/m0run.sh); test = delegation to the
# suite per D6 (tests/m3/run-m3-suite.sh, SUITE v3); install = wrapper on
# tools/install.sh (D1). M8 WP3 (docs/m8-plan.md) wires the two deferred
# targets: `bench` (M6 measurement foundation, bench/README.md §1) and
# `release-check` (the §12 release gate — see the target comment).
#
# Missing tools/ROMs/machines are reported as EXPLICIT unavailable results
# (§3:78) — never silent; unavailable is not a pass (§9). Gate verdicts are
# three-state (BEEBCC-Audit-1.0.4 finding 4): PASS (every leg rc 0) /
# PARTIAL (no FAIL, >=1 leg rc 3 = explicit UNAVAILABLE) / FAIL (any other
# rc). Exit codes: 0 PASS / 3 PARTIAL / 1 FAIL. Leg aggregation lives in
# tools/mkgate.sh (sourced by tools/release-gate.sh).

SHELL = /bin/sh

# M8 WP3 version home: driver/beebcc.py BEEBCC_VERSION is the single source;
# VERSION here is the build-side mirror (tests/m8/run-m8-release.sh asserts
# the two agree; tools/mkrelease.py records the driver constant).
VERSION = 1.0.33

# §3:72 invocation forms: make smoke TARGET=model-b MODE=7 OPT=-Os
TARGET ?= model-b
MODE ?= 7
OPT ?= -Os
# make install prefix (D1: --prefix flag or PREFIX env; installer default
# /usr/local — passed explicitly here).
PREFIX ?= /usr/local
# make test evidence base: scratch under build/ (gitignored). Formal
# evidence runs are dispatch-driven (D6: artifacts/m3 frozen, M4 close ->
# artifacts/m4) — a convenience wrapper must not write recorded evidence.
TEST_EVID ?= build/test-evidence
# M8 WP3: make bench workload subset (default: every workload under
# bench/workloads/ — bench/run-bench.sh default).
WORKLOADS ?=

.PHONY: help doctor bootstrap smoke test test-all install bench release-check release-check-build

help:
	@echo "BeebCC repository commands (PLAN.md §3:67-78):"
	@echo "  make doctor     environment check — explicit OK/FAIL/UNAVAILABLE per item"
	@echo "  make bootstrap  pinned toolchain acquisition (delegates to toolchain/bootstrap.sh; idempotent, no rebuild)"
	@echo "  make smoke      TARGET=model-b MODE=7 OPT=-Os — driver build + example run (m0run/beebjit; exit 0 PASS / 3 PARTIAL if no test machine / 1 FAIL)"
	@echo "  make test       TARGET=model-b — suite legs with scope <= m4-3 ONLY (NOT every wired leg — see tests/m3/legs.conf; complete set: make test-all); evidence: \$\$TEST_EVID"
	@echo "  make test-all   TARGET=model-b — COMPLETE suite: every wired leg (--all); the full release command (rc 0 pass / 1 fail / 3 partial)"
	@echo "  make install    PREFIX=/usr/local — install the SDK tree (delegates to tools/install.sh; offline, D1)"
	@echo "  make bench      WORKLOADS=subset — bench/run-bench.sh (default all workloads; rc 0 pass / 1 fail / 3 partial)"
	@echo "  make release-check  §12 fast offline gate: version+doctor+bootstrap+smoke+manifest — three-state verdict PASS exit 0 / PARTIAL exit 3 / FAIL exit 1 (suite = dedicated D6 run)"
	@echo "  make release-check-build  BUILD-ONLY subset (version+bootstrap+manifest; no execution legs) — NOT the release gate"

doctor:
	@sh tools/doctor.sh

bootstrap:
	@sh toolchain/bootstrap.sh

# make smoke — body lives in tools/smoke.sh (audit 1.0.4 finding 4: make
# masks a failing recipe as rc 2, so the gate needs the true 0/1/3 rc —
# the script is the contract; this target is the convenience wrapper).
smoke:
	@T='$(TARGET)' M='$(MODE)' O='$(OPT)' sh tools/smoke.sh

# make test — milestone-scoped suite subset ONLY (audit 1.0.4 finding 4:
# the old "every wired leg" claim was wrong — --milestone m4-3 selects the
# 21 legs whose scope is <= m4-3; the 20 later legs incl. beebdisc,
# m8-release, the ROM legs and the m5-5 audit regression suites are
# excluded, some profile-specific).
# The complete command is `make test-all` (suite --all, every wired leg).
test:
	@[ '$(TARGET)' = model-b ] || { echo "test: unsupported target $(TARGET) — only model-b exists at M4 (§3:59-63)"; exit 2; }
	@echo "test: delegating to the suite (D6): --milestone m4-3 = legs with scope <= m4-3 ONLY (NOT every wired leg — see tests/m3/legs.conf; complete set: make test-all), evidence $(TEST_EVID)"
	@sh tests/m3/run-m3-suite.sh --milestone m4-3 --evidence-dir $(TEST_EVID)

# make test-all — the complete release command: every wired leg
# (tests/m3/run-m3-suite.sh --all; 41 legs). Suite rc: 0 pass / 1 fail /
# 3 partial — propagated as-is (§9 doctrine).
test-all:
	@[ '$(TARGET)' = model-b ] || { echo "test-all: unsupported target $(TARGET) — only model-b exists at M4 (§3:59-63)"; exit 2; }
	@echo "test-all: delegating to the suite (D6): --all = every wired leg (complete release command; rc 0 pass / 1 fail / 3 partial), evidence $(TEST_EVID)"
	@sh tests/m3/run-m3-suite.sh --all --evidence-dir $(TEST_EVID)

install:
	@sh tools/install.sh --prefix $(PREFIX)

# make bench — M6 measurement foundation (bench/README.md §1; PLAN §10):
# delegates to bench/run-bench.sh. Default = every workload under
# bench/workloads/; WORKLOADS="sieve crc16" selects a subset. Runner rc:
# 0 = pass | 1 = fail | 3 = partial (PARTIAL/UNAVAILABLE rows — recorded
# results, never passes; make propagates the nonzero rc, §9 doctrine).
bench:
	@sh bench/run-bench.sh $(WORKLOADS)

# make release-check — M8 WP3 release gate (docs/m8-plan.md WP3; PLAN §12).
# Body: tools/release-gate.sh (thin wrapper here; the script carries the
# true exit codes — make masks a failing recipe as rc 2, printing
# "Error N" with the inner N). Offline, POSIX sh; missing tools/ROMs/
# machines => EXPLICIT unavailable results (§3:78 doctrine — never silent;
# unavailable is not a pass, §9). Legs (each logged to
# build/release-check-<stamp>/<leg>.log):
#   version   driver --version carries the VERSION mirror above
#   doctor    environment check (tools/doctor.sh; rc 0 = no FAIL)
#   bootstrap pinned toolchain verification (toolchain/bootstrap.sh —
#             idempotent skip path when already installed)
#   smoke     driver build + example run (tools/smoke.sh as-is)
#   manifest  tools/mkrelease.py emits build/release-manifest.txt and
#             --check re-verifies it against the tracked tree
# Deliberately NOT a leg: the test suite. This wrapper's own log writes
# (build/release-check-*, build/smoke-*) are flagged by the embedded
# suite's integrity check — a fast suite run would be self-contaminated;
# suite correctness is a dedicated D6 clean-window run (separate gate).
# Verdict (three-state, audit 1.0.4 finding 4 — leg logic in
# tools/mkgate.sh): every leg rc 0 => RELEASE-CHECK VERDICT: PASS (exit 0);
# no FAIL but >=1 leg rc 3 (explicit UNAVAILABLE, e.g. smoke without a test
# machine) => PARTIAL (exit 3); any other rc (build/run failure, missing
# command 127, timeout 124) => FAIL (exit 1). A PASS here never claims
# runtime qualification — that remains the dedicated D6 suite gate (§9/§12).
# Evidence: build/release-check-<stamp>/ (gitignored; §9 archive at RC).
release-check:
	@sh tools/release-gate.sh --target '$(TARGET)' --mode '$(MODE)' --opt '$(OPT)' --version '$(VERSION)'

# make release-check-build — BUILD-ONLY subset (audit 1.0.4 finding 4: an
# optional, clearly-named check that is unmistakably NOT the release gate):
# version + bootstrap + manifest legs only — no doctor, no smoke, no
# execution. Same three-state verdict mechanics (PASS 0 / PARTIAL 3 /
# FAIL 1). The full gate remains `make release-check`; runtime
# qualification remains the dedicated D6 suite run (§9/§12).
release-check-build:
	@sh tools/release-gate.sh --build-only --version '$(VERSION)'
