# BeebCC repository commands — PLAN.md §3:67-78; D7 RESOLVED
# (docs/m4-plan.md). M4-1 materializes `doctor` + `bootstrap`; M4-3 adds
# `smoke` + `test` + `install` (D7: "Implement commands as their
# milestones arrive", §3:78): smoke = driver build + example run through the
# established emulator runner (tools/m0run.sh); test = delegation to the
# suite per D6 (tests/m3/run-m3-suite.sh, SUITE v3); install = wrapper on
# tools/install.sh (D1). Deferred with recorded reasons: bench = M6 (§10 —
# M4 must not pre-empt measurement work), release-check = M8 (§12).
#
# Missing tools/ROMs/machines are reported as EXPLICIT unavailable results
# (§3:78) — never silent; unavailable is not a pass (§9).

SHELL = /bin/sh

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

.PHONY: help doctor bootstrap smoke test install

help:
	@echo "BeebCC repository commands (PLAN.md §3:67-78):"
	@echo "  make doctor     environment check — explicit OK/FAIL/UNAVAILABLE per item"
	@echo "  make bootstrap  pinned toolchain acquisition (delegates to toolchain/bootstrap.sh; idempotent, no rebuild)"
	@echo "  make smoke      TARGET=model-b MODE=7 OPT=-Os — driver build + example run (m0run/beebjit; UNAVAILABLE if no test machine)"
	@echo "  make test       TARGET=model-b — delegate to the suite (tests/m3/run-m3-suite.sh --milestone m4-3; evidence: \$\$TEST_EVID)"
	@echo "  make install    PREFIX=/usr/local — install the SDK tree (delegates to tools/install.sh; offline, D1)"
	@echo ""
	@echo "Deferred: bench (M6, §10), release-check (M8, §12)."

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
