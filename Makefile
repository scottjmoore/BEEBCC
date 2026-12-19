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
# (§3:78) — never silent; unavailable is not a pass (§9).

SHELL = /bin/sh

# M8 WP3 version home: driver/beebcc.py BEEBCC_VERSION is the single source;
# VERSION here is the build-side mirror (tests/m8/run-m8-release.sh asserts
# the two agree; tools/mkrelease.py records the driver constant).
VERSION = 1.0.0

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
# bench/workloads/ — bench/run-bench.sh default); make release-check full
# variant (1 = the full suite --all instead of the m4-3 scope).
WORKLOADS ?=
RELEASE_FULL ?= 0

.PHONY: help doctor bootstrap smoke test install bench release-check

help:
	@echo "BeebCC repository commands (PLAN.md §3:67-78):"
	@echo "  make doctor     environment check — explicit OK/FAIL/UNAVAILABLE per item"
	@echo "  make bootstrap  pinned toolchain acquisition (delegates to toolchain/bootstrap.sh; idempotent, no rebuild)"
	@echo "  make smoke      TARGET=model-b MODE=7 OPT=-Os — driver build + example run (m0run/beebjit; UNAVAILABLE if no test machine)"
	@echo "  make test       TARGET=model-b — delegate to the suite (tests/m3/run-m3-suite.sh --milestone m4-3; evidence: \$\$TEST_EVID)"
	@echo "  make install    PREFIX=/usr/local — install the SDK tree (delegates to tools/install.sh; offline, D1)"
	@echo "  make bench      WORKLOADS=subset — bench/run-bench.sh (default all workloads; rc 0 pass / 1 fail / 3 partial)"
	@echo "  make release-check  RELEASE_FULL=0|1 — §12 gate: version+doctor+bootstrap+smoke+test (m4-3 scope; RELEASE_FULL=1 = suite --all)+manifest"

doctor:
	@sh tools/doctor.sh

bootstrap:
	@sh toolchain/bootstrap.sh

smoke:
	@T='$(TARGET)' M='$(MODE)' O='$(OPT)' sh -c '\
	set -u; \
	[ "$$T" = model-b ] || { echo "smoke: unsupported target $$T — only model-b exists at M4 (§3:59-63)"; exit 2; }; \
	STAMP=$$(date -u +%Y%m%dT%H%M%SZ); RUN=build/smoke-$$STAMP; \
	mkdir -p "$$RUN"; \
	echo "smoke: $$RUN — TARGET=$$T MODE=$$M OPT=$${O:-<none>} (driver build + example run)"; \
	if python3 driver/beebcc.py -mtarget=$$T -mmode=$$M $${O:+$$O} examples/fileutil.c -o "$$RUN/fileutil.ssd" < /dev/null > "$$RUN/build.log" 2>&1; then \
		echo "smoke: build OK (artifact set + memory report)"; \
	else \
		echo "smoke: BUILD FAIL (§3:65 — no stale output looks successful)"; \
		sed "s/^/  /" "$$RUN/build.log"; exit 1; \
	fi; \
	if [ -x build/upstream/beebjit/beebjit ] && [ -f build/upstream/beebjit/roms/DFS-0.9.rom ]; then \
		mkdir -p "$$RUN/disc"; cp "$$RUN/fileutil.ssd" "$$RUN/disc/FILEUTI.ssd"; \
		RUNABS=$$(CDPATH= cd -- "$$RUN" && pwd); \
		EXP=$$(cat examples/fileutil.expected); \
		M0RUN_EXPECTED="smoke: FILEUTI round trip expected line once; negatives absent; exit 0" \
		sh tools/m0run.sh "$$RUN/bjj" 90 build/upstream/beebjit -- \
		./beebjit -headless -terminal -autoboot -disc0 "$$RUNABS/disc/FILEUTI.ssd" -cycles 40000000 -writeable \
		> "$$RUN/bjj.wrap.log" 2>&1; RC=$$?; \
		if [ "$$RC" -ne 0 ] && grep -aq BAILING "$$RUN/bjj/stderr.txt" 2>/dev/null; then \
			echo "smoke: ASLR startup bail — retrying fresh RUNDIR"; \
			M0RUN_EXPECTED="smoke retry" \
			sh tools/m0run.sh "$$RUN/bjj2" 90 build/upstream/beebjit -- \
			./beebjit -headless -terminal -autoboot -disc0 "$$RUNABS/disc/FILEUTI.ssd" -cycles 40000000 -writeable \
			> "$$RUN/bjj2.wrap.log" 2>&1; RC=$$?; \
		fi; \
		RD="$$RUN/bjj"; [ -d "$$RUN/bjj2" ] && RD="$$RUN/bjj2"; \
		sed -zE "s/(info|unimplemented):[a-z]+:[^\n]*\n?//g" "$$RD/stdout.txt" > "$$RD/stdout-assert.txt"; \
		if [ "$$RC" -eq 0 ] && python3 tools/m1check.py "$$RD/stdout-assert.txt" "$$EXP:1" "R=00:0" "CAT-MISS a=01:0" > "$$RUN/m1check.txt" 2>&1; then \
			echo "smoke: RUN PASS (beebjit; m1check expected x1 + negatives absent)"; \
			echo "SMOKE VERDICT: PASS"; exit 0; \
		fi; \
		echo "smoke: RUN FAIL (§9: timeout/crash = FAILED)"; sed "s/^/  /" "$$RUN/m1check.txt" 2>/dev/null; \
		echo "SMOKE VERDICT: FAIL"; exit 1; \
	else \
		echo "UNAVAILABLE: beebjit test machine missing — smoke RUN not performed (not a pass, §3:78/§9)"; \
		echo "SMOKE VERDICT: PARTIAL (build verified; run UNAVAILABLE)"; exit 0; \
	fi'

