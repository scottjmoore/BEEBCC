# BeebCC — C cross-compiler and SDK for the BBC Micro family

**Revision 2 · 15 December 2026 · Proposed implementation plan**

BeebCC is a working name. Development starts at M0. All checkboxes below are open. Commands describe the intended interface. No compiler build, hardware result or benchmark is claimed by this plan.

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

**Deferred work** includes a new frontend or general optimiser, a second object format, automatic code banking, general C interrupt handlers, dynamic Tube loading, custom RPC, a hosted C library, self-hosting and C++ qualification.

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

- [ ] All six emulator and optimisation combinations complete at `-O0`, `-O2` and `-Os`.
- [ ] Exact message and MOS newline observed once per invocation. The next command completes.
- [ ] Startup fixtures verify initial values, BSS clearing and a clean second invocation.
- [ ] Executed instructions and decoded executable sections obey the NMOS allowlist. Embedded data is excluded from instruction decoding.
- [ ] Application zero-page writes stay within the declared range. Attribute normal MOS writes separately.
- [ ] Linker rejects deliberate zero-page and main-memory overflow fixtures.
- [ ] An incompatible memory configuration is refused before the payload can overwrite live memory.
- [ ] A clean checkout can reproduce the disk and test report using documented dependencies.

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

- [ ] Document argument and return locations, saved state, stack direction, alignment, software stack pointer, decimal mode, flag assumptions, structures, variadic calls, callbacks and inline assembly clobbers.
- [ ] Exercise C calling assembly and assembly calling C across separately compiled files and mixed optimisation levels. Catch incompatible ABI or target metadata at link time.
- [ ] Test signed and unsigned conversions, shifts, division, array indexing, pointer differences, unions, structure layout, bit fields, function pointers, static locals and multiple translation units.
- [ ] Implement OSRDCH, OSBYTE, OSWORD, OSCLI, OSFILE and OSGBPB incrementally. Document register results, carry, control blocks, Escape, file errors and cleanup.
- [ ] Reuse tested memory and string routines. Add small console I/O, integer formatting and a minimal file example. Keep optional features removable and measure their linked cost.
- [ ] Define normal exit, failed initialisation and MOS BRK paths. Restore any claimed vectors and workspace. Test missing files, disk-full conditions, Escape and repeated execution.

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

**First implementation task** — run M0. Produce the inventory, independent DFS control, smallest LLVM-MOS probe and measured zero-page allocation before adding higher-level libraries. Continue to M1 when the decision rule passes.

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
| 3 | Static Tube RPC | Build paired images with registered functions, bounded copied buffers, timeouts and reset recovery. Demonstrate a workload faster than local execution including transfer costs. |
| 4 | Dynamic function loading | Prove dependency closure, relocation, ABI versioning, code and data bounds, client recovery and coexistence with MOS services. |

Treat the standard Tube as a communications link. Ordinary pointers have meaning only in their originating address space. Do not assume a client fault can be trapped and returned as an error. Model a hung client and failed transfer explicitly. Keep RPC optional even if it succeeds.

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
