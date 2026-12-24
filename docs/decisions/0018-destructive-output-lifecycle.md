# 0018 — Destructive-output lifecycle: architecture review + proportionate hardening

Status: **ACCEPTED — implemented 2026-12-23; D-1 remediated 2026-12-24;
landed with v1.0.16** (branch fix/v1.0.16-asm-deps, base 3de01b7,
v1.0.15). **Superseded in part by 0019 (v1.0.17)**: the cleanup
mechanism is now quarantine-based recoverable cleanup (0019); the
lifecycle architecture (plan → preflight → removal → staging →
publication) and the deferrals recorded here stand. Larger items
recorded here as a SEPARATE WORK PACKAGE (below) — deliberately NOT
implemented speculatively (task constraint: no large speculative redesign
without evidence). Provenance: v1.0.16 task — independent validation of
v1.0.15; WP3 recurring-class review ("driver removes files before
compilation based on incomplete read-prediction": F-21/F-22 are this
class; D-1 is the same class on the macro-substitution path).

## The lifecycle (as built, v1.0.12..v1.0.15)

One planning stage (`plan_filesystem`) enumerates every filesystem
contact BEFORE any destructive operation; `preflight_outputs` validates
the COMPLETE destination list against every protected input;
`remove_previous` deletes the previous outputs for this `-o` target
(stale-output discipline, PLAN §3:65); the build runs in a unique
private `mkdtemp` staging directory; artifacts are promoted only on
success; staging is cleaned on every failure path.

Review against the seven WP3 checkpoints:

1. **Private staging for EVERY generated artifact** — link builds: YES
   (all finals built in stage; `.inf` sidecars + memory report are the
   only direct-to-destination writers). Compile-only (`-S`/`-c`): NO
   staging — clang writes `-o` + dep destinations directly (accepted:
   clang is the sole writer, destinations are preflighted, no
   multi-artifact sequence to protect).
2. **Destructive publication deferred until compilation succeeds** —
   PARTIAL by design: stale-output REMOVAL happens BEFORE the build
   (§3:65: a failed build must never leave a previous success looking
   current); PUBLICATION (the moves) happens only after success. The
   two are deliberately separated — see the failed-build answer below.
3. **Explicit generated-artifact ownership (manifest/transaction
   record)** — NO. The artifact set is derived from the `-o` extension
   table in `plan_filesystem` (deterministic, complete); there is no
   persistent ownership record across invocations. Deferred (below).
4. **Destination-identity validation immediately before publication** —
   was NO (validate-at-preflight only); **v1.0.16: YES** — every final
   destination + the report destination is revalidated (lexists)
   immediately before publication; a destination that reappeared during
   the build is refused (nothing published, staging cleaned). This
   closes the deletion→publication window (the only window in which an
   external actor can plant a path between stale-removal and promotion).