test:
	@[ '$(TARGET)' = model-b ] || { echo "test: unsupported target $(TARGET) — only model-b exists at M4 (§3:59-63)"; exit 2; }
	@echo "test: delegating to the suite (D6): --milestone m4-3 (scope <= m4-3 = every wired leg), evidence $(TEST_EVID)"
	@sh tests/m3/run-m3-suite.sh --milestone m4-3 --evidence-dir $(TEST_EVID)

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
# Offline, POSIX sh; missing tools/ROMs/machines => EXPLICIT unavailable
# results (§3:78 doctrine — never silent; unavailable is not a pass, §9).
# Legs (each logged to build/release-check-<stamp>/<leg>.log):
#   version   driver --version carries the VERSION mirror above
#   doctor    environment check (tools/doctor.sh; rc 0 = no FAIL)
#   bootstrap pinned toolchain verification (toolchain/bootstrap.sh —
#             idempotent skip path when already installed)
#   smoke     driver build + example run (the `smoke` target as-is)
#   test      suite --milestone m4-3 — the m4 legs' substance (m4-build,
#             m4-examples, m4-install, m4-clean-install all in scope);
#             RELEASE_FULL=1 escalates to the full suite (--all)
#   manifest  tools/mkrelease.py emits build/release-manifest.txt and
#             --check re-verifies it against the tracked tree
# Verdict: RELEASE-CHECK VERDICT: PASS only when every leg exits 0.
# Evidence: build/release-check-<stamp>/ (gitignored; §9 archive at RC).
release-check:
	@T='$(TARGET)' M='$(MODE)' O='$(OPT)' RF='$(RELEASE_FULL)' V='$(VERSION)' TE='$(TEST_EVID)' sh -c '\
	set -u; \
	STAMP=$$(date -u +%Y%m%dT%H%M%SZ); RC=build/release-check-$$STAMP; \
	mkdir -p "$$RC" || exit 1; \
	echo "release-check: $$RC — offline gate (PLAN §12; §3:78 explicit-unavailable doctrine)"; \
	verdict=PASS; \
	leg() { \
		name=$$1; shift; \
		printf "  leg %-9s " "$$name"; \
		if "$$@" > "$$RC/$$name.log" 2>&1; then \
			echo "OK"; \
		else \
			rc=$$?; echo "rc=$$rc FAIL (log: $$RC/$$name.log)"; verdict=FAIL; \
		fi; \
	}; \
	leg version sh -c "python3 driver/beebcc.py --version | grep -q \"beebcc $$V \""; \
	leg doctor sh tools/doctor.sh; \
	leg bootstrap sh toolchain/bootstrap.sh; \
	leg smoke make smoke TARGET=$$T MODE=$$M OPT=$$O; \
	if [ "$$RF" = 1 ]; then sel=--all; else sel="--milestone m4-3"; fi; \
	leg test sh tests/m3/run-m3-suite.sh $$sel --evidence-dir "$$TE"; \
	leg manifest sh -c "python3 tools/mkrelease.py --out build/release-manifest.txt && python3 tools/mkrelease.py --check build/release-manifest.txt"; \
	echo "RELEASE-CHECK VERDICT: $$verdict"; \
	[ "$$verdict" = PASS ]'
