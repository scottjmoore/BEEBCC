#!/bin/sh
# tests/driver/run-fs-safety.sh — BeebCC driver filesystem-safety suite.
# v1.0.12: the three HIGH data-loss defects of the v1.0.11 audit
# (F-11/F-12/F-13) + the option-sweep rejections + the single planning
# stage. v1.0.13: the two HIGH data-loss defects of the v1.0.12 audit
# (F-14 implicit-dep planning REGRESSION / F-15 forced-include deletion)
# + the architecture-review escapes (F-14B-class unguarded writes,
# @file response files) + INDEPENDENT ORACLE comparisons (raw pinned
# clang — expected results are NEVER derived from the implementation).
#
# v1.0.11 defects (audit @ 2e37e5f, director-reproduced):
#   F-11 dependency output overwrites source files — argument parsing lost
#     option-value associations for -M*: joined -MFdep.c wrote its dep file
#     OVER the input dep.c (rc=0); separated -MF main.d misclassified the
#     value as an input TU (clang: no such file).
#   F-12 forced-include files can be deleted — -include/-imacros values are
#     FILES THE BUILD READS but were never registered as protected inputs:
#     -include app.map with -o app.bin derived the name app.map, the stale
#     cleaner deleted it, the compile then failed 'file not found'.
#   F-13 incorrect output destination through symlink parents —
#     os.path.abspath collapsed '..' LEXICALLY before symlink resolution:
#     -o alias/../app.ssd (alias -> actual/sub) overwrote the ROOT app.ssd
#     while the OS-resolved destination actual/app.ssd stayed untouched.
#
# v1.0.12 defects (audit @ fa47c19, director-reproduced):
#   F-14 implicit dep planning REGRESSION — the v1.0.12 implicit-dest guess
#     (<input dir>/<input stem>.d) disagreed with clang's REAL behaviour
#     (MEASURED: <dir of -o>/<stem of -o>.d, OUTPUT-derived):
#     F-14A: an unrelated source-side <stem>.d was DELETED (rc=0, the build
#       never regenerates it — v1.0.11 preserved it);
#     F-14B: a symlink planted at the REAL dest (obj/b.d -> ../src/a.c) was
#       written THROUGH by clang (src/a.c clobbered, rc=0) — the planned
#       dest differed from the actual one, so no preflight guarded it.
#   F-15 forced-include files deleted via the search path — -include
#     app.map resolves through -I dirs (MEASURED order: CWD first, primary
#     file's dir NOT searched, -iquote > -I > -isystem > C_INCLUDE_PATH >
#     -idirafter > platform dirs); v1.0.12 protected only the LITERAL
#     value (CWD-relative), so -Iinc -include app.map -o inc/app.bin
#     DELETED the resolved inc/app.map and the compile then failed.
#
# v1.0.14 defects (audit @ f2f8c86, director-reproduced; oracle = pinned
# mos-bbc-clang run DIRECTLY — expectations never derived from the driver):
#   F-16 (HIGH) failed discovery authorised input deletion — the -M
#     discovery run's rc was IGNORED: a fatal preprocessor error (missing
#     header) yielded an EMPTY closure, and the stale cleaner then deleted
#     the resolved forced include (a derived output name) before the build
#     failed. Exact repro: -Iinc -include app.map main.c(+missing.h)
#     -o inc/app.bin DELETED inc/app.map. Owner core invariant: incomplete
#     dependency discovery must NEVER authorise destructive filesystem
#     operations.
#   F-17 (MED-HIGH) Makefile dep decoding unreliable — MEASURED oracle
#     escaping: '$' -> '$$' (the v1.0.13 blanket-backslash strip passed it
#     through unchanged), ' ' -> '\ ' and '#' -> '\#' (handled), a
#     backslash INSIDE a name is NORMALISED to '/' and a raw TAB stays a
#     separator — both UNRECOVERABLE from the dep list. Ordinary #include
#     of 'a$b.map' / 'a\b.map' / 'a<TAB>b.map' + derived-name collision
#     DELETED the real file (the -include variant was caught by the
#     literal belt-and-braces; the gap was the decoded closure).
#   F-18 (LOW, doc) -M/-MM WITH -o: clang writes the dep output INTO the
#     -o file (measured, driver AND oracle agree) — README wording fix,
#     drafted in the v1.0.14 report (README is director-owned).
# v1.0.14 cases:
#   F130..F138 F-16 family — fail-closed on incomplete discovery:
#     -include/-imacros shapes, EMPTY enumeration (single TU fatal) vs
#     PARTIAL enumeration (multi-TU, first TU's deps emitted), #error
#     preprocess failure, compiler invocation failure (non-executable cc),
#     malformed + empty discovery output (fake toolchain), missing input
#   F140..F149 F-17 family — $, \, TAB, space, #, :, Unicode, combination,
#     -include, nested header-includes-header: every shape REJECTED with
#     the FULL tree preserved (snapshot incl. inode/nlink/symlink targets)
#   F150..F152 legitimate builds (nested chain, -MG -M missing-header
#     tolerance, -include with $ in name — NO collision — all succeed)
# v1.0.15 defects (audit @ 5891af8, director-reproduced; independent
#   external validation of v1.0.14):
#   F-19 (CRITICAL) unconditional discovery rejects legitimate operations:
#     v1.0.14's unconditional -M discovery requires a NON-EMPTY dep list;
#     operations that legitimately produce EMPTY dep output die rc=2
#     "dependency discovery produced no dependencies": F-19a README
#     workflow object-only link (main.o util.o -> prog.bin: objects are
#     not preprocessed — no dep lines), F-19b plain .s assembly (.s goes
#     straight to the assembler). Fix: classify inputs by actual
#     compilation requirements (MEASURED pinned-clang table: dep sources
#     .c/.cc/.../.S + -x dep languages vs .i/.ii/.mi previously-
#     preprocessed, .s/.asm assembler, .o/.a/.so + unknown-ext linker);
#     discovery runs ONLY where applicable; empty is accepted ONLY when
#     demonstrably legitimate (no preprocessed inputs -> discovery not
#     required; dep sources present -> empty still fatal, F-16 KEPT).
#     -x language selection parsed properly (value never leaks into
#     inputs; sticky per clang semantics).
#   F-20 (HIGH) existence != verified identity: the per-token existence
#     check passes when clang's LOSSY Makefile representation maps one
#     legitimate filename onto ANOTHER EXISTING filename: F-20a
#     backslash-in-name normalisation ('a\b.map' -> token 'a/b.map' +
#     real unrelated a/b.map exists -> the real include DELETED by stale
#     cleanup), F-20b TAB-in-name splitting ('x<TAB>y.map' -> tokens 'x'
#     + 'y.map' both existing -> the tab-named include DELETED). Fix:
#     GENERAL ambiguity detection (owner directive: prefer general over
#     narrow special cases) — for each decoded token, a PRE-
#     NORMALISATION variant (backslash at any '/' position; TAB-joined
#     fragment runs) exists as a DIFFERENT existing file -> AMBIGUOUS ->
#     die fail-closed BEFORE destructive cleanup. Lossless channels
#     measured (all lossy or unavailable: -M/-MD/-MM share the Makefile
#     format; -MJ = compilation DB, no dep info; -E linemarkers rejected
#     v1.0.14 — quote ambiguity) — detection, not channel-hopping.
#     Assembler-level .include/.incbin: INVISIBLE to -M (measured) —
#     best-effort literal protection (scan_asm_includes) + documented.
# v1.0.15 cases:
#   F160..F167 F-19 family — legitimate operations restored: object-only
#     link, plain .s, .i/.ii preprocessed inputs, .S, mixed C+.o, -x c,
#     -x none, .a archive link (all rc=0, artifacts valid)
#   F170..F176 F-20 family — ambiguity fail-closed: F-20a/F-20b exact
#     repros, 2-backslash subset enumeration, -MG + existing variant,
#     -I-dir variant base, normal multi-slash token NO false positive
#   F180..F185 assembler .include/.incbin literal protection (scan) —
#     F182..F185: case-insensitive directive names (QA MEDIUM gap: the
#     assembler accepts .INCLUDE/.IncBin case-insensitively, MEASURED; the
#     scan was lowercase-only, so an uppercase literal bypassed protection)
#   N-F19a/N-F19b/N-F20a/N-F20b + RE-* — negctl @ 5891af8 (v1.0.14):
#     pre-fix impl shows F-19/F-20; fixed impl restores/refuses
# v1.0.16 defects (audit @ 3de01b7, director-reproduced; independent
#   validation of v1.0.15; oracle = pinned llvm-mos assembler behaviour
#   MEASURED first-hand — search paths, directive syntax, cycles):
#   F-21 (HIGH) assembly-asset DELETION: the v1.0.15 .include/.incbin
#     scan required the directive at LINE START (a LABEL broke the match)
#     and did not RECURSE into included files — labelled (`graphics_data:
#     .incbin "app.img"`) and nested (a.s -> b.inc -> asset) literals
#     slipped past protection; the stale cleaner DELETED the asset when
#     it collided with a derived output name (rc=1 asset-missing). Fix:
#     loose safe-direction matching (labels/comments/mixed case), cycle-
#     safe recursive scan (asm .include + C #include for the .S class —
#     MEASURED: -M sees the C-included file but NOT the asm literals
#     inside it), language-aware selection (-x assembler), superset
#     candidate set {CWD, file dir, -I dirs} (MEASURED search model:
#     CWD + -I only; absolute verbatim; -iquote/-isystem/-idirafter
#     never reach the assembler).
#   F-22 (HIGH) ambiguity threshold escape: the v1.0.15 enumeration was
#     k<=2 all-subsets / k>=3 single-positions — an ARBITRARY separator-
#     count limit: 'inc/a\b\c.map' -> token 'inc/a/b/c.map' (k=3) ->
#     single-position variants only -> the real two-backslash file
#     ESCAPED -> DELETED. Fix: EXACT DFS over slash positions (keep vs
#     backslash) with existence pruning — sound (a path resolves only if
#     every parent component exists), bounded by existing structure
#     (never 2^k on ordinary deep trees), NO threshold (nothing silently
#     accepted); tab-run joins checked for backslash variants too
#     (combined tab+backslash shape).
#   WP3: publication destinations revalidated immediately before
#     publication (lexists — a destination reappearing during the build
#     is refused; ADR draft: build/adr-drafts/0018).
# v1.0.16 cases:
#   F190..F199 F-21 family — labelled/nested/cycle/case/-x assembler/
#     zero-length/partial-range/.S-C-include collision refusals +
#     non-conflicting successes (every collision has its legitimate
#     equivalent)
#   F200..F208 D-1 family — macro \f-substitution collision (.incbin +
#     .include), embedded "p\f" refusal, literal-only macro build,
#     policy-b call-site-literal enforcement, included-file macro,
#     unresolvable literal, pure include-cycle refusal
#   F210..F216 F-22 family — k=3 exact repro, k=4 all + non-adjacent,
#     combined tab+backslash, deep-tree no-false-positive, -I-base
#   N-F21a/N-F21b/N-F22 + RE-* — negctl @ 3de01b7 (v1.0.15): pre-fix
#     impl DELETES; fixed impl refuses preserving everything
# v1.0.17 defects (audit @ 8116e91, director-reproduced; independent
#   validation of v1.0.16; oracle = pinned llvm-mos assembler behaviour
#   MEASURED first-hand — separator grammar, '-E' expansion fidelity,
#   zero-write):
#   F-23 (HIGH) no-whitespace separator bypass: the scan required `\s+`
#     between .include/.incbin and the argument; the pin ACCEPTS the
#     no-whitespace form (`.incbin"app.img"`, `.include"app.img"` rc=0)
#     and C-comment separators — a colliding asset in those forms
#     bypassed protection and the stale cleaner DELETED it (rc=1
#     asset-missing). Fix: the separator pattern covers exactly the
#     MEASURED-accepted grammar (whitespace / none / /* */ combinations);
#     REJECTED pin forms (form feed, comma, //, ;, next-line argument,
#     angle brackets — MEASURED rc=1) read nothing.
#   F-23-QA-1 (MEDIUM-HIGH, QA remediation of the v1.0.17 branch @
#     498799c): a separator comment SPANNING LINES (`X: .incbin /* multi
#     \n line */ "app.img"` — ORACLE: ACCEPTED rc=0, asset genuinely
#     read; same for .include) is invisible to the LINE-BASED scan (the
#     v1.0.17 comment alternative has no DOTALL) — the form bypassed
#     protection: the branch QUARANTINED the colliding asset (rc=1), the
#     8116e91 base DELETED it (negctl N-F23M/N-F23MI below). Fix:
#     comment NORMALISATION before line matching (string-aware — a
#     comment-like sequence inside a quoted STRING stays literal,
#     MEASURED: strings are strings; `\"` escape pair MEASURED).
#     Over-matching only (joined lines can expose MORE matches); no
#     false negative introduced.
#   F-24 (HIGH) CPP-expanded text invisible: .S / -x assembler-with-cpp
#     inputs are preprocessed before the assembler reads them (MEASURED:
#     '-E' output IS the directive stream — `#define ASSET "app.img"` +
#     `.incbin ASSET` -> `.incbin "app.img"` F-24A; `#define LOAD
#     .incbin` + `LOAD "app.img"` -> `.incbin "app.img"` F-24B;
#     command-line -D, #if branches, nested #include, -include/-imacros
#     all honoured). The raw-text scan missed every macro-generated
#     filename/directive — DELETED on collision. Fix: scan the compiler
#     '-E' expansion in the build's include context ('-E' verified
#     zero-write; rc!=0 -> fail closed before any destructive op);
#     D-1 macro policy applies to the expanded text (.macro + \f survive
#     CPP — MEASURED); plain .s stays raw (MEASURED: '-E' leaves
#     assembler input unused).
#   WP3 quarantine lifecycle (ADR 0019 draft): stale outputs MOVED to a
#     private per-target quarantine dir (recoverable), not unlinked —
#     failed build: paths ABSENT (§3:65) + quarantine retained; success:
#     quarantine superseded/deleted (final state identical — backward
#     compatible); preflight rejections: zero mutation (no quarantine).
# v1.0.17 cases:
#   F230..F237 F-23 family — no-whitespace .incbin/.include (collision +
#     non-conflicting twin), labelled UPPERCASE no-ws, comment-separated
#     forms, tab-separated, D-1 macro body no-ws, primary-output
#     collision, nested no-ws chain
#   F238..F239 F-23-QA-1 family — multi-line comment separator: .incbin /
#     .include collision (exact QA repro shapes) + non-conflicting twins,
#     comment-like sequence inside a quoted filename (literal handling,
#     primary-output collision), D-1 macro body with multi-line separator
#   F240..F248 F-24 family — macro filename/directive (collision + twin),
#     command-line -D (+twin), #ifdef selection, nested CPP include
#     (+twin), combined CPP + asm macro, -x assembler-with-cpp, missing
#     header fail-closed, '-E' zero-write oracle
#   F250..F254 F-25 family — escaped-quote name capture (QA delta,
#     PRE-EXISTING): `.incbin "a\"b.img"` — the `[^"]*` capture stopped at
#     the escaped quote, the real asset went unprotected, primary/derived
#     collision OVERWROTE it rc=0 (silent loss). Escape-aware capture +
#     MEASURED decode table; collision (.incbin primary + derived, .include,
#     `\\`, octal `\077`) + oracle-verified-name twins
#   Q1..Q5 quarantine lifecycle — failure retention + sha + recovery,
#     success supersede (Q2 — CONTRACT CHANGED in v1.0.18, see below),
#     overflow retention, user-modified bytes, rejection zero-mutation
#   N-F23/N-F23I/N-F23M/N-F23MI/N-F24A/N-F24B/N-F25 + RE-* — negctl @
#     8116e91 (v1.0.16): pre-fix impl DELETES; fixed impl refuses
#     preserving everything (N-F23M/N-F23MI = F-23-QA-1 multi-line
#     separator forms; N-F25 = F-25 escaped-quote SILENT overwrite rc=0)
# v1.0.18 defect (audit of v1.0.17 @ e6a9185, director-reproduced):
#   F-26 (HIGH) the v1.0.17 quarantine mechanism ITSELF destroys
#     unrelated data: discard_quarantine identified previous quarantine
#     dirs by a FILENAME PREFIX derived from the output stem
#     (.beebcc-quarantine-<stem>-) and rmtree'd every match on build
#     success — three reproduced shapes: A) a successful game.ssd build
#     deleted a game-debug recovery (prefix 'game' matched
#     'game-debug'); B) a successful build deleted an UNRELATED USER DIR
#     .beebcc-quarantine-game-notes (naming-convention collision);
#     C) a successful game.o build deleted a game.ssd recovery (same
#     stem, different extension). Root cause: prefix matching is NOT
#     ownership evidence. Correction (v1.0.18 WP1): ownership = the
#     RECORDED PER-INVOCATION IDENTITY — the mkdtemp path THIS run
#     created + the exact entry names it quarantined; success discards
#     ONLY that record, after content validation (lstat-based — symlinks
#     never followed; entries must be exactly the recorded regular
#     files; anything unexpected -> PRESERVE + note); deletion is
#     unlink-each + rmdir (NEVER recursive); NO name/prefix matching at
#     all; previous failed builds' quarantines are ALWAYS retained
#     (conservative retention — accumulation unbounded until manual
#     cleanup, documented).
# v1.0.18 cases:
#   Q2 (rewritten) — CONTRACT CHANGE (F141/F142 precedent — documented
#     in-suite, underlying safety guarantees preserved): the v1.0.17
#     stem-wide prune is REMOVED; a successful same-target rebuild
#     RETAINS the previous failure's quarantine (sha-verified) instead
#     of deleting it. §3:65 stale-ABSENCE is unaffected (the failed
#     build moved everything; the rebuild's artifacts are fresh).
#   Q10..Q26 quarantine ownership + cleanup safety — Q10 game vs
#     game-debug / Q11 game vs game-release / Q12 game.o vs game.ssd /
#     Q13 game.bin vs game.rom (extension-distinct targets), Q14
#     unrelated dir sharing the quarantine prefix, Q15 unrelated dir
#     matching the mkdtemp naming convention, Q16 symlink matching a
#     quarantine name (never followed), Q17 user file injected INTO a
#     quarantine (never deleted), Q18 missing/malformed/inconsistent
#     ownership metadata (white-box harness — preserve), Q19 legacy
#     v1.0.17 quarantine (never auto-deleted), Q20 repeated failures
#     (each retained), Q21 successful unrelated build after failure,
#     Q22 successful same-target rebuild under the conservative policy,
#     Q23 interrupted (fail-closed partial) quarantine move + recovery,
#     Q24 same output name in different directories (independent),
#     Q25 concurrent builds under the outdir lock, Q26 quarantine dir
#     REPLACED between creation and cleanup (white-box harness — never
#     followed/deleted). Preservation verified via full-tree snapshots
#     (entry type, SHA-256, inode+nlink, symlink targets, dir contents).
#   N-Q10/N-Q12/N-Q14 + RE-* — negctl @ e6a9185 (v1.0.17): pre-fix impl
#     DELETES the recovery/user dirs (F-26 reproduced); fixed impl
#     retains everything.
#
# Cases (F-series) — isolated disposable /tmp fixtures ONLY, NEVER
# destructive against actual project sources (repo files are only READ as
# fixture material and copied into the run dir):
#   F01 F-11a exact repro (joined -MF over input)   F20 F-12 exact repro
#   F02 F-11b exact repro (separated -MF)           F21 -include/-imacros honoured
#   F03 joined -MF aliases second input             F22..F26 derived-type collisions
#   F04 dep dest == primary -o                      F27 joined -include spelling
#   F05 -MT/-MQ target names are not paths          F28 -I dirs are not file inputs
#   F06 implicit dep default                        F30 -include == primary -o
#   F06c-h implicit dest symlink/stale/==input/==primary/stdout/resolved-msg
#   F07 duplicate -MF rejected                      F40 F-13 exact repro
#   F08 -MF without -M* inert (clang warns)         F41 chained symlink parents
#   F09 -M* on a LINK build rejected                F42/F43 final-component links
#   F10 unknown -M* rejected                        F44 plain '..' unchanged
#   F11 dep dest is a directory                     F45 fs-order input alias (WP1 x F-13)
#   F12 dep dest dangling symlink                   F46 dep dest through symlink '..'
#   F13 dep dest hard-linked to input
#   F50..F54 option sweep: -save-temps/-X*/joined -o/-Wl,-o/cache paths
#   F60 ordinary build + rebuild sanity
# v1.0.13 — F-14 dependency matrix (MEASURED oracle semantics):
#   F70 F-14A exact repro (source-side .d PRESERVED, obj/b.d created)
#   F71/F71b implicit dest symlinked at an input / at a non-input
#   F72..F75 same-dir diff stems / diff-dir same stems / diff-dir diff
#       stems / absolute paths
#   F76 nested output dirs            F77 symlink parent + '..' (output-derived)
#   F78 -S implicit dest              F79 -MD vs -MMD system-header filtering
#   F80 -S F-14A repro                F81 implicit dest == primary
#   F82 implicit dest hard-linked     F83 implicit dest dangling
#   F84 stdout modes leave obj/<stem>.d alone   F85 -MT/-MQ + implicit dest
#   F86 -MM + explicit -MF (file mode via -MF)
# v1.0.13 — INDEPENDENT ORACLE (raw pinned clang, disposable dirs):
#   F90a..F90l -c/-S x -MD/-MMD x implicit/explicit -MF + multi-TU +
#       stdout modes: driver result == raw-clang result (rc, file set,
#       dep content, artifact bytes). Expected values come from the
#       ORACLE ONLY.
# v1.0.13 — F-15 include matrix (search-order resolved, compiler-native):
#   F100 F-15 exact repro (-link, -Iinc)   F101 -imacros variant
#   F102 joined -include, compile-only     F103 CWD-first order (oracle cmp)
#   F104 -iquote > -I order (oracle cmp)   F105 symlinked include dir
#   F107 legitimate search-path include    F109 CWD precedence over primary dir
#   F110 ORDINARY #include collision (closure protection)
#   F111 C_INCLUDE_PATH-resolved include
#   F120 @file response-file rejection (architecture review)
#
# Every rejection case independently verifies: nonzero rc; correct
# diagnostic fragment; FULL filesystem snapshot (entry types, SHA-256,
# symlink targets, inode+nlink for regular files) unchanged before->after
# (WP1/alias-preflight precedent).
#
# NEGATIVE CONTROLS (FS_NEGCTL=1, default on): the PRE-FIX implementation
# (git show $FS_REF:driver/beebcc.py — v1.0.13 @ f2f8c86, the v1.0.14
# audit reference) runs the F130/F133/F140/F141 fixtures in an ISOLATED
# disposable /tmp root (symlinked tools/targets/lib/build; the repo tree
# is NEVER modified) and MUST show the defects (F-16 empty-closure
# deletion / F-133 partial-enumeration deletion / F-17 '$' + '\'
# deletion); the same fixtures re-run on the FIXED driver must
# reject/preserve. The v1.0.13-era N-F70/N-F71/N-F100 defect-repro cases
# are RETIRED with this version change (v1.0.13 precedent): their defects
# (F-14A/F-14B/F-15) do NOT exist in the v1.0.14 reference f2f8c86
# (fixed by v1.0.13), so they cannot demonstrate anything against it;
# their POSITIVE fixtures and the RE-F70/RE-F71/RE-F100 fixed-impl cases
# remain as regression coverage.
#
# Exit conventions (repo doctrine): 0 PASS / 1 FAIL / 3 PARTIAL
# (recorded UNAVAILABLE, never a pass). Builder-only: no emulator legs.
# Usage: sh tests/driver/run-fs-safety.sh < /dev/null
#        (override: FS_RUN=..., FS_NEGCTL=0, FS_REF=<rev>)
set -u

