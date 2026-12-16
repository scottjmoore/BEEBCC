# Runtime core design — SDK runtime, console I/O, feature table

Status: **DECISIONS RESOLVED (director, 2026-12-16)** — dispatch
queued behind exit/BRK (tree overlap: tests/m2/); brief
pre-drafted: /tmp/opencode/beebcc-check/runtime-core-brief.md.
Contract: PLAN §7:188
("Reuse tested memory and string routines. Add small console I/O,
integer formatting and a minimal file example. Keep optional features
removable and measure their linked cost.") + the §7 feature-table
requirement ("Publish a feature table distinguishing frontend
acceptance, available runtime helpers and tested support").

## Reconnaissance results (2026-12-16, director — read-only)

### What the pinned SDK + platform already provide

- **libc.a** (44 objects; `build/toolchain/llvm-mos/mos-platform/bbc/lib/
  libc.a`, built by bootstrap): **printf family** (printf/sprintf/
  snprintf/vprintf/fprintf/fputs/fwrite/puts — weak/strong mix),
  **mem.c.obj** (WEAK memcpy/memmove/__memset), math.cc, char-conv.c,
  assert, ctype, errno, inttypes, setjmp.S, signal, abs, remove/rename,
  **stdio-minimal.c.obj + stdio-full.c.obj** (both present — a
  minimal/full switch exists = feature-table material), plus the
  platform objects (putchar.c, bbc.S, stack.S, crt0.S — bundled).
- **Console output route LANDED (M0)**: llvm-mos libc calls `__putchar`
  (stdio.h); `targets/platform/bbc/putchar.c` routes it to MOS OSWRCH
  (&FFEE via bbc.S). printf-family output should already work on
  target — UNTESTED on target so far (all fixtures use the direct
  oswrch/putstr path).
- **String routines — corrected by the P1 audit (2026-12-16)**: the
  initial recon claim "strcpy/strlen UNDEFINED in libc.a" was WRONG —
  **string.c.obj defines them WEAK** (the undefined references seen
  earlier were cross-references within libc, not gaps). memcpy/
  memmove/__memset weak in mem.c.obj; clang INLINE-EXPANDS builtins
  in default mode (the audit's CALL-NOBUILTIN form measures the
  shared-routine cost shape). **The real GAP is the stdio INPUT side**:
  getchar/fgetc/fgets wrap undefined `__getchar` (stdio-minimal.c.obj);
  fopen/fflush/fclose unlinkable (syscall deps: __sysremove/
  __osmaperrno) — 6 ADDR GAPs measured. Atomics: backend crash
  "unable to legalize G_ATOMICRMW_ADD" — UNAVAILABLE, not a pass.
- **mos-common.cfg** (SDK base): --target=mos, -flto, SDK common
  include/lib paths. Platform clang.cfg: -mlto-zp=0 (zp profile claim)
  + -Wl,-u,__bbc_crt0_init (crt0 determinism).
- **tests/m2/layout.c uses ZERO string functions** — the 15/15 probes
  test language semantics, not library routines. "Tested memory and
  string routines" is genuinely ahead of us: nothing string-like is
  tested on target yet.
- **Repo trees**: lib/ and examples/ DO NOT EXIST — this dispatch
  creates them (AGENTS.md: implementer owns lib/). SDK examples exist
  as pattern references (build/upstream/llvm-mos-sdk/examples/ —
  incl. fixed-point.cc, relevant to the wider-arithmetic row).
- **Heap**: disabled (manifest `heap = disabled`; M1 neg section D —
  libc.a contains malloc.cc but it is never pulled). Stays disabled;
  documented in the feature table.
- **Link-cost baselines**: M1/M2 image sizes recorded (payloads
  845-2575 B range; launcher 3539-3541 B; M1 neg section D pattern =
  the measurement methodology: image size + section breakdown).
- **Empirical link-cost baseline (director probe, 2026-12-16, /tmp —
  the driver's link invocation + pull-in tests)**: the llvm-mos driver
  passes `ld.lld --gc-sections -plugin-opt=-function-sections=1
  -data-sections=1 -u __bbc_crt0_init ... -lc` — section-level GC is
  DRIVER-BUILT-IN (not in any cfg). Measured images: bare (oswrch
  only) **107 B** (-O0 -fno-lto) / **120 B** (-O2 -flto); memcpy
  program **219 B** (clang INLINE-EXPANDS memcpy as a builtin — no
  external symbol at -O0; cost is per-call-site code, not a shared
  routine); printf("%d") **4937 B** (-O0) / **4782 B** (-O2 -flto) —
  **printf ≈ 4.8 KB = ~19% of the &6300 (25,344 B) payload budget** —
  the first cost driver to watch on the 32 KiB Model B; LTO DCE barely
  shrinks it (the machinery is intrinsically large). stdio-minimal vs
  stdio-full differential = feature-table work item 3. Two-level
  removal evidence: archive granularity (malloc.cc never pulled — M1
  neg D; printf members absent from bare/mem images) + section
  granularity (QA#7: unused probe functions dropped from images not
  calling them; bbc.S per-function .section directives). Budget
  enforcement: link.ld MEMORY region fails the link with exact region
  + excess bytes (M1 neg: "overflowed by 814 bytes"); runtime = the
  launcher refusal (LAUNCH2 BIG case).

## Work items (from §7:188 + feature table)

1. **Availability audit (P1)**: definitive inventory of the runtime
   surface — memory routines (memcpy/memmove/memset: libc weak vs
   builtin expansion), string routines (strcpy/strlen/strcmp/...:
   builtin-only? gap?), printf family (libc), integer conversion
   (char-conv? itoa-family?), math (math.cc — soft-float? cost?).
   For each: does it link (all opt levels), is the generated/builtin
   code NMOS-clean (scan), is it zp-clean (the portable profile),
   what does it cost (bytes).
2. **Tested reuse**: on-target correctness fixtures for the routines
   that survive the audit — the "reuse TESTED ... routines" half of
   §7:188. Correctness vectors per §9 discipline (exhaustive where
   domains are small — e.g. byte ops; seeded/vectors for large —
   string ops with edge cases: empty, boundary, overlap for memcpy/
   memmove). Gap-fill in lib/ where libc/builtins are absent or
   NMOS-unclean (the lib/ tree's first content).
3. **Small console I/O**: printf-family on-target tests via the
   __putchar→oswrch route (landed M0); format-specifier matrix
   (scope decision below); stdio-minimal vs stdio-full link-cost
   measurement (the removable-feature half).
4. **Integer formatting**: what exists (printf %d/%u/%x? char-conv
   helpers?) — test/document; minimal lib/ helper if a gap (e.g.
   itoa-family for fixed-width output).
5. **Minimal file example**: a small documented example using the
   LANDED bindings (OSFIND + OSFILE save/load round-trip + OSGBPB
   read) — examples/ tree; runnable on both emulators; the
   "demonstration" artifact for M4's MODE 7 file utility to build on.
6. **Optional-facility table** (§7 feature table): floating point
   (math.cc — support + link cost), VLAs, atomics, wider arithmetic
   (64-bit mul/div PARTIALLY measured — layout probes W64/P-div rows),
   stdio minimal/full — each row: frontend acceptance (clang accepts)
   vs runtime helper (libc/builtin provides) vs tested support
   (on-target evidence). NO full conformance claim. Table lives in
   docs/ (director integrates; dispatch proposes).
7. **zp placement via tested SDK attribute/macro** (m2-plan item 5's
   note; M5 preview: explicit handles for banked data) — investigate
   the SDK's zp attribute mechanism; document the tested pattern.

## Open design decisions — ALL RESOLVED (director, 2026-12-16; brief pre-drafted)

1. **lib/ tree shape — RESOLVED**: lib/ = gap-fill reusable routines +
   a public header (SDK mos-platform layout precedent: include/ + lib/);
   examples/ = demonstration programs (M4's MODE 7 file utility builds
   on them); tests/ = correctness fixtures (M3 consolidation reads
   tests/). Separation of concerns: M3 reads tests/, M4 packages
   examples/ + lib/.
2. **Testing depth — RESOLVED**: §9's exhaustive rule for byte-level
   domains (all 256 input values); SEEDED VECTORS + EDGE CASES for
   string/memory domains (empty, NUL boundary, overlap for
   memcpy/memmove, large domains via vectors) — the §9 "Wider
   arithmetic" row pattern (boundary vectors + seeded randoms +
   independently computed answers).
3. **printf scope — RESOLVED**: minimum matrix %d %u %x %c %s on
   target via the __putchar→oswrch route; wide rows (%ld/%llx) ride
   decision 6's wider-arithmetic tests; stdio-minimal vs stdio-full
   link-cost differential MEASURED for the feature table (both
   objects present in libc.a).
4. **File example scope — RESOLVED**: save + load round-trip +
   catalogue read (the OSFILE/OSFIND surface); NO error-path writes
   (the exit/BRK dispatch owns those); runnable on both emulators.
5. **Feature-table format — RESOLVED**: docs/feature-table.md —
   columns per §7 (frontend acceptance / available runtime helper /
   tested support) + a link-cost column (bytes, measured); rows:
   floating point, VLAs, atomics, wider arithmetic, stdio
   minimal/full, heap (disabled), string/memory routines. Dispatch
   proposes; director integrates.
6. **Wider arithmetic depth — RESOLVED**: 64-bit add/sub/mul/div —
   boundary vectors + seeded randoms + independently computed
   fixed-width answers (§9 "Wider arithmetic" row); the W64/P-div
   partial layout-probe results are the starting point.
7. **Heap — RESOLVED**: stays disabled (manifest); feature-table row
   documents "frontend accepts, helper present (malloc.cc), NOT
   linked, untested by design" (M1 neg section D precedent).

## Constraints + conventions (standing)

- §9 run discipline (fresh RUNDIR, versioned metas — beebjit version/
  rom_sha256/seed per run per the CLOSE D3 convention); NMOS scans;
  zp-clean (__rc31=8f); ASCII-only; both emulators where practical
  (beebjit primary; B-Em per bem-headless.md + LAUNCH2 hygiene).
- Link-cost methodology: image size + section breakdown (M1 neg
  section D pattern); per-feature deltas measured by add/remove links.
- Trees (at dispatch): lib/ (NEW), examples/ (NEW), tests/m2/ (NEW
  fixtures + runner), build/m2/, artifacts/m2/ (fresh evidence);
  targets/platform/bbc/ only if a platform hook is needed (bootstrap
  rc=0 + disclose).
- No conformance claims (PLAN §7); measured support only.

## Sequencing

- **After exit/BRK** (tree overlap: tests/m2/; exit/BRK's brief is
  dispatch-ready — it goes first when a slot frees).
- The optional-facility table (m2-plan item 5) ADJACENTS this dispatch
  (work item 6) — director call at dispatch time: fold into runtime
  core or keep separate (folding is preferred if the budget allows —
  one dispatch, one feature-table artifact).
- After: ABI freeze (item 6 — the gate; the feature table + runtime
  rows feed it).

## Spec touchpoints when implemented

- SPEC: SDK runtime section (what the SDK provides + tested support).
- docs/feature-table.md: the §7 feature table (published artifact).
- ABI.md §4: runtime-helper rows (zp placement pattern, lib/ surface).
- m2-acceptance-map rows 6 + feature table: evidence sources.