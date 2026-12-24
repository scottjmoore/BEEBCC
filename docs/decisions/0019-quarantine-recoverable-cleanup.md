# 0019 — Quarantine-based recoverable stale-output cleanup

Status: **ACCEPTED — implemented 2026-12-24 (v1.0.17 WP3, branch
fix/v1.0.17-asm-preprocessing)**. Supersedes the cleanup mechanism of
ADR 0018 (unlink-based stale removal); 0018's lifecycle architecture
(plan → preflight → stage → verify → publish) stands. Provenance:
v1.0.17 audit reopening of ADR 0018 — F-23/F-24 are new evidence for
the 0018 recurring class (missed input dependency → permanent deletion
during stale-output cleanup); the reopening mandate was explicit
("do not simply repeat the previous deferral without evaluating the
new evidence").

## The fundamental objective (audit text)

A missed input dependency must NOT automatically result in permanent
data loss during stale-output cleanup.

The v1.0.16 mechanism unlinked previous outputs BEFORE building (§3:65:
a failed build must never present stale output as current). That is
correct for the stale-present hazard, but it converts ANY discovery
miss (F-21/F-22/F-23/F-24 class — the protected-input set missing a
file the build would read) into PERMANENT, unrecoverable destruction of
a file that may be user data. F-23/F-24 (v1.0.17, director-reproduced)
demonstrated four new instances of the class. Discovery completeness
can be improved forever (F-23/F-24 fix the MEASURED grammar and the
CPP-expanded text), but the class is open-ended: the durable guarantee
is that a miss is SURVIVABLE, not merely rarer.

## The ten checkpoints re-evaluated (v1.0.17 audit mandate)

1. **Private staging for link/compile-only/dep outputs** — unchanged by
   this decision (link builds stage; compile-only writes clang-direct,
   0018 checkpoint 1). Staging does not address the deletion class:
   removal happens BEFORE staging exists.
2. **Deferring destructive cleanup until success** — REJECTED: §3:65
   requires a failed build to leave previous outputs ABSENT, never
   stale-present. Deferring cleanup to success leaves stale artifacts
   at their paths after a failure — a direct §3 violation.
3. **Ownership manifests (path/identity/content)** — REJECTED as the
   primary fix: the F-23/F-24 deleted files are not previous outputs of
   this target — they are user assets colliding with derived output
   names that discovery MISSED. An ownership record cannot protect a
   file the plan never knew about; the audit itself warns "do not
   assume an ownership manifest alone provides complete protection".
   Cost (persistent state, invalidation, audit tooling) with no benefit
   against the measured class.
4. **Detection of user-modified previous artifacts** — REJECTED as
   primary fix: content hashing costs more than the operation it
   protects, and still does not cover the missed-dependency file (same
   reasoning as 3 — the file is not in the plan).
5. **Protection of previously-generated artifacts reused as inputs** —
   this is exactly what the scan/discovery layer does; F-23 (separator
   grammar) and F-24 (CPP-expanded text) complete it against the
   MEASURED pin behaviour. Kept as the primary defence; quarantine is
   the safety net for what remains open-ended.
6. **Unknown-ownership existing files** — preflight already refuses
   directories/symlinks/non-regular/FIFO and input aliases with zero
   mutation. A regular file at a derived output path that is NOT a
   previous output (a user file) is deleted by design today — with
   quarantine it is moved aside and recoverable instead.
7. **Transactional publication / rollback / interruption recovery** —
   unchanged from 0018 (journal deferred; the publish window is small
   and flock-serialised). Quarantine does not claim to solve publish
   interruption; it solves CLEANUP loss (below).
8. **PLAN §3 stale-output preservation** — PRESERVED exactly: the
   destination paths are ABSENT during and after a failed build (the
   files are moved, never left in place), and a successful build's
   final state is byte-identical to the unlink era (quarantine deleted
   on success).
9. **Concurrent builds + outdir locking** — the outdir flock already
   serialises builds sharing an output directory; the quarantine
   directory is created INSIDE the locked outdir via mkdtemp (unique
   name, same filesystem — rename is atomic per file, no cross-device
   copy for the normal case). Uniqueness comes from mkdtemp, not from
   pid bookkeeping.
10. **Backward compatibility with build scripts/Makefiles** — success
    path: identical final filesystem state (quarantine removed before
    exit; zero leftover directories measured). Failure path: artifacts
    absent (as before) PLUS a hidden quarantine directory containing
    them — new, documented, recoverable. Scripts that assert "no extra
    files after a failed build" need the documented exception (the
    pubif P16 leg carries it in-suite).

## Decision: QUARANTINE-BASED RECOVERABLE CLEANUP (implemented)

`remove_previous` (driver/beebcc.py) now:

- preflights the complete destination list (unchanged — rejections
  happen with NOTHING touched);
- collects the existing targets; if none, does nothing (no directory
  created);
- creates a private quarantine directory INSIDE the (locked) outdir —
  `mkdtemp(prefix=".beebcc-quarantine-<stem>-", dir=outdir)`;
- RENAMES each existing target into it (basename-collision guard: two
  destinations sharing a basename get numbered names — quarantine never
  loses a file); a rename failure (e.g. cross-filesystem `-MF`
  destination, EXDEV) dies fail-closed BEFORE the build — files already
  moved stay recoverable, the rest stay untouched;
