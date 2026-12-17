# BeebCC repository commands — PLAN.md §3:67-78; D7 RESOLVED
# (docs/m4-plan.md). M4-1 materializes `doctor` + `bootstrap` ("Implement
# commands as their milestones arrive", §3:78): M4-3 adds smoke/test/install
# (D7); deferred with recorded reasons: bench = M6 (§10 — M4 must not
# pre-empt measurement work), release-check = M8 (§12).
#
# Missing tools/ROMs/machines are reported as EXPLICIT unavailable results
# (§3:78) — never silent; unavailable is not a pass (§9).

SHELL = /bin/sh

.PHONY: help doctor bootstrap

help:
	@echo "BeebCC repository commands (PLAN.md §3:67-78):"
	@echo "  make doctor     environment check — explicit OK/FAIL/UNAVAILABLE per item"
	@echo "  make bootstrap  pinned toolchain acquisition (delegates to toolchain/bootstrap.sh; idempotent, no rebuild)"
	@echo ""
	@echo "M4-3 will add: smoke TARGET=model-b MODE=7 OPT=-Os, test TARGET=model-b, install (D7)."
	@echo "Deferred: bench (M6, §10), release-check (M8, §12)."

doctor:
	@sh tools/doctor.sh

bootstrap:
	@sh toolchain/bootstrap.sh
