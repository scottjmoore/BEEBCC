# tools/mkgate.sh — three-state leg runner for the release gate
# (BEEBCC-Audit-1.0.4 finding 4). SOURCED by tools/release-gate.sh
# (make release-check / make release-check-build); not executable
# standalone.
#
# Doctrine (PLAN §3:78 / §9): explicit results, never silent; unavailable
# is not a pass. Per leg:
#   rc 0  -> OK
#   rc 3  -> PARTIAL (the leg's own explicit UNAVAILABLE result — e.g.
#            smoke with no test machine; the leg says so, we propagate it)
#   other -> FAIL (build/run failure rc 1/2, missing command 127,
#            timeout 124, ...)
# Aggregate precedence: FAIL > PARTIAL > PASS. The caller prints the
# verdict line and maps it to the exit code (PASS 0 / PARTIAL 3 / FAIL 1).
#
# Usage (after sourcing):
#   gate_leg LOGDIR NAME CMD [ARGS...]
# Runs CMD (argv after NAME), captures output to LOGDIR/NAME.log, prints
# one "  leg NAME ..." line, and updates GATE_VERDICT (initial PASS).

GATE_VERDICT=PASS

gate_leg() {
	_dir=$1; _name=$2; shift 2
	printf "  leg %-9s " "$_name"
	_rc=0
	"$@" > "$_dir/$_name.log" 2>&1 || _rc=$?
	case $_rc in
	0)	echo "OK" ;;
	3)	echo "PARTIAL (rc=3 — leg UNAVAILABLE, log: $_dir/$_name.log)"
		[ "$GATE_VERDICT" = FAIL ] || GATE_VERDICT=PARTIAL ;;
	*)	echo "rc=$_rc FAIL (log: $_dir/$_name.log)"
		GATE_VERDICT=FAIL ;;
	esac
	return 0
}