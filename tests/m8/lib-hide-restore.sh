# tests/m8/lib-hide-restore.sh — hide/restore mechanism for the release-gate
# regression harness (BEEBCC audit WP2 fix; MEDIUM). SOURCED by
# tests/m8/test-release-gate.sh (and its --interrupt-probe self-test); not
# executable standalone.
#
# Parameterised on purpose: callers supply SRC/BACKUP paths. The harness
# points them at per-invocation scratch (or fixture) paths and NEVER at a
# live emulator installation — WP3 runs legs in per-slot git-archive
# snapshots where build/upstream may be a symlink into the live tree, and
# moving through that symlink would move the LIVE install (parallel slots
# would see it vanish mid-run). Isolation beats live-tree surgery.
#
# Contract (audit WP2 requirements 1-6):
#   hr_hide SRC BACKUP
#     * BACKUP exists (any type, incl. dangling symlink) -> REFUSE (rc 1,
#       loud). An existing backup is never overwritten or deleted (req 4).
#     * SRC absent (not a directory) -> already unavailable: a VALID
#       initial condition for testing unavailable behaviour; no-op rc 0,
#       nothing recorded, NO placeholder created (req 1).
#     * otherwise -> mv SRC BACKUP and RECORD the move (req 2).
#   hr_restore
#     * Nothing moved by THIS invocation -> no-op rc 0 (req 3: restore
#       only own moves; foreign backups are left alone).
#     * SRC reappeared since the move -> REFUSE (rc 1) and KEEP the backup
#       on disk — never delete, never overwrite user-owned data (reqs 4/6).
#     * otherwise -> mv BACKUP SRC; clear the record.
#   hr_install_traps CLEANUP_FN
#     * trap EXIT -> CLEANUP_FN; trap INT -> exit 130; trap TERM -> exit
#       143 (each exit runs CLEANUP_FN via the EXIT trap): cleanup works
#       on normal exit, failure AND interruption (req 5).
#
# State: HR_MOVED (1 once hr_hide moved something, 0 otherwise), HR_SRC,
# HR_BAK. Single outstanding move at a time (the harness's usage).
set -u

HR_MOVED=0
HR_SRC=''
HR_BAK=''

hr_hide() { # SRC BACKUP
	if [ -e "$2" ] || [ -L "$2" ]; then
		echo "hide-restore: $2 already exists — refusing to move $1 over it (never clobber)" >&2
		return 1
	fi
	if [ ! -d "$1" ]; then
		# Initially absent = already unavailable (audit WP2 req 1).
		return 0
	fi
	mv -- "$1" "$2" || return 1
	HR_MOVED=1
	HR_SRC=$1
	HR_BAK=$2
	return 0
}

hr_restore() {
	if [ "$HR_MOVED" != 1 ]; then
		return 0
	fi
	if [ -e "$HR_SRC" ] || [ -L "$HR_SRC" ]; then
		echo "hide-restore: $HR_SRC reappeared — refusing to overwrite; backup preserved at $HR_BAK" >&2
		return 1
	fi
	mv -- "$HR_BAK" "$HR_SRC" || return 1
	HR_MOVED=0
	HR_SRC=''
	HR_BAK=''
	return 0
}

hr_install_traps() { # CLEANUP_FN
	# $1 expands NOW (trap command string); the cleanup fn name is fixed.
	trap "$1" EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
}
