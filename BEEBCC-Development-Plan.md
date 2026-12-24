# BeebCC development plan • M9–M17

**Qualification, performance and application development for the BBC Micro family**  
24 December 2026 • Revision 1 • Proposed companion to the repository contract  
Baseline [v1.0.18 source snapshot](https://github.com/scottjmoore/BEEBCC/tree/fa05147ec47ddbbaa57fa05274efe98c6d58b8c4) · main at `fa05147ec47ddbbaa57fa05274efe98c6d58b8c4`

## Start here

**First deliverable.** Give a developer one local command that builds and executes three carefully chosen C expressions on the Model B target, checks the observed bytes against an independent answer, catches deliberate errors, and saves enough information to replay any failure. Do this before generating thousands of programs or changing the compiler.

**First decision.** How much confidence can we put in code generated at different optimisation levels? M9 supplies the evidence. M10 then measures how much time and RAM the resulting programs cost. Those two results should decide whether the next engineering hour belongs in a runtime routine, an SDK API, a compiler setting or the backend.

**Intended end state.** An external developer can install a pinned SDK offline after dependency preparation, compile a multi-file C and assembly program, see why it fits or fails, boot it on a documented BBC configuration, measure it, diagnose a regression and build it again. Support claims are traceable to a target, a revision and an execution record.

This is a proposed execution plan. Apply the owner’s branch and version directions in §2 where they update prior guidance. Existing `AGENTS.md`, `PLAN.md`, `SPEC.md`, `ABI.md`, target manifests and accepted decisions remain authoritative. Keep this companion separate from root `PLAN.md`. Examples below use repository-relative paths. Items marked **proposed** need implementation or measurement. No new feature, version, platform or release is implied by the existence of this document.

### Reading routes

- **Director** — read §§1–4, then the current milestone, then §§14–16.
- **Implementer** — use the numbered work package, its test conditions and the evidence contract in §3. Use Appendix A for the first vertical slice.
- **QA** — use the public requirement, independent expected results, acceptance and negative controls. Develop extra cases before inspecting the implementation.
- **Owner** — use the milestone table, the decisions in §15 and the release checklist in §16.

### Contents

1. Current product and constraints
2. Sequence and dependencies
3. Evidence and reusable tests
4. OpenCode operating procedure
5. M9 • 1.1.0 • C language qualification
6. M10 • 1.2.0 • Comparable benchmarks
7. M11 • Compact runtime and file handling
8. M12 • 6502 code quality
9. M13 • Master 65C12 qualification
10. M14 • Game and graphics SDK
11. M15 • Six external applications
12. M16 • Advanced memory models
13. M17 • Production qualification
14. Regression matrix and triage
15. Risks and owner decisions
16. Completion and release checklist
17. Appendices • tested pilot, evidence examples, command guide and source map

---

## 1. Current product and constraints

### 1.1 What exists

BeebCC selects a pinned LLVM-MOS toolchain, adds a BBC platform, applies target memory rules, links the runtime and builds raw binaries, DFS and ADFS images and 16 KiB ROMs. Preserve the investment in its ABI probes, cold-boot automation, negative tests, memory reports and real-machine records. Changes to C semantics can arise in the frontend, optimiser, target backend, library, platform assembly or test oracle. Establish the failing layer before assigning a fix.

| Item | Baseline to verify at each new checkout |
|---|---|
| Compiler | LLVM-MOS Clang 24.0.0git at `a40207a371b60ff787ece46817d9c0f62eada719` |
| SDK | v23.4.0 at `327de902ffc49f8455ca5447b7682bc77be5de05`. Check `toolchain/pins.md` and `toolchain/bootstrap.sh` together. |
| C profile | Freestanding C99 development profile with selected C11 features. The project does not claim full standards conformance. |
| Representation | 8-bit unsigned plain char, 16-bit short and int, 32-bit long, 64-bit long long. 16-bit data and function pointers, size_t and ptrdiff_t. Little-endian. Use the frozen ABI tests for aggregate and bitfield details. |
| Startup | Model B startup forces decimal mode clear, sets up the software stack, initialises data and BSS as needed, calls main and returns through the platform exit route. ROM and self-relocation entry/exit contracts differ. |
| Zero page | `&70–&8F` belongs to the LLVM-MOS register ABI. Additional free zero page is not assumed. Platform disables extra LTO zero-page allocation. |
| Memory allocation | Portable configuration has no general heap by design. Preserve static allocation as the default. |
| Existing evidence | The v1.0.18 progress record reports 36 legs, 25 PASS, 0 FAIL, 11 PARTIAL, 0 MISSING and clean integrity. Reconfirm on a candidate. These are historical counts, never a required score or waiver. |
| Driver | Filesystem preflight, dependency discovery, private link staging and conservative per-invocation quarantine. Read ADRs 0018 and 0019. Previous recovery directories remain user property. |

### 1.2 Platform matrix

| Profile | Application model | Required distinction |
|---|---|---|
| `model-b` | Documented NMOS 6502, MOS 1.20, DFS 0.9, conventional load `&1900` | Current evidence is emulator-based. Record the owner labelling exception in ADR 0010. ADFS needs the corresponding controller and filing system. |
| `master128` | 65C12, MOS 3.20, normal application base `&0E00`, existing compiler contract restricted to documented NMOS opcodes | Keep current compatibility output. Treat native CMOS as a separate qualification. Distinguish shadow display modes from shadow API selection. |
| `tube-6502` | 6502 client, normal base `&0800`, high exclusion from `&F800`, display and filing on host | No client `-mmode`. Verify the system with Tube present and absent. Report the actual client core and clock. Wall time on a JIT core is separate from cycle evidence. |
| ROM outputs | 16 KiB image in `&8000–&BFFF` with distinct language/service and workspace conventions | Verify header, entry points, relocation of writable state and repeated calls. Separate sideways RAM experiments from EPROM-safe placement. |

Do not silently promote emulator coverage to real hardware. Existing Master and PiTube owner evidence applies to the recorded configurations. Large sideways transfers remain outside the proven surface until the outstanding hardware discrepancy is resolved. Do not make a new release depend on unverified sideways writes.

### 1.3 Memory budgets before optimisation

For the normal Model B loader, available interval = exclusive screen ceiling minus `&1900`. The planning column subtracts only the default 2,048-byte software stack. Other platform reservations, code, data, BSS, padding and any heap or scratch buffers must still fit. The link map and memory report govern the final verdict.

| Mode | Ceiling | Raw interval | After 2 KiB stack |
|---|---:|---:|---:|
| 0, 1, 2 | &3000 | 5,888 B | 3,840 B |
| 3 | &4000 | 9,984 B | 7,936 B |
| 4, 5 | &5800 | 16,128 B | 14,080 B |
| 6 | &6000 | 18,176 B | 16,128 B |
| 7 | &7C00 | 25,344 B | 23,296 B |

At `&0E00`, Master MODE 2 offers 8,704 bytes before stack, MODE 7 offers 28,160 and shadow modes 128–135 offer 29,184 up to `&8000`. The Tube interval from `&0800` to `&F800` is 61,440 bytes before reserved capacity. Do not infer the actual position of its software stack from the budget alone. Inspect the linker symbols.

For a self-relocating image, separately validate its loaded bytes and executing footprint. Check the whole copy stub, both endpoints, direction of overlap, resident workspace and exit route. Never spend screen memory, page one or MOS workspace as if it were unallocated RAM.

### 1.4 The six investment areas

| Area | Recommendation | Decision unlocked |
|---|---|---|
| C qualification | Build the target-width oracle and a fast runner first. | Can a change be trusted across optimisation settings? |
| Benchmarking | Establish repeatable numbers early, alongside the first small application. | Is size, CPU time, stack or I/O the actual bottleneck? |
| Runtime | Start with compact output and explicit file semantics. | Which services can a game or utility afford? |
| 6502 optimisation | Start from final linked listings and measured hot routines. | Does a source, SDK or backend change give the best return? |
| Master CMOS | Keep NMOS compatibility intact and qualify an opt-in candidate. | Is a separate CPU profile worth maintaining? |
| Applications | Start a consumer project during M9. Use M15 to qualify finished slices. | Can an external user build, run, recover and upgrade successfully? |

## 2. Sequence and dependencies

The following release targets assume main starts at 1.0.18. If the live project has already advanced, map completed work to the current history and reconcile any numbering conflicts before changing versions. The owner’s branch and version rules below apply throughout.

| Stage | Release target | Needs | Exit evidence |
|---|---|---|---|
| M9 | 1.1.0 • language | Baseline inventory | Independent oracle, target execution, permanent failures corpus, staged coverage |
| M10 | 1.2.0 • benchmarks | M9 pilot | Comparable, correct workload records and one validated external comparison where available |
| M11 | 1.3.0 • runtime | M9 core and M10 baseline | Costed output, file round trips, error recovery and opt-in facilities |
| M12 | 1.4.0 • code generation | M9 matrix and M10 baselines | Auditable improvement or a documented decision to retain the baseline |
| M13 | 1.5.0 • native Master | M9, M10, M12 measurement tools | CPU allowlist, negative tests, real-Master evidence before qualification |
| M14 | 1.6.0 • graphics SDK | M10–M12 | Tested rendering primitives, timing and memory evidence on selected profiles |
| M15 | 1.7.0 • applications | Start early, qualify once dependencies exist | Six scoped application records, with unavailable capabilities explicit |
| M16 | 1.8.0 • memory models | Measured application need, existing target safety evidence | Explicit bank ownership, restoration and error recovery |
| M17 | 1.9.0 • production | Candidate scope agreed, release gates satisfied | Reproducible external install, supported matrix and owner decision |

### 2.1 Branch and version contract

**Owner decision.** Give each milestone its own long-lived integration branch until accepted and merged to main. Every intermediate PR advances the destination branch by exactly one patch. The accepted milestone advances main by exactly one minor, with patch reset to zero. Use the live version from the destination tip. A package ID such as M9.2 is a work identifier, unrelated to the patch number.

| Milestone | Persistent branch | First intermediate version if starting from table | Accepted version on main |
|---|---|---|---|
| M9 | `milestone/m9` | 1.0.19 | 1.1.0 |
| M10 | `milestone/m10` | 1.1.1 | 1.2.0 |
| M11 | `milestone/m11` | 1.2.1 | 1.3.0 |
| M12 | `milestone/m12` | 1.3.1 | 1.4.0 |
| M13 | `milestone/m13` | 1.4.1 | 1.5.0 |
| M14 | `milestone/m14` | 1.5.1 | 1.6.0 |
| M15 | `milestone/m15` | 1.6.1 | 1.7.0 |
| M16 | `milestone/m16` | 1.7.1 | 1.8.0 |
| M17 | `milestone/m17` | 1.8.1 | 1.9.0 |

1. Start the milestone from the accepted main tip. Use one active milestone by default. Record the fork SHA and intended minor. If a milestone branch already exists, verify its base and progress and resume it. Never reset a shared branch. Keep early application research as fixtures in the active milestone or isolated experiments.
2. Start a short-lived branch such as `work/m9/01-pilot` from the current milestone tip. Target its PR at `milestone/m9`. Each intermediate PR, including tests, docs, fixes and features, updates both `BEEBCC_VERSION` in `driver/beebcc.py` and `VERSION` in `Makefile`. Multiple commits or review rounds on one PR consume one bump. A closed unmerged PR consumes none.
3. Before merge, refresh the target tip and retest the proposed combined tree. If two PRs start at 1.0.18, both may initially propose 1.0.19. After the first lands, the second must update to 1.0.20 and rerun. Never force-update the integration branch. Intermediate versions are internal. Identify them by branch plus SHA in every report.
4. Once all work passes, prepare the final **milestone PR** from the persistent branch to main. Set the candidate minor on that branch in a dedicated release preparation commit belonging to this final PR, after the last intermediate PR. Do not open an intermediate PR for the minor bump. Test this exact candidate. Keep the PR in draft until the checks and owner review are complete. Main stays unchanged throughout development.
5. If branch protection blocks candidate preparation, keep the milestone branch intact. Present the exact blocked operation to the owner for an authorised release preparation step on that branch. Do not bypass the protection or substitute another PR source.
6. If QA reopens work after a minor has been staged, keep main unchanged. Restore the previous internal version on the milestone in a recorded withdrawal of the unmerged candidate preparation, preserving history. Resume patch PRs, then prepare and test a fresh candidate. Never count the withdrawal as a merged release or rewrite shared history.
7. For a necessary independent main hotfix, use a separate reviewed patch PR against main. Bring the fix into the milestone through an intermediate patch PR, resolve the mirrors against its live base and rerun affected gates. Duplicate numeric internal and public versions are possible. Never publish intermediate tags. If main's minor changes unexpectedly, pause release numbering and reconcile the roadmap.
8. Require explicit owner acceptance for the tested candidate SHA before the final merge. Verify both mirrors and installed version on main after merge. Keep the milestone branch until acceptance and merge are confirmed. Delete only with authority. Begin the next milestone from the resulting main. Tagging, publishing and a future 2.0.0 are separate owner decisions.

### 2.2 Enforce the rule in CI

At `fa05147`, `.github/workflows/version-bump.yml` runs for main only. The Python checker allows either a patch or a minor and supports `--main-driver` for a different base. A green default check alone cannot enforce branch-specific policy. Include the following narrowly scoped governance update in the first M9 work PR, or a dedicated first patch PR if review requires separation. Record the owner's rules in the repository instructions and reconcile their older feature wording.

- Trigger on main and milestone PR targets. Fetch and verify the event's exact base and head commits, including the actual head rather than a synthetic merge commit. Pass the base driver's revision to the checker. Check both mirrors at both ends and fail on unreadable or malformed values.
- Enforce patch only for an intermediate PR, minor only for the agreed milestone promotion, and patch only for an approved main maintenance route. Reject direct work-to-main feature PRs. Validate the permitted source/destination pair and expected milestone using trusted configuration. Branch names alone do not prove acceptance. Retain the existing check name where branch protection depends on it.
- Use a read-only workflow with no secrets for PR code. Run fixture tests locally against the proposed workflow logic during bootstrap. Inspect the actual CI trigger and required checks after rollout. Until enforcement is demonstrated, record a manual equivalent for every PR. No claim that checks ran when the workflow did not trigger.
- Test 1.0.18 → 1.0.19 on M9, 1.0.27 → 1.0.28 within M9, and main 1.0.18 → 1.1.0 on promotion, even when M9 last carried 1.0.28. Reject unchanged, skipped patch, premature minor, 1.1.28 promotion, mismatched mirrors, stale target and missing base. Simulate two concurrent PRs and a main hotfix.

### 2.3 Six early engineering increments

1. **M9.0–M9.1** — inventory, one complete three-expression run, negative controls, replay and independent QA. End the pilot PR here.
2. **M9.2** — fixed-width evaluator and deterministic mixed-type corpus. Include counterexamples where host and target differ.
3. **M9.3** — multi-translation-unit ABI and memory probes. Establish one external hello project using the installed SDK.
4. **M9.4** — bounded random generation, small repeatable corpus, reducer, suite leg. Expand only after replay works.
5. **M10.0–M10.1** — baseline for sieve, memory copy and one graphics workload. Fix measurement defects before making optimisation claims.
6. **M11.0–M11.1** — remeasure formatting and implement one small decimal-output path. Demonstrate the improvement in a real score display.

The list highlights early deliverables. Finish M10.2 and M10.3 and accept M10 before starting M11. The director may split an increment when necessary for review. Keep correctness changes separate from optional tuning. A failed prerequisite blocks dependent claims but independent packages may continue. No milestone is complete while its required evidence remains unavailable.

## 3. Evidence and reusable tests

### 3.1 Levels of evidence

| Level | Establishes | Cannot establish alone |
|---|---|---|
| H • host | Oracle arithmetic, formats, parser errors, deterministic generation | Correct target execution |
| B • build | Syntax, diagnostics, symbol resolution, static bounds, opcode inspection | Runtime result |
| C • CPU | Linked 6502 behaviour under a recorded model with defined traps | Actual MOS behaviour, BBC timing, filing or interrupts |
| E • machine emulator | Loader, MOS calls, screen and filing behaviour for a specific setup | Real electrical or machine compatibility |
| R • real machine | The recorded physical-machine route works | Other ROMs, machines or clock rates |

Use one record per case, configuration, engine and attempt. Preserve first failures even if retries succeed. A passing build plus an unavailable execution remains incomplete. A timeout after a process starts, crash, failed assertion, malformed trace or missing expected result is a failure. Pre-declare expected negative diagnostics so valid refusals can pass.

### 3.2 Proposed evidence layout

- Tracked sources under `tests/qual/`, with subdirectories for fixtures, host evaluation, adapters, schemas and minimised regressions. Reuse `tests/m2`, `tests/host`, `tests/m3` and established benchmark infrastructure where applicable.
- Disposable products under `build/qual/<run>/<case>/<configuration>/`. Give every build a different output directory because multiple outputs share memory-report filenames.
- Retained evidence under `artifacts/qual/<run>/`, or a suite-assigned evidence root. Store manifest, raw output, observations, summary, all failure reproductions and an index. Use unique run IDs and refuse destructive reuse.
- Keep generated evidence, ROMs, external binaries, proprietary manuals and local secrets out of Git. Commit minimal original regression fixtures and portable documentation. Check licences and provenance before importing any third-party tests.
- Prefer existing versioned schemas and runner options. A new schema needs a version, migration rule and a parser that rejects unrecognised required fields or unsupported versions.

### 3.3 Required evidence fields

Record source revision and dirty status, file hashes, exact argument vectors and working directory, toolchain hashes, SDK revision, Python version, manifest hash, target, mode, optimisation, requested and effective LTO, linker script, memory and stack data, execution engine/version, machine and ROM fingerprints, completion condition, limit, seed, generator version, oracle version, expected bytes, actual bytes, return codes and verdict. Use explicit inapplicability for fields such as ROMs in a CPU-only run. Avoid absolute home paths in committed records.

Keep raw bytes separate from any human-readable decoding. An observation is complete only when execution reached the documented boundary. For a suite summary report **unique program IDs, vectors, attempted executions, checks and verdict lines separately**. One program may contain thousands of vectors. A repeated assertion does not increase language coverage.

### 3.4 Runner contracts

Use the M3 manifest grammar in `tests/m3/legs.conf` and its runner classes. Choose a short deterministic leg for regular use. Give long fuzzing and measurements separate bounded entry points. The quick leg should write a fresh summary and a machine-readable observation stream, then return the following aggregate result.

| Outcome | Direct script | Interpretation |
|---|---:|---|
| PASS | 0 | All required checks for the explicitly declared scope completed successfully |
| FAIL | 1 | Wrong result, crashed run, missing required output, timeout, compromised integrity or invalid evidence |
| PARTIAL | 3 | At least one required route unavailable, with no failed checks |

Respect the current repository's individual tool return codes. Driver rc 2 may be the expected result of an explicit negative fixture. GNU Make can mask nonzero recipe exits as 2. Parse the underlying direct script verdict and record both. Missing optional competitors must appear in the comparison ledger. They cannot inflate the pass count. Keep `FAIL > PARTIAL > PASS` precedence.

## 4. OpenCode operating procedure

### 4.1 Roles

Follow the live routing definitions in `.opencode/agents/`. The current repository uses Basalt for the director, implementer and independent QA, and Strata for researcher, emulator and performance work. Keep both providers local. Honour the active concurrency and endpoint rules in `AGENTS.md`. At the audit baseline Basalt permits at most two simultaneous backed agents, Strata one. Do not override model assignments or launch the unsupported agents. The director owns integration and evidence review. The owner accepts each milestone.

| Role | Work product |
|---|---|
| Director | Scope, acceptance text, file ownership, integration, decisions, progress and next checkpoint |
| Implementer | Minimal working code, focused regression, diagnostics, migration notes |
| QA | Independent reproduction, negative controls, counterexamples, unresolved questions, no source edits |
| Researcher | Pin/licence inventory, source references, rejected options and assumptions |
| Emulator | Validated machine configuration, cold and warm routes, raw capture and return evidence |
| Performance | Calibrated inputs, working set, measured cycles, size and regression analysis |

### 4.2 Repeat this cycle for every package

1. Read the live rules and latest progress tail. Record HEAD, branch, working changes and the owner of any in-flight suite. Preserve unrelated edits. Compare the desired behaviour against the current implementation.
2. Select the earliest incomplete package whose prerequisites are satisfied. Write the smallest acceptance list and a public reproduction. Inventory reusable fixtures before introducing a dependency.
3. Establish the old behaviour in a disposable directory. For a defect, reproduce and retain it. For a new feature, demonstrate an unmet acceptance condition.
4. Implement one complete path with a real input and observable output. Avoid large scaffolding changes before an executable result.
5. Run positive and negative cases. Confirm failure detection with a known-wrong expectation, malformed record and missing completion. Check unaffected cases.
6. Have QA independently exercise the contract. The director verifies evidence and assigns corrections. Preserve discrepancies and justify changes to any expectation.
7. Set both version mirrors per §2. Update public help, install rules, manifests, README, decision records and tests as required. Record exact commands, results, unavailable routes, size/cycle changes and the next action in `docs/progress.md`.
8. Before a clean-window run, finish tracked edits and stop other writers. During the run, nobody edits tracked files, commits or writes other products into the real tree's build or evidence roots. A violated run stays failed.
9. Inspect the final diff and status. Verify the §2 version change was included in the tested tree. Use a dedicated branch and PR under the live permissions. Keep main protected. Release tags and publishing require explicit owner authorisation.

### 4.3 Resume after interruption

Each progress entry ends with the current work ID, branch and tested revision, evidence path, remaining failed or unavailable cases, next command and next safe action. On restart verify that evidence belongs to the current code. Resume the earliest unresolved item. If a process is active, inspect its status before launching another. Never erase failed-build quarantines as a housekeeping step.

## 5. M9 • 1.1.0 • C language qualification

**Goal.** Establish what the pinned frontend, backend, platform and runtime actually support. Find silent wrong results and reduce each to a permanent regression. Keep separate columns for accepted syntax, successful link, target execution, ABI compatibility and performance.

### M9.0 • Baseline and reuse inventory

- Run the read-only inventory in Appendix C. Read the feature table and known deviations. Locate the existing language, ABI, host and runtime runners. Check the target manifest, machine availability and legal local ROM paths.
- Record which target assertions are already covered and the exact test IDs. Identify stale entries such as historical library observations that now have overrides. Verify the current behaviour before changing any status.
- Define five result classes for each feature — supported within a named profile, implementation-defined and documented, unavailable, unsupported by contract, or unresolved. Retain expected compile diagnostics separately from runtime failures.
- **Exit** — a compact coverage index and a clean reproduction of at least one existing host oracle and one target build. If ROMs are missing, continue with CPU verification and record the integration gap.

### M9.1 • First end-to-end increment

Implement the Appendix A pilot. Suggested files, subject to existing repository conventions, are `tests/qual/fixtures/widths.c`, `tests/qual/oracle.py`, `tests/qual/run-qual.sh`, a reviewed CPU or emulator adapter and `tests/qual/README.md`. Do not build a new emulator. Prefer an existing runner if it gives exact deterministic results. If adopting py65, document its licence, pin the tested release, keep it optional or explicitly prepared and demonstrate an offline route.

1. Use volatile runtime operands to limit constant folding. Compare an unsigned wrap, a mixed comparison and byte promotion. Return to the documented termination point.
2. Define a target-width reference independent from compiled C. Include a hand-derived fixture for each initial case. Keep the expected stream outside the program under test.
3. Run `-O0`, `-O2` and `-Os` with explicit LTO on and off on Model B MODE 7. Record the real flags and any overrides. Start with whole-program compilation. Check separate compilation independently.
4. Verify exact frame, case order, completion and limits. Store raw evidence. Corrupt a disposable expected nibble, truncate the observed stream, duplicate a frame and exercise a deliberate timeout. Verify each is detected without modifying the golden data.
5. Replay using a clean output directory and the recorded command. On a configured BBC emulator, repeat at least one route through MOS and validate normal return. Keep CPU and machine results separate.
6. **Exit** — six complete run records and 18 comparisons for the CPU matrix, replay, failing controls and independent QA. An unavailable machine is an explicit outstanding qualification item. Add a narrow M3 leg only after the execution and summary contracts are tested.

### M9.2 • Target-width evaluator

Build an independent Python evaluator from typed operations. It must first establish the C type of the expression, then evaluate, then perform the destination conversion. Masking every intermediate at the declaration width gives wrong answers.

| Rule | Checks to implement |
|---|---|
| Representation | Store width, signedness, rank and exact mathematical value. Distinguish plain char, signed char and unsigned char. Assert type widths against the target at startup. |
| Integer promotions | Target int represents every uint8_t value, so uint8_t promotes to int. It cannot represent every uint16_t value. Derive conversions using the actual typedefs and ranks. |
| Mixed operands | Promote both, apply usual arithmetic conversions, then evaluate. Test equal rank and unequal rank, including 32-bit long with 16-bit unsigned int. |
| Conversion | Apply modulo 2^N for unsigned destinations. Keep out-of-range signed conversions in the implementation-defined ledger until the contract is fixed. |
| Division | Truncate signed quotient toward zero without relying on host floating point. Derive remainder as a − q×b. Exclude zero divisors and unrepresentable signed quotients. |
| Shifts | Promote operands separately. Require 0 ≤ count < promoted left width. Exclude invalid signed left shifts. Treat negative signed right shift as implementation-defined in this profile. |
| Sequencing | No conflicting unsequenced modifications. Verify short-circuit evaluation with separate observable counters. Preserve sequence points and qualifications during reduction. |
| Addresses | Compare offsets within one live array, valid one-past values, valid function pointer calls and null tests. Never use a host address as the target answer. |
| Layout | Separate language rules from the BeebCC packed ABI. Compare field offsets and named bitfield properties. Do not compare indeterminate padding. |

Use separate oracles for exact arithmetic, target-specific ABI facts, externally visible byte sequences and hardware traces. A host C run is useful only for the compatible subset. Agreement among compiler options is a cross-check, not a correctness proof.

**Initial acceptance deck.** These are mathematical expectations under the stated BeebCC types. Record the expression type as well as the value.

| Expression or operation | Expected |
|---|---|
| `(uint16_t)(60000u + 10000u)` | 4464, hex 1170 |
| `(int16_t)-1 < (uint16_t)1` | 0 under the 16-bit target promotions |
| `(uint8_t)255 + 1` | 256 as int |
| `(uint8_t)((uint8_t)255 + 1)` | 0 |
| `(uint16_t)-1` | 65535 |
| `(uint16_t)0xff00u >> 8` | 255 |
| `(uint32_t)65535u * 65535u` | 4,294,836,225 |
| `-7 / 3` and `-7 % 3` | −2 and −1 |
| `(uint16_t)0xffffu + 1L` | 65536 as long |
| `(uint8_t)200 * (uint8_t)200` | Exclude as a numerical oracle case. Both operands promote to signed int and 40000 is unrepresentable. Test an explicitly widened alternative. |

### M9.3 • Deterministic corpus and ABI

The following are proposed target counts for **distinct logical checks**, not pass claims or an ISO certification. Freeze the initial 30 cases before widening to 150, 600 and finally 2,400. Reuse existing coverage with stable IDs. Count a case once regardless of flags or platforms.

| Category | Goal | Mandatory boundaries |
|---|---:|---|
| Integer arithmetic | 250 | 0, ±1, min/max, carry and borrow across bytes, multiplication and valid division |
| Signed/unsigned conversions | 250 | 7F/80, FF/100, 7FFF/8000, FFFF/10000, widening and narrowing |
| Promotions | 150 | Character arithmetic, conditional operator, enum, bitfield and variadic promotions |
| Bitwise | 200 | Complement, sparse/dense masks, byte operations, explicit unsigned result widths |
| Shifts | 150 | Counts 0, 1, 7, 8, width−1 and exclusion validation |
| Pointers | 200 | Array offsets, one-past equality, const qualification, callback tables |
| Arrays | 150 | Rows crossing pages, multidimensional indexing, strings, flexible members only where supported |
| Structures/unions | 200 | Nested fields, initialisation, by-value calls and return, packed offsets |
| Bitfields | 150 | Fields across byte boundaries, neighbour preservation, signedness and zero-width separators |
| Function pointers | 100 | Indirect calls, callbacks, tables and mixed translation units |
| Variadic calls | 100 | Default promotions, mixed widths, repeated va_start and proper va_end |
| Recursion and stack | 100 | Defined depth, mutual recursion, large locals, guards, interrupt budget |
| Control flow | 150 | Short circuit, fallthrough, nested loops, switch density and exits |
| Volatile access | 100 | Exact read/write order where required, repeated reads, hardware-dependent RMW |
| Initialisation | 150 | BSS, static lifetime, local aggregates, designated fields, startup ordering |
| **Total** | **2,400** | Across 12 valid configurations, at most 28,800 case/configuration observations per profile before engine variants |

Implement exhaustive unary byte sweeps and selected 65,536-pair sweeps in batches. Use a wider loop counter or explicit termination to avoid a wrapping uint8_t loop. Checksum batches for speed, then rerun mismatches with full tuples. Retain enough data to reveal swapped rows or compensating errors. Cross-check the aggregator with an independent implementation.

Start with the three baseline optimisation levels. Qualify `-O1`, `-O3` and `-Oz` only after verifying support and semantics. BeebCC adds `-fno-lto` for ordinary `-c` object builds. Never count a silently overridden LTO setting as a separate configuration. Use the actual link route in records.

Extend existing `tests/m2/interop-*` rather than replacing them. Keep C-to-assembly and assembly-to-C coverage for scalar arguments, the first pointer in the ABI-defined register pair, spill arguments, 4-byte and larger aggregates, hidden result pointers, function pointers, volatile effects, caller/callee saved registers, hardware SP and software stack restoration. Exercise mixed `-O0/-O2/-Os` objects and compare behaviour with single-pass LTO. Include a hand-written negative caller in a disposable fixture to establish that a damaged preservation rule is detected.

### M9.4 • Generated cases and reduction

1. Define a versioned, deterministic generator of typed expression trees. Start with unsigned arithmetic, fixed sizes and a bounded expression depth. Use explicit inputs, result types, value ranges and operation budgets. Keep randomness out of the target clock.
2. Reject undefined, unspecified-output and implementation-dependent cases unless the latter have a documented oracle. Validate every intermediate for overflow, shift counts, lifetime and sequencing. Keep a reject-reason histogram.
3. Pilot 100 generated inputs. Scale to 1,000 only after the same seed yields the same bytes. Benchmark the elapsed time for a batch of 100 before setting an overnight cap.
4. Aim for 100,000 generated checks per night when resources permit. Batch cases into small target images, respect code and stack limits, stop at a fixed wall-time or disk quota and publish completed, rejected and unrun counts. Do not interpret the goal as 100,000 individual compiler invocations.
5. Evaluate Csmith and applicable GCC torture and LLVM fixtures after reviewing licence, pin, target assumptions and required runtime. Csmith's host checksum alone is insufficient on a 16-bit int target. Limit generated subsets to those with reliable independent expectations.
6. Reduce a failing case by removing unused functions, statements and branches, simplifying types and values only while preserving the semantic preconditions and failure. Record seed, generator revision, flags, original and reduced source, reference derivation and disassembly.
7. Re-run the reduced case on the repository driver and, where possible, directly on the pinned platform compiler. Compare CPU execution to emulator execution. Classify as frontend, optimisation, backend, ABI, library, loader, harness or unresolved.

**M9 gate.** No unexplained wrong result in the declared passing subset. A documented unresolved defect remains red for that capability. Every known failure has a replay and an owner. QA reproduces at least one intentional failure independently. Add cases for every fixed regression. Preserve the freestanding scope and separately list implementation-defined features and unavailable atomics.

## 6. M10 • 1.2.0 • Repeatable performance and cross-compiler comparisons

**Question.** Where does C cost cycles, bytes or stack, and where are the costs acceptable? Determine this per workload, target and use case. A single overall speed score can hide a program that no longer fits.

### M10.0 • Inventory and calibration

Inventory the existing workload directory, metadata, runner, matrix script and M6 decisions. At this baseline it includes `copy0`, `copy1`, `copy3`, `crc16`, `dfsread`, `div`, `div-hw`, `fill0`, `fill1`, `line`, `mandel`, `mandel7`, `mosout`, `mul`, `probe`, `ptrwalk`, `scroll`, `sieve`, `sort`, `sprite`, `srcopy` and `tile`. Map each to the correct target, known checksum and completion marker. Measure harness overhead with an empty timing interval. Confirm the critical work survives optimisation in the final linked image.

For each timing engine document start and stop events, instruction inclusion, clock assumption, interrupt and display states, warm-up, alignment and data placement. Use the runner's existing calibrated protocol for official results. For new noisy routes start with at least five repeats, report distribution and an empty control, then derive an adequate sample size from observed variation. Preserve estimates as estimates.

### M10.1 • First comparisons

| Workload | Independent result | Report |
|---|---|---|
| Sieve below 2048 | 309 primes, wrapped sum hex 6998 | Cycles per completed sieve, raw bytes, flags footprint |
| Copy | Pattern source, unchanged surrounding guards, exact destination | Cycles per byte for short, 255, 256, 257 and multi-page lengths |
| MODE 2 sprite | Host reference framebuffer with clipping at all four edges | Cycles per sprite and modified byte, screen checksum, scratch bytes |
| Division | Fixed boundary and signedness vectors, valid divisors | Cycles per operation, helper symbols, worst and median |
| DFS reads | Exact file contents and EOF position | Bytes per second, setup and per-block time, end-to-end delay |

Start from correct Model B code under `-O0`, `-O2` and `-Os`. Use `-Oz` as a measured candidate. Report non-LTO and LTO separately. Verify that the appropriate linker and configuration actually changed. A smaller file with a missing workload is an invalid result.

**Reference measurement from the earlier CPU audit.** The v1.0.4 replay on the Model B profile used `-DWB_N=2048` with py65 and trapped console calls from entry until the completion write. Later sampled runs reproduced it. Official bracketed timings use a separate measurement method. Re-establish the CPU baseline locally before making a regression claim.

| Setting | Raw payload | Simulated cycles | Checksum |
|---|---:|---:|---|
| -O0 | 1,356 B | 1,309,531 | 6998 |
| -O2 | 690 B | 527,875 | 6998 |
| -Os | 619 B | 528,675 | 6998 |
| -Oz | 651 B | 552,950 | 6998 |

For this experiment `-Os` saves 71 bytes against `-O2` at an extra 800 simulated cycles. The M9 pilot in Appendix A shows a different ordering. Keep compiler defaults unchanged until a representative matrix supports a change.

### M10.2 • Compiler adapters

1. **BeebCC versus pinned LLVM-MOS.** Use the same BBC platform, runtime, linker, flags and inputs wherever possible. Attribute wrapper differences to flags or startup before claiming compiler speed differences.
2. **cc65 and vbcc.** Read existing toolchain inventory. Verify executable version, licensing, legal access and a compatible target. Begin with one portable arithmetic kernel and one memory kernel. Match widths, semantics, placement and optimisation objective. Report missing targets or inaccessible licences explicitly.
3. **KickC.** Optional exploratory comparison for a common language subset if the tool and target can be qualified. Never quietly translate away an expensive operation for one compiler.
4. **Hand assembly.** Use original reviewed routines for the same algorithm, alignment and output contract. Measure core-only with identical harness overhead and complete application separately. Keep NMOS and CMOS references separate.

Standardise the adapter result as tool identity, command vector, input hash, profile, build status, skipped features, load map, runtime route, checksum, counters and raw evidence. Support adoption incrementally. Do not bundle a restricted compiler or pull a network service into the ordinary build.

### M10.3 • Expansion and thresholds

Add arithmetic by width, memmove overlap, compare/search, pointer traversal, CRC, sorting, collision detection, entity updates, pathfinding, bounded RLE and LZ-style decompression, fixed-point, software float, Mandelbrot, terminal parsing, MOS character output, DFS/ADFS blocks, sideways transfer and Tube transport. For compression include truncated input, impossible offsets and exact output bounds.

For every workload record payload bytes, text, data, BSS, stack reservation and measured high-water marks, zero-page claims, cycles or elapsed time, static and dynamic instruction totals when available. Do not sum overlapping sections twice. Record measurement units and missing observations explicitly. Keep display activity, setup, disk latency and CPU-only costs distinct.

Use `delta = candidate − baseline`, `delta % = 100 × delta / baseline`. When the denominator is zero publish only absolute change. Compare C overhead to assembly only for semantically equivalent runs. A checksum mismatch disqualifies performance data. Reject memory overflow or broken ABI. Apply PLAN §10's review trigger for loss of fit or a reproducible increase above 5% in cycles or loaded bytes. Never conceal a slower outlier in a geometric mean. Record approved size versus speed trade-offs by named profile.

**M10 gate.** From a clean checkout the same inputs produce the same checksums, traceable command lines and comparable reports. A deliberately damaged checksum is rejected. Timing perturbation and synthetic regression fixtures exercise the policy. Publish one report with limitations, a disassembly extract and a recommended next optimisation. Where an external comparison is unavailable, leave that subgoal open.

## 7. M11 • 1.3.0 • Compact runtime and file handling

**Purpose.** Give a developer a predictable cost for the first use of each service. Small machines benefit most when a single new call does not pull in several unrelated facilities.

### M11.0 • Reproduce the cost of output

The earlier investigation supplied these working observations. Recreate all three from the same startup, same target, same linker configuration and identical baseline globals. Keep the exact source in the evidence. Treat them as leads until locally reproduced.

| Example | Reported image | Increment above minimal |
|---|---:|---:|
| Minimal program | 55 B | — |
| puts of Score | 233 B | 178 B |
| printf of Score, space, unsigned score and newline | 4,828 B | 4,773 B |

The reported figures were the same under `-Os`, `-O2` and `-Oz`. A 4,773-byte increment consumes about 81.1%, 47.8%, 29.6%, 26.3% and 18.8% of the raw Model B intervals in §1.3 respectively. In MODE 2 that increment alone exceeds the post-stack budget by 933 bytes. The first engineering question is whether the program fits.

Recheck the separate historical 4,927-byte formatting figure and 13,423-byte double-related increment in their original contexts. Preserve the `-O0 -fno-lto` series separately. Report differences in linked symbols, constant folding, stack, library selection and line ending semantics. Include integer-only formatting, dynamic format, a literal string and a floating conversion in separate images. Use volatile inputs and ensure the chosen function survives optimisation.

### M11.1 • Tiny text output

1. Inspect `lib/include/bbc/lib.h`, `lib/src/bbc-lib.c`, existing division-free integer conversions, MOS character output and installed header layout. Reuse an existing routine if it meets the budget.
2. Prototype explicit, separately linkable calls such as `bbc_print`, `bbc_print_u16` and `bbc_print_hex8`. Define terminator, leading zero, newline, encoding, null pointer preconditions, register clobbers and interrupt restrictions. Keep no hidden mutable global buffer. Avoid unrequested cursor or colour changes.
3. Start with decimal 0, 9, 10, 99, 100, 255, 256, 9999, 10000 and 65535. Sweep all 65,536 values against independently generated digits. Exercise all byte values for two-digit hex. Check zero output for an empty string and exact MOS bytes for line endings.
4. Compare repeated subtraction by decimal place, existing conversion plus print and an assembly reference for size, maximum cycles, stack and cold link cost. Inspect the map for unwanted division, float and general formatting helpers.
5. Build a score display with exactly equivalent visible output and a MODE 2 fit report. Measure both the first call and each extra call site. Prove an unused helper contributes no payload to the baseline.

| Proposed tier | Initial incremental size objective | Contract |
|---|---:|---|
| Tiny | <400 B | One unsigned score display and fixed text |
| Small | <1 KiB | Selected measured decimal, hex, signed and simple padding helpers |
| Standard subset | <2 KiB | Explicitly named compact formatter with a documented grammar |
| Existing general formatter | Measure | Preserve existing API semantics and all documented limitations |

The size objectives are engineering targets. If a tier misses, publish the closest correct result and the cost breakdown. No global replacement or redirection of printf. For any variadic subset, specify exact promoted types, unsupported conversion behaviour, null termination and truncation count. Test buffer sizes 0, 1, exact and one short, signed minima, adjacent conversions and literal percent. Keep unsupported formats diagnosable without reading an argument of the wrong type.

### M11.2 • Files with explicit lengths and errors

Start with whole-file read and write on disposable disk images. Build incremental operations only once error handling and cleanup are understood. Read the platform header and the existing BRK probes first. A MOS error can transfer control through BRK. A check of returned carry covers only normal returns.

| Proposed operation | Implementation question | Acceptance proof |
|---|---|---|
| Open | Map explicit modes to OSFIND. Construct bounded CR-terminated names. Reject embedded terminators and unsupported paths. | Existing, absent, invalid and already-open cases. Preserve originals during a failed create attempt. |
| Read | Use OSGBPB with a byte-addressed 13-byte block for relevant operations. Validate returned residual count. | Zero, one, short, exact, end-of-file and crossing a 256-byte boundary. |
| Write | Report actual transfer separately from status. Handle partial writes and no progress. | Fresh image, disk full, locked, write protected, interrupted and verified readback. |
| Seek and size | Establish the supported OSARGS contract first. Use explicit-width offsets and checked addition. | Start, middle, end, past end and out-of-range behaviour by filing system. |
| Close | Close exactly the live handle. Protect other open channels. | Two handles, repeated close, failed close, reopen, leak and caller-state checks. |
| Whole file | Reuse OSFILE only when load and metadata behaviour match the requested semantics. | Bounds, actual destination, file length, load/exec metadata and unchanged guards. |

For the existing `osgpbp_ex` wrapper check the low return byte and high-byte carry encoding against the header. For the relevant read/write actions the remaining count occupies bytes 5–8 inclusive. Decode little-endian bytes without assuming host packing. If remaining exceeds requested, report invalid state. Test host versus Tube buffer address encoding independently. Never pass a pointer into the wrong machine's memory.

Provide a caller-owned handle and a status with byte count. Define EOF after a short read and distinguish it from an error or Escape. Preserve MOS state, error vectors, original diagnostics and stack on every supported exit. Where a recoverable error cannot be guaranteed, document the restricted path and withhold a general-purpose API. Console input has different EOF semantics. Review ADR 0015 separately.

Run an eight-file round trip with lengths 0, 1, 255, 256, 257, 511, 512 and 4097 on fresh DFS and ADFS images with adequate room. Verify byte content and catalogue metadata independently on the host. Repeat after cold boot. Add interrupted and full disk tests on a separate copy. Use mock transport for future PicoFS. Only consider fopen, fread, fwrite, fseek and fclose wrappers once buffering, element counts, handle exhaustion, end conditions, text modes and errno have explicit tests. Record proposed standards support precisely.

### M11.3 • String functions, memory and arithmetic

- **Strings.** Recheck the project overrides in `lib/src/bbc-strings.c` and ADR 0017. Cover strncat with room for its terminator, strrchr searching for zero, strstr with an empty needle, lengths crossing pages and high bytes. Run guards around valid destinations. Avoid deriving expected results from undefined overlap.
- **Memory.** Keep static allocation as default. Prototype a caller-supplied arena with aligned allocation, mark and reset. Check capacity before arithmetic wraps. Test exact fill, oversize, alignment, nested marks, invalid reset and reinitialisation. Add a fixed pool only for measured object patterns. Any malloc family requires an opt-in reserved interval, fragmentation evidence, zero-size policy, overflow checks and failed realloc preserving the old block. Keep banked handles separate.
- **Fixed point.** Define signed Q8.8 and Q16.16 as 16- and 32-bit storage with 8 and 16 fraction bits. Specify rounding for negative values, saturation, divide-by-zero status and conversions. Use a wider intermediate or a reviewed split calculation. Compare multiply, divide, square root and optional table-driven sine/cosine against an independent rational or high-precision reference. Publish maximum error in low bits and the worst input. Validate the cost in the M15 renderer.
- **Floating point.** Reconcile existing `lib/src/fp`, PLAN §13.1 and ADR 0013. Preserve established behaviour, signed zero, exceptional-value policy and ABI. Measure software float separately. A fixed-point demonstration gives no evidence of IEEE conformance.

**M11 gate.** Installed examples compile, output bytes and file contents agree, tested errors recover as documented, stack and code costs are published and unused services leave the minimal image unchanged. Distinguish the required compact output and file slice from optional general formatting, heap and maths extensions in the accepted scope.

## 8. M12 • 1.4.0 • 6502 code quality

### M12.0 • Locate the expensive operations

For each of the top five M10 workloads capture optimised source, final linked listing, map, symbol sizes and repeatable execution trace. Annotate calls, reloads, software-stack traffic, zero-page moves, index setup, repeated pointer calculation, branch distances, page crossings, indirect accesses and helper routines. Rank by total cycles spent and bytes recoverable. A frequently executed two-byte sequence can matter more than a large cold routine.

### M12.1 • Controlled comparisons

| Pair | Preserve | Inspect |
|---|---|---|
| 8-bit versus 16-bit counter | Same number of iterations, termination at 256 explicitly handled | Carry chains, loop branch and spills |
| Pointer walk versus indexed array | Bounds, aliasing and equal element width | Base recomputation, Y reuse, page crossing |
| Constant multiply versus table or shifts | Agreed result width and overflow behaviour | Helper calls, table bytes and latency |
| Inline versus shared routine | Observable side effects and ABI | JSR/RTS, prologue, code duplication and depth |
| Switch versus explicit lookup | Default behaviour and index guards | Dispatch table size, indirect branches and cold cases |
| Fixed versus variable shifts | Defined count and unsigned representation | Byte shifts, loops and temporary storage |

For y × 320, choose a result range first. At y = 255 the result is 81,600. Use a widened unsigned operand before multiplication when retaining the full result. If implementing 256y + 64y, widen before both shifts. Check values just below and above the 16-bit limit. A faster truncated result fails correctness.

A hand-written reference for clearing exactly one 256-byte region can use the following inner routine. This illustrates a cost comparison. Integrate only through a valid ABI wrapper.

```asm
        LDY #0
        LDA #0
loop:
        STA (ptr),Y
        INY
        BNE loop
        RTS
```

The pointer pair must be valid and assigned under the ABI. The range must exclude the pointer itself, hardware registers, stacks and live code. A, Y and flags change. Include preparation, call and restoration in end-to-end timing. Check all 256 writes and both surrounding guard bytes at several alignments. Never commandeer an address inside &70–&8F or assume an additional scratch pair exists.

### M12.2 • Choose the least costly intervention

1. Fix obvious SDK algorithms and data layout first. Keep an ordinary readable C reference in tests. Make the trade-off visible in the API where it affects precision or memory.
2. Test existing optimiser settings or supported intrinsics on a complete program. Compare compiler defaults to the previous profile across all baseline workloads.
3. For a genuine backend issue reduce to a target-independent C fixture plus target listing. Reproduce on the pinned compiler. Propose an upstream test and narrowly scoped change separately. Keep local patches, licences, rebuild recipe and reversal path explicit if required.
4. Never trade volatile bus behaviour for speed. Check read-modify-write accesses, incidental reads, flag lifetimes and interrupts. A memory trace for RAM does not validate a peripheral access. Preserve documented decimal-mode, register and stack contracts.
5. Run the M9 corpus, relevant machine probes and M10 comparisons. Use the 5% review rule for regressions. A change that gains speed at one alignment and loses it elsewhere needs a documented placement assumption.

**M12 gate.** Provide five annotated comparisons, at least one independently reproduced decision, regression cases for each adopted change and no unexplained loss of fit. A measured decision to keep existing code is acceptable. Changing the compiler pin requires separate compatibility, rebuild, licensing and rollback evidence.

## 9. M13 • 1.5.0 • Native Master 65C12 qualification

### M13.0 • Establish the instruction boundary

Keep the existing `master128` contract and its NMOS restriction. Evaluate a separate opt-in profile provisionally called `master128-cmos`. Use a machine-specific documented instruction allowlist, verified assembler syntax and tests against the actual Acorn CPU. Do not assume every extension marketed under 65C02 is present. Keep Model B and the NMOS B+ 6512A excluded. Detect Tube client identity independently of the host.

| Candidate family | Potential use | Conditions to prove |
|---|---|---|
| STZ | Clear memory while retaining A | Compare flag effects, addressing modes and device bus cycles |
| BRA | Local unconditional transfer | Signed displacement and branch placement after final link |
| PHX, PLX, PHY, PLY | Preserve indices | Stack balance, pull flags, interrupt headroom |
| INC A, DEC A | Small arithmetic | Carry and overflow dependencies, assembler spelling |
| TRB, TSB | Bit manipulation | Original-byte zero test, side effects of memory writes |
| BIT immediate | Mask test | Correct subset of flags affected |
| LDA/STA (zp) | Pointer access | Legal pointer placement, register pressure, zero-page boundaries |
| JMP (abs,X) | Dispatch | Index bounds, two-byte entries and valid destinations |

### M13.1 • Prove the toolchain route

Interrogate the pinned target support. Assemble, disassemble and execute one fixture per permitted mode. Reject excluded extensions and invalid profile combinations. If compiler selection cannot constrain the instruction set, restrict the first experiment to reviewed assembly helpers. Never label that result full compiler support. Separate CPU selection, platform libraries, startup, link scripts, LTO objects, archives and caches by profile. Reject mixed incompatible objects before deployment.

### M13.2 • Prove the binary and machine contract

Build a complete map of executable regions using symbols, relocation data, reachable paths and explicit annotations for inline data. Validate startup, library, generated thunks, handlers and application code. A linear search for byte values produces false positives in strings and tables. Disassembly of direct control flow alone misses indirect calls. Require an explicit unresolved list. Include an injected illegal instruction and a legal data byte of the same value as opposite controls.

Run paired NMOS and CMOS builds with identical inputs. Compare output, machine state, interrupt and decimal behaviour, stack depth, ROM calls, disk access and return to MOS. Repeat a cold and warm route on the actual Master before claiming hardware qualification. Keep emulation results labelled. Ensure accidental selection on Model B fails before launch.

**M13 gate.** Publish the compatibility matrix, CPU evidence, negative routes and M10 deltas. Treat 5–10% smaller code and 5–15% faster suitable workloads as hypotheses only. If coverage or hardware is missing, preserve the default and mark the candidate experimental. An owner may accept a feasibility study as a reduced milestone with an explicit outstanding qualification record. Never convert unavailable tests into passes.

## 10. M14 • 1.6.0 • Game and graphics SDK

### M14.0 • Design around one screen

Start with an original MODE 2 moving sprite on Model B. Add a MODE 4 tile scene and a MODE 7 scrolling status display. Keep direct framebuffer operations, MOS text and shadow display support as explicit independent capabilities. Use a scripted input stream and fixed update count for repeatability.

| Illustrative MODE 2 allocation | Bytes |
|---|---:|
| Startup, game and rendering code | 2,048 |
| Sprite and mask data | 512 |
| Row lookup and addressing aids | 512 |
| Game state | 256 |
| Dirty region records and scratch | 256 |
| Remaining allowance for alignment, other sections and growth | 256 |
| **Total after 2 KiB stack** | **3,840** |

These are ceilings for an experiment. A single full-screen back buffer cannot fit in that interval. If the link map exceeds it, reduce assets, compute selected addresses, change mode or select a larger profile explicitly. Never shrink a stack until measured worst-case depth and interrupt allowance justify the change.

### M14.1 • Build the drawing path

1. Implement a host pixel model from the screen layout independently of the target routines. Generate reference bytes for palette patterns, every sub-byte position, row 7→8 transitions, first and last pixel, byte boundaries and screen wrap where supported. Include the screen start position in the input.
2. Write a reference C plotter, horizontal span, tile copy and masked sprite. A proposed interface is `bbc_sprite_draw(surface, sprite, x, y, clip)`. Specify signed coordinates, width, height, packed stride, transparency, data length, ownership and visible bounds. Check additions before narrowing. A fully clipped draw must touch no destination byte.
3. Generate row addresses and masks for the selected mode. Compare small tables, full tables and calculated offsets. Keep palette indices separate from hardware colour selection. Test black as an opaque pixel as well as transparent pixels.
4. Add dirty rectangles with bounded storage and a defined full-redraw fallback. Restore background before drawing overlapping objects in a stable order. Compare every resulting frame with a complete reference redraw. Test repeated movement, object removal and off-screen re-entry.
5. Produce a deterministic local asset converter for original assets. Validate dimensions, palette, packing, masks and decoded lengths. Reject invalid input before replacing previous generated output. Include a host decoder and reference preview.

### M14.2 • Frame pacing, input and deployment

At a nominal 2 MHz, 50 frames/s allows 40,000 CPU cycles per frame and 25 frames/s allows 80,000 before system costs. These figures are planning ceilings. Measure display synchronisation, IRQ handling, I/O stalls, simulation, drawing and wait time independently. Start at 25 frames/s with one sprite, then 4, 8 and 16. Report minimum, median, 95th percentile, worst and missed deadlines over a fixed 1,000-frame script. Averages alone hide missed frames.

Use existing MOS input and vertical-sync facilities where suitable. Check key release, simultaneous keys, Escape cleanup and stable update cadence after a late frame. Add optional sound-event hooks only within the project's existing platform scope. Keep terminal and display restoration reliable after early exit. Exercise Master shadow display with separate CPU write and display selections, restoring the original state.

**M14 gate.** Installed examples build without repository-relative includes. Host-decoded frames agree for all deterministic cases, guard bytes survive, measured profiles fit and each published frame target has machine evidence. A screenshot supports visual review. Keep pixel checks, memory checks and timing results independently reproducible.

## 11. M15 • 1.7.0 • Six external applications

**Purpose.** Exercise the installed SDK from a consumer's point of view. Develop small fixtures as earlier milestones allow, then bring them together on the M15 branch. Each is a bounded working slice with its own build, test and failure route. A feature list or collection of source files does not complete a slice.

### M15.0 • Common consumer contract

- Keep versioned consumer sources under the agreed examples or test location. Copy each into a fresh external directory with spaces. Install the SDK to a separate prefix and clear development-only search paths. Record which tools and headers were actually resolved. Repeat with the repository unavailable to the consumer.
- Include build instructions, target and mode, memory budget, deterministic test inputs, expected terminal bytes or screen state, disk recipe, verification command, limitations and asset provenance. Use portable Make rules with precise dependencies and no destructive wildcard cleanup.
- Verify cold build, second build with no source changes, one header edit, one asset edit and failed rebuild. Confirm only the expected targets are rebuilt. Inspect recovery files on failure and confirm unrelated siblings survive.
- Run the lowest supported configuration first. Add the Master or Tube variant only after the baseline passes. Keep a per-application table of payload, BSS, stack, remaining bytes, cycles per operation or frame, image format and boot result.

### M15.1 • Two-panel file manager

Start in MODE 7 using read-only catalogue browsing, paging, selection and a bounded hex viewer. Compare catalogue names, lengths and metadata against the host. Add copy with a verified byte count and readback before exposing move. Treat a move as an explicit multi-step operation where atomic rename is unavailable. Never delete a source after a partial copy. Make overwrite and deletion explicit, cancellable actions. Limit automated mutation tests to disposable images.

**Proof.** Navigate two directories or drives where supported, inspect an empty file and a multi-block file, cancel overwrite, copy a locked source, exhaust the destination, interrupt a transfer and recover on restart. Compare untouched entries byte-for-byte. Record any differences between DFS and ADFS naming and catalogue semantics.

### M15.2 • Original arcade platformer

Implement a single playable level with original tiles, four moving objects, input, collision, scoring, one hazard, restart and a finish condition. Begin in MODE 4 or 5 to leave headroom, then test a constrained MODE 2 scene. Use a deterministic tick and pre-recorded input. Keep scrolling and animation costs separate.

**Proof.** Replay a win and a loss. Check positions, tile collisions, score, final frame, stack and timing at fixed ticks. Verify no memory drift after 20 restarts. Exercise score persistence on a writable image and continue safely when writing is unavailable.

### M15.3 • Buffered terminal

Implement a bounded RX/TX ring with a mock transport first. Cover wraparound, partial delivery, queue full, back-pressure, flow control, Escape, reconnect and transfer timeout. Add RS423 using the documented machine contract. A User Port or PicoNet 128 transport is an optional adapter with separate hardware approval. Keep network protocol and display parsing independent.

**Proof.** Replay a known stream larger than each ring, split escape sequences across reads, send malformed sequences, verify the resulting screen and transfer counters. State the maximum tested sustained rate, latency and loss. A mock-only pass supports the parser and transport contract. Real port throughput requires measurement.

### M15.4 • Fixed-point raycasting demonstration

Start with a small enclosed grid, bounded ray steps and deterministic camera positions. Use a host numerical reference to verify intersections and distance order. Cover axis-aligned rays, grid edges, zero components, a missing wall and near-plane clipping. Use a low-resolution viewport, column drawing and optional lookup tables.

**Proof.** For eight views compare wall IDs, distance error, projected heights and image differences against declared tolerances. Bound every output column. Report rays/s, frame times, table bytes and stack. Compare fixed-point and software floating variants where both fit. Reserve a larger profile for optional texture work.

### M15.5 • Adventure engine

Build two original rooms, an inventory object, a conditional dialogue, one puzzle and a successful exit. Store room descriptions and graphics as bounded disk assets. Keep a one-room resident baseline and optional banked cache. Validate declared lengths and reject truncated data. Include a versioned save with range validation and a recoverable write procedure.

**Proof.** Replay the solution with and without saving. Cold boot, load and compare current room, inventory, dialogue flags and final state. Inject a corrupt save, missing asset and full disk. Preserve the last valid save or provide a verified recovery route. Demonstrate that the unbanked variant remains usable.

### M15.6 • PicoFS sideways ROM slice

Build a 16 KiB ROM with minimal reviewed assembly entry code, C dispatch and a mock transport. Start with a harmless identification command and leave unrelated services unclaimed. Add a bounded read-only directory or file transaction with framing, version, length, response status, timeout and retry rules. Keep host utilities local. Follow the ROM workspace and re-entry contract. Never assume writable code or a private stack owned by the ROM.

**Proof.** Inspect the header, boot with another ROM installed, issue repeated calls, verify registers and workspace on return and test an absent device, bad length, unsupported version and delayed reply. Require responsive return to MOS. Record simulated responses separately from a physical Pico. Full filing-system registration, writes and real network operation require their own acceptance criteria.

**M15 gate.** Six independently reproducible core slices, six documented failure routes and a fresh installed-SDK rerun by QA. An optional absent adapter is marked unavailable. A missing core slice leaves the milestone incomplete unless the owner explicitly narrows the scope. Route findings to a focused intermediate PR with a minimal regression case.

## 12. M16 • 1.8.0 • Advanced memory models

### M16.0 • Establish need and ownership

Use the M15 measurements to name a workload that runs out of space or spends measurable time reloading assets. Capture its unbanked baseline. Review `lib/include/bbc/sideways.h`, `lib/include/bbc/shadow.h`, the hardware evidence, PLAN §§13.2–13.3 and ADRs 0011, 0012, 0014 and 0016. Reconfirm which decisions are accepted and which remain proposals. Keep address domains explicit in both C types and documentation.

### M16.1 • Sideways storage without implicit pointers

1. Exercise existing `bbc_sd_present`, `bbc_sd_alloc`, `bbc_sd_reserve_buf`, `bbc_sd_read`, `bbc_sd_write` and `bbc_sd_copy_buf` only within documented limits. Inspect the effect of reservation on existing contents. Use sacrificial memory in tests. Exclude ROM, MOS, filing system and other owners' banks.
2. Define a checked handle carrying bank, offset, extent and lifetime. Keep ordinary pointers for currently mapped local objects. Reject stale handles, invalid ranges, overlap outside contract and writes to read-only regions. Validate with subtraction before computing an end address.
3. Save the selected bank and relevant hardware and MOS state. Restore it on normal completion, timeout, error and nested operation. Ensure executing code, stack and restoration data remain resident while switching. Specify IRQ and NMI assumptions. Avoid holding interrupts disabled across a long transfer.
4. Exercise zero, one, near-end, exact-end and beyond-end transfers. Compare two different banks containing sentinels at identical offsets. Verify neighbouring bytes, ROM selection, interrupts and original data. Make a failed reservation leave the previous mapping usable.
5. Isolate the existing large-transfer hardware discrepancy with incrementally larger lengths, distinct source and destination patterns and readback through an independent route. Stop at the first divergence. Do not increase the qualified limit until real hardware agrees.

### M16.2 • Shadow, overlays, ROM and Tube

| Facility | First experiment | Required failure behaviour |
|---|---|---|
| Master shadow | Alternate write and display surfaces using existing page and display selectors. Save original settings. | Restore ACCCON, MOS selection and display on Escape and error. |
| Overlay | Load a bounded data resource into a fixed arena and validate identity, length and address. | Reject invalid image before handing out a live handle. No execution of partial code. |
| Optional code overlay | Resident loader, versioned fixed entry interface and no outstanding references into evicted code. | Reject incompatible ABI and interrupted load. Retain a callable resident recovery path. |
| Sideways ROM | Repeat service calls using private permitted workspace. | Preserve unrelated service chains and remain readable with ROM write protection. |
| Tube | One bounded request and reply using ADR 0011 and the assigned channel. | Timeout, absent client, length mismatch and reset leave the host responsive. |

Re-run the adventure engine with a bank cache and the graphics test with shadow selection. Compare ordinary and extended versions on identical inputs. Report bytes freed, transfer cost, time saved, bank count and interruption latency. If there is no benefit, retain the simpler default.

**M16 gate.** Demonstrate one application-level benefit or a documented rejection of the experiment. Publish a supported-length and machine matrix. Complete restoration tests for every enabled path. No unsupported bank writes, implicit far-pointer ABI change or new mandatory hardware dependency.

## 13. M17 • 1.9.0 • Production qualification

### M17.0 • Freeze scope and rebuild

List supported profiles, conditional facilities, experimental components and excluded claims. Freeze toolchain and SDK pins, library revisions, test schema, compiler switches, ROM fingerprints and licences. Build twice in different clean roots. Compare installed tree structure, permissions, linked artifacts and disk contents. Classify path, timestamp or ordering differences and fix deterministic outputs where promised. Preserve originals for diagnosis. Never normalise away unexplained executable differences.

### M17.1 • Test as a new developer

Prepare a documented offline dependency cache. Install to a fresh prefix under an unprivileged account. Follow the published quick start verbatim. Build C, plain assembly, preprocessed assembly, separate objects, an archive consumer, all four hello formats and the six M15 slices. Check dependency generation, incremental builds, diagnostics after a missing header, disk full and unwritable paths. Reinstall and verify recovery using a previous known-good SDK in a different prefix. Leave project files and earlier failed-build quarantines untouched.

### M17.2 • Qualify and hand over

Run the M9 deterministic matrix, bounded generated suite, M10 performance baselines, machine boots, runtime error probes, ABI checks and complete repository gates against the final release tree. Rehearse rollback of the installed SDK, emulator configuration and writable disk images. For ROM experiments retain a known-good boot configuration and a documented method of disabling the candidate. Avoid live writes to user firmware.

Publish a concise quick start, supported C and MOS feature tables, examples, memory sizing guide, target selection, profiling tutorial, compatibility notes, release notes, recovery instructions, licence inventory and outstanding issues. State exactly which claims rely on owner evidence or emulation. Require QA to reproduce one cold installation and one reduced failure without the implementer's build directory.

**M17 gate.** The owner receives an acceptance dossier for **1.9.0**. Every supported claim has a traceable record. Unknown data loss, wrong code, incompatible ABI, loss of a required machine route or corrupted release evidence blocks promotion. A future 2.0.0 requires a separate rationale, compatibility policy and version-guard change. This roadmap grants no authority to tag or publish it.

## 14. Regression matrix and triage

### 14.1 Match tests to the change

| Change | Before review | Before milestone promotion |
|---|---|---|
| Governance and CI | Positive and negative version fixtures, branch routing, duplicate PR simulation | Verify actual checks against the final base and candidate, including both mirrors |
| Qualification harness | Oracle tests, pilot, malformed data, deliberate timeout and replay | Deterministic corpus, measured generated sample and machine cross-check |
| Driver or output handling | Filesystem safety, aliases, public interface, dependency paths and golden builds | Complete current suite, installed builds and interrupted rebuild recovery |
| Runtime and platform | Unit and ABI probes, load map, bytes, stack and error routes | Affected machine boots, consumer projects and benchmark comparison |
| Compiler flags, libraries or pins | M9 corpus, reduced regressions, listings and M10 comparisons | Every supported target, cold rebuilds, binary change review and rollback |
| Graphics, ROM, banking or Tube | Host model, machine traces, bounds, negative state and recovery | Physical evidence where claimed and independent verification of limitations |
| Documentation and packaging | Run documented commands from a fresh prefix | Verify externally visible version, help, install, examples and package contents |

Run the repository's mandatory checks even when this matrix lists a smaller focused set. Check every reported PARTIAL by ID and reason. At v1.0.18, the reported filesystem tally was 357 PASS lines, public interface 27 PASS and one unavailable, and alias checks 58 PASS. Q23 depends on permissions. Run it unprivileged where possible. The old M4-2 B6 sprite stream and Tube unavailability need individual disposition. Report actual case IDs, observations and output lines separately. Reconcile unexpected count changes.

### 14.2 Keep filesystem safety as a permanent release condition

The audit series found several ways to confuse an input, derived output or recovery file. Keep the successful fixes in routine regression coverage. Reopen driver work when an observable regression or a changed assumption warrants it.

| History | Invariant to preserve |
|---|---|
| F-14, F-15 | Implicit dependency names follow the output. Search-resolved forced includes and indirect inputs are protected. |
| F-16 through F-18 | Discovery failure for a required source refuses before mutation. Exercise malformed, partial and absent dependencies, escapes and the measured -M/-MM/-MF destination behaviour. |
| F-19, F-20 | Plain assembly, preprocessed C, objects and archives remain valid. Ambiguous decoded paths with another existing candidate refuse safely. |
| Later assembler discovery | Keep nested includes, incbin, case variants, comment separators, quoted escapes and macro-expanded .S assets protected in the real build context. |
| F-26 | Successful cleanup uses only this invocation's recorded quarantine. Preserve prior failures, similarly named directories, other targets, injected entries, links and unexpected types. |

For a refusal compare the complete fixture tree before and after, including path bytes, file kind, contents, symlink targets, device, inode and link count. Use a separate root for logs. On success whitelist only planned outputs and documented metadata. Check hard links outside the immediate output directory using sentinels inside the disposable fixture. Run a legitimate twin beside every refusal. Use historical negative controls in isolated roots with the intended base revision, preserving the suite's retirement rules.

**Boundary of the guarantee.** At the baseline, the cleanup record contains a directory path and expected entry names. The check verifies kinds and set membership. An outside writer replacing a regular file with a different regular file under the same name can evade those checks. There is also a validation-to-unlink race. Treat these as limits of the external-writer model. A path and a filename list do not establish object continuity. If concurrent hostile writers enter scope, commission a separate design review of directory handles, recorded identity and isolation. Identity checks alone cannot eliminate the final race.

Old failed-build quarantines can accumulate indefinitely. Print or document the recovery location. Do not automate age-, prefix- or pattern-based deletion. For manual recovery stop the relevant builds, inspect the exact diagnostic path, copy needed files into a new empty location and verify the copy before the owner considers removal. Multi-file promotion remains non-transactional. Avoid absolute claims about crash recovery or permanent elimination of deletion risks.

### 14.3 Rebuilt reference artifacts

At `fa05147ec47ddbbaa57fa05274efe98c6d58b8c4` the following four outputs were rebuilt for this document using `tests/m1/hello.c`, the repository driver, `-O0` and a separate fresh directory per build. All four matched the supplied QA references. Check these against the actual live baseline before adopting them as a gate.

| Output | Additional options | SHA-256 |
|---|---|---|
| hello.bin | `-mtarget=model-b -mmode=7` | `04e77de0391f0959f6dfa6412857d25f0b1c458921f3168c10817e2a91bc8906` |
| hello.ssd | `-mtarget=model-b -mmode=7` | `14cf8f9a9c7310f4ae2ae673bf64dfca69413509593dd13570ba778bfcf1b40f` |
| hello.adl | `-mtarget=master128 -mmode=7` | `1f39fed728a8e8b7dad2e501a1d6c2affa70a521470b1d7661efa6b37acd79fa` |
| hello.rom | `-mtarget=master128 -mrom-workspace=0x4000:0x4000` | `1822e3acf97dd1d91cbe9135e7a04322c307886c684ab43441e6a5242200e85d` |

The v1.0.18 entry in `docs/progress.md` near line 7594 contains a 63-character ROM digest ending in `524200e85d`. The reproduced suffix is `5242200e85d`. Independently rebuild and add a dated erratum including the full verified digest. Preserve the historical evidence. Check digest length automatically. This discrepancy concerns transcription.

For a test-only change require byte identity. A deliberate runtime or compiler change may legitimately alter bytes. Retain both builds, identify changed symbols or packaging fields, compare semantic execution, review timing and memory, and obtain explicit approval before replacing a golden. Never train the oracle on a failing candidate.

### 14.4 Triage order

1. Preserve the first failure, exact environment and outputs. Stop any step that could increase data loss. Reproduce in a disposable tree and compare the accepted parent with the candidate.
2. Verify completion and instrumentation before trusting a checksum. Check signedness, width, sequencing and defined behaviour before blaming code generation. Confirm the reference by an independent route.
3. Compare the driver and pinned compiler, LTO versus ordinary objects, CPU versus machine and cold versus warm. Minimise one dimension at a time. Save the smallest failing source and an adjacent passing example.
4. Assign the finding to the correct layer. Data loss, silent wrong code, ABI corruption and integrity failure block the affected release. Performance and footprint changes require a measured disposition. Cosmetic issues enter a tracked backlog.
5. Fix the cause, verify the historical negative control and rerun the focused tests plus affected full gates. An intermittent failure stays open until explained. Keep review findings separate from the implementer's self-assessment.

## 15. Risks, scope and owner decisions

| Risk | Early warning | Response |
|---|---|---|
| Endless driver repair | Repeated speculative rewrites while established checks remain green | Maintain the regression barrier and require a concrete failing case or changed threat model. |
| Milestone grows indefinitely | Optional components become implicit release requirements | Freeze a minimum scope at kickoff, record optional work separately and review material scope changes. |
| False confidence in test volume | Counts grow with duplicate flags or repeated PASS lines | Count unique cases, actual configurations and independent execution levels separately. |
| Resource exhaustion | Overnight jobs fill build or evidence storage | Estimate from 100 inputs, cap time and bytes, retain failures, stop cleanly and report remaining work. |
| Emulator drift | Timing changes without matching image changes | Pin configuration, compare calibration workloads and retain ROM fingerprints. |
| Hidden target regression | Master success masks a broken Model B build | Keep a minimum Model B fixture in every SDK PR and compare platform-specific results. |
| Integration drift | Parallel PRs propose the same patch or share evidence | Refresh the destination SHA, isolate outputs and revalidate one merge at a time. |
| Hardware or licence dependency | Required machine or legal ROM unavailable | Keep host and CPU paths running. Record the precise unavailable claim and its evidence owner. |

**Already decided by the owner.** Intermediate PRs add one patch. Every milestone remains on its own branch until accepted and merged into main. Every accepted milestone adds one minor. Do not ask the owner to repeat these choices.

**Proposed defaults.** Use one active milestone, short-lived package branches, local tools, one delegated worker at a time where the live routing allows it, independent QA in a separate turn, no unapproved compiler fork, ordinary static memory and existing NMOS compatibility. Treat specific benchmark targets, example sizes, test counts and API names as proposals until recorded at kickoff.

**Decisions requiring an explicit record.** Changing a public ABI or default target, withdrawing a promised route, accepting a material deviation, changing the compiler pin, enabling experimental hardware by default, replacing a golden, promotion to main and any tag or publication. Preserve existing permissions. Continue unaffected work while a decision is outstanding.

## 16. Completion and release checklist

### Before an intermediate PR merges

- [ ] Source branch is based on the intended milestone. Destination is that milestone, with the exact target SHA recorded.
- [ ] Exactly one patch increment in both mirrors. Recheck against the latest destination even after review.
- [ ] Scope, expected behaviour, observed results, independent controls, first failure and corrections recorded.
- [ ] Unavailable tests and known limitations visible. New tests detect the intended failure. Documentation and installed behaviour agree.
- [ ] No unrequested generated output, private paths, secrets, proprietary ROMs, unrelated edits or automatic recovery cleanup in the diff.
- [ ] All required checks passed for the tested revision. Reviewer and merge authority recorded.

### Before the milestone merges into main

- [ ] Every required package is accounted for by PR, tested revision and evidence. Owner-approved scope changes are explicit.
- [ ] Candidate includes all accepted milestone work. Both mirrors equal the next minor of main with zero patch. The PR source is the dedicated milestone branch.
- [ ] The actual candidate tree was tested after release preparation. Final branch comparison, runner integrity and version CI agree.
- [ ] Full result contains PASS, FAIL, PARTIAL, MISSING, unavailable IDs and integrity disposition. Every unexpected difference is explained.
- [ ] Golden comparison, supported machine evidence, installed consumer run, benchmarks, rollback instructions and release notes are attached where applicable.
- [ ] Independent QA verdict and owner acceptance identify the exact candidate and main base. A changed candidate or conflicting main update requires revalidation.
- [ ] No release-blocking issue remains. Promotion occurs only by authorised PR merge.

### After the merge

Verify main's resulting tree against the approved merge result, version mirrors, installed version and smoke checks. Record the actual merge SHA and any difference between reviewed and merged trees in the PR or external evidence ledger. Avoid creating an extra version bump just to describe the merge. Keep failed recovery paths available. Start the next milestone only from verified main. Never manufacture historical tags.

## 17. Appendices

### Appendix A • Tested M9.1 pilot

This standalone fixture was built and run during preparation of this plan in a scratch directory outside the repository. It is a prototype for a test, with no change to the compiler or the tracked tree.

```c
#include <stdint.h>
#include <bbc/mos.h>

static volatile uint16_t a = 60000u, b = 10000u, one = 1u;
static volatile int16_t neg = -1;
static volatile uint8_t byte = 255u;
static void emit(uint16_t x) {
    for (int shift = 12; shift >= 0; shift -= 4)
        oswrch((uint8_t)"0123456789ABCDEF"[(x >> shift) & 15u]);
}
int main(void) {
    oswrch('Q');
    emit((uint16_t)(a + b));
    emit((uint16_t)(neg < one));
    emit((uint16_t)(byte + 1));
    oswrch('!');
    return 0;
}
```

| Expression | Independent derivation | Hex digits |
|---|---|---|
| a + b | 70,000 reduced modulo 65,536 is 4,464 | 1170 |
| neg < one | Signed −1 converts to unsigned 65,535 for this comparison, so the result is false | 0000 |
| byte + 1 | 255 promotes to 16-bit int before addition, giving 256 | 0100 |

The complete stream is `Q117000000100!`, exactly 14 ASCII bytes with no trailing newline. Verify the frame independently from the execution stop condition. The program uses the compiler's own output routine to encode results, so isolate a suspected formatting failure by inspecting the computed values before emission.

| Optimisation | Explicit -flto payload | Explicit -fno-lto payload | Observed stream |
|---|---:|---:|---|
| -O0 | 559 B | 569 B | Exact on both |
| -O2 | 448 B | 448 B | Exact on both |
| -Os | 535 B | 535 B | Exact on both |

**Reproduction method.** Use a new working directory for each combination. Supply the absolute driver path and compile the source as `pilot.c` with `-mtarget=model-b -mmode=7 -O2 -flto pilot.c -o pilot.bin`, varying the two switches as shown. Read `__after_main` from `pilot.elf` with the pinned llvm-nm. Confirm the intended symbol exists exactly once. Load the raw binary at &1900 into a fresh py65 1.2.0 NMOS MPU with PC set to &1900. The prototype captured A on entry to &FFEE and simulated RTS by popping the saved word and adding one. Stop when PC reaches the recorded post-main symbol. Treat BRK, missing completion or 200,000 exhausted steps as a failure. Productionise the adapter with bounded memory, unrecognised-call detection, independent tests for the trap and explicit exit reasons.

The pilot verifies these three observations on a CPU model. It does not execute the MOS service, demonstrate a physical machine return, measure real cycles, qualify an optimiser or replace the machine tests. The source, expected bytes and observed sizes are included so the first implementer can tell immediately whether a different result needs investigation.

### Appendix B • Evidence and handover examples

Example observation fragment for one logical comparison. Attach it to a full §3 run manifest. This fragment alone is insufficient for release evidence.

```json
{
  "schema": 1,
  "work": "M9.1",
  "case": "promote-u8-255-plus-one",
  "target": "model-b",
  "mode": 7,
  "requested_flags": ["-O2", "-flto"],
  "engine": "py65-1.2.0",
  "evidence_level": "C",
  "expected_ascii": "0100",
  "observed_ascii": "0100",
  "frame_ascii": "Q117000000100!",
  "completion": "__after_main",
  "verdict": "PASS"
}
```

**Progress entry template**

- Work ID, branch, base and candidate SHA, version before and after, PR destination.
- Requirement, selected scope, sources inspected and previous behaviour.
- New behaviour, file list, public contract, deviations and rejected alternatives.
- Reproduction command, prerequisites, run ID, raw evidence location and independent expected result.
- Unique cases, attempts, executed configurations, unavailable IDs, failures, integrity and first failing seed.
- Payload, RAM, stack, timing and golden deltas where relevant.
- Independent QA verdict, new probes, open risks, owner decisions and next safe command.

**QA handover.** Supply the candidate, base, public claim and reproduction entry point. Ask QA to derive expectations independently, run at least one positive and one negative outside the implementer's selection, check that the test fails for the intended reason, and report discrepancies before seeing the implementer's verdict. Keep the original failing evidence after a correction. If independent QA cannot run, label self-review accurately and leave the QA gate open.

**Milestone acceptance summary.** Begin with the proposed main version, candidate SHA, base SHA, branch and decision requested. List included PRs in order, scope delivered, excluded claims, unresolved observations and rollback. Include a table with requirement, evidence ID, execution level, verdict and reviewer. End with one recommendation — accept, hold for evidence or return for correction.

### Appendix C • Commands at the inspected revision

Run from the repository root. Inspect current help first if the checkout differs. No command here authorises a remote write. The initial inventory is read-only.

```sh
git status --short --branch
git rev-parse HEAD
git branch --all
git log -1 --format='%h %s'
git config --get core.hooksPath
git grep -n 'BEEBCC_VERSION' -- driver/beebcc.py
git grep -n '^VERSION' -- Makefile
tail -n 90 docs/progress.md
sh tests/m3/run-m3-suite.sh --all --list
```

Confirm the expected pre-commit hook, local prerequisites and licence restrictions before development. A missing Git configuration value may return 1. Inspect existing hooks before changing local settings. Validate each referenced disk, ROM and image before emulator launch. Use only locally authorised assets. Check the README against the actual user interface before every push.

The commands below serve different purposes. Run them separately, retaining each verdict. Do not run them concurrently in the same working tree. Read the runner's current evidence-location rules before repeating a suite.

```sh
make doctor
make smoke TARGET=model-b MODE=7 OPT=-Os
sh tests/m3/run-m3-suite.sh --legs host-oracles,m1-manifest
make bench WORKLOADS="sieve crc16"
make test TARGET=model-b
make test-all TARGET=model-b
sh tools/release-gate.sh --build-only
sh tools/release-gate.sh
```

At the inspected revision `make test` selects 21 earlier legs. The full suite selects 36. Use the live list after additional legs are wired. The fast release gate has a different scope from the full M3 suite. For a replay, use the recorded ID and evidence file with `sh tests/m3/run-m3-suite.sh --replay-leg "$leg" --replay-record "$record"` after verifying both variables. Preserve the first run.

For an intermediate PR, a local arithmetic check using the existing checker can be run against a verified local target tip. Replace the branch name for later milestones. Ensure the local ref really is the latest destination.

```sh
base=$(git rev-parse --verify 'refs/heads/milestone/m9^{commit}') &&
python3 tools/check-version-bump.py --repo-root . \
  --main-driver "$base:driver/beebcc.py"
```

This invocation checks arithmetic and the candidate mirror. It does not enforce PR routing or patch-only policy at the inspected revision. For the final promotion compare to the verified main base. Use the expanded checks from §2.2 when available.

### Appendix D • Source map and confidence

The source snapshot is [scottjmoore/BEEBCC at fa05147](https://github.com/scottjmoore/BEEBCC/tree/fa05147ec47ddbbaa57fa05274efe98c6d58b8c4). All paths below are relative to that tree.

| Question | First places to inspect |
|---|---|
| What governs this work? | AGENTS.md, PLAN.md, SPEC.md, ABI.md, README.md, docs/progress.md |
| How are versions enforced? | .github/workflows/version-bump.yml, tools/check-version-bump.py, Makefile, driver/beebcc.py |
| What is pinned? | toolchain/pins.md, toolchain/bootstrap.sh, targets/, installed compiler version and binary fingerprints |
| Which language results already exist? | docs/feature-table.md, docs/lib-inventory.md, docs/m2-acceptance-map.md, tests/m2/, tests/host/ |
| What constitutes a suite result? | tests/m3/legs.conf, tests/m3/run-m3-suite.sh, docs/m3-acceptance-map.md, docs/m8-partial-dispositions.md |
| Where are memory and platform assumptions defined? | docs/memory-guide.md, targets/platform/bbc/, lib/include/bbc/, lib/src/, docs/hardware/ |
| How are timings and output safety tested? | bench/README.md, bench/workloads/, tests/driver/run-fs-safety.sh, docs/decisions/0018 and 0019 by number |
| What constitutes release readiness? | docs/m8-support-matrix.md, docs/m8-release-evidence.md, tools/release-gate.sh, Makefile |

The four artifact rebuilds and six pilot runs are direct observations for this plan. Earlier release totals and historical benchmarks provide context. No fresh full-suite, physical-machine or future milestone pass is implied. The proposed work is complete only when the relevant evidence exists and the owner accepts the milestone.