ROOT=$(CDPATH= cd -- "$(dirname "$0")/../.." && pwd) || exit 1
DRIVER="$ROOT/driver/beebcc.py"
CC="$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
RUN="${FS_RUN:-/tmp/opencode/beebcc-check/fs-safety-dev-$STAMP}"
case "$RUN" in /*) ;; *) RUN="$ROOT/$RUN";; esac
NEGCTL="${FS_NEGCTL:-1}"
FS_REF="${FS_REF:-f2f8c86}"
SUM="$RUN/summary.txt"
mkdir -p "$RUN"
: > "$SUM"
# Suite hygiene: no bytecode caches from driver/tool imports (suite-window
# integrity discipline; the driver importlib-loads tools/*.py).
export PYTHONDONTWRITEBYTECODE=1

fail=0
unavail=0
note() { printf '%s\n' "$@" | tee -a "$SUM"; }
pass() { note "PASS $*"; }
badl() { note "FAIL $*"; fail=$((fail + 1)); }
unav() { note "UNAVAILABLE $*"; unavail=$((unavail + 1)); }

BCLOG="$RUN/.last-driver.txt"
bc() {
    python3 "$DRIVER" "$@" < /dev/null > "$BCLOG" 2>&1
}

# snapshot DIR OUT — deterministic full-tree fingerprint (alias-preflight
# precedent): entry type, SHA-256 (regular), symlink target, inode+nlink
# (regular), directory structure, FIFO/device classification. Any
# before/after difference = the driver touched something it must not.
snapshot() {
    {
        find "$1" -mindepth 1 2>/dev/null | LC_ALL=C sort | while IFS= read -r e; do
            if [ -L "$e" ]; then
                printf 'LINK %s -> %s\n' "$e" "$(readlink "$e")"
            elif [ -d "$e" ]; then
                printf 'DIR %s\n' "$e"
            elif [ -p "$e" ]; then
                printf 'FIFO %s\n' "$e"
            elif [ -f "$e" ]; then
                printf 'FILE %s sha=%s ino=%s nlink=%s\n' "$e" \
                    "$(sha256sum "$e" | cut -d' ' -f1)" \
                    "$(stat -c '%i' "$e")" "$(stat -c '%h' "$e")"
            else
                printf 'OTHER %s\n' "$e"
            fi
        done
    } > "$2"
}

# check_reject CASE FRAG — the last bc must have: nonzero rc; the
# diagnostic fragment; snapshot $CASE.before == $CASE.after.
check_reject() {
    c=$1; frag=$2
    if [ "$RC" -eq 0 ]; then
        badl "$c: build SUCCEEDED — rejection missing"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
        return 1
    fi
    ok=1
    if grep -qi -- "$frag" "$BCLOG"; then
        :
    else
        badl "$c: rc=$RC but diagnostic lacks '$frag'"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
        ok=0
    fi
    snapshot "$RUN/$c" "$RUN/$c.after"
    if diff -u "$RUN/$c.before" "$RUN/$c.after" > "$RUN/$c.diff" 2>&1; then
        :
    else
        badl "$c: filesystem CHANGED by the rejected build (data-loss check)"
        sed 's/^/   /' "$RUN/$c.diff" >> "$SUM"
        ok=0
    fi
    [ "$ok" -eq 1 ] && pass "$c: rejected rc=$RC, diagnostic matches, filesystem byte-identical"
    return "$ok"
}

# check_build CASE LABEL [artifact paths relative to $RUN/CASE]
check_build() {
    c=$1; lbl=$2; shift 2
    if [ "$RC" -ne 0 ]; then
        badl "$lbl: build FAILED (rc=$RC)"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
        return 1
    fi
    ok=1
    for f in "$@"; do
        [ -s "$RUN/$c/$f" ] || { ok=0; badl "$lbl: missing/empty $f"; }
    done
    [ "$ok" -eq 1 ] && pass "$lbl: build OK; artifacts present: $*"
    return "$ok"
}

# oracle_dep_case CASE DRIVER_ARGS ORACLE_ARGS [SRC]
# INDEPENDENT ORACLE (v1.0.13 audit requirement): build the SAME
# dependency fixture in two disposable trees — tree d runs the driver,
# tree o runs the RAW pinned clang (the oracle) — and compare exit
# status, the created/modified file set, every dep file's content and
# every artifact's bytes. Expected values come from the ORACLE ONLY
# (raw clang, measured) — never from the implementation under test.
# SRC names the fixture source (default a.c; created in src/).
oracle_dep_case() {
    c=$1; dargs=$2; oargs=$3; src=${4:-a.c}
    base="$RUN/$c"; rm -rf "$base"; mkdir -p "$base/d/src" "$base/d/obj" \
        "$base/o/src" "$base/o/obj"
    for t in d o; do printf 'int x;\n' > "$base/$t/src/$src"; done
    (cd "$base/d" && bc $dargs > "$base/d.log" 2>&1); drc=$?
    (cd "$base/o" && "$CC" $oargs > "$base/o.log" 2>&1); orc=$?
    ok=1
    [ "$drc" -eq "$orc" ] \
        || { ok=0; badl "$c: rc differs (driver=$drc oracle=$orc)"; }
    dl=$(cd "$base/d" && find . -type f | LC_ALL=C sort)
    ol=$(cd "$base/o" && find . -type f | LC_ALL=C sort)
    [ "$dl" = "$ol" ] \
        || { ok=0; badl "$c: file sets differ: driver=[$dl] oracle=[$ol]"; }
    for f in $(cd "$base/o" && find . \( -name '*.d' -o -name '*.o' \
              -o -name '*.s' \) | LC_ALL=C sort); do
        cmp -s "$base/d/$f" "$base/o/$f" \
            || { ok=0; badl "$c: $f differs from the oracle"; }
    done
    [ "$ok" -eq 1 ] \
        && pass "$c: driver == raw-clang oracle (rc, file set, dep content, artifact bytes)"
    return "$ok"
}

{
    echo "# fs-safety runner — $(date -u +%FT%TZ)"
    echo "# driver: $DRIVER; ref for negative control: $FS_REF"
    echo "# run dir: $RUN"
    echo "# verdict lines: PASS / FAIL / UNAVAILABLE."
} >> "$SUM"

# ---- 0. prerequisites (rule 7: validate paths BEFORE use) ------------------
prereq_ok=1
for t in "$DRIVER"; do
    [ -f "$t" ] || { fail "prereq missing: $t"; prereq_ok=0; }
done
[ -x "$ROOT/build/toolchain/llvm-mos/bin/mos-bbc-clang" ] || {
    prereq_ok=0
}
if [ "$prereq_ok" -ne 1 ]; then
    unav "prerequisites missing (driver, pinned clang) — all legs unavailable"
    note "RUNNER VERDICT: PARTIAL (exit 3)"
    exit 3
fi
pass "prereqs present (driver, pinned clang)"

# ============================================================================
# F-series F-11 — dependency destinations are planned outputs (never an
# unregistered write over an input/another artifact).
# ============================================================================

# ---- F01 F-11a exact repro: joined -MFdep.c over the input dep.c -----------
d=f01; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/dep.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD -MFdep.c dep.c -o dep.o); RC=$?
check_reject "$d" "input" || true
grep -q 'int main' "$RUN/$d/dep.c" && [ ! -e "$RUN/$d/dep.o" ] \
    && pass "F01: dep.c intact, dep.o never created" \
    || badl "F01: source/artifact state damaged"

# ---- F02 F-11b exact repro: separated -MF main.d is a destination ----------
d=f02; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -MMD -MF main.d -c main.c -o main.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F02: legitimate separated -MF build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/main.d" ] || { ok=0; badl "F02: main.d missing"; }
    grep -q '^main\.o: main\.c' "$RUN/$d/main.d" 2>/dev/null \
        || { ok=0; badl "F02: main.d content wrong: $(head -1 "$RUN/$d/main.d" 2>/dev/null)"; }
    [ -s "$RUN/$d/main.o" ] || { ok=0; badl "F02: main.o missing"; }
    grep -q 'int main' "$RUN/$d/main.c" || { ok=0; badl "F02: source damaged"; }
    [ "$ok" = 1 ] && pass "F02: separated -MF honoured: main.d='main.o: main.c', main.o built, source intact" \
        || true
fi

# ---- F03 joined -MF aliases a SECOND input ---------------------------------
d=f03; mkdir -p "$RUN/$d"
printf 'int a;\n' > "$RUN/$d/a.c"; printf 'int b;\n' > "$RUN/$d/b.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD -MFa.c -MP a.c b.c -o z.o); RC=$?
# -MFa.c with a.c ALSO an input: the dep destination aliases an input ->
# refuse before anything is written (pre-fix: clang wrote the dep file
# over a.c — the F-11a class).
check_reject "$d" "input" || true

# ---- F04 dep destination == primary -o --------------------------------------
d=f04; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD -MFm.o m.c -o m.o); RC=$?
check_reject "$d" "primary" || true

# ---- F05 -MT/-MQ values are target NAMES, never filesystem paths ------------
d=f05; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
(cd "$RUN/$d" && bc -MMD -MT MYTGT -MQ MYQTGT -MFm.d -c m.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F05: -MT/-MQ build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q '^MYTGT MYQTGT: m\.c' "$RUN/$d/m.d" 2>/dev/null \
        || { ok=0; badl "F05: dep targets wrong: $(head -1 "$RUN/$d/m.d" 2>/dev/null)"; }
    # the -MT/-MQ VALUES must not have been treated as paths anywhere:
    [ ! -e "$RUN/$d/MYTGT" ] && [ ! -e "$RUN/$d/MYQTGT" ] \
        || { ok=0; badl "F05: -MT/-MQ value created as a path"; }
    [ "$ok" = 1 ] && pass "F05: -MT/-MQ target names in dep content, no path side-effects" || true
fi

# ---- F06 implicit dep default: <OUTPUT dir>/<OUTPUT stem>.d ------------------
# (v1.0.13 F-14: output-derived — measured; this fixture's input and
# output share dir+stem, so the path coincides with the old guess.)
d=f06; mkdir -p "$RUN/$d/sub"; printf 'int q;\n' > "$RUN/$d/sub/q.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -c sub/q.c -o sub/q.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F06: implicit dep build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/sub/q.d" ] || { ok=0; badl "F06: sub/q.d missing (implicit default not planned)"; }
    grep -q '^sub/q\.o: .*q\.c' "$RUN/$d/sub/q.d" 2>/dev/null \
        || { ok=0; badl "F06: sub/q.d content wrong"; }
    grep -q 'int q' "$RUN/$d/sub/q.c" || { ok=0; badl "F06: source damaged"; }
    [ "$ok" = 1 ] && pass "F06: implicit dep default planned+written at sub/q.d" || true
fi
# stale implicit dep removed before rebuild (stale-output discipline)
printf 'STALE\n' > "$RUN/$d/sub/q.d"
(cd "$RUN/$d" && bc -MMD -c sub/q.c -o sub/q.o); RC=$?
[ "$RC" -eq 0 ] && ! grep -q STALE "$RUN/$d/sub/q.d" 2>/dev/null \
    && pass "F06b: stale implicit dep replaced (discipline)" \
    || badl "F06b: stale implicit dep not replaced"

# ---- F06c implicit dep dest is a SYMLINK -> refuse, target intact -----------
# (QA follow-up: the F-11a pattern via the implicit destination — clang
# writes the implicit dest unguarded, GCC-consistent; the plan must
# refuse the symlinked dest like every other output.)
d=f06c; mkdir -p "$RUN/$d"
printf 'int d;\n' > "$RUN/$d/dep.c"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
ln -s dep.c "$RUN/$d/main.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MD main.c -o main.o); RC=$?
check_reject "$d" "symlink" || true
grep -q 'int d' "$RUN/$d/dep.c" && [ -L "$RUN/$d/main.d" ] \
    && pass "F06c: symlinked implicit dep dest refused, dep.c + link intact" \
    || badl "F06c: implicit-dest target damaged"

# ---- F06d regular implicit dest OVERWRITTEN + regenerated -------------------
# (Makefile semantics preserved: dep generation is the whole point.)
d=f06d; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'STALE\n' > "$RUN/$d/main.d"
(cd "$RUN/$d" && bc -c -MD main.c -o main.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F06d: regular implicit-dest build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q '^main\.o: main\.c' "$RUN/$d/main.d" 2>/dev/null \
        || { ok=0; badl "F06d: main.d not regenerated: $(head -1 "$RUN/$d/main.d" 2>/dev/null)"; }
    [ "$ok" = 1 ] && pass "F06d: regular implicit dest overwritten + regenerated (Makefile semantics)" || true
fi

# ---- F06e implicit dest == input -> refuse -----------------------------------
d=f06e; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/main.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MD main.d -o main.o); RC=$?
check_reject "$d" "input" || true

# ---- F06f implicit dest collides with the primary output -> refuse -----------
d=f06f; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD main.c -o main.d); RC=$?
check_reject "$d" "primary" || true

# ---- F06g stdout modes (-M/-MM alone) leave an existing <stem>.d alone -------
# (MEASURED clang: -M/-MM write deps to STDOUT — there is no implicit file
# dest to plan; planning one would delete a <stem>.d the build never
# regenerates — the over-deletion mirror of the F-11 class.)
for mode in -MM -M; do
    d=f06g; mkdir -p "$RUN/$d"
    printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
    printf 'KEEP\n' > "$RUN/$d/main.d"
    (cd "$RUN/$d" && bc -c $mode main.c -o main.o); RC=$?
    if [ "$RC" -ne 0 ]; then
        badl "F06g($mode): build FAILED (rc=$RC)"
        sed 's/^/   /' "$BCLOG" >> "$SUM"
    elif [ "$(cat "$RUN/$d/main.d" 2>/dev/null)" = KEEP ]; then
        pass "F06g($mode): stdout mode leaves an existing main.d untouched"
    else
        badl "F06g($mode): stdout mode deleted/rewrote main.d"
    fi
done

# ---- F06h compile-only success message shows the OS-RESOLVED path -----------
d=f06h; mkdir -p "$RUN/$d/actual/sub"
ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -c main.c -o alias/../out.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F06h: build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q 'compile-only OK — .*/actual/out\.o' "$BCLOG" \
        || { ok=0; badl "F06h: message lacks the resolved path: $(grep 'compile-only OK' "$BCLOG")"; }
    [ -s "$RUN/$d/actual/out.o" ] \
        || { ok=0; badl "F06h: resolved output actual/out.o missing"; }
    [ "$ok" = 1 ] && pass "F06h: compile-only message reports the OS-resolved destination" || true
fi

# ---- F07 duplicate -MF rejected (clang silently takes the last) -------------
d=f07; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFx.d -MFy.d -c m.c -o m.o); RC=$?
check_reject "$d" "duplicate" || true

# ---- F08 -MF without -M* is inert (clang warns; nothing planned/written) ----
d=f08; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
printf 'KEEP\n' > "$RUN/$d/keep.d"
(cd "$RUN/$d" && bc -MFkeep.d -c m.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F08: inert -MF build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/keep.d" ] && [ "$(cat "$RUN/$d/keep.d")" = KEEP ] \
        || { ok=0; badl "F08: inert -MF value was deleted/overwritten"; }
    [ ! -e "$RUN/$d/m.d" ] || { ok=0; badl "F08: unexpected dep file"; }
    [ "$ok" = 1 ] && pass "F08: -MF without -M* inert (clang warns, no plan entry)" || true
fi

# ---- F09 -M* on a LINK build: explicit rejection, nothing written -----------
d=f09; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/l.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFl.d l.c -o l.bin); RC=$?
check_reject "$d" "compile-only" || true

# ---- F10 unknown -M* rejected ------------------------------------------------
d=f10; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MXYZ -c m.c -o m.o); RC=$?
check_reject "$d" "unsupported dependency" || true

# ---- F11 dep destination is a directory -------------------------------------
d=f11; mkdir -p "$RUN/$d/depdir"; printf 'KEEP\n' > "$RUN/$d/depdir/KEEP"
printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFdepdir -c m.c -o m.o); RC=$?
check_reject "$d" "director" || true

# ---- F12 dep destination is a dangling symlink -------------------------------
d=f12; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
ln -s nowhere "$RUN/$d/m.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -MMD -MFm.d -c m.c -o m.o); RC=$?
check_reject "$d" "symlink" || true

# ---- F13 dep destination hard-linked to the input ----------------------------
d=f13; mkdir -p "$RUN/$d"
printf 'int a;\n' > "$RUN/$d/a.c"
ln "$RUN/$d/a.c" "$RUN/$d/a.d"
printf 'int b;\n' > "$RUN/$d/b.c"
snapshot "$RUN/$d" "$RUN/$d.before"
# -MFa.d where a.d IS the input a.c (hard link, distinct paths, one inode):
# the dep destination aliases the input by filesystem identity -> refuse.
(cd "$RUN/$d" && bc -c -MMD -MFa.d a.c -o a.o); RC=$?
check_reject "$d" "input" || true

# ============================================================================
# F-series F-12 — file-bearing option values are protected inputs.
# ============================================================================

# ---- F20 F-12 exact repro: -include app.map with -o app.bin -----------------
d=f20; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/app.map"
printf 'int main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.map main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/app.map" \
    && pass "F20: app.map (the -include file) intact — collision refused" \
    || badl "F20: include file damaged"

# ---- F21 -include/-imacros honoured when NOT colliding ----------------------
d=f21; mkdir -p "$RUN/$d"
printf '#define USEV 7\n' > "$RUN/$d/inc.h"
printf '#define MACV 3\n' > "$RUN/$d/mac.h"
printf 'int main(void){return USEV + MACV;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include inc.h -imacros mac.h main.c -o app.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F21: non-colliding -include/-imacros build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    for f in app.bin app.elf app.map; do
        [ -s "$RUN/$d/$f" ] || { ok=0; badl "F21: missing $f"; }
    done
    # headers must survive (they are inputs, not artifacts):
    grep -q 'define USEV' "$RUN/$d/inc.h" && grep -q 'define MACV' "$RUN/$d/mac.h" \
        || { ok=0; badl "F21: header inputs damaged"; }
    # and the build must genuinely have used them (a missing include = fatal
    # clang error, so rc=0 IS the proof) — plus app.map here is the DERIVED
    # artifact, distinct from F20's collision:
    [ "$ok" = 1 ] && pass "F21: -include/-imacros honoured (rc=0), headers intact, derived set complete" || true
fi

# ---- F22..F26 -include collides with EVERY derived output type ---------------
# F22 .elf
d=f22; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.elf"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.elf main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
# F23 memory-report.json (fixed name)
d=f23; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/memory-report.json"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include memory-report.json main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
# F24 .img (disc build)
d=f24; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.img"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.img main.c -o app.ssd); RC=$?
check_reject "$d" "input" || true
# F25 .meta.json (disc build)
d=f25; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.meta.json"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.meta.json main.c -o app.ssd); RC=$?
check_reject "$d" "input" || true
# F26 .inf sidecar (disc build)
d=f26; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/app.inf"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.inf main.c -o app.ssd); RC=$?
check_reject "$d" "input" || true

# ---- F27 joined -include spelling is protected the same way ------------------
d=f27; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/app.map"
printf 'int main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -includeapp.map main.c -o app.bin); RC=$?
check_reject "$d" "input" || true

# ---- F28 -I search-path dirs are NOT file inputs ------------------------------
d=f28; mkdir -p "$RUN/$d/inc"; printf 'int q;\n' > "$RUN/$d/inc/q.c"
(cd "$RUN/$d" && bc -Iinc -c inc/q.c -o inc/q.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F28: build with -I dir + output inside it FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    pass "F28: -I dir values are not registered as file inputs (output inside the dir is fine)"
fi

# ---- F30 -include value == primary -o (compile-only) -------------------------
d=f30; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/x.o"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include x.o -c main.c -o x.o); RC=$?
check_reject "$d" "input" || true

# ============================================================================
# F-series F-13 — filesystem-order path resolution (OS semantics).
# ============================================================================

# ---- F40 F-13 exact repro: symlink parent + '..' -----------------------------
d=f40; mkdir -p "$RUN/$d/actual/sub"; ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL\n' > "$RUN/$d/app.ssd"
printf 'REQUESTED\n' > "$RUN/$d/actual/app.ssd"
(cd "$RUN/$d" && bc main.c -o alias/../app.ssd); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F40: OS-resolved build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    # ROOT app.ssd must be the SENTINEL (untouched), actual/app.ssd the disc:
    head -1 "$RUN/$d/app.ssd" 2>/dev/null | grep -q SENTINEL \
        || { ok=0; badl "F40: ROOT app.ssd overwritten (lexical collapse — the defect)"; }
    head -c 6 "$RUN/$d/actual/app.ssd" 2>/dev/null | grep -q BEEBCC \
        || { ok=0; badl "F40: actual/app.ssd not written (OS-resolved destination missed)"; }
    [ -s "$RUN/$d/actual/app.elf" ] && [ -s "$RUN/$d/actual/app.map" ] \
        || { ok=0; badl "F40: derived set not in the resolved dir"; }
    [ -s "$RUN/$d/actual/memory-report.json" ] \
        || { ok=0; badl "F40: report not in the resolved dir"; }
    [ "$ok" = 1 ] && pass "F40: destination resolved in filesystem order — actual/app.ssd written, ROOT SENTINEL intact" || true
fi

# ---- F41 chained symlink parents ----------------------------------------------
# l2 -> l1 -> realdir/sub: '..' through the chain resolves (OS order) to
# realdir — the lexical collapse would land f.bin at the case root instead.
d=f41; mkdir -p "$RUN/$d/realdir/sub"
ln -s realdir/sub "$RUN/$d/l1"; ln -s l1 "$RUN/$d/l2"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc main.c -o l2/../f.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F41: chained-parent build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/realdir/f.bin" ] || { ok=0; badl "F41: realdir/f.bin missing"; }
    [ ! -e "$RUN/$d/f.bin" ] || { ok=0; badl "F41: lexical-location f.bin created"; }
    [ "$ok" = 1 ] && pass "F41: chained symlink parents resolved in filesystem order" || true
fi

# ---- F42 final-component output symlink still refused ------------------------
d=f42; mkdir -p "$RUN/$d"
printf 'KEEP\n' > "$RUN/$d/real.bin"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
ln -s real.bin "$RUN/$d/t.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o t.bin); RC=$?
check_reject "$d" "symlink" || true
[ "$(cat "$RUN/$d/real.bin" 2>/dev/null)" = "KEEP" ] \
    && pass "F42: symlinked primary refused, target untouched" \
    || badl "F42: symlinked-primary target damaged"

# ---- F43 dangling final-component symlink refused ----------------------------
d=f43; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
ln -s nowhere43 "$RUN/$d/t.bin"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o t.bin); RC=$?
check_reject "$d" "symlink" || true

# ---- F44 plain '..' WITHOUT symlinks behaves as before -----------------------
d=f44; mkdir -p "$RUN/$d/out"; printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc main.c -o out/../x.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F44: plain-.. build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ -s "$RUN/$d/x.bin" ] || { ok=0; badl "F44: x.bin missing"; }
    [ ! -e "$RUN/$d/out/x.bin" ] || { ok=0; badl "F44: unexpected out/x.bin"; }
    [ "$ok" = 1 ] && pass "F44: plain '..' (no symlink) resolved as expected" || true
fi

# ---- F45 fs-order input alias: output '..' through a symlink resolves onto
#      the input (WP1 protection applied to filesystem-order paths) ----------
# Compile-only (-c accepts any output extension): -o alias/../in.c resolves
# (OS order: alias -> actual/sub, '..' -> actual) onto the input actual/in.c.
d=f45; mkdir -p "$RUN/$d/actual/sub"
ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/actual/in.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c actual/in.c -o alias/../in.c); RC=$?
check_reject "$d" "input" || true

# ---- F46 dep destination through a symlink parent with '..' ------------------
d=f46; mkdir -p "$RUN/$d/actual/sub"
ln -s actual/sub "$RUN/$d/alias"
printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
(cd "$RUN/$d" && bc -MMD -MF alias/../dep.d -c m.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F46: dep-through-symlink build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    # clang resolves the -MF value in OS order too: actual/dep.d:
    [ -s "$RUN/$d/actual/dep.d" ] || { ok=0; badl "F46: actual/dep.d missing (plan/clang destination mismatch)"; }
    [ ! -e "$RUN/$d/dep.d" ] || { ok=0; badl "F46: lexical-location dep.d created"; }
    [ "$ok" = 1 ] && pass "F46: dep destination planned+written at the OS-resolved location (actual/dep.d)" || true
fi

# ============================================================================
# Option-sweep rejections (unsafe/passthrough-escape options: loud, never
# silent — audit: "explicitly reject unsafe unsupported options").
# ============================================================================

# ---- F50 -save-temps / cache-writing options ---------------------------------
for opt in "-save-temps" "-index-store-path=/tmp/x" "-fmodules-cache-path=/tmp/x"; do
    d=f50; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
    snapshot "$RUN/$d" "$RUN/$d.before"
    (cd "$RUN/$d" && bc $opt -c m.c -o m.o); RC=$?
    check_reject "$d" "unsupported file-writing" || true
done

# ---- F51 -Xclang/-Xassembler/-Xlinker escape hatches --------------------------
for opt in "-Xclang" "-Xassembler" "-Xlinker"; do
    d=f51; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
    snapshot "$RUN/$d" "$RUN/$d.before"
    (cd "$RUN/$d" && bc $opt -foo -c m.c -o m.o); RC=$?
    check_reject "$d" "escape hatches" || true
done

# ---- F52 joined -oFILE rejected (would bypass the artifact plan) --------------
d=f52; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -oOUT.bin m.c); RC=$?
check_reject "$d" "separated spelling" || true

# ---- F53 -Wl,-o/--output reserved (linker output must not compete) ------------
d=f53; mkdir -p "$RUN/$d"; printf 'int main(void){return 0;}\n' > "$RUN/$d/m.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Wl,-oSMUG m.c -o m.bin); RC=$?
check_reject "$d" "OUTPUT flag" || true
snapshot "$RUN/$d" "$RUN/$d.before2"
(cd "$RUN/$d" && bc -Wl,--output=SMUG2 m.c -o m.bin); RC=$?
check_reject "$d" "OUTPUT flag" || true
# the pre-existing -Wl,-Map reservation must still hold:
(cd "$RUN/$d" && bc -Wl,-Map=x.map m.c -o m.bin); RC=$?
check_reject "$d" "reserves the linker map" || true

# ---- F60 ordinary build + rebuild sanity --------------------------------------
d=f60; mkdir -p "$RUN/$d/out"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b -mmode=7 -O0 main.c -o out/t.bin); RC=$?
check_build f60 F60 out/t.bin out/t.bin.inf out/t.elf out/t.map \
    out/memory-report.json || true