- prints the quarantined list + the quarantine directory path.

Lifecycle:

- **build success** → `discard_quarantine`: the quarantine AND any older
  quarantine directories for the SAME stem are deleted (superseded —
  this build's artifacts are authoritative). Accumulation bound: at
  most one stale quarantine per target survives between successes.
- **build failure / overflow / interruption after the move sequence** →
  quarantine RETAINED; the failure path prints the recovery route
  (move/copy the files back, delete the directory). Recovery is a plain
  user-level file operation — no tooling required.

MEASURED (2026-12-24, pinned environment):

- rename-vs-unlink cost: +0.10 ms at the 7-file artifact set of a
  typical disc build (+0.64 ms at 100 files) — both are metadata
  operations; mkdtemp dominates. Negligible against the compile+link
  pass.
- §3 semantics: destination paths verified ABSENT after a failed build
  (functional test: syntax-error rebuild — all seven outputs absent,
  quarantine intact, manual recovery restores the disc).
- interruption behaviour: SIGKILL mid-sequence leaves a PARTIAL
  quarantine + partial stale-present state — the same interruption
  class as the unlink era (no journal; deferred), except that whatever
  was already moved is now recoverable instead of destroyed.
- concurrency: outdir flock serialisation unchanged; mkdtemp names are
  unique per invocation; two builds in one outdir never share a
  quarantine.
- backward compatibility: success-path final tree byte-identical to the
  unlink era (measured: rebuild cycle leaves zero quarantine
  directories); failure-path stdout gains the quarantine lines
  (additive, documented).

## Alternatives compared (complexity / performance / compatibility / prevention)

| Option | Complexity | Perf | Compat | Actual data-loss prevention (this class) |
|---|---|---|---|---|
| unlink (v1.0.16) | minimal | baseline | baseline | NONE — miss = permanent loss |
| defer cleanup to success | low | baseline | BREAKS §3:65 | none (stale-present hazard) |
| ownership manifest | high | low cost | new persistent state | NONE against missed-dependency files (not in plan) |
| user-modification detection (hash) | med-high | per-file hashing | new | partial (only previous outputs) |
| transactional publish journal | high | journal I/O | new | publish window only — not the cleanup class |
| **quarantine (chosen)** | **low (rename loop)** | **+0.1 ms/build** | success identical; failure adds hidden dir | **YES — every quarantined file recoverable; bounded accumulation** |

The audit's leading candidate was challenged on one point and CONFIRMED
overall: quarantine does not make discovery complete (it cannot — the
class is open-ended); its value is converting the CONSEQUENCE of a miss
from permanent loss to recoverable. It is therefore implemented as the
safety net UNDER the completed F-23/F-24 discovery fixes, not as a
replacement for them.

## Migration strategy

No user action required. Build scripts that enumerate output-directory
contents after a FAILED build must tolerate the hidden
`.beebcc-quarantine-*` directory (success path never shows it). Scripts
that parse the "removed previous outputs" stdout line must move to the
new "quarantined previous outputs" wording (additive lines; the
diagnostic fragments asserted by the suite are unchanged elsewhere).
The v1.0.16 unlink behaviour is fully superseded; no compatibility
shim is warranted (the final state is identical on the success path).

## Acceptance criteria (all measured, 2026-12-24)

1. Failed build: every destination path ABSENT (§3), quarantine
   directory present with the moved files byte-identical (sha-verified),
   recovery route printed.
2. Successful build after failures: quarantine(s) for the stem deleted;
   final tree byte-identical to the unlink-era result.
3. Preflight rejections: zero filesystem mutation (quarantine never
   created) — full-tree snapshots unchanged.
4. Collision cases (F-21..F-24 families): refused with the asset
   INTACT (discovery layer) — quarantine not exercised.
5. Cost: quarantine overhead ≤ 1 ms per build at realistic artifact
   counts (measured +0.10 ms).
6. Regression suites: fs-safety + pubif + alias + reloc-audit green
   with the quarantine wording exception carried in-suite (pubif P16).

## Residual risks (recorded, not claimed closed)

- **Interruption mid-sequence**: SIGKILL between renames leaves a
  partial quarantine + partial stale-present state — same class as the
  unlink era, no journal (deferred item of 0018 stands).
- **Disk accumulation**: repeated failed builds accumulate one quarantine
  per failure until the next success for the same stem deletes them;
  a retry-loop-on-failure workload accumulates unboundedly between
  successes. Documented manual route: delete `.beebcc-quarantine-*`.
- **Cross-filesystem `-MF` destinations (EXDEV)**: the quarantine rename
  fails closed BEFORE the build (files already moved remain recoverable
  in the quarantine; the rest untouched). Not silently copied.
- **Recovery is manual**: the driver never moves quarantined files back
  automatically (an automatic restore could re-introduce stale-present
  state — §3).
- **Basename-numbered quarantine entries**: two destinations sharing a
  basename are quarantined under numbered names — recovery must know
  the mapping (the printed list is order-stable).
- TOCTOU micro-window between revalidation and each publish move
  (0018, unchanged); multi-file publish not atomic (0018 deferred item,
  unchanged).

Not a claim of complete filesystem safety: the guarantees are exactly
the measured model + the fail-closed protocol + recoverable cleanup,
nothing broader.