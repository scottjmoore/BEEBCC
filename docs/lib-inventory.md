# Standard library inventory — what's usable, what's missing

Compiled 2026-12-19 (director). Methodology: `llvm-nm` symbol inventory of
the pinned toolchain archives (llvm-mos `a40207a3…` + SDK v23.4.0,
`toolchain/pins.md`), cross-referenced with the M2 runtime audit
(`artifacts/m2/m2-runtime-audit.txt`, 87 routines) and the measured
feature table (`docs/feature-table.md`, RUNTIME2 final run 24 PASS /
0 FAIL). Costs are O0-fno-lto image deltas vs the per-level bare
baseline (107 B) unless noted.

**Verdict semantics (feature table, applies here too):** PRESENT ≠
tested; the on-target-unverified set is listed explicitly. Link-time
availability (symbol exists) is not correctness.

## 1. Library layers

| Layer | Archive / path | Symbols | Role |
|---|---|---:|---|
| crt0 | `mos-platform/bbc/lib/libcrt0.a` | 15 | Startup: init stack, copy data, zero BSS (+ zp variants), init/fini arrays, exit chain (`__bbc_crt0_init` marker) |
| platform libc | `mos-platform/bbc/lib/libc.a` | 472 | mem/str, stdio, stdlib, ctype, errno, setjmp/signal, C++ stubs |
| common CRT | `mos-platform/common/lib/libcrt.a` | 138 | Integer arithmetic helper set: mul/div/mod/udiv/umod × qi/hi/si/di, divmod, rotl/rotr, ashl/ashr, `__set_v`, `__call_indir` (+ FP/di overlap with builtins) |
| compiler builtins | `lib/clang/24/lib/mos-unknown-unknown/libclang_rt.builtins.a` | 88 | Full FP set (arithmetic/comparisons/conversions incl. half extends, `__powisf2`/`__powidf2` integer powers, `__neg*`, `fe_*` machinery), overflow helpers (addv/subv/mulv/negv), clz/ctz/ffs/popcount/parity/bswap, `__mulod/osi4` |
| headers | `mos-platform/common/include` + clang builtin resource dir + platform | — | C set (stdio/stdlib/string/ctype/errno/assert/limits/inttypes/setjmp/signal/unistd/wchar/fcntl/alloca/math/time) + C++ subset (algorithm/iterator/type_traits/…); clang builtins: stdbool/stdarg/stddef/stdint/inttypes/limits/**float**/iso646/stdalign/**stdatomic**/stdnoreturn; platform: `time.h`, `bbc/mos.h` |
| BeebCC-provided | `lib/src/`, `lib/include/bbc/`, `targets/platform/bbc/` | — | MOS bindings (`bbc-lib.c`: osbyte/osfind/osfile/osgpbp/osword/… — ABI §6 measured), utoa/itoa gap-fill, sideways, shadow, `putchar.c` (`__putchar`→OSWRCH), `clock.c` (OSWORD &01), crt0/stack/MOS-wrapper asm, `clang.cfg`/`link.ld` |

Note: `unistd.h` is a cc65-lineage Unix-compat header; `time.h` declares
`time_t` = `long long` + `struct tm` (only `clock()` is implemented — below).

## 2. Usable inventory