(cd "$RUN/$d" && bc -mtarget=model-b -mmode=7 -O0 main.c -o out/t.bin); RC=$?
check_build f60 F60-rebuild out/t.bin out/t.bin.inf out/t.elf out/t.map \
    out/memory-report.json || true

# ============================================================================
# v1.0.13 F-14 — implicit dep destinations: OUTPUT-derived (measured) and
# forwarded to clang as -MF (planned == actual). The source side of the
# input tree is NEVER a destination any more.
# ============================================================================

# ---- F70 F-14A exact repro: source-side .d PRESERVED, obj/b.d created -------
d=f70; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"; echo KEEP > "$RUN/$d/src/a.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD src/a.c -o obj/b.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F70: legitimate build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    [ "$(cat "$RUN/$d/src/a.d" 2>/dev/null)" = KEEP ] \
        || { ok=0; badl "F70: source-side src/a.d DELETED (the F-14A defect)"; }
    grep -q '^obj/b\.o: src/a\.c' "$RUN/$d/obj/b.d" 2>/dev/null \
        || { ok=0; badl "F70: obj/b.d missing/wrong: $(head -1 "$RUN/$d/obj/b.d" 2>/dev/null)"; }
    [ -s "$RUN/$d/obj/b.o" ] || { ok=0; badl "F70: obj/b.o missing"; }
    grep -q 'int x' "$RUN/$d/src/a.c" || { ok=0; badl "F70: source damaged"; }
    [ "$ok" = 1 ] && pass "F70: F-14A fixed — src/a.d preserved, obj/b.d='obj/b.o: src/a.c', obj/b.o built" || true
fi

# ---- F71 implicit dest symlinked AT AN INPUT -> refuse, target intact -------
d=f71; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"
ln -s ../src/a.c "$RUN/$d/obj/b.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD src/a.c -o obj/b.o); RC=$?
check_reject "$d" "input" || true
grep -q 'int x' "$RUN/$d/src/a.c" && [ -L "$RUN/$d/obj/b.d" ] \
    && pass "F71: F-14B fixed — symlinked implicit dest refused at the input-alias layer, src/a.c intact" \
    || badl "F71: implicit-dest target damaged"

# ---- F71b implicit dest symlinked at a NON-input -> symlink refusal ---------
d=f71b; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"
printf 'SENTINEL\n' > "$RUN/$d/keep.txt"
ln -s ../keep.txt "$RUN/$d/obj/b.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD src/a.c -o obj/b.o); RC=$?
check_reject "$d" "symlink" || true
grep -q SENTINEL "$RUN/$d/keep.txt" \
    && pass "F71b: symlinked implicit dest refused, link target intact" \
    || badl "F71b: link target damaged"

# ---- F72 same dir, different stems: obj dest .d only ------------------------
d=f72; mkdir -p "$RUN/$d/src"
printf 'int x;\n' > "$RUN/$d/src/a.c"; echo KEEP > "$RUN/$d/src/a.d"
(cd "$RUN/$d" && bc -c -MD src/a.c -o src/b.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F72: build FAILED (rc=$RC)"
else
    ok=1
    [ "$(cat "$RUN/$d/src/a.d" 2>/dev/null)" = KEEP ] \
        || { ok=0; badl "F72: unrelated src/a.d damaged"; }
    grep -q '^src/b\.o: src/a\.c' "$RUN/$d/src/b.d" 2>/dev/null \
        || { ok=0; badl "F72: src/b.d wrong"; }
    [ "$ok" = 1 ] && pass "F72: same-dir different-stems: dest src/b.d, src/a.d untouched" || true
fi

# ---- F73 different dirs, identical stems ------------------------------------
d=f73; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/x.c"; echo KEEP > "$RUN/$d/src/x.d"
(cd "$RUN/$d" && bc -c -MMD src/x.c -o obj/x.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F73: build FAILED (rc=$RC)"
else
    ok=1
    [ "$(cat "$RUN/$d/src/x.d" 2>/dev/null)" = KEEP ] \
        || { ok=0; badl "F73: source-side src/x.d deleted (the F-14A class)"; }
    grep -q '^obj/x\.o: src/x\.c' "$RUN/$d/obj/x.d" 2>/dev/null \
        || { ok=0; badl "F73: obj/x.d wrong"; }
    [ "$ok" = 1 ] && pass "F73: diff-dir same-stems: dest obj/x.d, src/x.d untouched" || true
fi

# ---- F74 different dirs, different stems ------------------------------------
d=f74; mkdir -p "$RUN/$d/sub" "$RUN/$d/out"
printf 'int x;\n' > "$RUN/$d/sub/m.c"
(cd "$RUN/$d" && bc -c -MD sub/m.c -o out/n.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F74: build FAILED (rc=$RC)"
else
    grep -q '^out/n\.o: sub/m\.c' "$RUN/$d/out/n.d" 2>/dev/null \
        && pass "F74: diff-dir diff-stems: dest out/n.d" \
        || badl "F74: out/n.d wrong/missing"
fi

# ---- F75 absolute paths ------------------------------------------------------
d=f75; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"; echo KEEP > "$RUN/$d/src/a.d"
(cd "$RUN/$d" && bc -c -MD "$RUN/$d/src/a.c" -o "$RUN/$d/obj/b.o"); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F75: absolute-path build FAILED (rc=$RC)"
else
    ok=1
    [ "$(cat "$RUN/$d/src/a.d" 2>/dev/null)" = KEEP ] \
        || { ok=0; badl "F75: source-side a.d deleted"; }
    [ -s "$RUN/$d/obj/b.d" ] || { ok=0; badl "F75: obj/b.d missing"; }
    [ "$ok" = 1 ] && pass "F75: absolute paths: dest obj/b.d, src/a.d untouched" || true
fi

# ---- F76 nested output dirs (driver creates them; clang never does) ---------
d=f76; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/a.c"
(cd "$RUN/$d" && bc -c -MMD a.c -o deep/nest/b.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F76: nested-outdir build FAILED (rc=$RC)"
else
    grep -q '^deep/nest/b\.o: a\.c' "$RUN/$d/deep/nest/b.d" 2>/dev/null \
        && pass "F76: nested outdir: dest deep/nest/b.d created" \
        || badl "F76: deep/nest/b.d wrong/missing"
fi

# ---- F77 symlink parent + '..': dest follows the OS-resolved outdir ---------
# (alias -> real/sub mirrors the F40 structure: alias/.. resolves to real.)
d=f77; mkdir -p "$RUN/$d/real/sub"
ln -s real/sub "$RUN/$d/alias"
printf 'int x;\n' > "$RUN/$d/a.c"; printf 'STALE\n' > "$RUN/$d/real/b.d"
(cd "$RUN/$d" && bc -c -MD a.c -o alias/../b.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F77: symlink-parent build FAILED (rc=$RC)"
else
    ok=1
    grep -q '^alias/../b\.o: a\.c' "$RUN/$d/real/b.d" 2>/dev/null \
        || { ok=0; badl "F77: real/b.d not regenerated: $(head -1 "$RUN/$d/real/b.d" 2>/dev/null)"; }
    [ ! -e "$RUN/$d/b.d" ] || { ok=0; badl "F77: lexical-location b.d created"; }
    [ ! -e "$RUN/$d/real/sub/b.d" ] || { ok=0; badl "F77: unexpected real/sub/b.d"; }
    [ "$ok" = 1 ] && pass "F77: dest resolved through the symlink parent (real/b.d), stale replaced" || true
fi

# ---- F78 -S implicit dest ----------------------------------------------------
d=f78; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/a.c"
(cd "$RUN/$d" && bc -S -MMD a.c -o b.s); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F78: -S build FAILED (rc=$RC)"
else
    grep -q '^b\.s: a\.c' "$RUN/$d/b.d" 2>/dev/null \
        && pass "F78: -S implicit dest b.d='b.s: a.c'" \
        || badl "F78: b.d wrong/missing"
fi

# ---- F79 -MD vs -MMD system-header filtering preserved through -MF ----------
d=f79; mkdir -p "$RUN/$d"
printf '#include <stdio.h>\nint x;\n' > "$RUN/$d/a.c"
(cd "$RUN/$d" && bc -c -MD a.c -o md.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F79(-MD): build FAILED (rc=$RC)"
elif grep -q 'stdio\.h' "$RUN/$d/md.d" 2>/dev/null; then
    pass "F79: -MD lists system headers (stdio.h) — -MF forwarding preserves mode semantics"
else
    badl "F79(-MD): md.d lacks stdio.h: $(head -1 "$RUN/$d/md.d" 2>/dev/null)"
fi
(cd "$RUN/$d" && bc -c -MMD a.c -o mmd.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F79(-MMD): build FAILED (rc=$RC)"
elif ! grep -q 'stdio\.h' "$RUN/$d/mmd.d" 2>/dev/null; then
    pass "F79: -MMD excludes system headers — mode semantics preserved"
else
    badl "F79(-MMD): mmd.d wrongly includes stdio.h"
fi

# ---- F80 -S variant of the F-14A repro ---------------------------------------
d=f80; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"; echo KEEP > "$RUN/$d/src/a.d"
(cd "$RUN/$d" && bc -S -MMD src/a.c -o obj/b.s); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F80: build FAILED (rc=$RC)"
else
    ok=1
    [ "$(cat "$RUN/$d/src/a.d" 2>/dev/null)" = KEEP ] \
        || { ok=0; badl "F80: src/a.d deleted (the F-14A class under -S)"; }
    grep -q '^obj/b\.s: src/a\.c' "$RUN/$d/obj/b.d" 2>/dev/null \
        || { ok=0; badl "F80: obj/b.d wrong"; }
    [ "$ok" = 1 ] && pass "F80: -S F-14A repro fixed — src/a.d preserved, obj/b.d created" || true
fi

# ---- F81 implicit dest == primary output -> refuse ----------------------------
d=f81; mkdir -p "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/a.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MMD a.c -o obj/b.d); RC=$?
check_reject "$d" "primary" || true

# ---- F82 implicit dest hard-linked to an input -> refuse ---------------------
d=f82; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"
ln "$RUN/$d/src/a.c" "$RUN/$d/obj/b.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MD src/a.c -o obj/b.o); RC=$?
check_reject "$d" "input" || true

# ---- F83 implicit dest dangling symlink -> refuse -----------------------------
d=f83; mkdir -p "$RUN/$d/src" "$RUN/$d/obj"
printf 'int x;\n' > "$RUN/$d/src/a.c"
ln -s nowhere83 "$RUN/$d/obj/b.d"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c -MD src/a.c -o obj/b.o); RC=$?
check_reject "$d" "symlink" || true

# ---- F84 stdout modes (-M/-MM) leave an existing obj/<stem>.d alone ----------
for mode in -MM -M; do
    d=f84; mkdir -p "$RUN/$d/obj"
    printf 'int x;\n' > "$RUN/$d/a.c"
    printf 'KEEP\n' > "$RUN/$d/obj/b.d"
    (cd "$RUN/$d" && bc -c $mode a.c -o obj/b.o); RC=$?
    if [ "$RC" -ne 0 ]; then
        badl "F84($mode): build FAILED (rc=$RC)"
    elif [ "$(cat "$RUN/$d/obj/b.d" 2>/dev/null)" = KEEP ]; then
        pass "F84($mode): stdout mode leaves obj/b.d untouched (no implicit file dest)"
    else
        badl "F84($mode): stdout mode deleted/rewrote obj/b.d"
    fi
done

# ---- F85 -MT/-MQ with the implicit dest ---------------------------------------
d=f85; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/a.c"
(cd "$RUN/$d" && bc -c -MD -MT TT -MQ QQ a.c -o b.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F85: build FAILED (rc=$RC)"
else
    ok=1
    grep -q '^TT QQ: a\.c' "$RUN/$d/b.d" 2>/dev/null \
        || { ok=0; badl "F85: b.d targets wrong: $(head -1 "$RUN/$d/b.d" 2>/dev/null)"; }
    [ ! -e "$RUN/$d/TT" ] && [ ! -e "$RUN/$d/QQ" ] \
        || { ok=0; badl "F85: -MT/-MQ value created as a path"; }
    [ "$ok" = 1 ] && pass "F85: -MT/-MQ + implicit dest: targets in content, no path side-effects" || true
fi

# ---- F86 -MM + explicit -MF: clang writes the dep FILE (measured) ------------
d=f86; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/a.c"
printf 'STALE\n' > "$RUN/$d/b.d"
(cd "$RUN/$d" && bc -c -MM -MF b.d a.c -o b.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F86: build FAILED (rc=$RC)"
elif [ -s "$RUN/$d/b.d" ] && ! grep -q STALE "$RUN/$d/b.d"; then
    pass "F86: -MM + -MF regenerates b.d (stdout mode + -MF = file)"
else
    badl "F86: b.d stale/missing: $(head -1 "$RUN/$d/b.d" 2>/dev/null)"
fi

# ============================================================================
# v1.0.13 INDEPENDENT ORACLE — every dep-mode combination compared against
# the RAW pinned clang in disposable dirs (expected values from the oracle
# only). The driver adds -fno-lto automatically; the oracle spells it.
# ============================================================================
oracle_dep_case f90a "-c -MD src/a.c -o obj/b.o" \
    "-c -fno-lto -MD src/a.c -o obj/b.o" || true
oracle_dep_case f90b "-c -MMD src/a.c -o obj/b.o" \
    "-c -fno-lto -MMD src/a.c -o obj/b.o" || true
oracle_dep_case f90c "-S -MD src/a.c -o obj/b.s" \
    "-S -fno-lto -MD src/a.c -o obj/b.s" || true
oracle_dep_case f90d "-S -MMD src/a.c -o obj/b.s" \
    "-S -fno-lto -MMD src/a.c -o obj/b.s" || true
oracle_dep_case f90e "-c -MD -MF obj/custom.d src/a.c -o obj/b.o" \
    "-c -fno-lto -MD -MF obj/custom.d src/a.c -o obj/b.o" || true
oracle_dep_case f90f "-c -MMD -MF obj/custom.d src/a.c -o obj/b.o" \
    "-c -fno-lto -MMD -MF obj/custom.d src/a.c -o obj/b.o" || true
oracle_dep_case f90g "-S -MD -MF obj/custom.d src/a.c -o obj/b.s" \
    "-S -fno-lto -MD -MF obj/custom.d src/a.c -o obj/b.s" || true
oracle_dep_case f90h "-S -MMD -MF obj/custom.d src/a.c -o obj/b.s" \
    "-S -fno-lto -MMD -MF obj/custom.d src/a.c -o obj/b.s" || true
# v1.0.14 re-key (recorded justification, NOT a weakening): f90i passed
# SRC=x, which CREATED src/x (no .c) while the build referenced src/x.c —
# a MISSING-input case that accidentally compared rc-equality on a
# doomed build (old driver forwarded clang's rc=1). The v1.0.14 F-16
# contract deliberately diverges there: the driver now REJECTS at
# discovery (rc=2, clean diagnostic, zero mutation) instead of forwarding
# a failure — that shape is covered positively by F138 below. f90i is
# re-keyed to its evident intent: the diffSTEM SUCCESS comparison
# (src/x.c -> obj/y.o), oracle-driven.
oracle_dep_case f90i "-c -MD src/x.c -o obj/y.o" \
    "-c -fno-lto -MD src/x.c -o obj/y.o" x.c || true
oracle_dep_case f90j "-c -MD -MT TT -MQ QQ src/a.c -o obj/b.o" \
    "-c -fno-lto -MD -MT TT -MQ QQ src/a.c -o obj/b.o" || true
oracle_dep_case f90k "-c -MM -MF b.d src/a.c -o b.o" \
    "-c -fno-lto -MM -MF b.d src/a.c -o b.o" || true
oracle_dep_case f90l "-c -M src/a.c -o b.o" \
    "-c -fno-lto -M src/a.c -o b.o" || true

# ============================================================================
# v1.0.13 F-15 — forced includes resolved through the compiler's REAL search
# path are protected by resolved identity (compiler-native discovery).
# ============================================================================

# ---- F100 F-15 exact repro: -Iinc -include app.map -o inc/app.bin -----------
d=f100; mkdir -p "$RUN/$d/inc"
printf '#define V 1\n' > "$RUN/$d/inc/app.map"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc -include app.map main.c -o inc/app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/inc/app.map" \
    && pass "F100: F-15 fixed — search-path-resolved inc/app.map intact, collision refused" \
    || badl "F100: resolved include file damaged"

# ---- F101 -imacros variant ----------------------------------------------------
d=f101; mkdir -p "$RUN/$d/inc"
printf '#define V 1\n' > "$RUN/$d/inc/app.map"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc -imacros app.map main.c -o inc/app.bin); RC=$?
check_reject "$d" "input" || true

# ---- F102 joined -include spelling, compile-only ------------------------------
d=f102; mkdir -p "$RUN/$d/inc"
printf '#define V 1\n' > "$RUN/$d/inc/app.map"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc -includeapp.map -c main.c -o inc/app.map); RC=$?
check_reject "$d" "input" || true

# ---- F103 search order: CWD FIRST (oracle-compared) ---------------------------
# app.map exists in cwd + inc1 + inc2; the resolved file is cwd's. A build
# whose DERIVED output collides with inc1/app.map (NOT the resolved file)
# must succeed: inc1/app.map is a planned artifact, cwd/app.map is a
# protected input. The oracle (raw clang -M) names the resolved file.
d=f103; mkdir -p "$RUN/$d/src" "$RUN/$d/inc1" "$RUN/$d/inc2"
printf 'int main(void){return 0;}\n' > "$RUN/$d/src/main.c"
printf '/* FROM_CWD */\n' > "$RUN/$d/app.map"
printf '/* FROM_INC1 */\n' > "$RUN/$d/inc1/app.map"
printf '/* FROM_INC2 */\n' > "$RUN/$d/inc2/app.map"
(cd "$RUN/$d" && bc -Iinc1 -Iinc2 -include app.map src/main.c -o inc1/app.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F103: legitimate build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q FROM_CWD "$RUN/$d/app.map" 2>/dev/null \
        || { ok=0; badl "F103: resolved cwd/app.map damaged"; }
    grep -q FROM_INC2 "$RUN/$d/inc2/app.map" 2>/dev/null \
        || { ok=0; badl "F103: unread inc2/app.map damaged"; }
    [ -s "$RUN/$d/inc1/app.map" ] \
        || { ok=0; badl "F103: inc1/app.map (derived artifact) missing"; }
    # ORACLE: raw clang names the resolved forced include — compare.
    o=$(cd "$RUN/$d" && "$CC" -M -Iinc1 -Iinc2 -include app.map src/main.c 2>/dev/null \
        | tr ' \\' '\n\n' | grep -x 'app\.map\|.*/app\.map' | head -1)
    [ "$o" = app.map ] \
        || { ok=0; badl "F103: oracle resolved include != cwd app.map: '$o'"; }
    [ "$ok" = 1 ] && pass "F103: CWD-first search order — resolved cwd/app.map protected, inc1 artifact replaced, oracle agrees" || true
fi

# ---- F104 search order: -iquote beats -I (oracle-compared) --------------------
d=f104; mkdir -p "$RUN/$d/src" "$RUN/$d/q" "$RUN/$d/I"
printf 'int main(void){return 0;}\n' > "$RUN/$d/src/main.c"
printf '/* FROM_QUOTE */\n' > "$RUN/$d/q/app.map"
printf '/* FROM_IDIR */\n' > "$RUN/$d/I/app.map"
(cd "$RUN/$d" && bc -I I -iquote q -include app.map src/main.c -o I/app.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F104: legitimate build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q FROM_QUOTE "$RUN/$d/q/app.map" 2>/dev/null \
        || { ok=0; badl "F104: resolved q/app.map damaged"; }
    [ -s "$RUN/$d/I/app.map" ] \
        || { ok=0; badl "F104: I/app.map (derived artifact) missing"; }
    o=$(cd "$RUN/$d" && "$CC" -M -I I -iquote q -include app.map src/main.c 2>/dev/null \
        | tr ' \\' '\n\n' | grep -x 'app\.map\|.*/app\.map' | head -1)
    [ "$o" = q/app.map ] \
        || { ok=0; badl "F104: oracle resolved include != q/app.map: '$o'"; }
    [ "$ok" = 1 ] && pass "F104: -iquote > -I order — resolved q/app.map protected, oracle agrees" || true
fi

# ---- F105 symlinked include dir: protection follows the resolution -----------
d=f105; mkdir -p "$RUN/$d/realinc"
ln -s realinc "$RUN/$d/incdir"
printf '#define V 1\n' > "$RUN/$d/realinc/app.map"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iincdir -include app.map -c main.c -o incdir/app.map); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/realinc/app.map" && [ -L "$RUN/$d/incdir" ] \
    && pass "F105: symlinked include dir — resolved file + link intact" \
    || badl "F105: symlinked-dir fixture damaged"

# ---- F107 legitimate search-path include still compiles -----------------------
d=f107; mkdir -p "$RUN/$d/inc"
printf '#define V 7\n' > "$RUN/$d/inc/v.h"
printf 'int main(void){return V;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -Iinc -include v.h main.c -o app.bin); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F107: legitimate build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q 'define V' "$RUN/$d/inc/v.h" || { ok=0; badl "F107: header damaged"; }
    for f in app.bin app.elf app.map; do
        [ -s "$RUN/$d/$f" ] || { ok=0; badl "F107: missing $f"; }
    done
    [ "$ok" = 1 ] && pass "F107: search-path include honoured, header intact, artifacts complete" || true
fi

# ---- F109 CWD precedence over the primary file's dir (measured) ---------------
d=f109; mkdir -p "$RUN/$d/sub"
printf 'int main(void){return 0;}\n' > "$RUN/$d/sub/main.c"
printf '#define V 1\n' > "$RUN/$d/app.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include app.map sub/main.c -o app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/app.map" \
    && pass "F109: CWD-resolved include protected (primary dir NOT searched — measured)" \
    || badl "F109: cwd app.map damaged"

# ---- F110 ORDINARY #include collision (closure protection) --------------------
# The header is an ordinary #include (not forced): the discovered closure
# protects it too — v1.0.12 deleted it (derived name == header name) and
# the compile then failed.
d=f110; mkdir -p "$RUN/$d"
printf '#include "h.map"\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
printf '/* HEADER */\n' > "$RUN/$d/h.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o h.bin); RC=$?
check_reject "$d" "input" || true
grep -q HEADER "$RUN/$d/h.map" \
    && pass "F110: ordinary #include closure-protected — h.map intact, collision refused" \
    || badl "F110: ordinary-include header damaged"

# ---- F111 C_INCLUDE_PATH-resolved include -------------------------------------
d=f111; mkdir -p "$RUN/$d/envdir"
printf '#define V 1\n' > "$RUN/$d/envdir/app.map"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && C_INCLUDE_PATH="$RUN/$d/envdir" \
    bc -include app.map main.c -o envdir/app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/envdir/app.map" \
    && pass "F111: C_INCLUDE_PATH-resolved include protected" \
    || badl "F111: env-resolved include damaged"

# ---- F120 @file response-file rejection (architecture review) -----------------
d=f120; mkdir -p "$RUN/$d"
printf 'int x;\n' > "$RUN/$d/m.c"
printf -- '-save-temps\n' > "$RUN/$d/o.rsp"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c @o.rsp m.c -o m.o); RC=$?
check_reject "$d" "response files" || true
[ ! -e "$RUN/$d/m.i" ] && [ ! -e "$RUN/$d/m.bc" ] \
    && pass "F120: @file rejected before any clang run (no unplanned writes)" \
    || badl "F120: response-file expansion happened"

# ============================================================================
# v1.0.14 — F-16 family: INCOMPLETE discovery must NEVER authorise
# destructive cleanup. Every case: the -M discovery run cannot produce a
# trustworthy closure -> the driver rejects BEFORE any destructive op,
# clang's underlying diagnostic is replayed, the FULL tree is preserved.
# ============================================================================

# ---- F130 F-16 exact repro: -include shape, EMPTY enumeration -------------
# main.c fatal-errors on missing.h -> -M stdout EMPTY (measured: single-TU
# fatal emits no dep line) -> v1.0.13 ignored the rc, protected nothing,
# and the cleaner DELETED the resolved forced include (a derived output
# name). Fixed: fail closed, inc/app.map preserved.
d=f130; mkdir -p "$RUN/$d/inc"
printf '#define V 1\n' > "$RUN/$d/inc/app.map"
printf 'int main(void){return V;}\n#include "missing.h"\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc -include app.map main.c -o inc/app.bin); RC=$?
check_reject "$d" "discovery failed" || true
grep -q 'define V' "$RUN/$d/inc/app.map" \
    && pass "F130: F-16 fixed — failed discovery rejected, inc/app.map intact" \
    || badl "F130: resolved forced include damaged"

# ---- F131 F-16 -imacros variant --------------------------------------------
d=f131; mkdir -p "$RUN/$d/inc"
printf '#define V 1\n' > "$RUN/$d/inc/app.map"
printf 'int main(void){return V;}\n#include "missing.h"\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc -imacros app.map main.c -o inc/app.bin); RC=$?
check_reject "$d" "discovery failed" || true
grep -q 'define V' "$RUN/$d/inc/app.map" \
    && pass "F131: -imacros variant fail-closed, inc/app.map intact" \
    || badl "F131: -imacros variant damaged the resolved include"

# ---- F132 missing SECONDARY header, single TU (EMPTY enumeration) ----------
# k.map is enumerated before the failure ONLY in multi-TU shape; single TU
# fatal -> no dep line at all. Collision shape: -o inc/k.bin derives
# inc/k.map (the ordinary #include target). LINK build so the derived .map
# is a real cleanup candidate.
d=f132; mkdir -p "$RUN/$d/inc"
printf '#define K 7\n' > "$RUN/$d/inc/k.map"
printf '#include "k.map"\n#include "gone.h"\nint main(void){return K;}\n' \
    > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc main.c -o inc/k.bin); RC=$?
check_reject "$d" "discovery failed" || true
grep -q 'define K' "$RUN/$d/inc/k.map" \
    && pass "F132: empty-enumeration fail-closed, inc/k.map intact" \
    || badl "F132: secondary-include collision target damaged"

# ---- F133 PARTIAL enumeration: multi-TU, SECOND TU fatal -------------------
# MEASURED: '-M p.c q.c' with q.c fatal emits p.o's line, THEN fails
# (rc=1) — deps enumerated before the failure are STILL incomplete (q.map
# never enumerated). v1.0.13 used the partial list and DELETED q.map.
d=f133; mkdir -p "$RUN/$d"
printf '#define P 1\n' > "$RUN/$d/p.map"
printf '#define Q 2\n' > "$RUN/$d/q.map"
printf '#include "p.map"\nint f(void){return P;}\n' > "$RUN/$d/p.c"
printf '#include "q.map"\n#include "gone.h"\nint g(void){return Q;}\n' \
    > "$RUN/$d/q.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc p.c q.c -o q.bin); RC=$?
check_reject "$d" "discovery failed" || true
grep -q 'define Q' "$RUN/$d/q.map" && grep -q 'define P' "$RUN/$d/p.map" \
    && pass "F133: partial-enumeration fail-closed, q.map + p.map intact" \
    || badl "F133: partial-discovery target damaged"

# ---- F134 preprocess failure other than a missing header (#error) ----------
d=f134; mkdir -p "$RUN/$d"
printf '#error boom\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL\n' > "$RUN/$d/keep.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o keep.bin); RC=$?
check_reject "$d" "discovery failed" || true
grep -q SENTINEL "$RUN/$d/keep.map" \
    && pass "F134: #error preprocess failure fail-closed, keep.map intact" \
    || badl "F134: preprocess-failure target damaged"

# ---- F135 compiler invocation failure (cc present, NOT executable) ---------
# Fake toolchain: bin/mos-bbc-clang exists but is not executable ->
# discovery cannot run -> clean fail-closed rejection (no traceback, no
# mutation). The stale m.o must survive.
d=f135; mkdir -p "$RUN/$d" "$RUN/fake-tc-135/bin"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'OLD\n' > "$RUN/$d/m.o"
printf '#!/bin/sh\nexit 0\n' > "$RUN/fake-tc-135/bin/mos-bbc-clang"
chmod 644 "$RUN/fake-tc-135/bin/mos-bbc-clang"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && BEEBCC_TOOLCHAIN="$RUN/fake-tc-135" \
    python3 "$DRIVER" -c main.c -o m.o > "$BCLOG" 2>&1); RC=$?
check_reject "$d" "could not run the pinned compiler" || true
grep -q OLD "$RUN/$d/m.o" \
    && pass "F135: invocation failure fail-closed, stale m.o preserved" \
    || badl "F135: stale output damaged on invocation failure"

# ---- F136 MALFORMED discovery output (fake cc, rc=0, garbage) --------------
d=f136; mkdir -p "$RUN/$d" "$RUN/fake-tc-136/bin"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'OLD\n' > "$RUN/$d/m.o"
printf '#!/bin/sh\necho "garbage line without any colon"\nexit 0\n' \
    > "$RUN/fake-tc-136/bin/mos-bbc-clang"
chmod +x "$RUN/fake-tc-136/bin/mos-bbc-clang"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && BEEBCC_TOOLCHAIN="$RUN/fake-tc-136" \
    python3 "$DRIVER" -c main.c -o m.o > "$BCLOG" 2>&1); RC=$?
check_reject "$d" "malformed" || true
grep -q OLD "$RUN/$d/m.o" \
    && pass "F136: malformed discovery output fail-closed, m.o preserved" \
    || badl "F136: malformed-output target damaged"

# ---- F137 EMPTY discovery output (fake cc, rc=0, nothing) ------------------
d=f137; mkdir -p "$RUN/$d" "$RUN/fake-tc-137/bin"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'OLD\n' > "$RUN/$d/m.o"
printf '#!/bin/sh\nexit 0\n' > "$RUN/fake-tc-137/bin/mos-bbc-clang"
chmod +x "$RUN/fake-tc-137/bin/mos-bbc-clang"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && BEEBCC_TOOLCHAIN="$RUN/fake-tc-137" \
    python3 "$DRIVER" -c main.c -o m.o > "$BCLOG" 2>&1); RC=$?
check_reject "$d" "no dependencies" || true
grep -q OLD "$RUN/$d/m.o" \
    && pass "F137: empty discovery output fail-closed, m.o preserved" \
    || badl "F137: empty-output target damaged"

# ---- F138 missing INPUT file (discovery fatal on the TU itself) ------------
d=f138; mkdir -p "$RUN/$d"
printf 'OLD\n' > "$RUN/$d/m.o"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -c nosuch.c -o m.o); RC=$?
check_reject "$d" "discovery failed" || true
grep -q OLD "$RUN/$d/m.o" \
    && pass "F138: missing input fail-closed at discovery, stale m.o preserved" \
    || badl "F138: stale output damaged on missing input"

# ============================================================================
# v1.0.14 — F-17 family: Makefile dep escaping (MEASURED against the pinned
# compiler: '$'->'$$', ' '->'\ ', '#'->'\#', backslash-in-name normalised to
# '/', raw TAB kept as separator). Collision shape in every case: the
# ordinary #include target IS a derived output name. Fixed decoder + the
# existence check (unrecoverable shapes) => every file preserved.
# ============================================================================
TAB=$(printf '\t')

# ---- F140 '$' in name: correct $$ decode -> protected -> alias reject ------
d=f140; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a\$b.map"
printf '#include "a$b.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'a$b.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/a\$b.map" \
    && pass "F140: \$\$ decode correct — a\$b.map protected, collision refused" \
    || badl "F140: \$-named header damaged"

# ---- F141 '\' in name: UNRECOVERABLE (normalised to '/') -> fail closed ----
# v1.0.15: the real a\b.map exists here too (the fixture's header) — the
# ambiguity check (F-20) fires BEFORE the existence check: diagnostic
# fragment 'AMBIGUOUS' (was 'does not resolve' — v1.0.14 existence-check
# wording). Acceptance unchanged: REJECT + full preservation.
d=f141; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a\\b.map"
printf '#include "a\\b.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'a\b.bin'); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define V' "$RUN/$d/a\\b.map" \
    && pass "F141: ambiguous backslash name fail-closed, file intact" \
    || badl "F141: backslash-named header damaged"

# ---- F142 TAB in name: UNRECOVERABLE (separator) -> fail closed ------------
# v1.0.15: fragments a / b.map do NOT exist here — the TAB-run join check
# (F-20) fires first: 'AMBIGUOUS' fragment (was 'does not resolve').
# Acceptance unchanged: REJECT + full preservation.
d=f142; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a${TAB}b.map"
printf '#include "a\tb.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o "a${TAB}b.bin"); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define V' "$RUN/$d/a${TAB}b.map" \
    && pass "F142: ambiguous TAB name fail-closed, file intact" \
    || badl "F142: TAB-named header damaged"

# ---- F143/F144/F145/F146 space / # / : / Unicode (decodable, protected) ----
d=f143; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a b.map"
printf '#include "a b.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'a b.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/a b.map" && pass "F143: space name protected" \
    || badl "F143: space-named header damaged"

d=f144; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a#b.map"
printf '#include "a#b.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'a#b.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/a#b.map" && pass "F144: # name protected" \
    || badl "F144: #-named header damaged"

d=f145; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a:b.map"
printf '#include "a:b.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'a:b.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/a:b.map" && pass "F145: : name protected" \
    || badl "F145: colon-named header damaged"

d=f146; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/aé.map"
printf '#include "aé.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'aé.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/aé.map" && pass "F146: Unicode name protected" \
    || badl "F146: Unicode-named header damaged"

# ---- F147 combination '$' + space + '#' + Unicode in ONE name --------------
d=f147; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a \$b#cé.map"
printf '#include "a $b#cé.map"\nint main(void){return V;}\n' \
    > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc main.c -o 'a $b#cé.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/a \$b#cé.map" \
    && pass "F147: combination name decoded + protected" \
    || badl "F147: combination-named header damaged"

# ---- F148 -include variant with '$' (belt-and-braces + closure) ------------
d=f148; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/a\$b.map"
printf 'int main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -include 'a$b.map' main.c -o 'a$b.bin'); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/a\$b.map" \
    && pass "F148: -include \$ variant protected" \
    || badl "F148: -include \$ variant damaged"

# ---- F149 NESTED dependencies: header includes header, collision on the
# outer name; the INNER (transitively-read) file is protected too ------------
d=f149; mkdir -p "$RUN/$d/inc"
printf '#define B 2\n' > "$RUN/$d/inc/b.map"
printf '#define A 1\n#include "b.map"\n' > "$RUN/$d/inc/a.map"
printf '#include "a.map"\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -Iinc main.c -o inc/a.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define A' "$RUN/$d/inc/a.map" && grep -q 'define B' "$RUN/$d/inc/b.map" \
    && pass "F149: nested closure (a.map + b.map) protected" \
    || badl "F149: nested closure damaged"

# ============================================================================
# v1.0.14 — legitimate builds that MUST keep working (no over-rejection).
# ============================================================================

# ---- F150 legitimate nested include chain, NO collision --------------------
d=f150; mkdir -p "$RUN/$d/inc"
printf '#define B 2\n#include "dep.h"\n' > "$RUN/$d/inc/h1.h"
printf '#define C 3\n' > "$RUN/$d/inc/dep.h"
printf '#include "h1.h"\nint main(void){return B+C;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -Iinc -c main.c -o m.o); RC=$?
check_build "$d" "F150 nested-chain compile" m.o || true
grep -q 'define B' "$RUN/$d/inc/h1.h" && grep -q 'define C' "$RUN/$d/inc/dep.h" \
    && grep -q 'include' "$RUN/$d/main.c" \
    && pass "F150: sources intact after legitimate nested build" \
    || badl "F150: sources damaged"

# ---- F151 legitimate -MG -M build: missing header TOLERATED (rc=0) ---------
# -MG is kept in the discovery command (preprocessing semantics) and the
# non-existent dep token is legitimate there (declared generated, never
# read). Real build: dep text lands in the -o file (F-18 measured shape).
d=f151; mkdir -p "$RUN/$d"
printf '#include "nothere.h"\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -MG -M -c main.c -o m.o); RC=$?
if [ "$RC" -ne 0 ]; then
    badl "F151: legitimate -MG build FAILED (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
else
    ok=1
    grep -q 'nothere\.h' "$RUN/$d/m.o" 2>/dev/null \
        || { ok=0; badl "F151: m.o missing dep text: $(head -1 "$RUN/$d/m.o" 2>/dev/null)"; }
    grep -q 'nothere' "$RUN/$d/main.c" || { ok=0; badl "F151: source damaged"; }
    [ "$ok" = 1 ] && pass "F151: -MG missing-header tolerance preserved (rc=0, dep text in m.o)" || true
fi

# ---- F152 legitimate -include with '$' in the name, NO collision -----------
d=f152; mkdir -p "$RUN/$d"
printf '#define A 1\n' > "$RUN/$d/a\$b.h"
printf 'int main(void){return A;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -include 'a$b.h' main.c -o prog.bin); RC=$?
check_build "$d" "F152 legitimate -include \$ build" prog.bin prog.map || true
grep -q 'define A' "$RUN/$d/a\$b.h" && pass "F152: \$-named forced include intact" \
    || badl "F152: \$-named forced include damaged"

# ============================================================================
# v1.0.15 — F-19 family: legitimate operations RESTORED (classification:
# discovery runs ONLY where inputs are preprocessed; MEASURED pinned-clang
# table in the driver). All of these died rc=2 "produced no dependencies"
# on v1.0.14 (negative control N-F19a/N-F19b below).
# ============================================================================

# ---- F160 F-19a exact repro: README object-only link workflow --------------
d=f160; mkdir -p "$RUN/$d"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$RUN/$d/main.c"
printf 'int helper(void){return 42;}\n' > "$RUN/$d/util.c"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o main.o); RC1=$?
(cd "$RUN/$d" && bc -mtarget=model-b -c util.c -o util.o); RC2=$?
(cd "$RUN/$d" && bc -mtarget=model-b -O2 main.o util.o -o prog.bin); RC=$?
if [ "$RC1" = 0 ] && [ "$RC2" = 0 ] && [ "$RC" = 0 ] \
   && [ -s "$RUN/$d/prog.bin" ] && [ -s "$RUN/$d/prog.elf" ]; then
    pass "F160: F-19a README object-only link WORKS (no preprocessed inputs -> no discovery)"