5. **Previously generated outputs vs unrelated existing user files** —
   handled by the preflight classification (regular files only;
   symlink/directory/FIFO refused; input aliases refused by path AND
   device+inode). Unrelated user files are never in the plan, never
   touched. v1.0.16 preserves all of it (the F-21/F-22 fixes widen the
   PROTECTED-input set — the plan's read side — not the write side).
6. **Recovery from compilation failure / interruption / partial
   publication** — failure: staging cleaned, previous outputs already
   absent (§3:65 by design); interruption mid-publish: NO journal — a
   kill between moves leaves a partial artifact set. Deferred (below).
7. **PLAN §3 stale-output requirements** — preserved: "Never leave a
   stale output looking like a successful build" (removal-before-build)
   + the artifact-set rules (§3:65) unchanged.

## The recurring class and the F-21/F-22 lesson

Both v1.0.16 defects are the SAME class: destructive removal
authorised by an INCOMPLETE read-prediction (the protected set missed
what the build actually reads). The durable correction is not more
removal — it is making the read side complete (F-21: recursive,
label-aware, search-model-superset asm scan; F-22: exact DFS ambiguity
enumeration) and failing closed whenever identity cannot be
established. The pre-publication revalidation (checkpoint 4) is the
write-side analogue: never publish over content that was not verified
at publication time.

## Failed builds: artifact presentation (explicit answer)

A failed build NEVER presents previous artifacts as current results:
the previous outputs for the `-o` target were removed BEFORE compiling
(§3:65 discipline), so a failure leaves them ABSENT, not stale. The
one deliberate exception: a LINK OVERFLOW promotes ONLY
memory-report.json carrying status OVERFLOW (the diagnostic IS the
result; rc=1) — no bootable artifact. v1.0.16 keeps this exactly, with
the report destination revalidated before promotion like every other
destination.

## Deferred to a separate work package (evidence required first)

- **Transaction record / ownership manifest**: a persistent per-output
  record (created at stale-removal, consumed at publication) enabling
  crash recovery and ownership audits. Cost/benefit unproven: the
  current plan is deterministic and complete for the supported
  artifact sets; no observed defect motivates it yet.
- **Journal + rollback for multi-file publication**: rename-based
  journal entries would make partial publication recoverable. The
  window is small (moves + two small sidecar writes) and outdir
  builds are flock-serialised; an interruption mid-sequence is the
  only failure shape. Needs a measured threat model before adding
  filesystem-journal machinery to the driver.
- **Compile-only staging**: would unify checkpoint 1 across modes;
  changes the clang invocation shape (write-to-stage + move) — a
  public-interface change (timing, echo, error paths) that deserves
  its own validation wave, not a silent side-effect of a safety fix.

## Residual risks (recorded, not claimed closed)

- TOCTOU between revalidation and each move/write (microsecond window,
  external actor) — accepted model, unchanged.
- The asm scan's candidate set covers the MEASURED search model (CWD +
  -I; absolute paths); a search path outside it cannot be protected —
  none is known to exist.
- Macro/string-generated assembler directives: the earlier "escape
  class is empty" claim was FALSE (QA D-1, director reproduced; the
  cited oracle evidence was the INVALID unquoted-argument form).
  MEASURED against the pin (2026-12-24): H1 a QUOTED `"\f"` escape in a
  .macro body IS substituted at instantiation (`.incbin "\f"` +
  `M "one.bin"` reads one.bin, rc=0; a missing argument reads
  missing.bin, rc=1); H2 substitution is CHARACTER-LEVEL and
  concatenates (`"p\f"` + `M "one.bin"` yields 'pone.bin',
  `"\f\f"` yields 'one.binone.bin'); H3 parameters embedded in string
  tokens WITHOUT the escape form are NOT substituted (`"f.bin"` stays
  'f.bin', rc=1) and unquoted bare `\f` is rejected ('expected
  string'). The deletion repro existed pre-fix (macro `.incbin "\f"`
  called with the derived output name deleted the runtime asset).
  Post-fix policy (b, fail closed): a macro-body .include/.incbin
  directive carrying a backslash requires EVERY call site in the
  scanned closure to pass a LITERAL QUOTED string for each referenced
  parameter, resolving to an existing candidate-set file; supported
  shape is exactly `"\param"` — embedded/adjacent escapes, unknown
  parameters and bare call arguments are refused as a documented
  restriction, not guessed. Macro definitions are tracked across nested
  .include files; resolved call-site literals are protected and
  re-scanned. Zero call sites is safe (the macro is never
  instantiated). The scan remains the guard, not the compiler.
- Ambiguity detection is conservative-superset (protects/dies on
  candidates that may not be the real reads) — the safe direction, at
  the cost of refusing some builds that could theoretically proceed.
- MEASURED: the pinned assembler HANGS on .include cycles (infinite
  recursion, rc=124 under timeout). v1.0.16 D-1 remediation closes the
  driver-guardable part: the scan graph is already walked, so the scan
  now distinguishes true cycles (a file reached while on the recursion
  stack) from diamond revisits and REFUSES a cycle before the build —
  including the pure non-colliding cycle that previously reached clang
  and hung. The compiler-side hang itself is unchanged (clang is the
  hung party for sources the driver never scans); the driver no longer
  launches the build on a cycle it has detected.

Not a claim of complete filesystem safety: the guarantees are exactly
the measured model + the fail-closed protocol, nothing broader.