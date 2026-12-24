# 0019 — Quarantine-based recoverable stale-output cleanup


Status: **ACCEPTED — implemented 2026-12-24 (v1.0.17 WP3, branch
fix/v1.0.17-asm-preprocessing); cleanup mechanism corrected 2026-12-24
(v1.0.18 WP1, branch fix/v1.0.18-quarantine-ownership)**. Supersedes the
cleanup mechanism of ADR 0018 (unlink-based stale removal); 0018's
lifecycle architecture (plan → preflight → stage → verify → publish)
stands. Provenance: v1.0.17 audit reopening of ADR 0018 — F-23/F-24 are
new evidence for the 0018 recurring class (missed input dependency →
permanent deletion during stale-output cleanup); the reopening mandate
was explicit ("do not simply repeat the previous deferral without
evaluating the new evidence").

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

F-26 extends the objective one level out: the cleanup
mechanism must not destroy data OTHER than the stale outputs it moved.
A successful build's quarantine handling deleted unrelated directories
(other targets' recoveries, user files matching the naming pattern,
same-stem-different-extension recoveries) — three reproduced shapes.
Ownership of a deletion decision must be EVIDENCE (this run's recorded
identity), never a name/prefix/convention guess.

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
   RE-SCOPED, still not the primary fix: a PER-INVOCATION
   recorded identity (the mkdtemp path + entry names THIS run created,
   in memory only — no persistent state) is exactly what F-26 requires
   for the CLEANUP decision. It establishes ownership of the deletion,
   nothing more: it does not protect files the plan never knew about
   (checkpoint 3's original point stands), so it supplements — never
   replaces — the discovery layer.
4. **Detection of user-modified previous artifacts** — REJECTED as
   primary fix: content hashing costs more than the operation it
   protects, and still does not cover the missed-dependency file (same
   reasoning as 3 — the file is not in the plan).
5. **Protection of previously-generated artifacts reused as inputs** —
   this is exactly what the scan/discovery layer does; F-23 (separator
   grammar) + F-24 (CPP-expanded text) complete it against the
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
   final state is byte-identical to the unlink era **for this run's
   own artifacts** (its quarantine is deleted on success; PREVIOUS
   invocations' quarantines are retained — the success
   path no longer prunes anything else; see Cleanup policy).
9. **Concurrent builds + outdir locking** — the outdir flock already
   serialises builds sharing an output directory; the quarantine
   directory is created INSIDE the locked outdir via mkdtemp (unique
   name, same filesystem — rename is atomic per file, no cross-device
   copy for the normal case). Uniqueness comes from mkdtemp, not from
   pid bookkeeping.
10. **Backward compatibility with build scripts/Makefiles** — success
    path: identical final filesystem state for the target's own
    artifacts (the invocation's quarantine removed before exit).
    Plus a deliberate difference from v1.0.17: a failed
    build's quarantine is NEVER auto-deleted by a later success
    (conservative retention — recovery stays recoverable); scripts
    asserting "no extra files after any failure-then-success cycle"
    need the documented exception (fs-safety Q2/Q22 carry it
    in-suite). Failure path: artifacts absent (as before) PLUS a
    hidden quarantine directory containing them — new, documented,
    recoverable.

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
  destination, EXDEV; or an unwritable source directory, EACCES) dies
  fail-closed BEFORE the build — files already moved stay recoverable,
  the rest stay untouched;
- prints the quarantined list + the quarantine directory path;
- RECORDS the per-invocation identity: `(qdir, entry
  names)` — the mkdtemp path THIS run created and the exact entry names
  placed inside it. This record is the ONLY authority for the cleanup
  decision.

### Ownership rules (v1.0.18, exact)

A directory is deleted by the driver if and only if:

1. it is the mkdtemp path THIS invocation created (recorded in memory
   at creation — never re-derived from a name);
2. at cleanup time the recorded path still resolves to a directory
   (`lstat` — symlinks are NEVER followed; a path replaced by a
   symlink/file/anything is never deleted);
3. its entries are EXACTLY the recorded entry names (listdir match),
   each entry a regular file (`lstat` — symlinks/directories/FIFOs
   inside the directory are never followed or removed);
4. deletion is unlink-each-file + rmdir — NEVER recursive (a
   non-empty directory cannot be removed by this path).

Anything else — a failed validation, an unexpected entry, a replaced
path, a gone path — PRESERVES the directory and prints a note. NO
name/prefix/convention matching exists anywhere in the cleanup path:
naming is a human label, never ownership evidence. The v1.0.17
stem-wide prune (`shutil.rmtree` of every `.beebcc-quarantine-<stem>-*`
match in the outdir on success) is REMOVED — it is what F-26 measured
(deleting other targets' recoveries, user dirs matching the pattern,
same-stem-different-extension recoveries).

### Cleanup policy — build success (v1.0.18)

- THIS invocation's quarantine: discarded after the ownership rules
  validate (backward-compatible success path — zero leftover for the
  target's own artifacts).
- ALL other quarantine directories (any stem, any invocation, legacy
  v1.0.17 shape, plausible mkdtemp shape): UNTOUCHED. A failed build's
  recovery is retained until the USER decides otherwise — recovery
  stays recoverable.

### Cleanup policy — build failure / overflow / interruption (v1.0.18)

- The quarantine is RETAINED (unchanged from v1.0.17); the failure
  path prints the recovery route (move/copy the files back, delete the
  directory). Recovery is a plain user-level file operation — no
  tooling required.
- Each failure prints ITS OWN quarantine path; previous quarantines
  are independent (never consumed, never deleted).

### Legacy (v1.0.17) quarantines (v1.0.18)

Directories created by v1.0.17 (`.beebcc-quarantine-<stem>-<rand>`
holding moved previous outputs) are USER PROPERTY from v1.0.18 on:
they are never auto-deleted by any later build (the stem-wide prune is
gone). They are recovered manually (move the files back) or deleted
manually (rm -rf). No migration step is required or performed.

### Manual cleanup procedure (v1.0.18)

Recovery: move/copy the files out of the quarantine directory back to
their original paths (the printed list on failure is order-stable and
names every moved file; basename collisions were numbered
`.1`, `.2`, ... in move order). Deletion: `rm -rf` the quarantine
directory once its contents are recovered or discarded. The driver
never performs either automatically (an automatic restore could
re-introduce stale-present state — §3).

### Disk-space accumulation behaviour (v1.0.18 — CORRECTED)

Conservative retention changes the v1.0.17 accounting: quarantine
directories accumulate UNBOUNDED across failures until manual cleanup.
A retry-loop-on-failure workload grows the outdir by one quarantine per
failure indefinitely (v1.0.17's "at most one stale quarantine per
target survives between successes" bound held ONLY because the
stem-wide prune deleted them on success — the same mechanism that
caused F-26). Mitigation is documented, not automated: the failure
path prints each quarantine's path; manual cleanup is `rm -rf` after
recovery. This is the deliberate trade: unbounded-but-user-controlled
disk growth INSTEAD OF silent destruction of unrelated data.

MEASURED (2026-12-24, pinned environment):

- rename-vs-unlink cost: +0.10 ms at the 7-file artifact set of a
  typical disc build (+0.64 ms at 100 files) — both are metadata
  operations; mkdtemp dominates. Negligible against the compile+link
  pass.
- §3 semantics: destination paths verified ABSENT after a failed build
  (functional test: syntax-error rebuild — all seven outputs absent,
  quarantine intact, manual recovery restores the disc).
- interruption behaviour (CORRECTED wording): a kill
  mid-sequence leaves a PARTIAL quarantine + partial stale-present
  state — the individual renames are atomic, but the SEQUENCE is NOT
  transactional: a kill between renames leaves an arbitrary prefix of
  the moves completed. The quarantine holds whatever was moved
  (recoverable); the sequence itself has no journal (0018 deferral
  stands). The v1.0.17 phrase "SIGKILL-safe" over-claimed transaction
  atomicity and is corrected here.
- concurrency: outdir flock serialisation unchanged; mkdtemp names are
  unique per invocation; two builds in one outdir never share a
  quarantine (fs-safety Q25).
- backward compatibility: success-path final tree for the target's own
  artifacts byte-identical to the unlink era (measured: rebuild cycle
  leaves zero quarantine directories for the invocation's own
  quarantine); a failure-then-success cycle RETAINS the
  failure's quarantine (documented contract change, fs-safety Q2/Q22);
  the failure-path recovery route prints on stderr (additive,
  documented; the stdout quarantine list is the removal record).

## Alternatives compared (complexity / performance / compatibility / prevention)

| Option | Complexity | Perf | Compat | Actual data-loss prevention (this class) |
|---|---|---|---|---|
| unlink (v1.0.16) | minimal | baseline | baseline | NONE — miss = permanent loss |
| defer cleanup to success | low | baseline | BREAKS §3:65 | none (stale-present hazard) |
| ownership manifest (persistent) | high | low cost | new persistent state | NONE against missed-dependency files (not in plan) |
| user-modification detection (hash) | med-high | per-file hashing | new | partial (only previous outputs) |
| transactional publish journal | high | journal I/O | new | publish window only — not the cleanup class |
| **quarantine (chosen)** | **low (rename loop)** | **+0.1 ms/build** | success identical for own artifacts; failure adds hidden dir | **YES — every quarantined file recoverable** |
| **quarantine + recorded per-invocation ownership** | **low (validation + unlink/rmdir)** | **+0.0 ms/build** | own-artifact success identical; previous quarantines retained (documented) | **YES — AND the cleanup itself cannot destroy unrelated data (F-26 closed)** |

The audit's leading candidate was challenged on one point and CONFIRMED
overall: quarantine does not make discovery complete (it cannot — the
class is open-ended); its value is converting the CONSEQUENCE of a miss
from permanent loss to recoverable. It is therefore implemented as the
safety net UNDER the completed F-23/F-24 discovery fixes, not as a
replacement for them.

## Migration strategy

No user action required for builds. Build scripts that
enumerate output-directory contents after a FAILED build must tolerate
hidden `.beebcc-quarantine-*` directories; scripts that enumerate
contents after a FAILURE-THEN-SUCCESS cycle must also tolerate them
(retention contract change — v1.0.17 deleted them on success, v1.0.18
does not). Existing v1.0.17 quarantines: recover or delete manually
(never auto-deleted). Scripts that parse the "removed previous outputs"
stdout line must move to the new "quarantined previous outputs" wording
(additive lines; the diagnostic fragments asserted by the suite are
unchanged elsewhere). The v1.0.16 unlink behaviour is fully superseded;
no compatibility shim is warranted (the final state is identical on the
success path for the target's own artifacts).

## Acceptance criteria (all measured, 2026-12-24; v1.0.18 re-measured)

1. Failed build: every destination path ABSENT (§3), quarantine
   directory present with the moved files byte-identical (sha-verified),
   recovery route printed.
2. Successful build after failures: THIS invocation's
   quarantine (if any) deleted after validation; PREVIOUS quarantines
   RETAINED sha-identical (conservative retention — fs-safety Q2/Q10-
   Q22/Q24); final tree for the target's own artifacts byte-identical
   to the unlink-era result.
3. Preflight rejections: zero filesystem mutation (quarantine never
   created) — full-tree snapshots unchanged.
4. Collision cases (F-21..F-24 families): refused with the asset
   INTACT (discovery layer) — quarantine not exercised.
5. Cost: quarantine overhead ≤ 1 ms per build at realistic artifact
   counts (measured +0.10 ms; v1.0.18 validation adds listdir + lstat
   per entry — same order, still negligible).
6. Regression suites: fs-safety + pubif + alias + reloc-audit green
   with the quarantine wording/retention exceptions carried in-suite
   (pubif P16; fs-safety Q2 contract-change note, F141/F142 precedent).
7. F-26 closure: the three director-reproduced shapes
   (game vs game-debug; user dir sharing the prefix; game.o vs game.ssd)
   retain every recovery dir/user file under the fixed driver, and the
   defects reproduce against v1.0.17 @ e6a9185 in isolated negctl
   (fs-safety N-Q10/N-Q12/N-Q14 + RE-*).

## Residual risks (recorded, not claimed closed)

- **Interruption mid-sequence** (v1.0.18 corrected wording): SIGKILL
  between renames leaves a partial quarantine + partial stale-present
  state — individual renames are atomic, the SEQUENCE is not
  transactional; same class as the unlink era, no journal (deferred
  item of 0018 stands). A fail-closed mid-sequence rename failure
  (EXDEV/EACCES) leaves the same partial state, recoverable (fs-safety
  Q23 exercises the deterministic shape).
- **Disk accumulation** (v1.0.18 — CHANGED): repeated failed builds
  accumulate one quarantine per failure UNBOUNDED until manual cleanup
  (conservative retention — the v1.0.17 bound existed only via the
  F-26-defective prune). Documented manual route: recover, then
  `rm -rf` the printed quarantine path.
- **Cross-filesystem `-MF` destinations (EXDEV)**: the quarantine
  rename fails closed BEFORE the build (files already moved remain
  recoverable in the quarantine; the rest untouched). Not silently
  copied. Unwritable source directories (EACCES) behave identically.
- **Recovery is manual**: the driver never moves quarantined files
  back automatically (an automatic restore could re-introduce stale-
  present state — §3).
- **Basename-numbered quarantine entries**: two destinations sharing a
  basename are quarantined under numbered names — recovery must know
  the mapping (the printed list is order-stable).
- **TOCTOU micro-window between validation and each unlink** (an
  external actor swapping an entry between the lstat check and the
  unlink): unlinking a swapped symlink deletes the LINK only, never
  the target; the window cannot escalate into following a link. Same
  accepted model as 0018's publish TOCTOU (microsecond, external
  actor), unchanged.
- **Multi-file publish not atomic** (0018 deferred item, unchanged);
  quarantine creation→move→cleanup sequence not transactional
  (corrected above).

Not a claim of complete filesystem safety: the guarantees are exactly
the measured model + the fail-closed protocol + recoverable cleanup +
recorded-ownership cleanup, nothing broader.