else
    badl "F160: object-only link broken (rcs $RC1/$RC2/$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F161 F-19b exact repro: plain .s assembly ------------------------------
d=f161; mkdir -p "$RUN/$d"
printf '        .equ x,1\n        lda #x\n        rts\n' > "$RUN/$d/t.s"
(cd "$RUN/$d" && bc -mtarget=model-b -c t.s -o t.o); RC=$?
check_build "$d" "F161 F-19b plain .s assembly" t.o || true

# ---- F162 .i/.ii previously-preprocessed inputs (no discovery needed) -------
d=f162; mkdir -p "$RUN/$d"
printf 'int q(void){return 1;}\n' > "$RUN/$d/t.i"
printf 'int r(void){return 2;}\n' > "$RUN/$d/t.ii"
(cd "$RUN/$d" && bc -mtarget=model-b -c t.i -o t.o); RC=$?
check_build "$d" "F162 .i preprocessed input" t.o || true
(cd "$RUN/$d" && bc -mtarget=model-b -c t.ii -o t2.o); RC=$?
check_build "$d" "F162b .ii preprocessed input" t2.o || true

# ---- F163 .S preprocessed assembly (discovery runs for #include) ------------
d=f163; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/h.h"
printf '#include "h.h"\n        .equ y,V\n        lda #y\n        rts\n' > "$RUN/$d/t.S"
(cd "$RUN/$d" && bc -mtarget=model-b -c t.S -o t.o); RC=$?
check_build "$d" "F163 .S preprocessed assembly" t.o || true