| Facility | Status | Measured cost / notes |
|---|---|---|
| memory (memcpy/memmove/memcmp/memchr/memset) | PRESENT, on-target PASS | 173 / 345 / 189 / 195 / 123 B |
| string (strcpy…strtok family) | PRESENT, on-target PASS — **strncat NUL DEVIATION** (upstream defect; ACCEPT+RECORD, feature-table note 2) | strlen 158, strcpy 177, strcmp 162 B |
| console output (printf/sprintf/snprintf/v* family) | PRESENT, on-target PASS (model-b + master128; owner-hardware-verified) | printf 4,927 B ≈ 19% of the MODE 7 budget (note 1); puts 305, putchar 177 B |
| console input (getchar/fgets/fscanf/sscanf/…) | **GAP** — stdio.h declares them; libc defines no `__getchar` | Gap-fill candidate: platform `getchar.c` → OSRDCH/OSBYTE &00 (mirrors putchar.c/clock.c pattern) |
| stdio files (fopen/fclose/fread/fwrite/fseek/…) | **UNLINKABLE** — syscall deps (`open`/`close`/`write`/`__osmaperrno`/`__sysremove`) undefined | MOS file bindings exist (`lib/src/bbc-lib.c` osfile/osgpbp) — adaptation candidate (scope decision) |
| integer parsing (atoi/atol/atoll/strtol/strtoll/strtoul/strtoull) | PRESENT | atoi 395, strtol 2,374 B |
| integer formatting (utoa/itoa) | **ADDED gap-fill**, on-target PASS | utoa 2,397 / itoa 2,775 / combined 3,903 B |
| ctype (is*/to* family, 14 symbols) | PRESENT | on-target UNVERIFIED (low risk) |
| wider arithmetic (64-bit) | PRESENT, on-target PASS | 2,888 B (`__divdi3`/`__muldi3`/`__udivdi3` + libcrt di/qi/hi set) |
| FP (existing IEEE soft-float) | PRESENT, large | 13,423 B delta double-only (Os 12,962 B); full sf/df set in builtins+libcrt — **§13.1 modular runtime replaces/augments** |
| math | **only fmin/fmax/fminf/fmaxf** (math.h declares exactly these) | sqrt/fabs/floor/ceil/pow/trig/exp/log/trunc/round/fmod/hypot absent (declared AND implemented); sqrt = §13.1 optional extension |
| VLA | PRESENT | 572 B (`__mulhi3`) |
| time | `clock()` **ADDED**, on-target PASS both targets | +111 B (OSWORD &01, 100 Hz); wall-clock `time()` NOT provided (CMOS RTC Master-only) |
| setjmp/longjmp/signal/raise | PRESENT (4 symbols) | on-target UNVERIFIED |
| qsort/bsearch/rand/srand | PRESENT | on-target UNVERIFIED |
| malloc/calloc/realloc/aligned_alloc | PRESENT in libc — heap **DISABLED BY DESIGN** (manifest) | Linkable only in isolated probes; by design, not a defect |
| errno/assert | PRESENT (`_errno`/`__directerrno`/`__assert`) | — |
| getenv/system | PRESENT | BBC behaviour UNVERIFIED (no meaningful OSCLI backend for system() — treat as stub until probed) |
| MOS bindings + platform services | PRESENT, measured (ABI §6) | oswrch/osnewl/osbyte(_16)/osrdch(_ex)/oscli/osfind(_close)/osfile/osgpbp(_ex)/osword(_ex); putchar/clock/sideways/shadow/utoa/itoa |
| C++ runtime | stubs only (`__cxa_*`, personality) | C++ DEFERRED per §1 — not a gap to close |

## 3. Missing / gap table

| Gap | Evidence | Candidate route | Priority |
|---|---|---|---|
| Console input (`__getchar`) | stdio.h declares; libc undefined | platform `getchar.c` → OSRDCH/OSBYTE &00 | **High** (basic need, small) |
| stdio file I/O syscalls | open/close/write/__osmaperrno/__sysremove undefined | Adapt MOS osfile/osgbp bindings into the syscall layer | Medium (scope decision; bindings exist) |
| FP parsing (atof/strtod/strtof) | Absent from libc | Lands with §13.1 FP work (Phase 2+) | Medium (FP-coupled) |
| libm math (sqrt/fabs/floor/ceil/pow/trig/…) | math.h declares only fmin/fmax | Add declarations + implementations per program need; sqrt = §13.1 optional | Low–Medium |
| Wall-clock time() | CMOS RTC Master-only | Master-conditional binding candidate | Low |
| wchar/locale | Headers exist; no implementation | Unlikely needed on BBC | Low |
| Atomics | stdatomic.h present; backend legalize crash (`G_ATOMICRMW_ADD`) | Upstream limitation; no route without an LLVM patch (constraint) — record UNAVAILABLE | — (unavailable) |
| Heap | Disabled by design (manifest) | Manifest decision, not a gap | — (by design) |
| strncat NUL deviation | Upstream llvm-mos defect, recorded | M3+ candidate if a conformant strncat is needed | Low |
| Unverified PRESENT set (ctype/qsort/rand/setjmp/signal/getenv/system) | Not in the M2 tested set | Verification sweep into the §9 test families | Hygiene |

## 4. FP plan interaction (§13.1)

- The existing FP set is the full-IEEE baseline (13,423 B, incl. `fe_*`
  exception machinery + half-float extends) — the modular fast-path
  runtime overrides it by archive precedence (§13.1 §3).
- `__powisf2`/`__powidf2` (integer powers) and `__neg*` exist in
  builtins — reusable or replaced per phase measurement.
- FP parsing (atof/strtod/strtof) and optional sqrt land after the FP
  core (§13.1 Phases 2+).

## 5. Recommendations

1. **getchar gap-fill** (platform `getchar.c`) — smallest high-value gap; mirrors the putchar.c/clock.c pattern.
2. **stdio↔MOS syscall adaptation** — scope decision (M8+ candidate); the MOS file bindings already exist.
3. **FP work per §13.1** — float/double core, then parsing/libm as needed.
4. **Verification sweep** of the unverified PRESENT set (ctype/qsort/rand/setjmp/signal) into the §9 test families — availability without correctness is not a release claim (§12).
5. Keep `docs/feature-table.md` as the cost source of truth; this inventory is the availability map.