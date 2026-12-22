# BeebCC — C cross-compiler and SDK for the BBC Micro family

**Revision 5 · 21 December 2026 · Implementation plan — M0–M8 CLOSED; v1.0.0 SIGNED OFF + tagged (activation 2026-12-21); branch governance live**

BeebCC is a working name. M0–M8 are CLOSED with recorded evidence (docs/progress.md; decisions 0001–0016). The `v1.0.0` tag was withdrawn 2026-12-21 (owner: not yet comfortable labelling it 1.0) and RE-TAGGED at sign-off the same day — activation = branch governance (main locked, PR-only merges, version-bump CI on PRs). Release content and evidence stand (release notes: docs/release-notes-1.0.0.md; support matrix: docs/m8-support-matrix.md). Version strings track merges (+0.0.1 per merge; untagged — next-tag decision is the owner's; the queued suite rerun landed 2026-12-22: PARTIAL verdict + CLEAN integrity). Repo PUBLIC (owner decision 2026-12-21: no serious risks). Post-1.0 work proceeds under the §13 queue (soft-float Phase 1 CLOSED with owner delta sign-off; Tube IPC contract; paged ROM + language tooling delivered). The §5/§7 checklists are checked off (milestone evidence recorded); §12 release criteria are met (M8 closed). Commands describe the implemented interface — README.md is authoritative for usage.

## 1. Product and first decision

Build a Linux-hosted C toolchain that turns ordinary C and assembly into small, reliable BBC programs. A developer should be able to select a machine and screen mode, produce a runnable disk, inspect exactly where the program fits and reproduce a failure in an emulator.

**Start with a BBC platform port of LLVM-MOS.** Reuse Clang, the MOS backend, assembler, object format, linker, archiver and suitable SDK components. Keep the first BBC changes in platform configuration, startup, libraries, tests and packaging. The first decision is whether the pinned toolchain can satisfy the BBC memory and calling conventions at an acceptable cost.

The highest-risk early question is whether a useful C program can coexist with MOS using only the 32 bytes of zero page at `&70–&8F`. Test that before designing a new ABI or extending the language.

### Scope of 1.0

- A tested Model B and Master 128 SDK, with a named Acorn 6502 second processor configuration as the third release target.
- A documented freestanding C environment, MOS bindings, compact library, mixed C and assembly examples, memory reports and DFS disk creation.
- Explicit Master shadow display and sideways data operations. Native execution under the existing Tube operating system.
- Reproducible Linux x86-64 distribution, developer documentation and automated regression tests.

Ship Model B previews as soon as they are useful. If a later profile cannot qualify, publish the narrower support matrix with that profile marked experimental. Record the scope change in the release decision.

**Deferred work** includes a new frontend or general optimiser, a second object format, automatic code banking, general C interrupt handlers, dynamic Tube loading, custom RPC, a hosted C library, self-hosting, C++ qualification and a size-optimised soft-float runtime (§13.1).

## 2. Target contracts

Each target manifest must identify the machine, legal CPU instructions, MOS and filing system, ROM identifiers, Tube state, entry method, display, load and execution addresses, zero-page ownership, stack budgets and memory exclusions. Record tested combinations individually.

| Profile | First configuration to qualify | Limits |
|---|---|---|
| `model-b` | 32 KiB Model B, NMOS 6502, MOS 1.20, named DFS ROM, Tube disabled | Start with MODE 7. Add MODE 2 to expose tight memory budgets. |
| `master128` | Master 128, 65C12, MOS 3.20, DFS, Tube disabled | First run the NMOS subset. Qualify CMOS output separately. Add MOS 3.50 as a separate test row. |
| `tube-6502` | One original Acorn 6502 Second Processor with 64 KiB and a recorded host, host software and client ROM | Use the normal client application model. Establish the client memory map independently. |
| Later profiles | Model A, B+ 64/128, Master Compact, Master Turbo and other Tube clients | Require separate memory, loading and hardware tests for each model. |

The B+ uses an NMOS 6512A. Never infer CMOS support from shadow RAM. The Master 65C12 needs an explicit supported instruction list. Check what the selected backend CPU actually emits. Exclude undocumented instructions and unsupported CMOS variants, including instructions that other 65C02 implementations add.

Use one canonical spelling per option. Initially derive CPU selection from the target. Reject incompatible overrides. Addresses in prose use Acorn hexadecimal notation. C and manifests use `0x`.

## 3. Project structure and build interface

| Path | Responsibility |
|---|---|
| `PLAN.md`, `SPEC.md`, `ABI.md` | Roadmap, supported language and machine contracts, assembly interoperability |
| `docs/decisions/`, `docs/hardware/` | Evidence, rejected alternatives, ROM references and unresolved discrepancies |
| `toolchain/` | Pinned LLVM-MOS compiler and SDK revisions, checksums, bootstrap and any small patches |
| `driver/`, `targets/` | Driver, validated manifests, SDK platform files and linker scripts |
| `crt/`, `include/bbc/`, `lib/` | Startup and exit, public headers, MOS bindings and platform services |
| `tools/` | Disk builder, standalone disc packaging tool (`beebdisc`, decision 0008), map validator, execution adapters and report generator |
| `examples/`, `tests/`, `bench/` | User programs, automated correctness fixtures and performance workloads |
| `build/`, `artifacts/` | Ignored local build products, logs, maps, traces and release evidence |

Use a small Python 3 driver initially. Keep compilation, linking, disk packaging and emulator execution separate so each can be diagnosed in isolation. Prefer existing SDK platform mechanisms to a permanent compiler fork. Use the existing beebasm workflow for independent assembly fixtures. Assemble linked code with a tool that produces compatible relocatable objects.

### Proposed developer interface

```sh
beebcc -mtarget=model-b -mmode=7 -Os hello.c -o hello.ssd
beebcc -mtarget=model-b -mmode=2 -Os sprite.c -o sprite.bin
beebcc -mtarget=master128 -mmode=2 -mshadow -O2 demo.c -o demo.ssd
beebcc -mtarget=tube-6502 -Os sieve.c -o sieve.ssd
```

Support separate compilation, `-S`, `-c`, include paths, defines, dependency files, warnings, `-Werror`, verbose commands and linker maps. Keep the linked symbol-bearing artifact, listing, raw image, disk metadata and machine-readable memory report alongside a disk build. Explain unsupported options and exit nonzero. Never leave a stale output looking like a successful build.

**Disc format is user-selectable, independent of the machine target** (decision 0007): DFS (`.ssd`) and ADFS (`.adl`) are available for every target via `-mfs=dfs|adfs` and the matching extension. The target manifest's `filing_system` names the native/default filing system (driver default + note), not a restriction. ADFS and DFS are not strictly Master/ADFS and BBC/DFS — the Master uses both, and a Model B with the correct ROMs and 1770 controller can use both; the driver notes the hardware requirement for a non-native combination rather than rejecting it. Boot chains are format-driven (`.adl` ⇒ `*ADFS` prefix); load/exec addresses stay target-driven (memory map is orthogonal to disc format).

### Proposed repository commands

```sh
make doctor
make bootstrap
make smoke TARGET=model-b MODE=7 OPT=-Os
make test TARGET=model-b
make bench TARGET=model-b
make release-check
```

Implement commands as their milestones arrive. Report missing tools, ROMs or test machines as explicit unavailable results. After bootstrap, builds and tests should work offline. Keep local paths and ROMs outside version control.

## 4. M0 — Prove the architecture

**Deliverable** — `docs/decisions/0001-toolchain.md`, pinned versions, reproducible probes and a measured comparison. Time-box the initial investigation to one working week, then record the evidence and unresolved risks.

1. Inventory the actual repository, installed compilers, available B-Em and beebjit builds, disk tools and user-supplied ROMs. Record hashes and versions. Run an independent assembly control from disk before testing C.
2. Inspect the pinned LLVM-MOS SDK for an existing BBC platform and reusable components. Extend any suitable port. Otherwise create the smallest platform configuration using the SDK porting guide.
3. Build a leaf function, nested calls with stack locals, a pointer-copy loop and a 16-bit divide. Inspect symbols, runtime helpers, assembly, zero-page placement and stack use at `-O0`, `-O2` and `-Os`.
4. Link a tiny MOS output program using exactly `&70–&8F`. Exercise both direct output and a C call across an assembly wrapper. Verify MOS and DFS still work after exit.
5. Compile equivalent defined workloads with vbcc and cc65 where the installed versions support them. Document configuration differences and missing capabilities. Use hand-written assembly as a size and cycle reference.
6. Record total loaded bytes, runtime overhead, BSS, zero-page ownership, stack high-water marks, cycles over identical regions and output correctness. Keep failing probes.

**Decision rule.** Continue with LLVM-MOS if it can produce legal NMOS code, link within the selected profile, execute correctly and explain its workspace use. If the portable budget fails, identify the exact symbols responsible, try an SDK or runtime placement change and test a separate standalone profile. Document any loss of BASIC compatibility. If architecture changes remain necessary, compare the cost of a narrow upstream patch, a different backend and a custom implementation before committing to one.

A standalone success cannot qualify the BASIC-compatible profile. Poor performance on one kernel warrants investigation before replacing the backend.

## 5. M1 — First runnable Model B disk

**Goal** — boot a DFS disk in MODE 7, run the following program and return cleanly through the documented entry path.

```c
#include <stdint.h>
#include <bbc/mos.h>

static const char message[] = "Hello from BeebCC!";

int main(void)
{
    for (uint8_t i = 0; message[i] != '\0'; ++i)
        oswrch((uint8_t)message[i]);

    osnewl();
    return 0;
}
```

### Implementation order

1. Create a fixed Model B manifest. For the first fixture require a compatible DFS configuration, MODE 7 and load base `&1900`. Define the launch and return contract before writing startup.
2. Place startup first. Set the required decimal flag state, initialise the software stack, arrange initialised data and clear BSS. Preserve the caller's return path. Use separate tests for multiple initialised objects and zero-filled arrays.
3. Implement ABI-correct OSWRCH at `&FFEE` and OSNEWL at `&FFE7`. Inspect the generated call sites and preserve required registers and compiler workspace.
4. Link a raw image, write DFS load and execution metadata, add a tested boot option and `!BOOT` sequence. Confirm the disk catalogue with an independent reader.
5. Automate cold boot, timeout, output collection and return detection in B-Em and beebjit. Capture the program's character stream separately from the boot banner and command echo. Use screenshots as supplementary evidence.
6. Execute a second command after return and repeat the program. Retain maps, listings, traces, exit status and timings for every run.

### Acceptance checklist

- [x] All six emulator and optimisation combinations complete at `-O0`, `-O2` and `-Os`.
- [x] Exact message and MOS newline observed once per invocation. The next command completes.
- [x] Startup fixtures verify initial values, BSS clearing and a clean second invocation.
- [x] Executed instructions and decoded executable sections obey the NMOS allowlist. Embedded data is excluded from instruction decoding.
- [x] Application zero-page writes stay within the declared range. Attribute normal MOS writes separately.
- [x] Linker rejects deliberate zero-page and main-memory overflow fixtures.
- [x] An incompatible memory configuration is refused before the payload can overwrite live memory.
- [x] A clean checkout can reproduce the disk and test report using documented dependencies.

## 6. Memory and loading rules

### Model B

The application occupies a declared interval between its load base and the first excluded address. The hardware stack at `&0100–&01FF`, MOS vectors and workspace, filing system, display memory and any resident loader have independent owners. Never treat all RAM below the screen as available.

These examples assume a compatible load base of `&1900` and a conventional non-shadow display. Capacity includes code, runtime, data, BSS, heap and reserved software stack.

| Mode | Exclusive ceiling | Capacity in bytes | KiB |
|---|---|---:|---:|
| 0, 1, 2 | `&3000` | 5,888 | 5.75 |
| 3 | `&4000` | 9,984 | 9.75 |
| 4, 5 | `&5800` | 16,128 | 15.75 |
| 6 | `&6000` | 18,176 | 17.75 |
| 7 | `&7C00` | 25,344 | 24.75 |

**master128 exception (ADR 0005, owner directive 2026-12-18):** the
Master relocates the disc workspace, so its flat-profile payloads load
and execute from `&E00` — MODE 7 capacity is `&7C00 - &E00` = 28,160 B
and MODE 2 is `&3000 - &E00` = 8,704 B (+2,816 B over the table); the
table above stays correct for model-b (`&1900`).

**Shadow modes 128..135 (Master 128 only, owner directive 2026-12-18):**
MODE 128..135 = MODE 0..7 with the screen in LYNNE RAM (MRM "Shadow
Screen" — screen memory separate from the main area, more room for
programs; "the BASIC variable HIMEM will always have the value &8000
when LYNNE is used", MRM:1179). Exclusive ceiling `&8000`; master128
(`&E00`) capacity = 29,184 B (+1,024 over MODE 7's 28,160). model-b
rejects 128..135 (no shadow hardware — same rule as `-mshadow`).
Driver accepts `-mmode=0..7|128..135`; the boot script `MODE {n}` is a
valid Master command (beebjit-qualified, MOS 3.20). `-mshadow`
(shadow-screen API selection) is orthogonal — the combination is valid.

**Before loading**, a launcher outside the payload range must check the actual OS high-water mark and screen boundary using documented MOS calls, including OSBYTE `&83` and `&84` where applicable. Set the intended mode before final validation. Prove that loading cannot overwrite the active launcher, its return path or live workspace. If a raw image relies on a preconfigured machine, publish those preconditions. An entry-point check alone comes too late to protect the load.

At link time, assert non-overlap of all live sections and reservations. Report file size separately from runtime footprint. Count each byte once within each address space, including alignment and any simultaneous data copies. Print the failing interval, excess bytes and largest contributors on overflow. Reject a mode change that would overlap live memory through the SDK's checked mode API. Document the risks of bypassing it through direct VDU output.

### Zero page and stacks

| Profile | Candidate workspace | Conditions |
|---|---|---|
| Portable host | `&70–&8F`, 32 bytes | Reserve for this program explicitly. Coordinate with other machine-code routines. |
| Standalone host | `&00–&8F`, 144 bytes | Only under a verified language replacement or preservation contract. |
| Tube client | Defined per client | Verify client OS, language and runtime reservations before allocating. |

For the portable experiment map `__rc0` through `__rc31` to `&70–&8F` using the SDK's supported linker definitions. Assert endpoints, pair layout and absence of extra allocations. The 32 bytes leave no spare space for independent scratch. Inspect runtime objects and wrapper code as well as C symbols. Do not count the software stack pointer twice if it already occupies ABI registers.

Budget page-one return addresses, nested MOS calls and interrupt headroom separately from the RAM-based C stack. Measure both with debug instrumentation. For recursion and indirect calls, publish unknown bounds and require explicit test budgets. Begin with the heap disabled. Enable it only within a declared region with tested exhaustion behaviour.

## 7. M2 — Language, ABI and core SDK

Adopt the pinned LLVM-MOS ABI unless M0 demonstrates a specific blocker. Record the compiler and SDK pair together. Generate layout probes and run them on target before freezing `SPEC.md` or publishing binary compatibility.

| Property | Intended baseline |
|---|---|
| Language | C99 core development profile with tested C11 features, freestanding environment |
| Integer widths | 8-bit byte, 16-bit short and int, 32-bit long, 64-bit long long |
| Pointers | 16-bit ordinary data and function pointers in the flat model |
| Size and differences | Verify 16-bit size_t and ptrdiff_t, signedness and usable ranges |
| Representation | Little endian, compiler-defined plain char signedness recorded explicitly |
| Optional facilities | Document actual support and link costs for floating point, VLAs, atomics and wider arithmetic |

Publish a feature table distinguishing frontend acceptance, available runtime helpers and tested support. Avoid a full standards-conformance claim until justified. Keep ordinary pointers stable. Express zero-page placement through a tested SDK attribute or macro. Use explicit handles for banked data.

### ABI and runtime deliverables

- [x] Document argument and return locations, saved state, stack direction, alignment, software stack pointer, decimal mode, flag assumptions, structures, variadic calls, callbacks and inline assembly clobbers.
- [x] Exercise C calling assembly and assembly calling C across separately compiled files and mixed optimisation levels. Catch incompatible ABI or target metadata at link time.
- [x] Test signed and unsigned conversions, shifts, division, array indexing, pointer differences, unions, structure layout, bit fields, function pointers, static locals and multiple translation units.
- [x] Implement OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE and OSGBPB incrementally. Document register results, carry, control blocks, Escape, file errors and cleanup.
- [x] Reuse tested memory and string routines. Add small console I/O, integer formatting and a minimal file example. Keep optional features removable and measure their linked cost.
- [x] Define normal exit, failed initialisation and MOS BRK paths. Restore any claimed vectors and workspace. Test missing files, disk-full conditions, Escape and repeated execution.

Start with assembly wrappers for interrupt-sensitive code. Calling ordinary C asynchronously requires a proven reentrancy contract covering imaginary registers, compiler static storage, both stacks, MOS restrictions and restoration of any changed bank.

## 8. M3–M8 — Qualification and release sequence

| Milestone | Deliverable | Exit evidence |
|---|---|---|
| M3 · Correctness | Automated language, ABI, runtime and negative tests | Independent expected results, corruption checks, deterministic failure replay and regression fixtures |
| M4 · Model B preview | Installable Linux SDK with DFS packaging and memory reports | Clean installation builds and runs a MODE 7 file utility and a MODE 2 sprite demo. A deliberately oversized build fails clearly. |
| M5 · Master 128 | Shadow screen and sideways data APIs | Display and CPU mapping verified independently, bank-boundary tests pass, MOS calls still work after restoration |
| M6 · Performance | Repeatable comparisons and selected optimisations | Byte, cycle and stack reports for each benchmark. Correctness suite passes after every change. |
| M7 · Native Tube | Client startup, linker profile and MOS service bindings | Same C calculation runs locally and on the named second processor. Client identity, memory use, output and return are verified. |
| M8 · 1.0 | Versioned distribution, compatibility matrix and release evidence | All release criteria in section 12 pass for each advertised configuration. |

M3 consolidates tests written from M0 onward. Run the relevant subset at every milestone. Repeat M6 measurements for the Tube target once M7 works.

### M5 implementation notes

The Master contains 32 KiB main RAM, 64 KiB sideways RAM, 20 KiB LYNNE, 8 KiB HAZEL and 4 KiB ANDY. The last two areas together form the 12 KiB private allocation. Exclude both from the application allocator.

1. Start with flat Model B-compatible code on the Master. Qualify 65C12 instructions individually, including short branch range and NMOS fallback tests.
2. Separate what the CRTC displays from what the CPU and MOS VDU routines access. Test LYNNE over `&3000–&7FFF` using distinct main and shadow patterns. Keep the switching routine, its callees, active stack, data and interrupt dependencies accessible throughout the transition.
3. Discover banks with OSBYTE `&44` and their allocation modes with `&45`. Respect the existing owner's allocation. Test with missing, occupied and non-contiguous banks. Never assume that all four banks are disposable.
4. Distinguish `*SRDATA` pseudo-addressing from `*SRROM` absolute addressing. Verify OSWORD `&42` control blocks, lengths and boundary behaviour against the selected MOS and dedicated test banks. Establish the mapping experimentally with known patterns before exposing the API.
5. Expose checked read, write and copy functions with explicit lengths and error returns. Keep physical bank IDs separate from logical pseudo-addresses. Verify zero length, final byte, crossing a 16 KiB boundary, rejected overflow and restoration after errors.
6. Demonstrate more than 32 KiB of combined assets using an explicitly provisioned fixture. Read each block back and compare its checksum. Verify keyboard, screen and disk operations afterwards.

Use the existing shadow-screen and sprite fixtures as controls where available. Keep a small independent assembly reference for each mapping operation.

### M7 implementation notes

Start with a conventional application running on the second processor. The host provides I/O. Compile the application once per target with a common source and distinct startup and linker profiles.

- Establish the client OS high-water mark, resident language, available zero page, hardware stack, upper boundary and Tube client workspace for the actual firmware. Produce disjoint linker regions for that configuration.
- Verify filing-system load and execution address encoding with a small known-good binary. Prove which CPU executed it using the client identity or a processor-specific trace.
- Exercise console output, input, file access, Escape and exit through normal services. Test absent and disabled Tube configurations. Prevent an incompatible program silently running on the host.
- Keep host hardware addresses out of client APIs. Do not assume shared RAM, take over Tube registers or replace the normal service protocol in this milestone.
- Use a Tube-capable emulator configuration and confirm on the named hardware. Record unsupported emulator features explicitly.

## 9. Correctness and regression strategy

For every test record source revision, toolchain versions, target manifest, ROM hashes, flags, emulator version, seed, expected result, observed result and execution limit. A timeout, crash or missing output fails the run. Preserve the complete reproduction command and failing files.

| Test family | Independent check |
|---|---|
| Integer operations | Exhaust all 256 input values for unary byte operations and all 65,536 operand pairs for selected binary operations. Use explicit C promotion and narrowing rules. |
| Wider arithmetic | Boundary vectors, seeded random cases and independently computed fixed-width answers |
| Language features | Small focused fixtures plus applicable GCC torture and LLVM tests after reviewing licences and assumptions |
| Generated programs | Constrained Csmith cases with recorded seeds and defined behaviour under the target data model |
| ABI and workspace | Assembly callers with known register patterns, stack guards and checks around MOS calls |
| Volatile I/O | Bus traces for read and write order, duplicate accesses and NMOS versus CMOS read-modify-write behaviour |
| Placement | Linker assertions, deliberate exhaustion cases and runtime sentinels around writable regions |
| Integration | Cold boot, warm rerun, invalid configuration, file errors, Escape, clean return and hardware smoke tests |

Avoid undefined signed overflow, invalid shifts and host-width assumptions in reference code. Use an explicit target-width oracle when native Linux C would promote operands differently. Optimisation-level agreement is useful secondary evidence. A mismatch must be reduced to a regression test with a justified expected result.

**Test cadence**

- Every change runs fast unit checks, linker failures and Model B smoke tests. Changes to a target also run its own integration tests.
- Nightly runs cover supported optimisation levels, mixed objects, random seeds and the full available emulator matrix.
- Release candidates repeat clean builds, replay all failures, run real-machine smoke tests and archive results. Do not count skipped tests as passes.

## 10. Performance policy

Start with existing `-O0`, `-O2` and `-Os` settings. Evaluate `-Oz`, `-O3` and link-time optimisation only after verifying the pinned toolchain and running the correctness suite. Choose the default from the measurements. Preserve an unmodified LLVM-MOS baseline to isolate the effect of BBC-specific changes.

| Workload group | Examples | Metrics |
|---|---|---|
| Arithmetic | Sieve, CRC16, multiply, divide, fixed-point Mandelbrot | Cycles per result, code and helper bytes |
| Data movement | Copy, fill, pointer traversal, sort | Cycles per byte, alignment sensitivity, stack peak |
| Graphics | MODE 2 sprite, MODE 4 tile, line drawing, MODE 7 scroll | Cycles per frame, screen checksum, footprint |
| Platform | MOS character output, DFS block read, sideways copies, Tube transfers | End-to-end elapsed cycles, payload throughput and setup overhead |

Specify inputs, output checksums, address alignment, timing boundaries, interrupt policy and emulator settings. Measure the computation separately from startup and I/O. Compare like-for-like variants, including the same algorithm, display mode and integer widths. Report unavailable competitors honestly. Use hardware timing to check representative emulator results.

Prioritise unused-library removal, zero-page pressure, addressing modes, call overhead, branch layout and unnecessary loads. Distinguish estimated instruction costs from measured machine cycles. Branch direction, page crossing, I/O wait states and interrupts can alter totals. Review final linked assembly before adding backend passes.

**Initial regression policy** — reject incorrect results, memory overflow and broken ABI contracts. Flag any loss of fit or a reproducible increase above 5% in cycles or loaded bytes for review. Show absolute and relative changes. Allow a documented trade-off for size versus speed when the target still fits. Revisit the threshold after measuring noise.

## 11. Working rules for OpenCode

1. Read the repository instructions, this plan, current contracts and last milestone report. Inspect existing tools and fixtures before creating replacements.
2. Work on the earliest incomplete milestone. Implement the smallest runnable change with a test. Keep architecture changes separate from unrelated cleanup.
3. Run the relevant commands and log actual outcomes. If a tool is missing, record the gap, use another valid route where possible and continue independent checks.
4. Keep the build local. Avoid unpinned network dependencies, hard-coded home directories and committed proprietary ROMs. Keep generated files out of source directories.
5. Preserve failing cases. Change an expected result only with independent evidence and a recorded explanation.
6. If using the optional single QA subagent, give it the public contract and reproduction steps. Have it test independently and report failures. The primary implementer owns fixes and retesting.
7. Update `docs/progress.md` with the milestone, changed files, exact commands, passing, failing and unavailable cases, memory and cycle deltas, remaining risks and next action. Check off work only when its evidence exists.

**Current implementation task** — post-1.0 queue (§13). M0–M8 CLOSED; v1.0.0 SIGNED OFF + re-tagged 2026-12-21 (activation: branch governance live — main locked, PR-only merges, version-bump CI); repo PUBLIC (owner: no serious risks). Version strings merge-tracked (+0.0.1 per merge; untagged — next-tag decision is the owner's; queued suite rerun landed 2026-12-22: PARTIAL verdict + CLEAN integrity). §13.3 paged ROM: Phase 1 closed + WP3 language-ROM tooling DELIVERED (decisions 0012/0014). §13.1 soft-float: Phase 1 CLOSED (P1+P2 complete 2026-12-20; owner declared-delta sign-off 2026-12-21) — remaining: optional ZP dynamic probe (integration-suite rerun landed 2026-12-22: PARTIAL verdict + CLEAN integrity — see progress.md). §13.2 Tube IPC: contract only (decision 0011). External code review: waves 1–3 COMPLETE. Self-relocation `-mrelocate` package landed (full wave PASS). M0 decision rule passed (decision 0001); milestone history in docs/progress.md.

## 12. Release criteria

- [ ] Every supported profile identifies exact CPU, ROM, filing system, display, loader and execution conditions. Publish experimental and unsupported configurations separately.
- [ ] All required tests pass on the declared matrix. No known unresolved wrong-code, workspace corruption, ABI, data-loss or loading defects affect supported usage.
- [ ] At least one documented real-machine run per supported hardware profile covers loading, execution, output, recovery and exit. Emulator-only profiles remain labelled experimental.
- [ ] An independent clean Linux installation can build and run the examples offline after dependency preparation. Compare two clean builds of the same input and explain or remove any binary differences.
- [ ] Provide versioned tools, headers, libraries, checksums, source revisions, licence notices, installation and removal instructions, a quick start, ABI reference, memory guide, troubleshooting notes and migration policy.
- [ ] Include a sample listing, symbol map, memory report, benchmark report and instructions for reproducing every release test. Document the minimum information needed for a bug report.

## 13. Post-1.0 research

| Order | Experiment | Evidence needed to proceed |
|---|---|---|
| 1 | Linker-managed banked data | Explicit handles prevent stale pointers. Placement reports and boundary tests cover all allocations. |
| 2 | Banked executable code | Resident trampolines survive nested calls, callbacks, interrupts and errors. Unsupported pointer escapes are diagnosed. |
| 3 | Static Tube RPC — extended design in §13.2 (client→host launch + concurrent-program IPC) | Build paired images with registered functions, bounded copied buffers, timeouts and reset recovery. Demonstrate a workload faster than local execution including transfer costs. |
| 4 | Dynamic function loading | Prove dependency closure, relocation, ABI versioning, code and data bounds, client recovery and coexistence with MOS services. |
| 5 | Soft-float runtime — 32-bit `float` + 64-bit `double` (§13.1) | Phase 0 probe evidence: full libcall enumeration, ABI slot measurement, per-helper baseline cost. |
| 6 | 16KB ROM image support (§13.3) | Phase 0 evidence: the ROM image format from documentation (NAUG/UG/MRM), emulator ROM loaders, owner hardware configuration. |

Treat the standard Tube as a communications link. Ordinary pointers have meaning only in their originating address space. Do not assume a client fault can be trapped and returned as an error. Model a hung client and failed transfer explicitly. Keep RPC optional even if it succeeds.

### 13.1 Soft floating point — phased implementation plan (float/double)

Owner directive 2026-12-18. Goal: 32-bit `float` and 64-bit `double`
support via a standalone, modular, fast-path soft-float runtime. No
implementation code yet — this section is the contract for future work.
The pinned toolchain already links a full-IEEE soft-float set (evidence
below); this plan replaces/augments it with routines sized for the BBC.

**Hard constraints (owner).** (1) No BBC BASIC ROM calls — standalone
runtime library. (2) Strict, fixed scratchpad budget that collides
neither with the `__rc0`–`__rc31` imaginary registers nor with MOS
zero-page usage. (3) Small footprint + modularity — every libcall in
its own assembly unit/section so the linker dead-strips unused
routines: a `float`-only program pays zero bytes for `double`, and a
program using only `+`/`-`/`*` must not link division. (4) LLVM
compatibility — standard IEEE-754 `binary32`/`binary64` bit layouts in
memory so APFloat constant folding and the Clang frontend work without
patching LLVM. (5) Fast-path optimisation — flush subnormals to zero,
simplified NaN/Inf handling (optional fast-math mode), fast
unpack/repack into byte-aligned working registers (no repeated
cross-byte bit-shifting), optional 65C02 paths (Master) with clean
NMOS 6502 compatibility (Model B). (6) A compiler switch enforcing
float-only and disallowing double — owner directive 2026-12-18,
designed in §6 below.

**Evidence baseline (measured 2026-12-18).**

- Emitted libcalls (probe TU, `-O0 -fno-lto`): `__addsf3 __mulsf3
  __divsf3 __floatsisf __fixsfsi __adddf3 __muldf3`. Full enumeration
  (all operators/conversions, `-O0/-O2/-Os`, volatile inputs) =
  Phase 0.
- APFloat folding works out of the box: `1.5f + 2.5f` → 0 calls at
  `-O1` — constraint (4) holds with no LLVM patch (platform runtime
  only, per §1).
- Helpers live in `mos-platform/common/lib/libcrt.a` +
  `libclang_rt.builtins.a` (bbc `libc.a` has no FP symbols): the full
  IEEE set — sf3/df3 arithmetic, sf2/df2 comparisons (`__cmpsf2`
  form), all int↔float conversions, `__extendsfdf2`, half-float
  extends, `__fe_getround`/`__fe_raise_inexact` exception machinery,
  di helpers. Existing cost: **13,423 B** delta double-only (Os
  12,962 B; `docs/feature-table.md`); wider-arith di helpers 2,888 B.
- Zero-page ownership: the portable profile owns exactly `&70–&8F` =
  `__rc0`–`__rc31` (link.ld zp region LENGTH=0; `-mlto-zp=0`;
  `ASSERT __rc31 == 0x8F`; §6: "no spare space for independent
  scratch").
- NAUG §2.10 (verbatim, `references/New_Advanced_User_Guide.txt`):
  `&70–&8F` is BASIC's user reservation ("the only zero page locations
  that a user program … should use"); **`&0–&6F` is BASIC's zero-page
  workspace, "available to the machine code program if BASIC is not
  required while the code is running"** — the NAUG-sanctioned basis for
  the optional ZP scratch mode below (matches the §6 standalone-host
  row: verified language replacement or preservation contract).

#### 1. Architecture and ABI integration

Float/double need **no ABI change** — they fit the measured CC_MOS
rules (ABI §1); Phase 0 confirms each by measurement:

| Surface | Mapping (ABI §1 rules) |
|---|---|
| `float` (4 B) arg/return | ≤4 B aggregate rule → register-pool scalarization (A/X/`__rc2`/`__rc3`) by value and by return |
| `double` (8 B) arg/return | ≥5 B rule → pointer RS1 (`__rc2`/`__rc3`) by value (caller-managed memory); return via hidden sret pointer (callee returns void) at the C↔asm boundary |
| Internal libcalls | Signatures/return shapes fixed by CC_MOS — the runtime must match exactly what clang emits (call-site listings; uint64-shaped returns may use the A/X/`__rc2`..`__rc7` register form — Phase 0 measures which form clang expects) |
| Soft stack | Overflow only — FP signatures fit the pool; no new stack machinery |
| Flags | D=0 contract (crt0 CLD; D callee-saved) — FP code uses `clc`/`adc` chains, never sets D; Y is not an argument slot (ABI C-3) |
| Structs with FP fields | Packed layout (SPEC §5); asm access at packed offsets |

#### 2. Scratchpad — two placement modes, one logical layout

Constraint (2) excludes `__rc0`–`__rc31` and MOS ZP; the portable
profile has zero spare ZP — so the **default mode is RAM**, with an
**optional ZP mode** for profiles that never run a language:

- **Mode RAM (portable / BASIC-compatible — default).** Fixed
  `__fp_scratch` window in `.bss` inside the manifest ram region
  (budget ceiling 48 B, linker-enforced; memory-report row; §9
  placement sentinels). Access: absolute indexed (`LDA $xx,X`, 4
  cycles/3 bytes).
- **Mode ZP (standalone/native option — owner directive 2026-12-18).**
  When BASIC or any other language ROM is not required while the code
  runs, NAUG §2.10 makes `&0–&6F` (112 B, BASIC's workspace) available
  — real ZP scratch (3 cycles/2-byte addressing) for the unpacked
  working registers. Gating: the §6 standalone-host language contract,
  declared in the manifest `zero_page` row; driver spelling
  `-mfp-scratch=ram|zp` (one canonical form; `zp` rejected when the
  manifest does not declare the contract). The exact safe subset of
  `&0–&6F` (NAUG ch.12 memory usage + language-disabled emulator
  probes) is Phase 0 evidence, not assumed.
- **Tube client:** distinct ZP contract (decision 0006 +
  `docs/hardware/tube-client-memory-map.md` §1 zero-page list) —
  evaluated separately, never assumed from the host profiles.
- **Rejected alternative:** the caller-saved rc pool (`__rc2`..`__rc19`,
  14 B, ABI-legal callee scratch) — excluded by constraint (2) and
  fragile (incoming pointer arguments occupy RS slots; LTO
  interaction). Recorded, not used.

Shared logical layout (byte-aligned unpacked fields — mantissa as one
byte per 8-bit digit, so arithmetic loops run on byte boundaries
without cross-byte shifts; `float` and `double` share the window by
time-multiplexing; identical assembly, placement and addressing mode
differ per profile):

| Offset | Size | Field |
|---|---|---|
| +0 | 1 | `sign_a` — operand A sign |
| +1..+2 | 2 | `exp_a` — A exponent (u16; float uses the low byte) |
| +3..+10 | 8 | `mant_a` — A mantissa digit bytes, LE (float 3–4, double 7–8) |
| +11 | 1 | `sign_b` |
| +12..+13 | 2 | `exp_b` |
| +14..+21 | 8 | `mant_b` |
| +22 | 1 | `sign_r` — result accumulator |
| +23..+24 | 2 | `exp_r` |
| +25..+32 | 8 | `mant_r` — 8 bytes (64 bits): clean carry-out / remainder headroom for 53-bit `double` mul/div (owner refinement 2026-12-19) |
| +33 | 1 | `shift_n` — shift/iteration counter |
| +34 | 1 | `round_f` — guard/round/sticky bits + mode |
| +35..+36 | 2 | `tmp1`/`tmp2` |

Total 37 B (well within the 48 B ceiling). Unpack/pack converts IEEE
`binary32`/`binary64` (LE, in RAM/software stack) ↔ scratch window —
memory layout stays standard (constraint 4). Layout is provisional
until Phase 1 measurement.

**Non-reentrancy:** `__fp_scratch` is strictly non-reentrant — FP
operations inside IRQs/event routines are forbidden unless the handler
explicitly saves and restores the scratchpad window (the ABI §4
reentrancy contract; the §13.2 no-OS-calls-in-event-routines rule
applies a fortiori).

#### 3. Runtime library breakdown

`lib/src/fp/` — one assembly unit per libcall; each routine in its own
section and archive member, so existing `--gc-sections` + on-demand
archive extraction dead-strip it (§3 caveat about silently-dropped zp
sections does not apply — FP routines claim no zp section). Zero-cost
fixtures prove constraint (3) per phase.

| Priority | Routines |
|---|---|
| P1 float arithmetic | `__addsf3 __subsf3 __mulsf3 __divsf3` |
| P1 float comparisons | `__eqsf2 __nesf2 __ltsf2 __lesf2 __gtsf2 __gesf2` + unordered (`__cmpsf2` form — exact emitted names Phase 0) |
| P1 float↔int | `__floatsisf __fixsfsi __floatunsisf __fixunsfsi` (target `int` is 16-bit — measured emission uses 32-bit modes + truncate; Phase 0 confirms shapes) |
| P2 double arithmetic | `__adddf3 __subdf3 __muldf3 __divdf3` + comparison set (X=d) |
| P2 double↔int | `__floatsidf __fixdfsi __floatunsidf __fixunsdfsi` (+ di modes `__floatdidf __fixdfdi __floatundidf __fixunsdfdi` if emitted) |
| P2 conversions | `__extendsfdf2` (float→double), `__truncdfsf2` (double→float) |
| Shared helpers | normalization, byte-shift loop, rounding/sticky — own sections, linked only when referenced |
| Out of scope initially | half-float extends (libcrt has them), sqrt/libm, `fe_*` exception machinery (fast path drops it — declared semantic delta) |

**Relationship to the existing runtime:** our definitions override
`libcrt.a` members by archive precedence (a defined symbol is never
extracted from an archive — Phase 0 verifies by measurement); libcrt
stays the fallback for symbols we do not provide. **LTO caveat (Phase
0 must resolve):** the platform config enables `-flto` by default
(mos-common.cfg; SPEC §4 compilation-inspection rule) — under LTO,
LLVM may synthesise libcall references *after* archive scanning, so
archive precedence alone may not reliably pick `libfp.a` over
`libcrt.a`/`libclang_rt.builtins.a`. Phase 0 verifies the override
under `-flto` **and** `-fno-lto`; if precedence fails, decide linker
ordering (`libfp.a` first) or symbol retention (`-Wl,-u` /
`--whole-archive` for libfp) — recorded in the Phase 0 decision. The **declared
semantic delta** vs the existing IEEE runtime (subnormal flush to
zero, simplified NaN/Inf, no exception flags) is a contract change:
SPEC feature-table row + ABI amendment per phase, differential
harness encodes it (Phase 4).

#### 4. Phased roadmap

| Phase | Deliverable | Exit evidence |
|---|---|---|
| 0 — Evidence & freeze (no runtime code) | Full libcall enumeration (probe TU, all operators/conversions, `-O0/-O2/-Os`, volatile inputs); ABI slot measurement (float/double args/returns at the C↔asm boundary; libcall return shapes); override-precedence verification **under `-flto` (platform default) and `-fno-lto`** — §3 LTO caveat; per-helper baseline cost (feature-table method); safe-subset determination for Mode ZP (NAUG ch.12 + language-disabled emulator probes); scratch size freeze | Frozen libcall list; ABI rows [M]; per-phase cost baseline; decision record |
| 1 — float core | P1 set + Mode RAM scratch + linker enforcement + sentinels + zero-cost fixtures (float-only image: zero double bytes; `+`/`-`/`*`-only image: no div section — nm + map + memory-report) + `-mfp=float-only` switch + its positive/negative fixtures (§6) + differential-harness skeleton (host IEEE reference generator + 6502 runner, §9 target-width oracle) | float-only runtime ≤ 2,048 B (initial target, Phase 0-calibrated); differential PASS on normal range; switch rejects double with named symbols |
| 2 — double + conversions | P2 set + shared helpers + di-helper reuse decision (reuse the measured 2,888 B wider-arith helpers vs inline — size/speed measured) | float+double ≤ 5,120 B; differential PASS incl. `__extendsfdf2`/`__truncdfsf2` |
| 3 — Size/speed pass | Table-assisted multiplication; Karatsuba/quarter-square for `double` (optional — complexity/size measured); 65C02 fast paths **gated on a master128 manifest `cpu.rules` extension (owner decision — the current manifest rejects CMOS instructions; model-b stays pure NMOS; CPU is target-derived per §2)** | §10 5% policy honoured; per-routine cycle/byte report |
| 4 — Verification harness | Full differential testing vs host C/IEEE-754: normal ranges + edge cases encoding the declared fast-path semantics (subnormal flush, NaN/Inf policy), rounding contract (nearest-even default), seeded random vectors, emulator matrix (beebjit + B-Em × model-b/master128/tube-6502), representative hardware timing (§10/§12) | Regression fixtures banked; feature-table float row + costs; owner-hardware spot check |

#### 5. Budgets and metrics

- **Size (initial targets, Phase 0-calibrated):** float-only runtime
  ≤ 2,048 B; float+double ≤ 5,120 B; per-routine float add/sub ≤ 256
  B, mul ≤ 384 B, div ≤ 512 B, comparison ≤ 96 B, conversion ≤ 160 B;
  double ≈ 2× float per routine. Existing baseline 13,423 B (double
  only) → target ≥ 60% reduction from modularity + corner-case removal.
- **Cycles:** `bench/` arithmetic-group workloads (fixed input vectors,
  volatile, §9 discipline): float add/mul/div + double add/mul/div
  cycle counts on beebjit; like-for-like vs the existing libcrt
  baseline; §10 5% regression threshold; owner-hardware spot checks on
  representative vectors (§10/§12).
- **Reports:** memory-report + map per phase; feature-table FP rows
  updated per phase; `docs/progress.md` per §11.7.

#### 6. Float-only enforcement switch (`-mfp=float-only`)

Owner directive 2026-12-18. Canonical spelling `-mfp=float-only`
(the `-mfp=` namespace is reserved for the future fast-math value of
constraint 5). Stock Clang has no disallow-double switch for C and
constraint (4) forbids LLVM patches — so enforcement lives at the
driver level, per the repo's link-time-rejection pattern (`-mfs`
mismatch, zp overflow):

- **Symbol verification = the guarantee.** After link, the driver scans
  the final symbol table/map for the double libcall set (`__adddf3`
  `__subdf3` `__muldf3` `__divdf3`, df comparisons, df conversions,
  `__extendsfdf2`/`__truncdfsf2`, df di-mode helpers if emitted). Any
  hit = rejection with the exact offending symbols + nonzero exit
  (never leave a stale output looking successful).
- **Source lint = the diagnostic layer (best effort).** A pre-compile
  pass warns on `double` keywords and double literals (`1.0` without
  `f` — C's default literal type). Lint is advisory; the symbol check
  is the contract. Documented limitation: constant-folded double use
  (`double x = 1.5;`) may leave no libcall symbol — lint covers that
  gap heuristically; the symbol scan catches everything that reaches
  codegen.
- **libcrt fallback interaction:** under the switch, libcrt's df
  members would silently satisfy a stray `__adddf3` reference — the
  symbol scan catches it either way; Phase 1 measures whether an
  explicit link-level exclusion (keeping libcrt df members out) is
  cleaner than scan-only.
- **Fixtures (Phase 1):** positive — float-only program under the
  switch: zero double bytes (nm/map) + zero double symbols; negative —
  `double` use rejected with the named-symbol diagnostic; lint warning
  fixture for the `1.0` literal case.
- **Variadic-promotion caveat:** C's default argument promotions
  auto-promote `float` → `double` in variadic calls (`printf("%f", x)`
  passes a `double`) — that emits `__extendsfdf2` and triggers the
  symbol-scan rejection **by design** (the float-only contract).
  Formatting floats under `-mfp=float-only` must use a dedicated
  non-variadic helper (e.g. `bbc_fmt_f32` — a lib/ gap-fill candidate,
  Phase 1+); the lint layer should flag `%f`/`%e`/`%g` format strings
  under the switch.
- **Target-independent:** same switch for every target (incl.
  tube-6502 — the FP runtime is target-independent).
- **Budget interaction:** the switch is what makes the float-only
  size budget (§5) a guaranteed shape rather than an incidental
  gc-sections outcome.

#### Constraint compliance

| Constraint | Mechanism | Verification |
|---|---|---|
| 1. No BASIC ROM calls | Pure-software runtime; no MOS vectors in FP code | Symbol audit per routine |
| 2. Strict scratch budget | Mode RAM default (linker-enforced 48 B ceiling); Mode ZP only under the §6 language contract; no rc usage | Linker asserts + sentinels + memory-report |
| 3. Dead-strip modularity | One section + one archive member per libcall; existing gc-sections/extraction | Zero-cost fixtures (nm + map) per phase |
| 4. LLVM compatibility | IEEE LE in memory; APFloat folding measured; no LLVM patch | Folding probe (done: 0 calls) + per-phase |
| 5. Fast paths | Subnormal flush + NaN/Inf simplification + byte-aligned scratch + 65C02 phase-3 manifest gate | Differential harness (declared semantics) + §10 metrics |
| 6. Float-only switch | `-mfp=float-only`: post-link double-symbol scan (contract) + source lint (diagnostic) + libcrt df-member handling (Phase 1 measurement) | Positive/negative fixtures (zero double bytes + named-symbol rejection) |

### 13.2 Tube IPC — client→host launch + concurrent-program communication

Owner directive 2026-12-19. Post-1.0 (§1 defers custom RPC). Extends
M7's host→client offload to **bidirectional RPC** (the Tube client
launches code on the I/O host side) and **IPC between two concurrent
programs** (a host BeebCC program ↔ a Tube client program) over the
Tube interface. No implementation yet — this section is the contract
for future work.

**Evidence base (MRM §12 + NAUG §18.7/§18.8 + decision 0006 + M7;
recorded 2026-12-19):**

- Register sets: host `&FEE0–&FEE7`, client `&FEF8–&FEFF` (R1–R4
  STATUS/DATA); four independent bi-directional byte channels with
  one-byte buffering (MRM "Register Locations").
- Channel roles (MRM §12): **R1** = MOS OSWRCH parameters P°H (24-byte
  FIFO) + ESCAPE + parasite-IRQ source (I bit); **R2** = MOS call /
  command data (P°H task request, H°P return); **R3+R4** = filing-
  system fast transfer, *"may be used for high-speed protocols by
  claiming the Tube"* — R3DATA bi-directional fast data (host-
  programmable two-byte mode; DA3/NF3; parasite NMI via M bit), R4DATA
  control (H°P: host writes an action byte → parasite IRQ, reading
  clears it; P°H: control channel requesting R3 block transfers;
  DA4/NF4; parasite IRQ via J bit).
- Host ownership: MOS claim/release at `&0406` — claim = `&C0|ID`,
  relinquish = `&80|ID`; IDs `&0`/`&1`/`&2–&3` cassette/disc/Econet,
  TFS=5, VFS=7, SRM=8, Z80=9, **`&F` = independent manufacturer**
  (NAUG §18.8 + MRM §12) — the documented route for third-party
  high-speed protocols.
- Host operation = **polling** (MRM: the host "will normally poll
  R1STATUS"; the chip's host-IRQ facility, Q bit, is "not used") —
  polling is the documented default; IRQ-driven host service is an
  undocumented experiment.
- Host with Tube active: OSHWM varies (interrogate via OSBYTE `&B4` —
  never assume); host Tube software occupies language workspace; DNFS
  copies Tube software to host pages 4–7 (NAUG §18.7;
  `docs/hardware/tube-client-memory-map.md`).
- Client-side discipline: 0006's "&FEF8–&FEFF NEVER touch" applies to
  MOS-managed BeebCC client programs; the MRM parasite protocol itself
  operates these registers (client startup: wait for data in R2DATA;
  byte `&80` → execute from the R4 type-4 transfer address). An IPC
  client layer is a **separate contract** following the parasite
  protocol — a new decision record is required before implementation.
- Recovery: R1STATUS P bit = parasite reset (active low) — the
  host-side hung-client recovery mechanism (§13: "Model a hung client
  and failed transfer explicitly").

**Design:**

- Two libraries: `tube-host` + `tube-client` (new `lib/tube/` or
  `targets/platform/bbc/` + client-side counterpart for tube-6502):
  - **Host**: claim/release the Tube (`&0406`, ID `&F`); poll R3/R4;
    registration/dispatch table (`fn_id` → host C function); bounded
    copy buffers; send/recv.
  - **Client**: `tube_call(fn_id, args…)` RPC stub (client→host
    launch — the owner's first ask); `tube_send`/`tube_recv`;
    parasite-side R3/R4 discipline; optional NMI/IRQ-driven receive
    (documented M/J bits) — with the UG ch10 rule: no OS calls inside
    event routines on the SP, so IPC receive inside NMI/IRQ must not
    call MOS.
- Channel selection: IPC = **R3 (data) + R4 (control/IRQ)**; **R1/R2
  stay MOS-owned** (OSWRCH params/ESCAPE + MOS commands) — the
  collision-avoidance rule. Host→client action via R4DATA H°P
  (documented); client→host request via R3 P°H + R4 P°H control.
- Concurrency model: host = polling server loop (documented mode),
  co-operative with MOS. Default half-duplex request/response (avoids
  R3 bi-directional collision); full-duplex = separate R3/R4
  directions with sequencing rules (extension).
- Semantics (the §13 principles hold): data copied through bounded
  buffers — pointers have meaning only in their originating address
  space; timeouts + P-bit parasite reset for hung clients; failed
  transfers modelled explicitly; RPC optional — both sides detect
  absence (client: 0006 OSBYTE `&EA` identity probe; host: claim
  failure / no client).
- Contract changes required before implementation: (a) new decision
  record for the IPC client register-access contract (vs 0006
  never-touch); (b) host claim discipline — interaction with MOS Tube
  sessions (a co-processor language session owns R1/R2 + session
  state; claim/release coordinates ownership; the MOS error-string
  path uses R4 H°P + R2 — collision analysis needed).

**Open items (Phase 0 evidence):**

1. Full MRM parasite-protocol extraction (from "Parasite Protocols",
   MRM ~line 4388) — exact R3/R4 handshake sequences for a claimed
   high-speed protocol.
2. 65tube/PiTube Direct R3/R4 behaviour (two-byte mode? NMI/IRQ
   generation on the Pi core?) — M7 verified client startup on
   PiTube; high-speed protocol behaviour is unverified.
3. MOS claim interaction: Tube session state when a co-processor
   language session is active; error-string path collision during an
   IPC session.
4. Host workspace/OSHWM interaction for a Tube-active host program
   (`&B4` interrogation; DNFS pages 4–7).
5. Client NMI/IRQ discipline under the 0006 memory model (event-
   routine restrictions above).

**Phases (post-1.0):** P0 evidence extraction (MRM parasite protocol +
PiTube docs + emulator probes) → P1 `tube-host` (claim + poll +
dispatch + echo RPC; beebjit + B-Em tube=6) → P2 `tube-client`
(`tube_call` + send/recv; client→host launch demo) → P3 concurrency
(full-duplex, timeouts, P-bit reset recovery, hung-client fixtures) →
P4 hardware qualification (PiTube Direct + the §12 real-machine run).

### 13.3 16KB ROM image support

Owner directive 2026-12-19: compile correctly formatted 16KB ROM
images for the system. Post-1.0 (§13). No implementation yet — this
section is the contract for future work.

**Uses (owner):** (a) adding the runtime to sideways RAM where
available, or to an EEPROM; (b) writing our own languages with the C
compiler. Adjacent, recorded: service-ROM-style images; client-ROM
questions are distinct (the 0006 `&F800` MOS copy is a separate
mechanism — out of initial scope).

**Evidence base (Phase 0 extraction — §14 discipline: no byte layout
transcribed from memory until checked against the documentation and
the running configuration):**

- ROM image format: **evidence LANDED —
  docs/hardware/rom-image-format.md (2026-12-19)**: NAUG §17.1
  header table + MRM Part 1 corroborate — entry vectors (language/
  service JMP), type flag, copyright/version strings, title, 4-byte
  2nd-processor relocation address, then code/data. **No checksum/
  status byte exists in the paged-ROM header** (the earlier "status
  bytes" phrasing was unsupported — corrected; OSBYTE &A4 + RFS data
  CRC are the real mechanisms). UG ch11 genuinely absent (GAP);
  NAUG-vs-MRM type-flag discrepancy D1 recorded; selection/banking +
  language-ROM contract + emulator loaders + *SRLOAD recipe all cited
  in the doc.
- Emulator ROM loaders: B-Em ROM configuration + beebjit `roms/`
  directory (README: `build/upstream/beebjit/roms/DFS-0.9.rom`) —
  how a test ROM is selected and run headlessly.
- beebasm ROM-image conventions: **GAP — beebasm 1.10 has no ROM
  image output** (help + source grep); the independent reference must
  come from elsewhere (e.g. hand-assembled headers per the NAUG
  §17.4.2 service-ROM example).
- Owner hardware configuration: Master sideways RAM (available — M5
  API: OSBYTE `&44`/`&45`, `lib/src/bbc-sideways.c`), ROM sockets,
  EEPROM programmer — which deployment targets are real for the owner.

**Design sketch (Phase 0 freezes it):**

- `tools/mkrom.py` — builder + independent read-back verification
  (the mkssd/mkadfs pattern: build + read; a malformed ROM never
  passes silently).
- Driver output mode: `-o FILE.rom` (or a `-mrom` flag — canonical
  spelling a Phase 0 decision, §2:39 one-canonical-spelling rule) +
  a ROM-profile linker configuration (load base + header emission;
  the current link.ld produces the disc raw image at
  `__bbc_load_base` — the ROM profile is a sibling configuration,
  target-independent like the disc format per 0007).
- A ROM program runs from its paged location (`&8000–&BFFF` when
  selected — per the evidence); the init/entry contract follows the
  image format. Runtime-in-ROM deployment is a design decision
  (runtime-as-ROM-service API vs program+runtime bundle) — Phase 1
  scope: the generic correctly formatted image first.
- Sideways-RAM deployment recipe: load the image through the existing
  sideways API (M5) + banking contract; EEPROM = image-level only
  (burning is owner hardware tooling).
- Language ROM in C (Phase 2+, owner call): the MOS language contract
  — language vectors, `*language`, edit/run/escape hooks (MRM
  language-processor sections) — scoped separately before commitment;
  this is the ambitious sub-project of the three uses.

**Phases:** P0 evidence extraction (format + emulator loaders + owner
configuration) → P1 `mkrom.py` + driver mode + a test ROM verified in
beebjit/B-Em (minimal ROM running OSWRCH when selected) → P2
deployment recipes (sideways-RAM load via the M5 API; owner hardware:
Master sockets/EEPROM) → P3 language-ROM contract (separate scoping).

**Verification:** emulator ROM load + run (beebjit `roms/` + B-Em);
owner-hardware spot check (§12 discipline); read-back gate on every
build; NMOS/CMOS instruction legality per target manifest (a ROM
image is code — the §5 allowlist scans apply).

## 14. Reference register

Use these sources to begin the evidence log. Record document edition, section or page, relevant firmware and the reproducing test for each hardware decision. Resolve disagreements before freezing the affected profile.

- [LLVM-MOS compiler](https://github.com/llvm-mos/llvm-mos) and [SDK](https://github.com/llvm-mos/llvm-mos-sdk) — inspect pinned upstream sources and platform examples.
- [SDK extension guide](https://www.llvm-mos.org/wiki/Extending_SDK), [calling convention](https://www.llvm-mos.org/wiki/C_calling_convention) and [zero page](https://llvm-mos.org/wiki/Zero_page) — linker definitions, ABI and register allocation.
- [cc65](https://github.com/cc65/cc65) and [vbcc](http://www.compilers.de/vbcc.html) — comparison tools. Record the actual versions and target libraries used.
- [BBC Micro User Guide](https://www.bbcmicrobot.com/docs/BBC_User_Guide.pdf) and [Within the BBC Microcomputer](https://8bs.com/othrdnld/manuals/hnooijen/Within-the-BBC-Microcomputer.pdf) — display and system memory.
- [Acorn B+ specification](https://www.4corn.co.uk/archive/showpdfs/05%20Acorn%20User%20July%201985%20-%20Barbican/Acorn%20-%20The%20BBC%20Model%20B%2B.pdf) — B+ CPU identification.
- [Master Reference Manual, Part 1](https://retrosix.wiki/uploads/Master_Reference_Manual_Part_1-1.pdf) and [Acorn Application Note 030](https://8bs.com/submit/acornappspdf/030.pdf) — OSBYTE 68/69, shadow display selection and sideways RAM addressing.
- [Advanced Reference Manual for the BBC Master](https://theoddys.com/acorn/acorn_system_computers/bbc_master/Advanced%20Reference%20Manual%20for%20the%20BBC%20Master.pdf) — machine-specific calls and workspace.
- [Acorn 6502 Second Processor Service Manual](https://www.retro-kit.co.uk/user/custom/Acorn/8bit/6502SecondProcessor/manuals/Acorn_65022ndprocSM.pdf) — hardware baseline. Consult the exact Tube client documentation and firmware before fixing application addresses.

The original proposal refers to local copies of the New Advanced User Guide and Master Reference Manual. Locate and identify those editions during M0. Treat transcribed addresses and timing claims as hypotheses until checked against the relevant documentation and running configuration.