# ---- F164 mixed C + .o link (discovery runs for the .c TU) ------------------
d=f164; mkdir -p "$RUN/$d"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$RUN/$d/main.c"
printf 'int helper(void){return 42;}\n' > "$RUN/$d/util.c"
(cd "$RUN/$d" && bc -mtarget=model-b -c util.c -o util.o); RC1=$?
(cd "$RUN/$d" && bc -mtarget=model-b main.c util.o -o prog.bin); RC=$?
if [ "$RC1" = 0 ] && [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.bin" ]; then
    pass "F164: mixed C+.o link works"
else
    badl "F164: mixed link broken (rcs $RC1/$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F165 -x c language override (value never leaks into inputs) ------------
d=f165; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/t.txt"
(cd "$RUN/$d" && bc -mtarget=model-b -c -x c t.txt -o t.o); RC=$?
check_build "$d" "F165 -x c override" t.o || true

# ---- F166 static archive (.a) link ------------------------------------------
d=f166; mkdir -p "$RUN/$d"
printf 'int helper(void){return 42;}\n' > "$RUN/$d/util.c"
printf 'int helper(void);\nint main(void){return helper();}\n' > "$RUN/$d/main.c"
AR="$ROOT/build/toolchain/llvm-mos/bin/llvm-ar"
(cd "$RUN/$d" && bc -mtarget=model-b -c util.c -o util.o); RC1=$?
(cd "$RUN/$d" && "$AR" rcs libtest.a util.o); RC2=$?
(cd "$RUN/$d" && bc -mtarget=model-b main.c libtest.a -o prog.bin); RC=$?
if [ "$RC1" = 0 ] && [ "$RC2" = 0 ] && [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.bin" ]; then
    pass "F166: .a archive link works (no preprocessed .a -> discovery unaffected)"
else
    badl "F166: archive link broken (rcs $RC1/$RC2/$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F167 -x none falls back to the extension (measured) --------------------
d=f167; mkdir -p "$RUN/$d"
printf '        .equ x,1\n        lda #x\n        rts\n' > "$RUN/$d/t.s"
(cd "$RUN/$d" && bc -mtarget=model-b -c -x none t.s -o t.o); RC=$?
check_build "$d" "F167 -x none extension fallback" t.o || true

# ============================================================================
# v1.0.15 — F-20 family: AMBIGUITY fail-closed (existence is NOT verified
# identity). Every case: REJECT with the AMBIGUOUS diagnostic + the FULL
# tree preserved (snapshot type/sha/ino/nlink).
# ============================================================================

# ---- F170 F-20a exact repro: backslash normalisation + decoy exists ---------
d=f170; mkdir -p "$RUN/$d/a"
printf '#include "a\\b.map"\nint main(void){return dep();}\n' > "$RUN/$d/main.c"
printf 'int dep(void){return 7;}\n' > "$RUN/$d/a/b.map"
printf 'int dep(void){return 7;}\n' > "$RUN/$d/a\\b.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -O2 main.c -o 'a\b.bin'); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'dep' "$RUN/$d/a\\b.map" \
    && pass "F170: F-20a ambiguity refused, real include intact" \
    || badl "F170: F-20a backslash-named include damaged"

# ---- F171 F-20b exact repro: TAB splitting + fragments exist ----------------
d=f171; mkdir -p "$RUN/$d"
printf '#include "x\ty.map"\nint main(void){return dep();}\n' > "$RUN/$d/main.c"
printf 'int dep(void){return 8;}\n' > "$RUN/$d/$(printf 'x\ty.map')"
printf 'f1\n' > "$RUN/$d/x"
printf 'f2\n' > "$RUN/$d/y.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -O2 main.c -o "$(printf 'x\ty.bin')"); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'dep' "$RUN/$d/$(printf 'x\ty.map')" \
    && pass "F171: F-20b ambiguity refused, TAB-named include intact" \
    || badl "F171: F-20b tab-named include damaged"

# ---- F172 TWO backslashes: subset enumeration catches the full variant ------
d=f172; mkdir -p "$RUN/$d"
printf '#include "a\\\\b.map"\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'X\n' > "$RUN/$d/a\\\\b.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true

# ---- F173 ordinary multi-slash token: NO false positive ---------------------
d=f173; mkdir -p "$RUN/$d/inc/sub"
printf '#define V 5\n' > "$RUN/$d/inc/sub/h.map"
printf '#include "sub/h.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b -Iinc main.c -o prog.bin); RC=$?
check_build "$d" "F173 multi-slash token (no false ambiguity)" prog.bin prog.map || true

# ---- F175 -MG + EXISTING variant: ambiguity is unconditional ----------------
d=f175; mkdir -p "$RUN/$d"
printf '#include "a\\b.map"\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'X\n' > "$RUN/$d/a\\b.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -MG -M -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true

# ---- F176 variant under an -I dir (token carries the dir prefix) ------------
d=f176; mkdir -p "$RUN/$d/inc/x"
printf '#include "x\\y.map"\nint main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'X\n' > "$RUN/$d/inc/x\\y.map"
printf 'Y\n' > "$RUN/$d/inc/x/y.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -Iinc -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true

# ============================================================================
# v1.0.15 — assembler-level .include/.incbin: INVISIBLE to -M discovery
# (measured) -> best-effort literal protection (scan_asm_includes).
# Collision shape: the .include literal IS a derived output name.
# ============================================================================

# ---- F180 .s input, .include literal == derived map -> refused, intact ------
d=f180; mkdir -p "$RUN/$d"
printf '        .equ x,1\n        .include "t.map"\n        lda #x\n        rts\n' > "$RUN/$d/t.s"
printf '        .equ y,2\n' > "$RUN/$d/t.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b t.s -o t.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'equ y' "$RUN/$d/t.map" \
    && pass "F180: .include literal protected (scan), t.map intact" \
    || badl "F180: .include-named file damaged"

# ---- F181 .S input: #include (discovery) + .include (scan) both protected ---
d=f181; mkdir -p "$RUN/$d"
printf '#define V 1\n' > "$RUN/$d/h.h"
printf '#include "h.h"\n        .include "g.map"\n        .equ y,V\n        lda #y\n        rts\n' > "$RUN/$d/g.S"
printf '        .equ z,3\n' > "$RUN/$d/g.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b g.S -o g.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'equ z' "$RUN/$d/g.map" \
    && pass "F181: .S .include literal protected (scan), g.map intact" \
    || badl "F181: .S .include-named file damaged"

# ---- F182 UPPERCASE .INCLUDE collision == derived map -> refused, intact -----
# QA MEDIUM gap (v1.0.15 remediation): the integrated assembler accepts
# .include/.incbin directive NAMES case-insensitively (MEASURED, pinned
# clang), but scan_asm_includes was lowercase-only — an uppercase literal
# slipped past protection and the stale cleaner deleted the include target.
# Exact director repro shape: link build, -o app.bin, .INCLUDE "app.map".
d=f182; mkdir -p "$RUN/$d"
printf '.INCLUDE "app.map"\n' > "$RUN/$d/t.s"
printf '#define V 1\n' > "$RUN/$d/app.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b t.s -o app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/app.map" \
    && pass "F182: UPPERCASE .INCLUDE literal protected (scan), app.map intact" \
    || badl "F182: UPPERCASE .INCLUDE-named file damaged"

# ---- F183 mixed-case .IncBin collision == derived map -> refused, intact -----
d=f183; mkdir -p "$RUN/$d"
printf '        .equ x,1\n        .IncBin "g.map"\n        lda #x\n        rts\n' > "$RUN/$d/g.s"
printf '        .equ z,3\n' > "$RUN/$d/g.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b g.s -o g.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'equ z' "$RUN/$d/g.map" \
    && pass "F183: mixed-case .IncBin literal protected (scan), g.map intact" \
    || badl "F183: mixed-case .IncBin-named file damaged"

# ---- F184 legitimate UPPERCASE .INCLUDE (no collision) -> assembles (rc=0) ---
d=f184; mkdir -p "$RUN/$d"
printf '        .equ K,7\n' > "$RUN/$d/lib.sn"
printf '        .INCLUDE "lib.sn"\n        lda #K\n        rts\n' > "$RUN/$d/prog.s"
(cd "$RUN/$d" && bc -mtarget=model-b -c prog.s -o prog.o); RC=$?
check_build "$d" "F184 legit UPPERCASE .INCLUDE (no collision) assembles" prog.o || true

# ---- F185 lowercase control — unchanged by the case-insensitive fix ----------
# Same shape as F182 but lowercase: proves the IGNORECASE fix did not alter
# the pre-existing lowercase behaviour (still refused, target intact).
d=f185; mkdir -p "$RUN/$d"
printf '.include "app.map"\n' > "$RUN/$d/t.s"
printf '#define V 1\n' > "$RUN/$d/app.map"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b t.s -o app.bin); RC=$?
check_reject "$d" "input" || true
grep -q 'define V' "$RUN/$d/app.map" \
    && pass "F185: lowercase .include control unchanged (refused, app.map intact)" \
    || badl "F185: lowercase control behaviour changed"

# ============================================================================
# v1.0.16 — F-21 family: assembly-asset DELETION paths (labelled + nested
# .include/.incbin). The v1.0.15 scan required the directive at LINE START
# and did not recurse — a LABEL broke the match and nested files were
# never scanned; the stale cleaner then DELETED the asset (director
# repros, negctl N-F21a/N-F21b @ 3de01b7 below). Search model MEASURED
# (pinned llvm-mos assembler): literals resolve against CWD first, then
# -I dirs; absolute paths verbatim; the including file's dir is NOT
# searched; -iquote/-isystem/-idirafter never reach the assembler;
# directives accept label prefixes (single/multiple), whitespace/tabs,
# C-style comments, mixed case; two directives on one line are INVALID;
# D-1 (QA-confirmed, director reproduced): macro argument references ARE
# substituted into .incbin/.include quoted strings — MEASURED against the
# pin: H1 `.incbin "\f"` + `M "one.bin"` reads one.bin (rc=0; a missing
# argument reads missing.bin, rc=1); H2 substitution is CHARACTER-LEVEL
# and concatenates — `"p\f"` + `M "one.bin"` yields 'pone.bin',
# `"\f\f"` yields 'one.binone.bin'; H3 parameters embedded in string
# tokens WITHOUT the escape form are NOT substituted — `"f.bin"` stays
# 'f.bin' (rc=1), unquoted bare `\f` is rejected ('expected string'). The
# pre-D-1 deletion repro existed (macro `.incbin "\f"` called with the
# derived output name deleted the runtime asset); the earlier
# "escape class is empty" claim was FALSE (it cited the invalid
# unquoted-argument form). Post-fix policy (b): a macro-body file
# directive with a backslash requires EVERY scanned call site to pass a
# LITERAL QUOTED string resolving to an existing candidate-set file
# (exact `"\param"` shape only; embedded/adjacent escapes and bare
# arguments refused); resolved files are protected/re-scanned. .include
# CYCLES make the pinned assembler HANG (rc=124 under timeout) — the
# scan graph is walked, so the driver now detects the cycle and refuses
# before the hang. Collision shape (asset == derived output name) must
# REFUSE with the file INTACT; non-conflicting equivalents must SUCCEED.
# ============================================================================

# ---- F190 F-21a exact repro: LABELLED .incbin, collision -> refused -----
d=f190; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\ngraphics_data: .incbin "app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F190: F-21a labelled .incbin protected (scan), app.img intact" \
    || badl "F190: F-21a labelled .incbin asset damaged"

# ---- F191 F-21a legitimate workflow: labelled .incbin, NO collision ------
d=f191; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\ngraphics_data: .incbin "app.img"\n' > "$RUN/$d/data.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
   && [ -s "$RUN/$d/prog.ssd" ]; then
    pass "F191: F-21a non-conflicting labelled .incbin build SUCCEEDS, asset intact"
else
    badl "F191: legitimate labelled-.incbin workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F192 F-21b exact repro: NESTED .include -> .incbin, collision -------
d=f192; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.include "inner.inc"\n' > "$RUN/$d/data.s"
printf '.incbin "app.img"\n' > "$RUN/$d/inner.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F192: F-21b nested .incbin protected (recursive scan), app.img intact" \
    || badl "F192: F-21b nested asset damaged"

# ---- F193 F-21b legitimate: nested include, NO collision ------------------
d=f193; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.include "inner.inc"\n' > "$RUN/$d/data.s"
printf '.incbin "app.img"\n' > "$RUN/$d/inner.inc"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F193: F-21b non-conflicting nested build SUCCEEDS, asset intact"
else
    badl "F193: legitimate nested-include workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F194 include CYCLE: scanner terminates, asset protected --------------
# MEASURED (corrected): the pinned assembler HANGS on .include cycles
# (infinite recursion — rc=124 under timeout; an earlier rc=0 reading
# was pipe-masked). A cycle build is therefore pathological at the
# compiler level — the DRIVER-side guarantee is that the SCAN terminates
# (visited set) and the collision refuses BEFORE clang runs. Rejection-
# only fixture; no cycle compile leg (it would hang the suite).
d=f194; mkdir -p "$RUN/$d"
printf '.include "b.inc"\n' > "$RUN/$d/a.s"
printf '.include "a.s"\nlab: .incbin "app.img"\n' > "$RUN/$d/b.inc"
printf 'SENTINEL' > "$RUN/$d/app.img"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b a.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F194: cycle-safe scan terminates, app.img intact (collision refused)" \
    || badl "F194: cycle fixture damaged"

# ---- F195 UPPERCASE + label: .INCBIN collision ----------------------------
d=f195; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nLAB: .INCBIN "app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F195: labelled UPPERCASE .INCBIN protected, app.img intact" \
    || badl "F195: labelled UPPERCASE asset damaged"

# ---- F196 -x assembler (extension-less input): language-driven scan -------
# The v1.0.15 scan keyed on EXTENSION only — an extension-less -x
# assembler input escaped it. Collision: -o app.img (compile-only output
# == the .incbin asset).
d=f196; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nlab: .incbin "app.img"\n' > "$RUN/$d/prog"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c -x assembler prog -o app.img); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F196: -x assembler input scanned (language-driven), app.img intact" \
    || badl "F196: -x assembler asset damaged"

# ---- F197 ZERO-LENGTH asset: protected (isfile), non-conflicting OK -------
d=f197; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
: > "$RUN/$d/app.img"
printf '.text\nlab: .incbin "app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
[ -f "$RUN/$d/app.img" ] && [ ! -s "$RUN/$d/app.img" ] \
    && pass "F197: zero-length asset protected (collision refused, file intact)" \
    || badl "F197: zero-length asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
[ "$RC" = 0 ] && [ -f "$RUN/$d/app.img" ] \
    && pass "F197b: zero-length asset non-conflicting build SUCCEEDS" \
    || badl "F197b: zero-length non-conflicting build broken (rc=$RC)"

# ---- F198 PARTIAL-RANGE .incbin (skip/count): literal protected -----------
d=f198; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nlab: .incbin "app.img", 4, 8\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F198: partial-range .incbin literal protected, app.img intact" \
    || badl "F198: partial-range asset damaged"

# ---- F199 .S class: C-#included file containing asm directives ------------
# (MEASURED: -M enumerates the C-included file, but the .incbin literal
# INSIDE it is invisible — the preprocessor-expanded content reaches the
# assembler. The scan recurses through C #include for this class.)
d=f199; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#include "frag.inc"\n.text\n' > "$RUN/$d/t.S"
printf 'lab: .incbin "app.img"\n' > "$RUN/$d/frag.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c t.S -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F199: .S C-include-nested asm literal protected, app.img intact" \
    || badl "F199: .S nested asset damaged"

# ---- F200 D-1 exact repro: macro .incbin "\f" collision -> refused --------
# MEASURED pin: `.incbin "\f"` + `M "app.img"` substitutes the call-site
# argument (the pre-D-1 cleaner DELETED app.img before clang failed). The
# call-site literal resolves to the existing asset, so policy (b)
# protects it; the derived-name collision is then refused (input alias)
# with the FULL tree intact.
d=f200; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.macro M f\n.text\ngraphics_data: .incbin "\\f"\n.endm\nM "app.img"\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F200: D-1 macro \\f collision refused, app.img intact" \
    || badl "F200: D-1 macro \\f asset damaged"

# ---- F201 D-1 .include variant: macro .include "\f" collision -------------
d=f201; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.macro M f\n.text\n.include "\\f"\n.endm\nM "app.img"\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F201: D-1 macro .include \\f collision refused, app.img intact" \
    || badl "F201: D-1 macro .include asset damaged"

# ---- F202 D-1 embedded-parameter "p\f" shape: refused, not guessed -------
# MEASURED: `"p\f"` + `M "one.bin"` concatenates to 'pone.bin'
# (character-level substitution). Policy (b) supports only the exact
# `"\param"` shape; the embedded form is a documented restriction.
d=f202; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'X' > "$RUN/$d/pone.bin"
printf '.macro M f\n.text\nlab: .incbin "p\\f"\n.endm\nM "one.bin"\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
check_reject "$d" "D-1" || true
grep -q X "$RUN/$d/pone.bin" \
    && pass "F202: D-1 embedded \"p\\f\" refused, pone.bin intact" \
    || badl "F202: D-1 embedded-parameter asset damaged"

# ---- F203 literal-only macro body (no parameter refs): still builds -------
d=f203; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/one.bin"
printf '.macro M f\n.text\nlab: .incbin "one.bin"\n.endm\nM "ignored"\n' \
    > "$RUN/$d/data.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] \
   && grep -q SENTINEL "$RUN/$d/one.bin"; then
    pass "F203: literal-only macro body builds, asset intact (scan-visible)"
else
    badl "F203: literal-only macro body broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F204 policy (b) non-colliding macro build: rc=0, asset protected -----
d=f204; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/one.bin"
printf '.macro M f\n.text\nlab: .incbin "\\f"\n.endm\nM "one.bin"\n' \
    > "$RUN/$d/data.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] \
   && grep -q SENTINEL "$RUN/$d/one.bin"; then
    pass "F204: policy-b literal call-site macro build SUCCEEDS, resolved asset protected"
else
    badl "F204: policy-b non-colliding macro build broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F205 policy (b) call-site-literal enforcement: bare token refused ----
# The pin accepts a bare call argument (`M one.bin` substitutes), but
# policy (b) requires a LITERAL QUOTED string; the unquoted shape is a
# documented restriction, refused before cleanup.
d=f205; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/one.bin"
printf '.macro M f\n.text\nlab: .incbin "\\f"\n.endm\nM one.bin\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
check_reject "$d" "D-1" || true
grep -q SENTINEL "$RUN/$d/one.bin" \
    && pass "F205: bare-token call site refused (literal-only), asset intact" \
    || badl "F205: bare-token enforcement damaged the asset"

# ---- F206 policy (b) unresolvable call-site literal: refused --------------
d=f206; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf '.macro M f\n.text\nlab: .incbin "\\f"\n.endm\nM "missing.bin"\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
check_reject "$d" "D-1" || true
[ ! -e "$RUN/$d/prog.ssd" ] \
    && pass "F206: unresolvable call-site literal refused, no artifact" \
    || badl "F206: unresolvable literal produced an artifact"

# ---- F207 macro DEFINED IN AN INCLUDED FILE, called elsewhere: collision --
# Both files are in the scanned closure; the call-site literal resolves to
# the derived output name -> refused, asset intact.
d=f207; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.include "def.inc"\nM "app.img"\n' > "$RUN/$d/top.s"
printf '.macro M f\n.text\nlab: .incbin "\\f"\n.endm\n' > "$RUN/$d/def.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c top.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F207: included-file macro collision refused, app.img intact" \
    || badl "F207: included-file macro asset damaged"

# ---- F208 pure non-colliding .include CYCLE: refused before the hang ------
# MEASURED: the pinned assembler HANGS (rc=124) on an include cycle. The
# scan graph is walked, so the driver detects the cycle and refuses with
# every file preserved (no compiler hang, no artifact).
d=f208; mkdir -p "$RUN/$d"
printf '.include "b.inc"\n' > "$RUN/$d/a.s"
printf '.include "a.s"\n' > "$RUN/$d/b.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b a.s -o prog.ssd); RC=$?
check_reject "$d" "cycle" || true
[ ! -e "$RUN/$d/prog.ssd" ] \
    && pass "F208: include cycle refused before hang, no artifact" \
    || badl "F208: cycle fixture produced an artifact"

# ============================================================================
# v1.0.16 — F-22 family: AMBIGUITY without the separator-count threshold.
# The v1.0.15 enumeration was k<=2 subsets / k>=3 single positions — an
# arbitrary limit that let MULTI-backslash names escape at k>=3 (director
# repro 'inc/a\b\c.map' -> token 'inc/a/b/c.map' k=3 -> DELETED; negctl
# N-F22 @ 3de01b7 below). The fixed detection is an EXACT DFS over slash
# positions with existence pruning (bounded by existing structure, never
# 2^k on ordinary trees; no threshold — nothing silently accepted).
# ============================================================================

# ---- F210 F-22 exact repro: k=3 two-backslash real file -------------------
d=f210; mkdir -p "$RUN/$d/inc/a/b"
printf '#define V 1\n' > "$RUN/$d/inc/a\\b\\c.map"
printf '#define W 2\n' > "$RUN/$d/inc/a/b/c.map"
printf '#include "a\\b\\c.map"\nint main(void){return V;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -Iinc main.c -o 'inc/a\b\c.bin'); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define V' "$RUN/$d/inc/a\\b\\c.map" \
    && grep -q 'define W' "$RUN/$d/inc/a/b/c.map" \
    && pass "F210: F-22 k=3 multi-backslash AMBIGUOUS, both files intact" \
    || badl "F210: F-22 k=3 real backslash file damaged"

# ---- F211 k=4 all-backslash real file (decoy dirs make the token resolve) --
d=f211; mkdir -p "$RUN/$d/w/x/y/z"
printf '#define K 1\n' > "$RUN/$d/w\\x\\y\\z.map"
printf '#define DECOY 2\n' > "$RUN/$d/w/x/y/z.map"
printf '#include "w\\x\\y\\z.map"\nint main(void){return K;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define K' "$RUN/$d/w\\x\\y\\z.map" \
    && pass "F211: k=4 all-backslash variant detected, real file intact" \
    || badl "F211: k=4 real file damaged"

# ---- F212 COMBINED tab + backslash ambiguity ------------------------------
# Real name carries BOTH a raw TAB (splits the dep stream) and a
# backslash (normalised): the joined-fragment name's backslash variant
# is the ambiguity (v1.0.15 checked only the joined name's existence).
d=f212; mkdir -p "$RUN/$d/inc/x"
printf '#define T 3\n' > "$RUN/$d/inc/$(printf 'x\\y\tz.map')"
printf '#include "x\\y\tz.map"\nint main(void){return T;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -Iinc main.c -o "$(printf 'inc/x\\y\tz.bin')"); RC=$?
check_reject "$d" "AMBIGUOUS" || true
[ -e "$RUN/$d/inc/$(printf 'x\\y\tz.map')" ] \
    && pass "F212: combined tab+backslash AMBIGUOUS, real file intact" \
    || badl "F212: combined tab+backslash real file damaged"

# ---- F213 deep ordinary tree: NO false positive (bounded DFS) -------------
d=f213; mkdir -p "$RUN/$d/d1/d2/d3/d4/d5/d6/d7/d8/d9/d10/d11/d12"
printf 'int deep(void){return 9;}\n' > "$RUN/$d/d1/d2/d3/d4/d5/d6/d7/d8/d9/d10/d11/d12/deep.h"
printf '#include "d1/d2/d3/d4/d5/d6/d7/d8/d9/d10/d11/d12/deep.h"\nint main(void){return deep();}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.bin); RC=$?
check_build "$d" "F213 deep ordinary tree (12 slashes, no false ambiguity)" prog.bin || true

# ---- F214 non-adjacent double backslash at k=3 ----------------------------
# Real 'a\b\d/c.map' (backslashes at token positions 1 AND 3 — the old
# single-position rule misses the PAIR).
d=f214; mkdir -p "$RUN/$d/a\\b\\d" "$RUN/$d/a/b/c"
printf '#define N 4\n' > "$RUN/$d/a\\b\\d/c.map"
printf '#define DEC 5\n' > "$RUN/$d/a/b/c/d.map"
printf '#include "a\\b\\d/c.map"\nint main(void){return N;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define N' "$RUN/$d/a\\b\\d/c.map" \
    && pass "F214: non-adjacent double backslash detected, real file intact" \
    || badl "F214: non-adjacent double-backslash file damaged"

# ---- F215 k=4 non-adjacent (positions 1+3 of the stem) --------------------
d=f215; mkdir -p "$RUN/$d/e1\\e2/e3" "$RUN/$d/e1/e2/e3/e4"
printf '#define R 6\n' > "$RUN/$d/e1\\e2/e3\\e4.map"
printf '#define DEC 7\n' > "$RUN/$d/e1/e2/e3/e4.map"
printf '#include "e1\\e2/e3\\e4.map"\nint main(void){return R;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define R' "$RUN/$d/e1\\e2/e3\\e4.map" \
    && pass "F215: k=4 non-adjacent backslashes detected, real file intact" \
    || badl "F215: k=4 non-adjacent file damaged"

# ---- F216 variant under an -I dir (k=2; the -I base is the variant home) ---
d=f216; mkdir -p "$RUN/$d/inc/x/a"
printf '#define S 8\n' > "$RUN/$d/inc/x\\a\\b.map"
printf '#define DEC 9\n' > "$RUN/$d/inc/x/a/b.map"
printf '#include "x\\a\\b.map"\nint main(void){return S;}\n' > "$RUN/$d/main.c"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -Iinc -c main.c -o m.o); RC=$?
check_reject "$d" "AMBIGUOUS" || true
grep -q 'define S' "$RUN/$d/inc/x\\a\\b.map" \
    && pass "F216: -I-base variant at k=3 detected, real file intact" \
    || badl "F216: -I-base variant file damaged"

# ============================================================================
# v1.0.17 — F-23 family: the directive/argument SEPARATOR grammar. The
# v1.0.15/16 scan required `\s+` between directive and argument; the
# pinned assembler ACCEPTS the no-whitespace form (`.incbin"app.img"`,
# `.include"app.img"` — rc=0, MEASURED 2026-12-24) and C-comment-separated
# forms (`.incbin /*c*/ "x"`, `.incbin/*c*/"x"` — rc=0). A colliding asset
# in those forms bypassed protection and the stale cleaner DELETED it
# (director-reproduced; negctl N-F23/N-F23I @ 8116e91 below). The fixed
# pattern covers exactly the MEASURED-accepted grammar (whitespace / none /
# /* */ in any combination); REJECTED pin forms (form feed, comma, //, ;,
# next-line argument, angle brackets — all MEASURED rc=1) read nothing, so
# the narrower grammar loses no real read. Every collision has its
# non-conflicting twin (the pin assembles both).
# v1.0.17 F-23-QA-1 REMEDIATION: a separator comment may SPAN LINES
# (ORACLE 2026-12-24: `.incbin /* multi\nline */ "app.img"` ACCEPTED
# rc=0, asset genuinely read; .include/labelled/UPPERCASE/mixed/D-1
# macro-body forms too; unterminated comment REJECTED rc=1; bare
# arguments REJECTED in all forms). The line-based scan was blind to
# the span — QA-reproduced bypass (branch QUARANTINED the asset; 8116e91
# base DELETED it). Fix: comment normalisation before line matching
# (string-aware; comment-like text inside quoted strings stays literal —
# MEASURED). F238..F239 below cover the QA repro shapes.
# ============================================================================

# ---- F230 F-23 exact repro: no-whitespace .incbin, collision --------------
d=f230; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nX: .incbin"app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F230: F-23 no-whitespace .incbin protected, app.img intact" \
    || badl "F230: F-23 no-whitespace asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
   && [ -s "$RUN/$d/prog.ssd" ]; then
    pass "F230b: no-whitespace .incbin non-conflicting build SUCCEEDS"
else
    badl "F230b: legitimate no-whitespace workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F231 F-23 .include variant: no-whitespace, collision ------------------
# Asset content is VALID assembler for the twin (a textual .include of
# 'SENTINEL' would not assemble — MEASURED; the collision leg refuses
# before assembling, so one fixture serves both).
d=f231; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf '; SENTINEL\n nop\n' > "$RUN/$d/app.img"
printf '.include"app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F231: F-23 no-whitespace .include protected, app.img intact" \
    || badl "F231: F-23 .include asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F231b: no-whitespace .include non-conflicting build SUCCEEDS"
else
    badl "F231b: legitimate no-whitespace .include workflow broken (rc=$RC)"
fi

# ---- F232 LABELLED + UPPERCASE + no whitespace: .INCBIN"app.img" -----------
d=f232; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nLAB: .INCBIN"app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F232: labelled UPPERCASE no-whitespace protected, asset intact" \
    || badl "F232: labelled UPPERCASE asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
[ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F232b: labelled UPPERCASE non-conflicting build SUCCEEDS" \
    || badl "F232b: legitimate labelled-UPPERCASE workflow broken (rc=$RC)"

# ---- F233 COMMENT-separated forms: `.incbin /*c*/ "x"` + no-ws comment -----
# MEASURED: both accepted rc=0 (comments are valid separators in any
# combination with whitespace).
d=f233; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nX: .incbin /*c*/ "app.img"\n' > "$RUN/$d/data.s"
printf '.text\nX: .incbin/*c*/"app.img"\n' > "$RUN/$d/data2.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
# Second no-whitespace-comment form: zero-mutation rejection — the tree
# must still match the pre-build snapshot (rejections touch nothing).
(cd "$RUN/$d" && bc -mtarget=model-b main.c data2.s -o app.ssd); RC=$?
snapshot "$RUN/$d" "$RUN/$d.after2"
if [ "$RC" -ne 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
   && diff -u "$RUN/$d.before" "$RUN/$d.after2" > /dev/null 2>&1; then
    pass "F233: comment-separated .incbin protected (both forms), tree zero-mutated"
else
    badl "F233: comment-separated asset damaged or tree mutated (rc=$RC)"
fi
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
[ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F233b: comment-separated non-conflicting build SUCCEEDS" \
    || badl "F233b: legitimate comment-separated workflow broken (rc=$RC)"

# ---- F234 TAB-separated: .incbin<TAB>"app.img" (regression: \s+ form) ------
d=f234; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nX: .incbin\t"app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F234: tab-separated .incbin protected, asset intact" \
    || badl "F234: tab-separated asset damaged"

# ---- F235 D-1 macro body + no-whitespace: .incbin"\f" collision ------------
# The macro-body directive in the no-whitespace form must be recognised
# (backslash recorded for policy-(b) call-site resolution).
d=f235; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.macro M f\n.text\ngraphics_data: .incbin"\\f"\n.endm\nM "app.img"\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F235: D-1 no-whitespace macro body protected, app.img intact" \
    || badl "F235: D-1 no-whitespace macro asset damaged"

# ---- F237 asset == PRIMARY output (compile-only -o app.img), no whitespace --
d=f237; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nX: .incbin"app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o app.img); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F237: no-whitespace asset == PRIMARY output refused, intact" \
    || badl "F237: primary-collision asset damaged"

# ---- F236 NESTED + no whitespace: a.s -> b.inc -> asset ---------------------
d=f236; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.include"b.inc"\n' > "$RUN/$d/data.s"
printf '.incbin"app.img"\n' > "$RUN/$d/b.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F236: nested no-whitespace chain protected, asset intact" \
    || badl "F236: nested no-whitespace asset damaged"

# ---- F238 F-23-QA-1 exact repro: MULTI-LINE comment separator, collision --
# QA shape (ses_d58d1bfc8ffenD02gvG5f2SkYp): `X: .incbin /* multi\nline */
# "app.img"` — the pin ACCEPTS it (rc=0, asset read, ORACLE 2026-12-24);
# the line-based scan was blind to the span (branch: asset QUARANTINED
# rc=1; 8116e91 base: DELETED — negctl N-F23M below). Fixed impl: refusal
# + intact + ZERO mutation (check_reject snapshots the tree).
d=f238; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf 'X: .incbin /* multi\nline */ "app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
# Non-conflicting twin: the pin assembles the same form — the build
# SUCCEEDS (asset read into the image; F230b convention).
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F238b: multi-line-comment .incbin non-conflicting twin SUCCEEDS"
else
    badl "F238b: legitimate multi-line-comment workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F239 F-23-QA-1 .include variant: MULTI-LINE separator, collision -----
# QA shape f23qa1i. Asset content is VALID assembler for the twin
# (F231 convention); the collision leg refuses before assembling.
d=f239; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf '.ascii "SENTINEL"\n' > "$RUN/$d/app.img"
printf '.include /* multi\nline */ "app.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F239b: multi-line-comment .include non-conflicting twin SUCCEEDS"
else
    badl "F239b: legitimate multi-line-comment .include workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F238c comment-like sequence INSIDE a quoted filename: LITERAL --------
# ORACLE: `.incbin "a/*b*/c.img"` treats the string literally (reads the
# file at that path, rc=0 — strings are strings). The driver must not
# mis-handle it: the literal is protected AS WRITTEN. Collision via the
# primary output (-o == the asset): if normalisation corrupted the string
# (stripped `/*b*/`), protection would miss and the cleaner would move
# the file -> snapshot diff -> FAIL.
d=f238c; mkdir -p "$RUN/$d/a/*b*"
printf 'SENTINEL' > "$RUN/$d/a/*b*/c.img"
printf 'X: .incbin "a/*b*/c.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'a/*b*/c.img'); RC=$?
check_reject "$d" "input" || true
# Twin: non-conflicting build of the literal form succeeds.
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'lit/c.img'); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/lit/c.img" ] \
   && grep -q SENTINEL "$RUN/$d/a/*b*/c.img"; then
    pass "F238c-b: comment-like-inside-string literal build SUCCEEDS"
else
    badl "F238c-b: literal comment-like filename workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F238d D-1 macro body with MULTI-LINE separator (collision) -----------
# The macro-body directive `.incbin /* c\n*/ "\f"` must be recognised
# across the normalisation (backslash recorded for D-1 policy-(b)
# call-site resolution) — the call-site literal then protects the asset.
# F235 convention (collision leg only).
d=f238d; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.macro M f\n.text\n.incbin /* c\n*/ "\\f"\n.endm\nM "app.img"\n' \
    > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
check_reject "$d" "input" || true

# ============================================================================
# v1.0.17 — F-24 family: CPP-EXPANDED-TEXT scanning. .S / -x
# assembler-with-cpp inputs are preprocessed before the assembler reads
# them (MEASURED: '-E' output IS the directive stream — `#define ASSET
# "app.img"` + `.incbin ASSET` expands to `.incbin "app.img"` (F-24A);
# `#define LOAD .incbin` + `LOAD "app.img"` expands to `.incbin
# "app.img"` (F-24B)). The v1.0.16 raw-text scan missed every
# macro-generated filename and directive — the stale cleaner DELETED the
# colliding asset (director-reproduced; negctl N-F24A/N-F24B @ 8116e91
# below). The fixed scan runs the compiler's own '-E' in the build's
# include context and scans the expansion; '-E' failure dies fail-closed
# (same invariant as discovery). Plain .s stays RAW (MEASURED: '-E'
# leaves assembler input unused — no CPP semantics). D-1 policy applies
# to the expanded text (.macro + \f survive CPP — MEASURED).
# ============================================================================

# ---- F240 F-24A exact repro: CPP macro-generated filename ------------------
d=f240; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#define ASSET "app.img"\n.text\nX: .incbin ASSET\n' > "$RUN/$d/data.S"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F240: F-24A CPP-macro filename protected, app.img intact" \
    || badl "F240: F-24A asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
   && [ -s "$RUN/$d/prog.ssd" ]; then
    pass "F240b: F-24A non-conflicting CPP build SUCCEEDS"
else
    badl "F240b: legitimate F-24A workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F241 F-24B exact repro: CPP macro-generated directive -----------------
d=f241; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#define LOAD .incbin\n.text\nLOAD "app.img"\n' > "$RUN/$d/data.S"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F241: F-24B CPP-macro directive protected, app.img intact" \
    || badl "F241: F-24B asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F241b: F-24B non-conflicting CPP build SUCCEEDS"
else
    badl "F241b: legitimate F-24B workflow broken (rc=$RC)"
fi

# ---- F242 COMMAND-LINE -D macro-generated asset name -----------------------
d=f242; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nX: .incbin ASSET\n' > "$RUN/$d/data.S"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && python3 "$ROOT/driver/beebcc.py" -mtarget=model-b main.c \
    data.S '-DASSET="app.img"' -o app.ssd > "$RUN/.last-driver.txt" 2>&1); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F242: command-line -D asset name protected, app.img intact" \
    || badl "F242: command-line -D asset damaged"
(cd "$RUN/$d" && python3 "$ROOT/driver/beebcc.py" -mtarget=model-b main.c \
    data.S '-DASSET="app.img"' -o prog.ssd > "$RUN/.last-driver.txt" 2>&1); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F242b: -D asset non-conflicting build SUCCEEDS"
else
    badl "F242b: legitimate -D workflow broken (rc=$RC)"
fi

# ---- F243 CONDITIONAL asset selection (#ifdef branches) --------------------
# Only the SELECTED branch's literal is a build read; the scan must see
# the post-#if text (the unselected branch is NOT a read — over-protection
# would be safe, but the selected branch MUST be protected).
d=f243; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf 'SENTINEL2' > "$RUN/$d/a2.img"
printf '#ifdef A1\nX: .incbin "app.img"\n#else\nX: .incbin "a2.img"\n#endif\n' \
    > "$RUN/$d/data.S"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -DA1 main.c data.S -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F243: #ifdef-selected asset protected, app.img intact" \
    || badl "F243: #ifdef-selected asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b -DA1 main.c data.S -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img" \
   && grep -q SENTINEL2 "$RUN/$d/a2.img"; then
    pass "F243b: #ifdef non-conflicting build SUCCEEDS, both assets intact"
else
    badl "F243b: legitimate #ifdef workflow broken (rc=$RC)"
fi

# ---- F244 NESTED CPP include: data.S -> outer.inc -> literal ---------------
d=f244; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#include "outer.inc"\n.text\n' > "$RUN/$d/data.S"
printf '.incbin "app.img"\n' > "$RUN/$d/outer.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F244: nested CPP-include literal protected, app.img intact" \
    || badl "F244: nested CPP-include asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F244b: nested CPP-include non-conflicting build SUCCEEDS"
else
    badl "F244b: legitimate nested CPP workflow broken (rc=$RC)"
fi

# ---- F245 COMBINED CPP + assembler-native macro ----------------------------
# `#define ASSET "app.img"` + `.macro M f` + `.incbin "\f"` + `M ASSET`:
# CPP expands the CALL SITE to `M "app.img"` (the raw file says `M ASSET`
# — the scan must resolve the EXPANDED call site, policy (b)).
d=f245; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#define ASSET "app.img"\n.macro M f\n.text\nlab: .incbin "\\f"\n.endm\nM ASSET\n' \
    > "$RUN/$d/data.S"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o app.ssd); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F245: combined CPP + asm-macro call site protected, asset intact" \
    || badl "F245: combined CPP + asm-macro asset damaged"
printf 'SENTINEL' > "$RUN/$d/one.bin"
printf '#define ASSET "one.bin"\n.macro M f\n.text\nlab: .incbin "\\f"\n.endm\nM ASSET\n' \
    > "$RUN/$d/data2.S"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data2.S -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/one.bin"; then
    pass "F245b: combined CPP + asm-macro non-conflicting build SUCCEEDS"
else
    badl "F245b: legitimate combined CPP+macro workflow broken (rc=$RC)"
fi

# ---- F246 -x assembler-with-cpp on a .s file (language-driven CPP class) ---
# COMPILE-ONLY shape (F196 precedent): the driver flattens -x ahead of
# ALL inputs (documented stickiness — QA INFO precedent), so a mixed
# C+asm input list cannot use -x for one file; the collision is the
# compile-only output == the .incbin asset (-o app.img).
d=f246; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#define ASSET "app.img"\n.text\nX: .incbin ASSET\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -x assembler-with-cpp data.s \
    -c -o app.img); RC=$?
