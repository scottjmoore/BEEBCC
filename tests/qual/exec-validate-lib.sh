# exec-validate-lib.sh — BeebCC M9-F02 (Fix-B) SHARED execution-contract
# entry points for the qualification runners (SINGLE SOURCE: all logic
# lives in tests/qual/exec-validate.py — this file only adapts the shell
# invocation; runners MUST NOT re-implement any check inline).
#
# Source AFTER setting QUAL (the tests/qual directory):
#   . "$QUAL/exec-validate-lib.sh"
#
# Contract (owner, Fix-B): capture the adapter rc IMMEDIATELY
# (rc=$? as the very next statement after the adapter invocation) and
# pass it to exec_validate_run / exec_validate_batches. A nonzero/
# invalid result FAILS the config/batch — never a silent skip.
#
# Functions (all print EXEC-VALID / EXEC-DIAG lines; rc 0 valid / 1
# invalid / 2 usage):
#   exec_validate_run <rc> <adapter.json> [extra exec-validate args]
#   exec_validate_batches <dirs-csv> <rcs-csv> [extra args]
#   exec_validate_capture <capture-file> <frame-str> [extra args]

exec_validate_run() {
    _evl_rc=$1; _evl_json=$2; shift 2
    python3 "$QUAL/exec-validate.py" --rc "$_evl_rc" \
        --adapter-json "$_evl_json" "$@"
}

exec_validate_batches() {
    _evl_dirs=$1; _evl_rcs=$2; shift 2
    python3 "$QUAL/exec-validate.py" --batches "$_evl_dirs" \
        --rcs "$_evl_rcs" "$@"
}

exec_validate_capture() {
    _evl_cap=$1; _evl_frame=$2; shift 2
    python3 "$QUAL/exec-validate.py" --capture-file "$_evl_cap" \
        --expected-frame-str "$_evl_frame" "$@"
}