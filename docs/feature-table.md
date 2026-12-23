# BeebCC optional-facility feature table (M2 runtime-core)

Integrated 2026-12-17 (director) from the RUNTIME2 final-run proposal
(`artifacts/m2/m2-feature-table-proposal.txt`, generated
2026-12-17T03:12:36Z; final evidence run RUNNER EXIT: 0, 24 PASS /
0 FAIL). Compiler: clang 24.0.0git (llvm-mos a40207a3). Cost basis:
linked-image delta vs the per-level bare baseline (O0-fno-lto, bare
= 107 B). Raw evidence: `artifacts/m2/m2-runtime-audit.txt`
(87-routine inventory), summary sections I.b/I.c/II-VI, run dirs
`bjj-RT*`/`bem-FILEDEM`.

## Verdict semantics (PLAN §9)

- **PRESENT + tested** = linked, NMOS-clean, on-target correctness
  PASS.
- **GAP** = declared in the SDK header, unresolved in libc.a (link
  failure is the evidence).
- **UNAVAILABLE** = backend/platform cannot produce it; NOT a pass.
- **DISABLED BY DESIGN** = manifest decision (heap), not a defect.

## Facility table

| Facility | Status | Measured / notes |
|---|---|---|
| memory (memcpy/memmove/memcmp/memchr/memset) | PRESENT libc-weak; on-target PASS (II) | 173 B memcpy delta (O0-fno-lto); memmove 345, memset 123, memcmp 189, memchr 195 |
| string (strcpy..strtok family) | PRESENT; strncat/strrchr/strstr **CONFORMANT via lib/ overrides** (driver auto-wired, all builds) | 158 B strlen delta; strcpy 177, strcmp 162. Pinned-libc deviations (strncat NUL, strrchr terminator, strstr empty haystack) overridden by lib/src/bbc-strings.c — driver auto-wires every link; unreferenced programs dead-strip at zero cost (ADR 0017, note 2) |
| console output (printf family) | PRESENT; on-target PASS (III) model-b + master128 (2026-12-18: mkadfs multi-track truncation FIXED dcceca3 — master128 ADFS printf verified all sizes, OWNER-HARDWARE-VERIFIED on real Master 128 (hello world + %d); regressions straddle-roundtrip + adfs-printf) | 4927 B printf delta — ~19% of the 25,344 B budget (see note 1) |
| console output (puts/putchar) | PRESENT (`__putchar`→oswrch, M0) | 305 B puts delta; putchar 177 B |
| console input (getchar/fgetc/fgets) | **PRESENT — gap-fill ADDED** (2026-12-19, owner directive "we need input"); on-target PASS (rt-in emulator round, run 5 authoritative; runs 3/4 harness-bug FAILs preserved per §9) | platform `getchar.c` → `__getchar` → osrdch (tail jmp &FFE0; ~10 B in-image; 3,284 B raw obj); fixture images O0 2,966 / Os 1,366 B. **No-EOF contract**: blocking input has no end — returns (unsigned char)char; **NUL-via-RS423 first measurement: 0 delivered, not -1/EOF** (0x00-vs-EOF proven on target); ESC pass-through (D2); fgets size-1 stop + CR-as-data (`'\n'` stop UNTESTABLE on beebjit stdin — serial_ula.c:282-285 rewrites 0x0A→0x0D, source-verified; real-hardware candidate); keyboard path untestable (EMU#3). Suite leg `m2-rtin` wired |
| stdio files (fopen/fclose/fflush) | **UNLINKABLE**: syscall deps absent | audit I.c: `close`/`open`/`write`/`__osmaperrno`/`__sysremove` undefined |
| integer parsing (atoi/strtol family) | PRESENT libc | 395 B atoi delta; strtol 2374 B |
| integer formatting (lib/ utoa/itoa) | **ADDED gap-fill**; on-target PASS (IV) | libcost probe (`artifacts/m2/m2-libcost-probes.txt` — sources embedded, F1-banked): combined 3903 B; utoa 2397 B, itoa 2775 B, div-infra 876 B |
| time (clock()/time.h) | **ADDED** (pre-M7 SDK, 2026-12-18, owner directive); on-target PASS both targets | platform clock.c → osword OSWORD &01 (100 Hz system clock, 5-byte LE, low 32 bits); linked delta +111 B (clock.c.obj 3,528 B raw, on-demand archive pull); CLOCKS_PER_SEC 100; wall-clock time() NOT provided (CMOS RTC Master-only); tests/m7-time PASS=5/0/0 (DELTA 104/103 in physically-derived 96..108 band — VIA-T1 handler ~1.2K cyc/tick inside span, rateprobe evidence) |
| wider arithmetic (64-bit) | PRESENT via compiler helpers; PASS (VI) | img=2995 B, delta=2888 B, helpers `[__divdi3 __muldi3 __udivdi3]` |
| atomics | **UNAVAILABLE**: backend legalize crash | BUILD-FAIL `G_ATOMICRMW_ADD` on all 4 configs (not a pass) |
| FP double (soft-float) | PRESENT; large | img=13530 B, delta=13423 B, helpers `[__adddf3 __ashldi3 __fe_getround __lshrdi3 __muldf3 __muldi3]` |
| VLA | PRESENT | img=679 B, delta=572 B, helpers `[__mulhi3]` |
| heap (malloc/free) | **DISABLED BY DESIGN** (manifest) | M1 neg section D: malloc.cc never pulled; no heap row in images. Linkable in isolated probes — both facts coexist by design |
| zero-page placement | STRUCTURALLY ABSENT (link-enforced) | zp region LENGTH=0; `.zp.*` attrs overflow with exact byte counts (VII-A/B) |

## Director notes

1. **Cost reconciliation**: the earlier provisional printf-family
   citation (≈4830 B, IMPL#RUNTIME first agent) vs the final-run
   measurement (4927 B, RUNTIME2, reproduced) — **4927 B is
   authoritative** (final evidence run, same O0-fno-lto basis). The
   `lib/include/bbc/lib.h` comment citation is updated to match.
2. **strncat deviation — RESOLVED: conformant by default** (audit
   BEEBCC-Audit-1.0.4 finding 3; owner decision 2026-12-23, ADR 0017).
   Pinned-libc deviations: strncat omits the mandatory NUL when
   strlen(src) ≥ n; strrchr never tests the terminator; strstr never
   matches an empty haystack. lib/src/bbc-strings.c provides conformant
   overrides (strong strncat/strrchr + __wrap_strstr under
   -Wl,--wrap=strstr) and the DRIVER auto-wires them into EVERY link —
   every default build is conformant; programs referencing none of the
   routines dead-strip at zero cost (byte-identity gates hold).
   Explicit wiring is redundant but accepted (driver dedupes the input;
   repeated wrap flag idempotent). History: recorded 2026-12-17 as
   ACCEPT DEVIATION + RECORD (director disposition, ADR 0003 discipline,
   STRNCAT-DEV fixture split) while the defect sat upstream in llvm-mos
   libc; the audit (2026-12-22) made conformance mandatory — deviation
   retired, STRNCAT-OK + AUD3 three-bit fixture required on target.
3. **SPEC conversions enabled**: §2 row 20 (standard profile), row 39
   (floating point — measured cost 13,423 B delta), row 40 (VLAs /
   atomics / wider arithmetic — measured above) have the data they
   need; conversion happens at the freeze-integration pass.
4. **Freeze-gate inputs** (ADR 0004 skeleton lists these as recorded
   limitations): atomics UNAVAILABLE, stdio-input GAPs (6 routines),
   heap disabled by design, zp structurally absent.
5. **Heap-row decision (director, 2026-12-17)**: DISABLED BY DESIGN
   stands — the manifest governs (M1 neg section D: malloc.cc never
   pulled; no heap row in images). The audit's isolated-probe fact
   (libc defines the malloc family STRONG — linkable in call probes)
   is recorded alongside; it does not change the product decision.
6. **signal/__assert audit BUILD-FAILs = probe-form artifacts** (not
   libc gaps): volatile fn-ptr type mismatch / 3-arg call vs the
   platform's 4-arg declaration; both are avail=ok 8/8. A future
   dispatch may fix the probe forms.

## Evidence pointers

- Proposal (generated, authoritative text):
  `artifacts/m2/m2-feature-table-proposal.txt` — incl. raw evidence
  lines (gap-reasons, per-config OPT probes, stdio minimal/full
  differential, archive symbol differentials, per-routine RTN cost
  deltas).
- Audit inventory (87 routines × 8 configs):
  `artifacts/m2/m2-runtime-audit.txt`.
- Run verdicts: `artifacts/m2/m2-runtime-summary.txt` (sections
  I-VII; RUNNER VERDICT line).
- Runner: `tests/m2/run-m2-runtime.sh`; fixtures: `tests/m2/rt-*.c`;
  lib/: `lib/include/bbc/lib.h` + `lib/src/bbc-lib.c`; lib/ cost-probe
  record (F1-banked): `artifacts/m2/m2-libcost-probes.txt`.