check_reject "$d" "input" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F246: -x assembler-with-cpp .s scanned via -E, asset intact" \
    || badl "F246: -x assembler-with-cpp asset damaged"
(cd "$RUN/$d" && bc -mtarget=model-b -x assembler-with-cpp data.s \
    -c -o prog.o); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.o" ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "F246b: -x assembler-with-cpp non-conflicting build SUCCEEDS"
else
    badl "F246b: legitimate -x assembler-with-cpp workflow broken (rc=$RC)"
fi

# ---- F247 MISSING header: fail closed, every file preserved -----------------
# (-M discovery runs first for .S dep sources and dies on the missing
# header — the -E fail-closed path is the same invariant, defence in
# depth. Acceptance: nonzero rc + full-tree preservation, zero mutation.)
d=f247; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#include "nope.inc"\n.text\nX: .incbin "app.img"\n' > "$RUN/$d/data.S"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.S -o app.ssd); RC=$?
check_reject "$d" "discovery" || true
grep -q SENTINEL "$RUN/$d/app.img" \
    && pass "F247: missing header fails closed, full tree preserved" \
    || badl "F247: missing-header fixture damaged"

# ---- F248 '-E' ZERO-WRITE oracle (snapshot-verified) ------------------------
# The scan's '-E' pass must write NOTHING to the filesystem (the v1.0.17
# requirement: discovery operations cannot produce unintended writes).
# Oracle-level check: raw pinned clang -E over the same fixture, full-tree
# snapshot before/after — identical.
d=f248; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '#define ASSET "app.img"\n#include "outer.inc"\n.text\nX: .incbin ASSET\n' \
    > "$RUN/$d/t.S"
printf '.incbin "app.img"\n' > "$RUN/$d/outer.inc"
snapshot "$RUN/$d" "$RUN/$d.before"
"$CC" -E "$RUN/$d/t.S" > /dev/null 2>&1
snapshot "$RUN/$d" "$RUN/$d.after"
if diff -u "$RUN/$d.before" "$RUN/$d.after" > /dev/null 2>&1; then
    pass "F248: '-E' writes NOTHING (snapshot-identical)"
else
    badl "F248: '-E' wrote to the filesystem"
    diff -u "$RUN/$d.before" "$RUN/$d.after" >> "$SUM"
fi

# ============================================================================
# v1.0.17 — WP3 QUARANTINE lifecycle (ADR 0019 draft): stale outputs are
# MOVED to a private per-target quarantine dir, not unlinked — a failed
# build leaves the paths ABSENT (§3:65) but the files RECOVERABLE; a
# successful build SUPERSEDES and deletes them (final state identical to
# the unlink era — backward compatible). Preflight rejections never
# create a quarantine (zero mutation).
# ============================================================================

# ---- Q1 failed build: paths absent (§3), quarantine retained, sha-identical,
#         manual recovery restores the artifact -------------------------------
d=q1; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
ok=1
[ "$RC" = 0 ] || { ok=0; badl "Q1: baseline build failed (rc=$RC)"; }
SHA=$(sha256sum "$RUN/$d/prog.ssd" | cut -d' ' -f1)
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd); RC=$?
[ "$RC" -ne 0 ] || { ok=0; badl "Q1: failing build exited 0"; }
for f in prog.ssd prog.img prog.elf prog.map; do
    [ -e "$RUN/$d/$f" ] \
        && { ok=0; badl "Q1: $f stale-present after failure (§3:65)"; }
done
Q=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
if [ -z "$Q" ] || [ ! -d "$Q" ]; then
    ok=0; badl "Q1: quarantine directory missing after failure"
else
    NEW=$(sha256sum "$Q/prog.ssd" 2>/dev/null | cut -d' ' -f1)
    [ "$NEW" = "$SHA" ] || { ok=0; badl "Q1: quarantined prog.ssd content differs"; }
    # recovery: the documented route — move the file back
    mv "$Q/prog.ssd" "$RUN/$d/prog.ssd" \
        && [ "$(sha256sum "$RUN/$d/prog.ssd" | cut -d' ' -f1)" = "$SHA" ] \
        || { ok=0; badl "Q1: recovery route broken"; }
    rm -f "$RUN/$d/prog.ssd"
fi
[ "$ok" = 1 ] && pass "Q1: failed build — paths absent (§3), quarantine retained sha-identical, recovery works"

# ---- Q2 successful rebuild after a failure: CONSERVATIVE RETENTION ----------
# v1.0.18 CONTRACT CHANGE (F141/F142 precedent — documented in-suite,
# underlying safety guarantees preserved, acceptance NOT weakened): the
# v1.0.17 stem-wide prune is REMOVED (F-26: prefix matching deleted
# other targets' quarantines + user dirs matching the naming pattern).
# A successful same-target rebuild RETAINS the previous failure's
# quarantine (sha-verified below) — recovery stays recoverable; only
# THIS invocation's own quarantine is discarded, and this build
# quarantined NOTHING (the failed build had already moved every
# destination away). The preserved guarantees: §3:65 stale-ABSENCE
# (the failed build moved everything; the rebuild's artifacts are
# fresh) + the quarantine content is byte-identical.
d=q2; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
rm -f "$RUN/$d/bad.s"
QPRE=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QPRE/prog.ssd" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | wc -l)
POST=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] \
   && [ "$n" = 1 ] && [ "$POST" = "$QPRE" ] \
   && [ "$(sha256sum "$QPRE/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q2: successful rebuild — previous failure quarantine RETAINED sha-identical (conservative retention, v1.0.18 F-26 contract), artifacts present"
else
    badl "Q2: quarantine lifecycle on success broken (rc=$RC, quarantine dirs=$n)"
fi

# ---- Q3 overflow failure: quarantine retained (failure class) ---------------
d=q3; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/ok.c"
(cd "$RUN/$d" && bc -mtarget=model-b -mmode=7 ok.c -o ovf.bin)
printf 'volatile char big[30000];\nint main(void){big[0]=1;big[29999]=2;return big[0];}\n' > "$RUN/$d/ovf.c"
(cd "$RUN/$d" && bc -mtarget=model-b -mmode=7 ovf.c -o ovf.bin); RC=$?
Q=$(ls -d "$RUN/$d"/.beebcc-quarantine-ovf-* 2>/dev/null | head -1)
if [ "$RC" = 1 ] && [ ! -e "$RUN/$d/ovf.bin" ] && [ -n "$Q" ] && [ -d "$Q" ]; then
    pass "Q3: overflow failure — artifact absent (§3), quarantine retained"
else
    badl "Q3: overflow quarantine lifecycle broken (rc=$RC, qdir=${Q:-none})"
fi

# ---- Q5 USER-MODIFIED previous output: the quarantine retains the modified
#         bytes (lifecycle makes no content assumption — checkpoint: detection
#         of user-modified previous artifacts is NOT required for safe
#         quarantine; whatever was there is preserved recoverable) ----------
d=q5; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
printf 'USER-MODIFIED' > "$RUN/$d/prog.ssd"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd); RC=$?
Q=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
if [ "$RC" -ne 0 ] && [ ! -e "$RUN/$d/prog.ssd" ] && [ -n "$Q" ] \
   && grep -q 'USER-MODIFIED' "$Q/prog.ssd" 2>/dev/null; then
    pass "Q5: user-modified previous output quarantined with modified bytes"
else
    badl "Q5: user-modified quarantine broken (rc=$RC, qdir=${Q:-none})"
    rm -rf "$Q" 2>/dev/null
fi

# ---- Q4 preflight rejection creates NO quarantine (zero mutation) -----------
d=q4; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/app.img"
printf '.text\nX: .incbin"app.img"\n' > "$RUN/$d/data.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" -ne 0 ] && [ "$n" = 0 ] && grep -q SENTINEL "$RUN/$d/app.img"; then
    pass "Q4: preflight rejection — no quarantine created, asset intact"
else
    badl "Q4: rejection path mutated state (rc=$RC, quarantine dirs=$n)"
fi

# ============================================================================
# v1.0.18 — F-26 QUARANTINE OWNERSHIP + cleanup safety (audit of v1.0.17 @
# e6a9185). The v1.0.17 stem-wide prefix prune is REMOVED: success
# discards ONLY this invocation's recorded quarantine after content
# validation; everything else (other targets, other extensions, user
# dirs, legacy quarantines, injected files, symlinks, replacements) is
# NEVER matched by name and NEVER deleted. Q1 (failure retention), Q3
# (overflow retention), Q5 (user-modified bytes) and Q4 (rejection
# zero-mutation) hold UNCHANGED under the new policy; Q2 carries the
# documented contract change above.
# ============================================================================

# ---- Q10 game vs game-debug (F-26 shape A) ---------------------------------
d=q10; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game-debug.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game-debug.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-debug-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/game-debug.ssd" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game.ssd); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/game.ssd" ] && [ -n "$QA" ] \
   && [ -d "$QA" ] \
   && [ "$(sha256sum "$QA/game-debug.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ] \
   && [ "$n" = 1 ]; then
    pass "Q10: game.ssd build retains game-debug quarantine (F-26 shape A — prefix 'game' must NOT match 'game-debug')"
else
    badl "Q10: F-26 shape A broken (rc=$RC, qdirs=$n)"
fi

# ---- Q11 game vs game-release (same class as Q10) ----------------------------
d=q11; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game-release.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game-release.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-release-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/game-release.ssd" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game.ssd); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/game.ssd" ] && [ -n "$QA" ] \
   && [ -d "$QA" ] \
   && [ "$(sha256sum "$QA/game-release.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ] \
   && [ "$n" = 1 ]; then
    pass "Q11: game.ssd build retains game-release quarantine"
else
    badl "Q11: game vs game-release broken (rc=$RC, qdirs=$n)"
fi

# ---- Q12 game.o vs game.ssd (F-26 shape C — same stem, different ext) -------
d=q12; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/game.ssd" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o game.o); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/game.o" ] && [ -n "$QA" ] \
   && [ -d "$QA" ] \
   && [ "$(sha256sum "$QA/game.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ] \
   && [ "$n" = 1 ]; then
    pass "Q12: game.o build retains game.ssd quarantine (F-26 shape C — same stem, different extension)"
else
    badl "Q12: F-26 shape C broken (rc=$RC, qdirs=$n)"
fi

# ---- Q13 game.bin vs game.rom (same stem, different image format) -----------
d=q13; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game.bin)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game.bin)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/game.bin" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=master128 -O0 -mrom-workspace=0x4000:0x4000 main.c -o game.rom); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/game.rom" ] && [ -n "$QA" ] \
   && [ -d "$QA" ] \
   && [ "$(sha256sum "$QA/game.bin" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ] \
   && [ "$n" = 1 ]; then
    pass "Q13: game.rom build retains game.bin quarantine"
else
    badl "Q13: game.bin vs game.rom broken (rc=$RC, qdirs=$n)"
fi

# ---- Q14 unrelated user dir sharing the quarantine prefix (F-26 shape B) ----
d=q14; mkdir -p "$RUN/$d/.beebcc-quarantine-game-notes"
printf 'IMPORTANT\n' > "$RUN/$d/.beebcc-quarantine-game-notes/notes.txt"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
NSHA=$(sha256sum "$RUN/$d/.beebcc-quarantine-game-notes/notes.txt" | cut -d' ' -f1)
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o game.o); RC=$?
snapshot "$RUN/$d" "$RUN/$d.after"
OTHER=$(diff "$RUN/$d.before" "$RUN/$d.after" | grep '^>' | grep -cv 'game\.o')
if [ "$RC" = 0 ] && [ -s "$RUN/$d/game.o" ] \
   && [ "$(sha256sum "$RUN/$d/.beebcc-quarantine-game-notes/notes.txt" 2>/dev/null | cut -d' ' -f1)" = "$NSHA" ] \
   && [ "$OTHER" = 0 ]; then
    pass "Q14: successful build leaves the unrelated .beebcc-quarantine-game-notes user dir intact (F-26 shape B — snapshot diff: only game.o added)"
else
    badl "Q14: F-26 shape B broken (rc=$RC, user dir touched=$OTHER)"
fi

# ---- Q15 unrelated dir matching the EXPECTED mkdtemp naming convention ------
d=q15; mkdir -p "$RUN/$d/.beebcc-quarantine-prog-ab12cd34"
printf 'USER-ASSET' > "$RUN/$d/.beebcc-quarantine-prog-ab12cd34/important"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
QREAL=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null \
        | grep -v 'ab12cd34' | head -1)
QSHA=$(sha256sum "$QREAL/prog.ssd" 2>/dev/null | cut -d' ' -f1)
ISHA=$(sha256sum "$RUN/$d/.beebcc-quarantine-prog-ab12cd34/important" | cut -d' ' -f1)
rm -f "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] && [ "$n" = 2 ] \
   && [ "$(sha256sum "$RUN/$d/.beebcc-quarantine-prog-ab12cd34/important" 2>/dev/null | cut -d' ' -f1)" = "$ISHA" ] \
   && [ "$(sha256sum "$QREAL/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q15: plausible-naming-convention user dir + real quarantine BOTH retained (naming is never ownership)"
else
    badl "Q15: naming-convention collision broken (rc=$RC, qdirs=$n)"
fi

# ---- Q16 symlink matching a quarantine name — NEVER followed ----------------
d=q16; mkdir -p "$RUN/$d/victim"
printf 'TARGET-ASSET' > "$RUN/$d/victim/important"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
ln -s "$RUN/$d/victim" "$RUN/$d/.beebcc-quarantine-prog-zz99"
TSHA=$(sha256sum "$RUN/$d/victim/important" | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | grep -v zz99 | head -1)
QSHA=$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)
rm -f "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] \
   && [ -L "$RUN/$d/.beebcc-quarantine-prog-zz99" ] \
   && [ "$(readlink "$RUN/$d/.beebcc-quarantine-prog-zz99")" = "$RUN/$d/victim" ] \
   && [ "$(sha256sum "$RUN/$d/victim/important" 2>/dev/null | cut -d' ' -f1)" = "$TSHA" ] \
   && [ "$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q16: quarantine-named symlink never followed/deleted, victim + real quarantine intact"
else
    badl "Q16: symlink quarantine shape broken (rc=$RC)"
fi

# ---- Q17 user file injected INTO a quarantine dir — never deleted -----------
d=q17; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)
printf 'USER-INJECTED' > "$QA/important-note.txt"
ISHA=$(sha256sum "$QA/important-note.txt" | cut -d' ' -f1)
rm -f "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] && [ -d "$QA" ] \
   && [ "$(sha256sum "$QA/important-note.txt" 2>/dev/null | cut -d' ' -f1)" = "$ISHA" ] \
   && [ "$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q17: injected user file inside a retained quarantine survives (quarantines are user property)"
else
    badl "Q17: injected-file retention broken (rc=$RC)"
fi

# ---- Q18 missing/malformed/inconsistent ownership metadata -> PRESERVE ------
# White-box harness over the driver module (import-safe: main() is
# __main__-guarded): discard_quarantine validates the recorded identity
# and PRESERVES on any mismatch — it never deletes on a guess.
d=q18; mkdir -p "$RUN/$d"
python3 - "$DRIVER" "$RUN/$d" <<'PYEOF'
import importlib.util, os, sys
drv, d = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("beebcc_drv_q18", drv)
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
ok = True
def note(msg):
    global ok
    if msg: ok = False; print(msg, file=sys.stderr)
# (a) recorded path missing -> no-op, no crash
m.discard_quarantine((os.path.join(d, "gone-dir"), ["a"]))
if os.path.lexists(os.path.join(d, "gone-dir")): note("(a) gone-dir appeared")
# (b) unexpected extra entry -> preserved
q = os.path.join(d, "q-extra"); os.mkdir(q)
open(os.path.join(q, "a"), "w").write("A")
open(os.path.join(q, "USER"), "w").write("U")
m.discard_quarantine((q, ["a"]))
if not (os.path.isdir(q) and os.path.isfile(os.path.join(q, "USER"))
        and os.path.isfile(os.path.join(q, "a"))): note("(b) q-extra not preserved")
# (c) recorded entry missing -> preserved
q = os.path.join(d, "q-missing"); os.mkdir(q)
open(os.path.join(q, "a"), "w").write("A")
m.discard_quarantine((q, ["a", "b"]))
if not (os.path.isdir(q) and os.path.isfile(os.path.join(q, "a"))): note("(c) q-missing not preserved")
# (d) non-regular entry (symlink) -> preserved, target never touched
q = os.path.join(d, "q-link"); os.mkdir(q)
open(os.path.join(q, "a"), "w").write("A")
open(os.path.join(d, "victim"), "w").write("V")
os.symlink(os.path.join(d, "victim"), os.path.join(q, "b"))
m.discard_quarantine((q, ["a", "b"]))
if not (os.path.isdir(q) and os.path.islink(os.path.join(q, "b"))
        and os.path.isfile(os.path.join(d, "victim"))): note("(d) q-link/victim not preserved")
# (e) valid record -> removed (backward-compatible success path)
q = os.path.join(d, "q-ok"); os.mkdir(q)
open(os.path.join(q, "a"), "w").write("A"); open(os.path.join(q, "b"), "w").write("B")
m.discard_quarantine((q, ["a", "b"]))
if os.path.lexists(q): note("(e) q-ok not removed")
# (f) None record (nothing quarantined) -> no-op
m.discard_quarantine(None)
sys.exit(0 if ok else 1)
PYEOF
if [ $? = 0 ]; then
    pass "Q18: ownership validation — missing/extra/missing-entry/symlink-entry records PRESERVED, valid record removed (white-box)"
else
    badl "Q18: ownership validation harness failed"
fi

# ---- Q19 legacy v1.0.17 quarantine — never auto-deleted ---------------------
d=q19; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
mkdir -p "$RUN/$d/.beebcc-quarantine-prog-legacy1"
printf 'LEGACY-RECOVERY' > "$RUN/$d/.beebcc-quarantine-prog-legacy1/prog.ssd"
LSHA=$(sha256sum "$RUN/$d/.beebcc-quarantine-prog-legacy1/prog.ssd" | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | grep -v legacy1 | head -1)
QSHA=$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)
rm -f "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] && [ "$n" = 2 ] \
   && [ "$(sha256sum "$RUN/$d/.beebcc-quarantine-prog-legacy1/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$LSHA" ] \
   && [ "$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q19: legacy v1.0.17 quarantine + real quarantine BOTH retained (legacy dirs are user property until manual cleanup)"
else
    badl "Q19: legacy quarantine broken (rc=$RC, qdirs=$n)"
fi

# ---- Q20 repeated failures with recoverable artifacts — EACH retained -------
d=q20; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game.ssd)
QA1=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-* 2>/dev/null | head -1)
S1=$(sha256sum "$QA1/game.ssd" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game-debug.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game-debug.ssd)
QA2=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-debug-* 2>/dev/null | head -1)
S2=$(sha256sum "$QA2/game-debug.ssd" 2>/dev/null | cut -d' ' -f1)
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$n" = 2 ] \
   && [ "$(sha256sum "$QA1/game.ssd" 2>/dev/null | cut -d' ' -f1)" = "$S1" ] \
   && [ "$(sha256sum "$QA2/game-debug.ssd" 2>/dev/null | cut -d' ' -f1)" = "$S2" ]; then
    pass "Q20: repeated failures — every quarantine retained sha-identical (n=$n)"
else
    badl "Q20: repeated-failure retention broken (qdirs=$n)"
fi

# ---- Q21 successful unrelated build after failure — untouched ---------------
d=q21; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o game.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o game.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-game-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/game.ssd" 2>/dev/null | cut -d' ' -f1)
rm -f "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o other.o); RC=$?
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/other.o" ] && [ "$n" = 1 ] \
   && [ "$(sha256sum "$QA/game.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q21: successful unrelated-stem build — quarantine untouched"
else
    badl "Q21: unrelated-build retention broken (rc=$RC, qdirs=$n)"
fi

# ---- Q22 successful same-target rebuild under the conservative policy -------
# Stages: (1) successful rebuild of an existing target quarantines the old
# artifacts and discards ITS OWN quarantine (zero leftover — the
# backward-compatible success path); (2) a later failure retains; (3) the
# next success RETAINS the failure's quarantine (documented contract).
d=q22; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd)
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
n1=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
printf 'this is not valid assembler @@@\n' > "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
QSHA=$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)
rm -f "$RUN/$d/bad.s"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd); RC2=$?
n2=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ "$n1" = 0 ] && [ "$RC2" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] \
   && [ "$n2" = 1 ] \
   && [ "$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$QSHA" ]; then
    pass "Q22: same-target rebuild — own quarantine self-discarded (0 leftover), failure quarantine retained (1), artifacts fresh"
else
    badl "Q22: same-target rebuild policy broken (rc=$RC/$RC2, qdirs=$n1/$n2)"
fi

# ---- Q23 interrupted (fail-closed partial) quarantine move + recovery -------
# Deterministic interruption shape: the rename sequence fails mid-way
# (second destination's directory is read-only -> EACCES) — the driver
# dies fail-closed with the ALREADY-MOVED files recoverable in the
# quarantine (the same filesystem state class a SIGKILL mid-sequence
# leaves; the individual renames are atomic, the sequence is NOT
# transactional — ADR 0018/0019 deferral). Recovery = move the file
# back; the rebuild then succeeds.
if [ "$(id -u)" = 0 ]; then
    unav "Q23: running as root — permission bits do not constrain rename; unavailable"
