# BeebCC 1.0.4 independent technical audit

22 December 2026 · Linux x86-64 · [source snapshot](https://github.com/scottjmoore/BEEBCC/tree/d6a591bde31735b354601d53e75213f579550537) · d6a591bde31735b354601d53e75213f579550537

**Recommendation — withhold unrestricted production sign-off.** First prevent host data loss and invalid relocation images. The pinned toolchain, reproducible sample disc and mixed-language ABI results support continued controlled development. Use disposable, separate output directories and avoid self-relocation until the first two fixes land. Do not run the oversized demonstration image.

## Scope and evidence

I reviewed the public contract (PLAN §§3, 6–12 and post-1.0 work), target and ABI documentation, driver, linker and startup paths, selected pinned libc sources, packaging utilities, tests, release workflow and recorded qualification. This is a sampled source and execution audit. It does not certify every LLVM optimisation, library routine or target combination. No tracked files changed.

The clean checkout bootstrapped SDK v23.4.0 at 327de902ffc49f8455ca5447b7682bc77be5de05 and LLVM-MOS a40207a371b60ff787ece46817d9c0f62eada719. The Linux archive SHA-256 matched the repository pin 0b1dbc8a2b15db88a1a400a687ea24cf1a38548c5ba9fdd61a473e4580ba00c1. The workspace proxy required per-command TLS verification exceptions for retrieval. The pins establish consistency with the checkout, without independent publisher authentication.

The evidence ZIP includes a tested replay, two C fixtures, selected original runner logs and the generated relocation report. Extract it separately and run `python3 /path/to/replay.py` from the bootstrapped repository root with py65 1.2.0 installed, using normal Python assertions. It creates temporary builds and prints observations. A zero exit means collection finished. Read the marker, boot option, status and AX values to assess the defects. No BBC ROMs or disc images are included.

## Findings in repair order

### 1 · Critical · The compiler recursively deletes unrelated directories

[driver/beebcc.py](https://github.com/scottjmoore/BEEBCC/blob/d6a591bde31735b354601d53e75213f579550537/driver/beebcc.py#L615-L630) lines 615–630, 985–997 and 1067–1103. The stale-output cleaner calls shutil.rmtree on directory paths in the output list. With a dummy test.map/KEEP present, compiling probe.c to test.bin returned 0 and replaced that directory with a regular map file. The user never named test.map on the command line. This is actual loss of the disposable marker. No pre-existing user data was involved.

**Fix** — preflight the complete destination list before changing anything. Refuse directories, unexpected links, input aliases and conflicting outputs. Use a unique private temporary directory and limit recursive cleanup to that invocation's own directory. Preserve stale-output diagnostics independently. The shared memory-report.json also makes simultaneous builds in one directory ambiguous. Give each output a distinct report or serialize access.

**Acceptance** — sentinel trees at the output, map, report and staging paths survive both successful and failing compilation attempts. A collision returns a clear error before any sibling is deleted. Test compile-only paths as well.

### 2 · Critical · Self-relocation can place the entry point in sideways memory

[Driver](https://github.com/scottjmoore/BEEBCC/blob/d6a591bde31735b354601d53e75213f579550537/driver/beebcc.py#L917-L925) lines 917–925, 1352–1355 and 1555–1564. See also targets/platform/bbc/link.ld lines 62 and 131–141 and tools/memory-report.py line 580. The linker checks the destination beginning at E. The source image loaded at L has a separate lifetime and upper bound. The final FITS test did not enforce both.

Run `bin/beebcc -mrelocate=0x400 large.c -o big.ssd` in an isolated output directory with the supplied fixture, adjusting paths. On Model B in default MODE 7 the command succeeded. The 27,233 bytes load at &1900 and extend to &8361 exclusive, 1,889 bytes past &7C00. The DFS entry point &830A lies beyond the end of main RAM at &8000. The report says FITS. Its warning concerns low destination workspace. The same defect appeared with a 151-byte program at explicit L=&7BF0, entry &7C30. These are measured catalogue and address defects. I did not attempt a hardware boot.

**Fix** — before packaging, independently bound [L,L+file_size), the entire stub and its entry, and the destination runtime footprint including BSS and stack. Use the active loader and screen constraints. Preserve permitted overlap between source and destination for the forward copy. Emit both intervals in the report. Reject invalid images without promoting any bootable artefact. Test exact fit, one-byte excess, default and overridden L, different modes and both supported machines. Keep safe small relocation cases passing.

### 3 · High · Three reproducible string-library contract violations

Pinned SDK mos-platform/common/c/string.c lines 42, 104 and 126. The linked BBC binaries returned AX = 7,0 at -O0, -O2, -Os and -Oz with -fno-builtin. Both positive search controls passed. A conforming result is zero.

| Bit | Input and required result | Observed cause |
|---|---|---|
| 1 | Append one byte of "bc" to "a" using strncat. Byte 2 must be zero. | The bounded copy leaves the sentinel in place. Already disclosed in docs/feature-table.md. |
| 2 | strrchr("bc", 0) must point to the final NUL. | The loop stops before testing the terminator. |
| 4 | strstr(empty, empty) must return the first argument. | The outer loop never enters for the empty haystack. |

These observations implicate the pinned runtime. They do not establish a compiler backend miscompile. The first defect can lead subsequent string operations beyond the intended end. The repository's tests/m2/rt-str.c lines 315–325 exercise related nonempty cases. The full three-bit fixture exposes the gaps even when those checks pass.

**Fix** — correct or update the pinned runtime, taking care that strstr is a strong definition. Verify the selected link symbols, test with and without compiler builtins and LTO, then turn the recorded STRNCAT-DEV into a required conforming result. Include exact-length, zero-count, empty, terminator and guarded-buffer cases.

### 4 · High · The fast release gate reports success when execution is unavailable

[Makefile](https://github.com/scottjmoore/BEEBCC/blob/d6a591bde31735b354601d53e75213f579550537/Makefile#L88-L99) lines 92, 97–98 and 132–150. Here doctor recorded seven unavailable checks. Smoke built the disc, explicitly skipped execution and printed PARTIAL, then exited 0. The wrapper recorded smoke OK and RELEASE-CHECK VERDICT PASS. The wrapper intentionally excludes the full suite. Its result cannot establish runtime qualification under PLAN §§9 and 12.

The default make test message also says every wired leg, but selects through m4-3. The 31 configured entries include ten later entries, including beebdisc, m8-release and ROM legs. Some later legs are profile-specific. Clarify the scope and expose a complete release command.

**Acceptance** — missing execution prerequisites yield an explicit aggregate PARTIAL and distinct exit code such as 3. Preserve an optional clearly named build-only check. Test success, unavailable, failed, missing and timeout paths. Require a separate clean run of the release matrix against the candidate revision with reviewed exceptions.

### 5 · Medium · Adding ordinary files can re-enable autoboot

tools/beebdisc.py lines 504–517 and 562–574. For both SSD and ADFS L I created a disc, added !BOOT, set opt4 to 0 and verified it. Packaging only foo changed option 0 to 3 (EXEC). Structural read-back still passed. An existing boot file triggers the same policy as a newly supplied one. The README line 181 example also passes 4 where the command accepts 0–3.

**Fix** — preserve the selected option on unrelated additions. Define the default when a new boot file is supplied. Test all four options across SSD, DSD and ADFS and compare untouched file bytes and attributes. For better failure recovery, write a sibling temporary image, verify it, then atomically replace the original. Current package paths truncate the destination during final write. Interrupted-write loss is a source-review risk, not a fault-injection result.

## Verification record

| Area | Independent result |
|---|---|
| Bootstrap and install | Clean bootstrap succeeded with CMake 3.31.6 and Ninja package 1.11.1.4. Installed into a temporary prefix. The installed driver required BEEBCC_TOOLCHAIN pointing to the source toolchain as described in the generated install notes. Add that export to the README. |
| Reproducibility | Two separate -Os Model B tests/m1/hello.c output directories and the installed SDK produced identical SSD SHA-256 52a94c39907f9549f11ebc92221eef29bbd39038cb04dd6ce95fb6ec5d4f3003. One host and one prepared dependency tree. Independent-machine reproducibility remains open. |
| Profiles | Built hello.bin for Model B and Master modes 0–7, 16 successes. Tube correctly rejected all eight explicit host modes and built without a mode at &0800. No runtime claim. |
| Repository tests | Host oracles 7/7, Master manifest, beebdisc, driver .inf, M4-1 and M8 release runner passed. M4-2 returned 3 PARTIAL. See m41.txt, m42.txt and m8.txt. |
| ABI and data model | Mixed -O0/-O2/-Os non-LTO objects plus handwritten assembly passed 9/9 on simulated NMOS 6502, including aggregate return and pointer passing. Layout 15/15 and enum layout 9/9. This supports the tested ABI subset. |
| Runtime | rt-mem and rt-fmt emitted success markers, the latter linked with lib/src/bbc-lib.c. The existing rt-str test reported STRNCAT-DEV. All 24 rt-wide result rows matched independent signed and unsigned Python arithmetic. |
| Unverified | No complete BBC machine, real MOS, filing-system execution, interrupt timing, Tube handshakes, ROM socket, shadow screen, sideways RAM or real-hardware recovery test here. The full suite was not rerun. |

The replay loads actual Model B binaries at &1900 under py65, runs startup and stops at __after_main or the benchmark's &FEE2 completion write. Console calls are intercepted. A first sieve run waited for main to return and timed out because the fixture deliberately loops after the completion write. The final harness observes that write and verifies the checksum. No simulated console call establishes MOS compatibility.

## Code generation and performance

Sieve with WB_N=2048, expected checksum 6998, passed at all four settings. Counts below include startup and checksum output through completion, excluding MOS execution. These are CPU simulator counts, outside the repository's bracketed hardware benchmark protocol.

| Flag | Raw bytes | Simulated cycles |
|---|---:|---:|
| -O0 | 1,356 | 1,309,531 |
| -O2 | 690 | 527,875 |
| -Os | 619 | 528,675 |
| -Oz | 651 | 552,950 |

For this workload -Os saved 71 bytes over -O2 for 800 extra cycles. It also beat -Oz on both measures. Keep existing defaults until arithmetic, graphics, file I/O and stack high-water measurements support a broader decision.

## Release decision against PLAN §12

The latest clean full-suite entry I found in docs/progress.md at line 6812 records 4099ee1 (1.0.2), 21 PASS, 10 PARTIAL, zero failures and clean integrity. It is historical evidence for a different revision. The support matrix explicitly records an owner exception to the experimental label for emulator-only Model B. Master and PiTube have recorded owner hardware evidence. Large sideways transfers remain outside the proven surface. Keep those distinctions visible.

Prioritise findings 1 and 2 before distributing another general build. Fix the string cases and verdict propagation next, then preserve disc boot policy. Run the complete suite in a clean window as required by AGENTS.md, retain per-leg evidence with the exact revision, and repeat a cold boot, output, error-recovery and exit check on each available profile. Keep any unavailable profile or capability explicitly scoped. No evidence here justifies abandoning LLVM-MOS or rewriting the compiler backend.