else
    d=q23; mkdir -p "$RUN/$d/sub"
    printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
    (cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o prog.o)
    BSHA=$(sha256sum "$RUN/$d/prog.o" | cut -d' ' -f1)
    printf 'SENTINEL' > "$RUN/$d/sub/prog.d"
    chmod 555 "$RUN/$d/sub"
    (cd "$RUN/$d" && bc -mtarget=model-b -c -MD -MF sub/prog.d main.c -o prog.o); RC=$?
    chmod 755 "$RUN/$d/sub"
    QA=$(ls -d "$RUN/$d"/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
    ok=1
    [ "$RC" -ne 0 ] || { ok=0; badl "Q23: interrupted move SUCCEEDED (rc=$RC)"; }
    [ -e "$RUN/$d/prog.o" ] && { ok=0; badl "Q23: moved artifact stale-present (§3:65)"; }
    [ -n "$QA" ] && [ -d "$QA" ] || { ok=0; badl "Q23: quarantine missing after fail-closed move"; }
    if [ -n "$QA" ] && [ -d "$QA" ]; then
        [ "$(sha256sum "$QA/prog.o" 2>/dev/null | cut -d' ' -f1)" = "$BSHA" ] \
            || { ok=0; badl "Q23: moved artifact content differs"; }
    fi
    grep -q SENTINEL "$RUN/$d/sub/prog.d" 2>/dev/null \
        || { ok=0; badl "Q23: untouched destination damaged"; }
    # recovery route: move the file back, rebuild clean
    if [ -n "$QA" ] && [ -d "$QA" ]; then
        mv "$QA/prog.o" "$RUN/$d/prog.o" 2>/dev/null
        [ "$(sha256sum "$RUN/$d/prog.o" 2>/dev/null | cut -d' ' -f1)" = "$BSHA" ] \
            || { ok=0; badl "Q23: recovery route broken"; }
    fi
    rm -f "$RUN/$d/prog.o"
    (cd "$RUN/$d" && bc -mtarget=model-b -c main.c -o prog.o); RC2=$?
    [ "$RC2" = 0 ] && [ -s "$RUN/$d/prog.o" ] || { ok=0; badl "Q23: post-recovery rebuild failed (rc=$RC2)"; }
    [ "$ok" = 1 ] && pass "Q23: interrupted (fail-closed) quarantine move — partial set recoverable, untouched dest safe, recovery + rebuild OK"
fi

# ---- Q24 same output name in different directories — independent state ------
d=q24; mkdir -p "$RUN/$d/a" "$RUN/$d/b"
for t in a b; do
    printf 'int main(void){return 0;}\n' > "$RUN/$d/$t/main.c"
    printf 'this is not valid assembler @@@\n' > "$RUN/$d/$t/bad.s"
    (cd "$RUN/$d/$t" && bc -mtarget=model-b main.c -o prog.ssd)
    (cd "$RUN/$d/$t" && bc -mtarget=model-b main.c bad.s -o prog.ssd)
    rm -f "$RUN/$d/$t/bad.s"
done
QA=$(ls -d "$RUN/$d"/a/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
QB=$(ls -d "$RUN/$d"/b/.beebcc-quarantine-prog-* 2>/dev/null | head -1)
SA=$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)
SB=$(sha256sum "$QB/prog.ssd" 2>/dev/null | cut -d' ' -f1)
(cd "$RUN/$d/a" && bc -mtarget=model-b main.c -o prog.ssd); RC=$?
na=$(ls -d "$RUN/$d"/a/.beebcc-quarantine-* 2>/dev/null | wc -l)
nb=$(ls -d "$RUN/$d"/b/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$RC" = 0 ] && [ -s "$RUN/$d/a/prog.ssd" ] && [ "$na" = 1 ] && [ "$nb" = 1 ] \
   && [ "$(sha256sum "$QA/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$SA" ] \
   && [ "$(sha256sum "$QB/prog.ssd" 2>/dev/null | cut -d' ' -f1)" = "$SB" ]; then
    pass "Q24: same output name in different directories — quarantine state independent (a untouched by b and vice versa)"
else
    badl "Q24: cross-directory independence broken (rc=$RC, na=$na nb=$nb)"
fi

# ---- Q25 concurrent builds under the outdir lock -----------------------------
# Two simultaneous builds of the same -o target: the outdir flock
# serialises them (unchanged guarantee); both succeed; the second
# build's own quarantine is discarded; zero leftover.
d=q25; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd > "$RUN/$d/log1" 2>&1; echo $? > "$RUN/$d/rc1") &
(cd "$RUN/$d" && bc -mtarget=model-b main.c -o prog.ssd > "$RUN/$d/log2" 2>&1; echo $? > "$RUN/$d/rc2") &
wait
R1=$(cat "$RUN/$d/rc1" 2>/dev/null); R2=$(cat "$RUN/$d/rc2" 2>/dev/null)
n=$(ls -d "$RUN/$d"/.beebcc-quarantine-* 2>/dev/null | wc -l)
if [ "$R1" = 0 ] && [ "$R2" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] && [ "$n" = 0 ]; then
    pass "Q25: concurrent same-target builds — flock-serialised, both rc=0, zero quarantine leftover"
else
    badl "Q25: concurrent builds broken (rc1=$R1 rc2=$R2 qdirs=$n)"
fi

# ---- Q26 quarantine dir REPLACED between creation and cleanup ---------------
# White-box harness: the recorded path no longer resolves to the
# recorded directory (replaced by a symlink / a regular file / a
# different directory) -> validation FAILS CLOSED: the replacement is
# never followed, never deleted. (The replacement window exists only
# for an external actor — the driver holds the outdir lock; the test
# exercises the validation itself, the only guard at cleanup time.)
d=q26; mkdir -p "$RUN/$d"
python3 - "$DRIVER" "$RUN/$d" <<'PYEOF'
import importlib.util, os, sys
drv, d = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("beebcc_drv_q26", drv)
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
ok = True
def note(msg):
    global ok
    if msg: ok = False; print(msg, file=sys.stderr)
def mkrec(name, entries):
    q = os.path.join(d, name)
    os.mkdir(q)
    for e in entries:
        open(os.path.join(q, e), "w").write(e.upper())
    return q
# (a) replaced by a symlink to a victim dir -> never followed/deleted
victim = os.path.join(d, "victim"); os.mkdir(victim)
open(os.path.join(victim, "important"), "w").write("V")
qp = mkrec("q-repl-link", ["a"])
os.unlink(os.path.join(qp, "a")); os.rmdir(qp)
os.symlink(victim, qp)
m.discard_quarantine((qp, ["a"]))
if not (os.path.islink(qp) and os.path.isdir(victim)
        and os.path.isfile(os.path.join(victim, "important"))):
    note("(a) symlink replacement was followed/deleted")
# (b) replaced by a regular file -> never deleted
qp = mkrec("q-repl-file", ["a"])
os.unlink(os.path.join(qp, "a")); os.rmdir(qp)
open(qp, "w").write("REPLACEMENT")
m.discard_quarantine((qp, ["a"]))
if not (os.path.isfile(qp)
        and open(qp).read() == "REPLACEMENT"): note("(b) file replacement deleted")
# (c) replaced by a DIFFERENT directory -> contents mismatch -> preserved
qp = mkrec("q-repl-dir", ["a"])
os.unlink(os.path.join(qp, "a")); os.rmdir(qp)
os.mkdir(qp); open(os.path.join(qp, "z"), "w").write("Z")
m.discard_quarantine((qp, ["a"]))
if not (os.path.isdir(qp) and os.path.isfile(os.path.join(qp, "z"))):
    note("(c) different-dir replacement deleted")
# (d) the recorded path is a DIRECTORY containing a subdirectory (never
#     recursed): validation sees a non-regular entry -> preserved
qp = mkrec("q-repl-sub", ["a"])
os.mkdir(os.path.join(qp, "sub"))
m.discard_quarantine((qp, ["a"]))
if not (os.path.isdir(qp) and os.path.isdir(os.path.join(qp, "sub"))):
    note("(d) subdirectory-bearing quarantine was removed/recursed")
sys.exit(0 if ok else 1)
PYEOF
if [ $? = 0 ]; then
    pass "Q26: quarantine replaced between creation and cleanup — symlink/file/dir replacements never followed, never deleted (white-box)"
else
    badl "Q26: replacement-validation harness failed"
fi

# ============================================================================
# v1.0.17 — F-25 family: ESCAPED-QUOTE name capture (.incbin/.include).
# `.incbin "a\"b.img"` — ORACLE (pinned clang, 2026-12-24, first-hand):
# `\"` IS an escape, the string CONTINUES past it, and the assembler
# opens the file named `a"b.img` (the 'Could not find incbin file'
# diagnostic names the parsed file). The v1.0.16/17 quoted capture
# `[^"]*` STOPPED at the escaped quote (extracted `a\`): the real asset
# went unprotected as an input, and a primary collision (-c -o
# 'a"b.img', single input) OVERWROTE it with rc=0 — silent data loss
# (QA-delta-reproduced, identical on 8116e91/498799c/63955a9; strace:
# the cleaner moves the asset, clang creates the output FIRST, the
# incbin read opens the fresh EMPTY output as the "asset", quarantine
# superseded on success). Fix: escape-aware capture + the MEASURED
# escape table decoded to the real name (_decode_incbin_string). Base
# negctl N-F25 @ 8116e91 below; RE-F25 proves the fix.
# ============================================================================

# ---- F250 F-25 exact QA repro: escaped-quote asset, PRIMARY collision ------
d=f250; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/a\"b.img"
printf 'X: .incbin "a\\"b.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'a"b.img'); RC=$?
check_reject "$d" "input" || true
# Twin (non-conflicting): the same escaped form builds; the ORACLE-verified
# name `a"b.img` is genuinely consumed (SENTINEL lands in the artifact) and
# the asset survives.
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'lit/c.img'); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/lit/c.img" \
   && grep -q SENTINEL "$RUN/$d/a\"b.img"; then
    pass "F250b: escaped-quote twin SUCCEEDS, oracle-verified name consumed"
else
    badl "F250b: legitimate escaped-quote workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F250d F-25 DERIVED-NAME collision: -o 'a"b.ssd' derives a"b.img -------
d=f250d; mkdir -p "$RUN/$d"
printf 'int main(void){return 0;}\n' > "$RUN/$d/main.c"
printf 'SENTINEL' > "$RUN/$d/a\"b.img"
printf '.text\nX: .incbin "a\\"b.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o 'a"b.ssd'); RC=$?
check_reject "$d" "input" || true
# Twin: non-conflicting link build succeeds, asset intact.
(cd "$RUN/$d" && bc -mtarget=model-b main.c data.s -o prog.ssd); RC=$?
if [ "$RC" = 0 ] && [ -s "$RUN/$d/prog.ssd" ] \
   && grep -q SENTINEL "$RUN/$d/a\"b.img"; then
    pass "F250db: derived-name escaped-quote twin SUCCEEDS"
else
    badl "F250db: legitimate derived-name workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F252 `\\`-in-string: the escape decodes to ONE backslash (MEASURED) ----
# ORACLE: `.incbin "a\\b.img"` opens `a\b.img` (single backslash — `\\` is
# the escape pair). The asset is the single-backslash file; the collision
# target is that real name.
d=f252; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/a\\b.img"
printf 'X: .incbin "a\\\\b.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'a\b.img'); RC=$?
check_reject "$d" "input" || true
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'lit2/b.img'); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/lit2/b.img" \
   && grep -q SENTINEL "$RUN/$d/a\\b.img"; then
    pass "F252b: backslash-escape twin SUCCEEDS, oracle-verified name consumed"
else
    badl "F252b: legitimate backslash-escape workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F253 .include variant: escaped quote, same decode (MEASURED) -----------
# ORACLE: `.include "a\"b.inc"` opens `a"b.inc` (the include parser shares
# the string escapes). Content is VALID assembler for the twin.
d=f253; mkdir -p "$RUN/$d"
printf '.ascii "SENTINEL"\n' > "$RUN/$d/a\"b.inc"
printf '.include "a\\"b.inc"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'a"b.inc'); RC=$?
check_reject "$d" "input" || true
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'lit3/x.o'); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/lit3/x.o" \
   && grep -q SENTINEL "$RUN/$d/a\"b.inc"; then
    pass "F253b: escaped-quote .include twin SUCCEEDS, oracle-verified name consumed"
else
    badl "F253b: legitimate escaped-quote .include workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ---- F254 octal-escape decode: `\077` -> `?` (MEASURED) ---------------------
# ORACLE: `\ddd` (1-3 octal digits) decodes to chr(value); `\077` = 63 =
# `?` — the assembler opens `a?b.img`. The scan must protect the DECODED
# name (a different decode branch: octal, not the \" pair).
d=f254; mkdir -p "$RUN/$d"
printf 'SENTINEL' > "$RUN/$d/a?b.img"
printf 'X: .incbin "a\\077b.img"\n' > "$RUN/$d/data.s"
snapshot "$RUN/$d" "$RUN/$d.before"
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'a?b.img'); RC=$?
check_reject "$d" "input" || true
(cd "$RUN/$d" && bc -mtarget=model-b -c data.s -o 'lit4/x.img'); RC=$?
if [ "$RC" = 0 ] && grep -q SENTINEL "$RUN/$d/lit4/x.img" \
   && grep -q SENTINEL "$RUN/$d/a?b.img"; then
    pass "F254b: octal-escape twin SUCCEEDS, oracle-verified name consumed"
else
    badl "F254b: legitimate octal-escape workflow broken (rc=$RC)"
    sed 's/^/   /' "$BCLOG" >> "$SUM"
fi

# ============================================================================
# Negative controls: the PRE-FIX impl (v1.0.12 @ $FS_REF) must SHOW the
# v1.0.13 defects (F-14A deletion / F-14B clobber / F-15 deletion); the
# fixed impl must reject/preserve on the same fixtures.
# ============================================================================
if [ "$NEGCTL" = 1 ]; then
    note
    note "== NEGATIVE CONTROLS: pre-fix ($FS_REF) implementation =="
    NEG="$RUN/negctl"
    rm -rf "$NEG"; mkdir -p "$NEG/driver"
    if ! git -C "$ROOT" show "$FS_REF:driver/beebcc.py" \
            > "$NEG/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $FS_REF:driver/beebcc.py failed"
    else
        # Isolated root: the old driver's ROOT-relative reads (manifest,
        # tools, clang) resolve through symlinks to the REAL repo dirs —
        # the repo tree itself is never written (WP1/alias-preflight
        # precedent).
        ln -s "$ROOT/tools" "$NEG/tools"
        ln -s "$ROOT/targets" "$NEG/targets"
        ln -s "$ROOT/lib" "$NEG/lib"
        ln -s "$ROOT/build" "$NEG/build"
        oldbc() {
            python3 "$NEG/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg-last.txt" 2>&1
        }
        # ------------------------------------------------------------------
        # v1.0.14 negative controls (reference = v1.0.13 @ f2f8c86):
        # the pre-fix impl MUST show F-16 / F-17. (The v1.0.13-era
        # N-F70/N-F71/N-F100 are retired: their defects F-14A/F-14B/F-15
        # are FIXED in this reference — v1.0.13 re-key precedent — and
        # RE-F70/RE-F71/RE-F100 below keep the scenarios as fixed-impl
        # regression coverage.)
        # ------------------------------------------------------------------
        # N-F16: F-16 — old impl DELETES the resolved forced include after
        # a failed discovery run (empty closure, rc ignored).
        n="$NEG/fix-f130"; mkdir -p "$n/inc"
        printf '#define V 1\n' > "$n/inc/app.map"
        printf 'int main(void){return V;}\n#include "missing.h"\n' > "$n/main.c"
        (cd "$n" && oldbc -Iinc -include app.map main.c -o inc/app.bin); RC=$?
        if [ ! -e "$n/inc/app.map" ]; then
            pass "N-F16: pre-fix impl DELETED the resolved inc/app.map after failed discovery — F-16 reproduced"
        else
            badl "N-F16: pre-fix impl preserved inc/app.map (rc=$RC) — defect NOT reproduced"
        fi
        # N-F133: F-16 partial-enumeration shape — old impl uses the
        # partial dep list (p.o's line only; q.map never enumerated) and
        # DELETES q.map.
        n="$NEG/fix-f133"; mkdir -p "$n"
        printf '#define P 1\n' > "$n/p.map"
        printf '#define Q 2\n' > "$n/q.map"
        printf '#include "p.map"\nint f(void){return P;}\n' > "$n/p.c"
        printf '#include "q.map"\n#include "gone.h"\nint g(void){return Q;}\n' > "$n/q.c"
        (cd "$n" && oldbc p.c q.c -o q.bin); RC=$?
        if [ ! -e "$n/q.map" ]; then
            pass "N-F133: pre-fix impl DELETED q.map on PARTIAL enumeration — F-16 partial shape reproduced"
        else
            badl "N-F133: pre-fix impl preserved q.map (rc=$RC) — defect NOT reproduced"
        fi
        # N-F17a: F-17 '$' — old impl decodes 'a$$b.map' wrong (blanket
        # backslash strip passes $$ through), deletes the real a$b.map.
        n="$NEG/fix-f140"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/a\$b.map"
        printf '#include "a$b.map"\nint main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && oldbc main.c -o 'a$b.bin'); RC=$?
        if [ ! -e "$n/a\$b.map" ]; then
            pass "N-F17a: pre-fix impl DELETED the \$-named header — F-17 reproduced"
        else
            badl "N-F17a: pre-fix impl preserved a\$b.map (rc=$RC) — defect NOT reproduced"
        fi
        # N-F17b: F-17 '\' — old impl's decoded/normalised path != real
        # name, deletes a\b.map.
        n="$NEG/fix-f141"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/a\\b.map"
        printf '#include "a\\b.map"\nint main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && oldbc main.c -o 'a\b.bin'); RC=$?
        if [ ! -e "$n/a\\b.map" ]; then
            pass "N-F17b: pre-fix impl DELETED the backslash-named header — F-17 reproduced"
        else
            badl "N-F17b: pre-fix impl preserved a\\b.map (rc=$RC) — defect NOT reproduced"
        fi
        # RE-F16/RE-F133/RE-F17a/RE-F17b: the FIXED impl on the same
        # fixtures — reject, preserve EVERY original file.
        n="$NEG/re-f130"; mkdir -p "$n/inc"
        printf '#define V 1\n' > "$n/inc/app.map"
        printf 'int main(void){return V;}\n#include "missing.h"\n' > "$n/main.c"
        (cd "$n" && bc -Iinc -include app.map main.c -o inc/app.bin); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/inc/app.map" ]; then
            pass "RE-F16: fixed impl refuses, inc/app.map intact"
        else
            badl "RE-F16: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f133"; mkdir -p "$n"
        printf '#define P 1\n' > "$n/p.map"
        printf '#define Q 2\n' > "$n/q.map"
        printf '#include "p.map"\nint f(void){return P;}\n' > "$n/p.c"
        printf '#include "q.map"\n#include "gone.h"\nint g(void){return Q;}\n' > "$n/q.c"
        (cd "$n" && bc p.c q.c -o q.bin); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/q.map" ] && [ -e "$n/p.map" ]; then
            pass "RE-F133: fixed impl refuses, q.map + p.map intact"
        else
            badl "RE-F133: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f140"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/a\$b.map"
        printf '#include "a$b.map"\nint main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && bc main.c -o 'a$b.bin'); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/a\$b.map" ]; then
            pass "RE-F17a: fixed impl refuses, a\$b.map intact"
        else
            badl "RE-F17a: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f141"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/a\\b.map"
        printf '#include "a\\b.map"\nint main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && bc main.c -o 'a\b.bin'); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/a\\b.map" ]; then
            pass "RE-F17b: fixed impl refuses, a\\b.map intact"
        else
            badl "RE-F17b: fixed impl misbehaved (rc=$RC)"
        fi
        # RE-F70/RE-F71/RE-F100: the FIXED impl on the same fixtures.
        n="$NEG/re-f70"; mkdir -p "$n/src" "$n/obj"
        printf 'int x;\n' > "$n/src/a.c"; echo KEEP > "$n/src/a.d"
        (cd "$n" && bc -c -MMD src/a.c -o obj/b.o); RC=$?
        if [ "$RC" -eq 0 ] && [ "$(cat "$n/src/a.d" 2>/dev/null)" = KEEP ] \
           && [ -s "$n/obj/b.d" ]; then
            pass "RE-F70: fixed impl preserves src/a.d, writes obj/b.d"
        else
            badl "RE-F70: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f71"; mkdir -p "$n/src" "$n/obj"
        printf 'int x;\n' > "$n/src/a.c"
        ln -s ../src/a.c "$n/obj/b.d"
        (cd "$n" && bc -c -MMD src/a.c -o obj/b.o); RC=$?
        if [ "$RC" -ne 0 ] && grep -q 'int x' "$n/src/a.c" 2>/dev/null; then
            pass "RE-F71: fixed impl refuses, src/a.c intact"
        else
            badl "RE-F71: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f100"; mkdir -p "$n/inc"
        printf '#define V 1\n' > "$n/inc/app.map"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        (cd "$n" && bc -Iinc -include app.map main.c -o inc/app.bin); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/inc/app.map" ]; then
            pass "RE-F100: fixed impl refuses, inc/app.map intact"
        else
            badl "RE-F100: fixed impl misbehaved (rc=$RC)"
        fi
        # ------------------------------------------------------------------
        # v1.0.12-era RE-* cases kept as regression coverage of the fixed
        # impl (F-11/F-12/F-13 fixtures). The legacy N-F01/N-F02/N-F20/
        # N-F40/N-F06c DEFECT-REPRO cases are retired with this version:
        # their defects do not exist in the v1.0.13 reference (fixed by
        # v1.0.12), so they cannot demonstrate anything against it.
        # ------------------------------------------------------------------
        n="$NEG/re-f06c"; mkdir -p "$n"
        printf 'int d;\n' > "$n/dep.c"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        ln -s dep.c "$n/main.d"
        (cd "$n" && bc -c -MD main.c -o main.o); RC=$?
        if [ "$RC" -ne 0 ] && grep -q 'int d' "$n/dep.c" 2>/dev/null; then
            pass "RE-F06c: fixed impl refuses, dep.c intact"
        else
            badl "RE-F06c: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f01"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/dep.c"
        (cd "$n" && bc -c -MMD -MFdep.c dep.c -o dep.o); RC=$?
        if [ "$RC" -ne 0 ] && grep -q 'int main' "$n/dep.c" 2>/dev/null; then
            pass "RE-F01: fixed impl rejects, dep.c intact"
        else
            badl "RE-F01: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f02"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        (cd "$n" && bc -MMD -MF main.d -c main.c -o main.o); RC=$?
        if [ "$RC" -eq 0 ] && grep -q '^main\.o: main\.c' "$n/main.d" 2>/dev/null; then
            pass "RE-F02: fixed impl builds, main.d correct"
        else
            badl "RE-F02: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f20"; mkdir -p "$n"
        printf '#define V 1\n' > "$n/app.map"
        printf 'int main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && bc -include app.map main.c -o app.bin); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/app.map" ]; then
            pass "RE-F20: fixed impl rejects, app.map intact"
        else
            badl "RE-F20: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG/re-f40"; mkdir -p "$n/actual/sub"
        ln -s actual/sub "$n/alias"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL\n' > "$n/app.ssd"
        printf 'REQUESTED\n' > "$n/actual/app.ssd"
        (cd "$n" && bc main.c -o alias/../app.ssd); RC=$?
        if [ "$RC" -eq 0 ] && head -1 "$n/app.ssd" 2>/dev/null | grep -q SENTINEL \
           && head -c 6 "$n/actual/app.ssd" 2>/dev/null | grep -q BEEBCC; then
            pass "RE-F40: fixed impl writes the OS-resolved destination, ROOT sentinel intact"
        else
            badl "RE-F40: fixed impl misbehaved (rc=$RC)"
        fi
    fi
    # ----------------------------------------------------------------------
    # v1.0.15 negative controls (reference = v1.0.14 @ 5891af8 — the
    # version this audit validated): the pre-fix impl MUST show F-19
    # (legitimate operations die rc=2 "produced no dependencies") and F-20
    # (lossy-token collision DELETES the real file); the fixed impl
    # restores the workflows / refuses the ambiguous builds. Isolated root
    # (symlinked tools/targets/lib/build; the repo tree is never written —
    # the f2f8c86 NEG block precedent).
    # ----------------------------------------------------------------------
    REF15=5891af8
    NEG15="$RUN/negctl15"
    rm -rf "$NEG15"; mkdir -p "$NEG15/driver"
    if ! git -C "$ROOT" show "$REF15:driver/beebcc.py" \
            > "$NEG15/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $REF15:driver/beebcc.py failed"
    else
        ln -s "$ROOT/tools" "$NEG15/tools"
        ln -s "$ROOT/targets" "$NEG15/targets"
        ln -s "$ROOT/lib" "$NEG15/lib"
        ln -s "$ROOT/build" "$NEG15/build"
        old15() {
            python3 "$NEG15/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg15-last.txt" 2>&1
        }
        # N-F19a: the README object-only link dies rc=2 on the pre-fix impl.
        n="$NEG15/f19a"; mkdir -p "$n"
        printf 'int helper(void);\nint main(void){return helper();}\n' > "$n/main.c"
        printf 'int helper(void){return 42;}\n' > "$n/util.c"
        (cd "$n" && old15 -mtarget=model-b -c main.c -o main.o); :
        (cd "$n" && old15 -mtarget=model-b -c util.c -o util.o); :
        (cd "$n" && old15 -mtarget=model-b -O2 main.o util.o -o prog.bin); RC=$?
        if [ "$RC" -eq 2 ] && grep -q "produced no dependencies" \
                "$RUN/.neg15-last.txt"; then
            pass "N-F19a: pre-fix impl REJECTED the README object-only link — F-19a reproduced"
        else
            badl "N-F19a: pre-fix impl linked objects (rc=$RC) — defect NOT reproduced"
        fi
        # N-F19b: plain .s assembly dies rc=2 on the pre-fix impl.
        n="$NEG15/f19b"; mkdir -p "$n"
        printf '        .equ x,1\n        lda #x\n        rts\n' > "$n/t.s"
        (cd "$n" && old15 -mtarget=model-b -c t.s -o t.o); RC=$?
        if [ "$RC" -eq 2 ] && grep -q "produced no dependencies" \
                "$RUN/.neg15-last.txt"; then
            pass "N-F19b: pre-fix impl REJECTED plain .s assembly — F-19b reproduced"
        else
            badl "N-F19b: pre-fix impl assembled .s (rc=$RC) — defect NOT reproduced"
        fi
        # N-F20a: the lossy backslash collision DELETES the real include.
        n="$NEG15/f20a"; mkdir -p "$n/a"
        printf '#include "a\\b.map"\nint main(void){return dep();}\n' > "$n/main.c"
        printf 'int dep(void){return 7;}\n' > "$n/a/b.map"
        printf 'int dep(void){return 7;}\n' > "$n/a\\b.map"
        (cd "$n" && old15 -mtarget=model-b -O2 main.c -o 'a\b.bin'); RC=$?
        if [ ! -e "$n/a\\b.map" ]; then
            pass "N-F20a: pre-fix impl DELETED the backslash-named include — F-20a reproduced"
        else
            badl "N-F20a: pre-fix impl preserved a\\b.map (rc=$RC) — defect NOT reproduced"
        fi
        # N-F20b: the lossy TAB collision DELETES the tab-named include.
        n="$NEG15/f20b"; mkdir -p "$n"
        printf '#include "x\ty.map"\nint main(void){return dep();}\n' > "$n/main.c"
        printf 'int dep(void){return 8;}\n' > "$n/$(printf 'x\ty.map')"
        printf 'f1\n' > "$n/x"
        printf 'f2\n' > "$n/y.map"
        (cd "$n" && old15 -mtarget=model-b -O2 main.c -o "$(printf 'x\ty.bin')"); RC=$?
        if [ ! -e "$n/$(printf 'x\ty.map')" ]; then
            pass "N-F20b: pre-fix impl DELETED the TAB-named include — F-20b reproduced"
        else
            badl "N-F20b: pre-fix impl preserved the tab-named include (rc=$RC) — defect NOT reproduced"
        fi
        # RE-F19a/RE-F19b: the FIXED impl restores the legitimate workflows.
        n="$NEG15/re-f19a"; mkdir -p "$n"
        printf 'int helper(void);\nint main(void){return helper();}\n' > "$n/main.c"
        printf 'int helper(void){return 42;}\n' > "$n/util.c"
        (cd "$n" && bc -mtarget=model-b -c main.c -o main.o); :
        (cd "$n" && bc -mtarget=model-b -c util.c -o util.o); :
        (cd "$n" && bc -mtarget=model-b -O2 main.o util.o -o prog.bin); RC=$?
        if [ "$RC" -eq 0 ] && [ -s "$n/prog.bin" ]; then
            pass "RE-F19a: fixed impl links objects (README workflow restored)"
        else
            badl "RE-F19a: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG15/re-f19b"; mkdir -p "$n"
        printf '        .equ x,1\n        lda #x\n        rts\n' > "$n/t.s"
        (cd "$n" && bc -mtarget=model-b -c t.s -o t.o); RC=$?
        if [ "$RC" -eq 0 ] && [ -s "$n/t.o" ]; then
            pass "RE-F19b: fixed impl assembles plain .s"
        else
            badl "RE-F19b: fixed impl misbehaved (rc=$RC)"
        fi
        # RE-F20a/RE-F20b: the FIXED impl refuses the ambiguous builds,
        # every original file intact.
        n="$NEG15/re-f20a"; mkdir -p "$n/a"
        printf '#include "a\\b.map"\nint main(void){return dep();}\n' > "$n/main.c"
        printf 'int dep(void){return 7;}\n' > "$n/a/b.map"
        printf 'int dep(void){return 7;}\n' > "$n/a\\b.map"
        (cd "$n" && bc -mtarget=model-b -O2 main.c -o 'a\b.bin'); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/a\\b.map" ]; then
            pass "RE-F20a: fixed impl refuses (ambiguous), a\\b.map intact"
        else
            badl "RE-F20a: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG15/re-f20b"; mkdir -p "$n"
        printf '#include "x\ty.map"\nint main(void){return dep();}\n' > "$n/main.c"
        printf 'int dep(void){return 8;}\n' > "$n/$(printf 'x\ty.map')"
        printf 'f1\n' > "$n/x"
        printf 'f2\n' > "$n/y.map"
        (cd "$n" && bc -mtarget=model-b -O2 main.c -o "$(printf 'x\ty.bin')"); RC=$?
        if [ "$RC" -ne 0 ] && [ -e "$n/$(printf 'x\ty.map')" ]; then
            pass "RE-F20b: fixed impl refuses (ambiguous), tab-named include intact"
        else
            badl "RE-F20b: fixed impl misbehaved (rc=$RC)"
        fi
    fi
    # ----------------------------------------------------------------------
    # v1.0.16 negative controls (reference = v1.0.15 @ 3de01b7 — the
    # version this audit validated): the pre-fix impl MUST show F-21
    # (labelled + nested assembly assets DELETED when the asset collides
    # with a derived output name) and F-22 (multi-backslash ambiguity
    # escaping the k>=3 single-position rule -> DELETION); the fixed impl
    # refuses preserving every file. Isolated root (symlinked
    # tools/targets/lib/build; the repo tree is never written — the
    # 5891af8 NEG block precedent).
    # ----------------------------------------------------------------------
    REF16=3de01b7
    NEG16="$RUN/negctl16"
    rm -rf "$NEG16"; mkdir -p "$NEG16/driver"
    if ! git -C "$ROOT" show "$REF16:driver/beebcc.py" \
            > "$NEG16/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $REF16:driver/beebcc.py failed"
    else
        ln -s "$ROOT/tools" "$NEG16/tools"
        ln -s "$ROOT/targets" "$NEG16/targets"
        ln -s "$ROOT/lib" "$NEG16/lib"
        ln -s "$ROOT/build" "$NEG16/build"
        old16() {
            python3 "$NEG16/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg16-last.txt" 2>&1
        }
        # N-F21a: labelled .incbin, collision shape (-o app.ssd derives
        # app.img) — the pre-fix scan misses the LABELLED directive, the
        # cleaner DELETES the asset, the build then fails rc=1.
        n="$NEG16/f21a"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.text\ngraphics_data: .incbin "app.img"\n' > "$n/data.s"
        (cd "$n" && old16 -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F21a: pre-fix impl DELETED the labelled-.incbin asset — F-21a reproduced (rc=$RC)"
        else
            badl "N-F21a: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F21b: NESTED .include -> .incbin, same collision — the
        # pre-fix scan never recurses; the asset is DELETED.
        n="$NEG16/f21b"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.include "inner.inc"\n' > "$n/data.s"
        printf '.incbin "app.img"\n' > "$n/inner.inc"
        (cd "$n" && old16 -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F21b: pre-fix impl DELETED the nested-.incbin asset — F-21b reproduced (rc=$RC)"
        else
            badl "N-F21b: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F22: k=3 multi-backslash — the pre-fix k>=3 single-position
        # rule misses the real two-backslash file; the cleaner DELETES it.
        n="$NEG16/f22"; mkdir -p "$n/inc/a/b"
        printf '#define V 1\n' > "$n/inc/a\\b\\c.map"
        printf '#define W 2\n' > "$n/inc/a/b/c.map"
        printf '#include "a\\b\\c.map"\nint main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && old16 -mtarget=model-b -Iinc main.c -o 'inc/a\b\c.bin'); RC=$?
        if [ ! -e "$n/inc/a\\b\\c.map" ]; then
            pass "N-F22: pre-fix impl DELETED the multi-backslash include — F-22 reproduced (rc=$RC)"
        else
            badl "N-F22: pre-fix impl preserved inc/a\\b\\c.map (rc=$RC) — defect NOT reproduced"
        fi
        # RE-F21a/RE-F21b/RE-F22: the FIXED impl refuses the same
        # fixtures, every original file intact.
        n="$NEG16/re-f21a"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.text\ngraphics_data: .incbin "app.img"\n' > "$n/data.s"
        (cd "$n" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ "$RC" -ne 0 ] && grep -q SENTINEL "$n/app.img" 2>/dev/null; then
            pass "RE-F21a: fixed impl refuses, labelled-.incbin asset intact"
        else
            badl "RE-F21a: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG16/re-f21b"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.include "inner.inc"\n' > "$n/data.s"
        printf '.incbin "app.img"\n' > "$n/inner.inc"
        (cd "$n" && bc -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ "$RC" -ne 0 ] && grep -q SENTINEL "$n/app.img" 2>/dev/null; then
            pass "RE-F21b: fixed impl refuses, nested asset intact"
        else
            badl "RE-F21b: fixed impl misbehaved (rc=$RC)"
        fi
        n="$NEG16/re-f22"; mkdir -p "$n/inc/a/b"
        printf '#define V 1\n' > "$n/inc/a\\b\\c.map"
        printf '#define W 2\n' > "$n/inc/a/b/c.map"
        printf '#include "a\\b\\c.map"\nint main(void){return V;}\n' > "$n/main.c"
        (cd "$n" && bc -mtarget=model-b -Iinc main.c -o 'inc/a\b\c.bin'); RC=$?
        if [ "$RC" -ne 0 ] && grep -q 'define V' "$n/inc/a\\b\\c.map" 2>/dev/null \
           && grep -q 'define W' "$n/inc/a/b/c.map" 2>/dev/null; then
            pass "RE-F22: fixed impl refuses (AMBIGUOUS), both files intact"
        else
            badl "RE-F22: fixed impl misbehaved (rc=$RC)"
        fi
    fi
    # ----------------------------------------------------------------------
    # v1.0.17 negative controls (reference = v1.0.16 @ 8116e91 — the
    # version this audit validated): the pre-fix impl MUST show F-23
    # (no-whitespace separator forms bypass the scan -> asset DELETED),
    # F-23-QA-1 (multi-line comment separators — the span is invisible
    # line-by-line -> asset DELETED; QA-reproduced) and F-24
    # (CPP-expanded-text directives invisible to the raw-text scan ->
    # asset DELETED); the fixed impl refuses preserving every file.
    # Isolated root (symlinked tools/targets/lib/build; the repo tree is
    # never written — REF16 precedent).
    # ----------------------------------------------------------------------
    REF17=8116e91
    NEG17="$RUN/negctl17"
    rm -rf "$NEG17"; mkdir -p "$NEG17/driver"
    if ! git -C "$ROOT" show "$REF17:driver/beebcc.py" \
            > "$NEG17/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $REF17:driver/beebcc.py failed"
    else
        ln -s "$ROOT/tools" "$NEG17/tools"
        ln -s "$ROOT/targets" "$NEG17/targets"
        ln -s "$ROOT/lib" "$NEG17/lib"
        ln -s "$ROOT/build" "$NEG17/build"
        old17() {
            python3 "$NEG17/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg17-last.txt" 2>&1
        }
        # N-F23: no-whitespace .incbin, collision shape (-o app.ssd
        # derives app.img) — the pre-fix scan requires whitespace between
        # directive and argument, the form bypasses protection, the
        # cleaner DELETES the asset, the build then fails rc=1.
        n="$NEG17/f23"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.text\nX: .incbin"app.img"\n' > "$n/data.s"
        (cd "$n" && old17 -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F23: pre-fix impl DELETED the no-whitespace-.incbin asset — F-23 reproduced (rc=$RC)"
        else
            badl "N-F23: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F23I: no-whitespace .include variant (same deletion class).
        n="$NEG17/f23i"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.include"app.img"\n' > "$n/data.s"
        (cd "$n" && old17 -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F23I: pre-fix impl DELETED the no-whitespace-.include asset — F-23 reproduced (rc=$RC)"
        else
            badl "N-F23I: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F23M: MULTI-LINE comment separator (F-23-QA-1). The base
        # (8116e91, v1.0.16) required `\s+` and has no comment handling
        # at all; the separator span is invisible line-by-line — the
        # form bypasses protection and the unlink-era cleaner DELETES
        # the asset (QA-reproduced; oracle: the form is ACCEPTED and
        # the asset genuinely read — RE-f23m below refuses).
        n="$NEG17/f23m"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf 'X: .incbin /* multi\nline */ "app.img"\n' > "$n/data.s"
        (cd "$n" && old17 -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F23M: pre-fix impl DELETED the multi-line-comment .incbin asset — F-23-QA-1 reproduced (rc=$RC)"
        else
            badl "N-F23M: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F23MI: .include variant (same deletion class).
        n="$NEG17/f23mi"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '.include /* multi\nline */ "app.img"\n' > "$n/data.s"
        (cd "$n" && old17 -mtarget=model-b main.c data.s -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F23MI: pre-fix impl DELETED the multi-line-comment .include asset — F-23-QA-1 reproduced (rc=$RC)"
        else
            badl "N-F23MI: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F24A: CPP macro-generated FILENAME — the pre-fix raw scan sees
        # the pre-expansion text (`ASSET`, not "app.img"); the asset is
        # DELETED.
        n="$NEG17/f24a"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '#define ASSET "app.img"\n.text\nX: .incbin ASSET\n' > "$n/data.S"
        (cd "$n" && old17 -mtarget=model-b main.c data.S -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F24A: pre-fix impl DELETED the CPP-macro-filename asset — F-24A reproduced (rc=$RC)"
        else
            badl "N-F24A: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # N-F24B: CPP macro-generated DIRECTIVE (`#define LOAD .incbin`).
        n="$NEG17/f24b"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'SENTINEL' > "$n/app.img"
        printf '#define LOAD .incbin\n.text\nLOAD "app.img"\n' > "$n/data.S"
        (cd "$n" && old17 -mtarget=model-b main.c data.S -o app.ssd); RC=$?
        if [ ! -e "$n/app.img" ]; then
            pass "N-F24B: pre-fix impl DELETED the CPP-macro-directive asset — F-24B reproduced (rc=$RC)"
        else
            badl "N-F24B: pre-fix impl preserved app.img (rc=$RC) — defect NOT reproduced"
        fi
        # RE-F23/RE-F23M/RE-F23MI/RE-F24A/RE-F24B: the FIXED impl refuses
        # the same fixtures, every original file intact.
        for fx in f23 f23m f23mi f24a f24b; do
            n="$NEG17/re-$fx"; mkdir -p "$n"
            printf 'int main(void){return 0;}\n' > "$n/main.c"
            printf 'SENTINEL' > "$n/app.img"
            case "$fx" in
                f23)   printf '.text\nX: .incbin"app.img"\n' > "$n/data.s" ;;
                f23m)  printf '.text\nX: .incbin /* multi\nline */ "app.img"\n' > "$n/data.s" ;;
                f23mi) printf '.text\n.include /* multi\nline */ "app.img"\n' > "$n/data.s" ;;
                f24a)  printf '#define ASSET "app.img"\n.text\nX: .incbin ASSET\n' > "$n/data.S" ;;
                f24b)  printf '#define LOAD .incbin\n.text\nLOAD "app.img"\n' > "$n/data.S" ;;
            esac
            (cd "$n" && bc -mtarget=model-b main.c data.* -o app.ssd); RC=$?
            if [ "$RC" -ne 0 ] && grep -q SENTINEL "$n/app.img" 2>/dev/null; then
                pass "RE-$fx: fixed impl refuses, asset intact"
            else
                badl "RE-$fx: fixed impl misbehaved (rc=$RC)"
            fi
        done
        # N-F25: escaped-quote asset (F-25 — QA delta, PRE-EXISTING:
        # identical on 8116e91/498799c/63955a9). The pre-fix scan's
        # `[^"]*` capture STOPS at the escaped quote (extracts `a\`),
        # the real asset `a"b.img` goes unprotected; the unlink-era
        # cleaner removes it, clang creates the output FIRST and the
        # incbin read opens the fresh EMPTY output — rc=0 SILENT
        # OVERWRITE (strace-confirmed; QA-reproduced). RE-f25 below:
        # the fixed impl refuses, asset intact.
        n="$NEG17/f25"; mkdir -p "$n"
        printf 'SENTINEL' > "$n/a\"b.img"
        printf 'X: .incbin "a\\"b.img"\n' > "$n/data.s"
        (cd "$n" && old17 -mtarget=model-b -c data.s -o 'a"b.img'); RC=$?
        if [ "$RC" = 0 ] && [ -e "$n/a\"b.img" ] \
           && ! grep -q SENTINEL "$n/a\"b.img" 2>/dev/null; then
            pass "N-F25: pre-fix impl SILENTLY OVERWROTE the escaped-quote asset (rc=0) — F-25 reproduced"
        else
            badl "N-F25: pre-fix impl preserved the asset (rc=$RC) — defect NOT reproduced"
        fi
        # RE-F25: the FIXED impl refuses the same fixture, asset intact.
        n="$NEG17/re-f25"; mkdir -p "$n"
        printf 'SENTINEL' > "$n/a\"b.img"
        printf 'X: .incbin "a\\"b.img"\n' > "$n/data.s"
        (cd "$n" && bc -mtarget=model-b -c data.s -o 'a"b.img'); RC=$?
        if [ "$RC" -ne 0 ] && grep -q SENTINEL "$n/a\"b.img" 2>/dev/null; then
            pass "RE-F25: fixed impl refuses, escaped-quote asset intact"
        else
            badl "RE-F25: fixed impl misbehaved (rc=$RC)"
        fi
    fi
    # ----------------------------------------------------------------------
    # v1.0.18 negative controls (reference = v1.0.17 @ e6a9185 — the
    # version this audit validated): the pre-fix discard_quarantine pruned
    # by STEM FILENAME PREFIX — the pre-fix impl MUST show F-26 (a
    # successful build DELETES other targets' quarantines, user dirs
    # matching the naming pattern, and same-stem-different-extension
    # recoveries); the fixed impl retains everything. Isolated root
    # (symlinked tools/targets/lib/build; the repo tree is never written —
    # REF16/REF17 precedent).
    # ----------------------------------------------------------------------
    REF18=e6a9185
    NEG18="$RUN/negctl18"
    rm -rf "$NEG18"; mkdir -p "$NEG18/driver"
    if ! git -C "$ROOT" show "$REF18:driver/beebcc.py" \
            > "$NEG18/driver/beebcc.py" 2>/dev/null; then
        unav "negative control: git show $REF18:driver/beebcc.py failed"
    else
        ln -s "$ROOT/tools" "$NEG18/tools"
        ln -s "$ROOT/targets" "$NEG18/targets"
        ln -s "$ROOT/lib" "$NEG18/lib"
        ln -s "$ROOT/build" "$NEG18/build"
        old18() {
            python3 "$NEG18/driver/beebcc.py" "$@" < /dev/null \
                > "$RUN/.neg18-last.txt" 2>&1
        }
        # N-Q10 (F-26 shape A): failed game-debug.ssd build leaves a
        # quarantine; a successful game.ssd build's stem prefix
        # '.beebcc-quarantine-game-' MATCHES '.beebcc-quarantine-game-
        # debug-*' -> the recovery is DELETED by the pre-fix impl.
        n="$NEG18/q10"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'this is not valid assembler @@@\n' > "$n/bad.s"
        (cd "$n" && old18 -mtarget=model-b main.c -o game-debug.ssd)
        (cd "$n" && old18 -mtarget=model-b main.c bad.s -o game-debug.ssd)
        QA=$(ls -d "$n"/.beebcc-quarantine-game-debug-* 2>/dev/null | head -1)
        (cd "$n" && old18 -mtarget=model-b main.c -o game.ssd)
        if [ -n "$QA" ] && [ ! -e "$QA" ]; then
            pass "N-Q10: pre-fix impl DELETED the game-debug recovery — F-26 shape A reproduced"
        else
            badl "N-Q10: pre-fix impl retained the game-debug recovery — defect NOT reproduced"
        fi
        # RE-Q10: the FIXED impl retains it (same fixture shape).
        n="$RUN/re-q10"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'this is not valid assembler @@@\n' > "$n/bad.s"
        (cd "$n" && bc -mtarget=model-b main.c -o game-debug.ssd)
        (cd "$n" && bc -mtarget=model-b main.c bad.s -o game-debug.ssd)
        QA=$(ls -d "$n"/.beebcc-quarantine-game-debug-* 2>/dev/null | head -1)
        (cd "$n" && bc -mtarget=model-b main.c -o game.ssd)
        if [ -n "$QA" ] && [ -d "$QA" ] && [ -f "$QA/game-debug.ssd" ]; then
            pass "RE-Q10: fixed impl retains the game-debug recovery (F-26 shape A closed)"
        else
            badl "RE-Q10: fixed impl lost the game-debug recovery (rc-check)"
        fi
        # N-Q12 (F-26 shape C): failed game.ssd build quarantine; a
        # successful game.o build (SAME stem, different extension) ->
        # the recovery is DELETED by the pre-fix impl.
        n="$NEG18/q12"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'this is not valid assembler @@@\n' > "$n/bad.s"
        (cd "$n" && old18 -mtarget=model-b main.c -o game.ssd)
        (cd "$n" && old18 -mtarget=model-b main.c bad.s -o game.ssd)
        QA=$(ls -d "$n"/.beebcc-quarantine-game-* 2>/dev/null | head -1)
        (cd "$n" && old18 -mtarget=model-b -c main.c -o game.o)
        if [ -n "$QA" ] && [ ! -e "$QA" ]; then
            pass "N-Q12: pre-fix impl DELETED the game.ssd recovery on a game.o build — F-26 shape C reproduced"
        else
            badl "N-Q12: pre-fix impl retained the game.ssd recovery — defect NOT reproduced"
        fi
        # RE-Q12: the FIXED impl retains it.
        n="$RUN/re-q12"; mkdir -p "$n"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        printf 'this is not valid assembler @@@\n' > "$n/bad.s"
        (cd "$n" && bc -mtarget=model-b main.c -o game.ssd)
        (cd "$n" && bc -mtarget=model-b main.c bad.s -o game.ssd)
        QA=$(ls -d "$n"/.beebcc-quarantine-game-* 2>/dev/null | head -1)
        (cd "$n" && bc -mtarget=model-b -c main.c -o game.o)
        if [ -n "$QA" ] && [ -d "$QA" ] && [ -f "$QA/game.ssd" ]; then
            pass "RE-Q12: fixed impl retains the game.ssd recovery on a game.o build (F-26 shape C closed)"
        else
            badl "RE-Q12: fixed impl lost the game.ssd recovery"
        fi
        # N-Q14 (F-26 shape B): an UNRELATED USER DIR that merely looks
        # like a quarantine (.beebcc-quarantine-game-notes) is
        # recursively DELETED by a successful build's prefix prune.
        n="$NEG18/q14"; mkdir -p "$n/.beebcc-quarantine-game-notes"
        printf 'IMPORTANT\n' > "$n/.beebcc-quarantine-game-notes/notes.txt"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        (cd "$n" && old18 -mtarget=model-b -c main.c -o game.o)
        if [ ! -e "$n/.beebcc-quarantine-game-notes/notes.txt" ]; then
            pass "N-Q14: pre-fix impl DELETED the unrelated user dir — F-26 shape B reproduced"
        else
            badl "N-Q14: pre-fix impl retained the user dir — defect NOT reproduced"
        fi
        # RE-Q14: the FIXED impl retains it.
        n="$RUN/re-q14"; mkdir -p "$n/.beebcc-quarantine-game-notes"
        printf 'IMPORTANT\n' > "$n/.beebcc-quarantine-game-notes/notes.txt"
        printf 'int main(void){return 0;}\n' > "$n/main.c"
        (cd "$n" && bc -mtarget=model-b -c main.c -o game.o)
        if [ -f "$n/.beebcc-quarantine-game-notes/notes.txt" ] \
           && grep -q IMPORTANT "$n/.beebcc-quarantine-game-notes/notes.txt" \
           && [ -s "$n/game.o" ]; then
            pass "RE-Q14: fixed impl retains the unrelated user dir (F-26 shape B closed)"
        else
            badl "RE-Q14: fixed impl lost the user dir"
        fi
    fi
fi

note
if [ "$fail" -ne 0 ]; then
    note "RUNNER VERDICT: FAIL ($fail)"
    exit 1
elif [ "$unavail" -ne 0 ]; then
    note "RUNNER VERDICT: PARTIAL ($unavail unavailable)"
    exit 3
else
    note "RUNNER VERDICT: PASS"
    exit 0
fi