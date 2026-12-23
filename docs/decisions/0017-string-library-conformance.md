# 0017 — String-library conformance: lib/ overrides + driver auto-wiring

Status: **ACCEPTED — owner decision 2026-12-23 (conformance BY DEFAULT);
IMPLEMENTED 2026-12-23** on branch fix/audit-3-strings (base 05182ec).
Provenance: BEEBCC-Audit-1.0.4 finding 3 (2026-12-22/23): three
reproducible pinned-libc C99 violations in linked BBC binaries at
-O0/-O2/-Os/-Oz with -fno-builtin.

## The defect (audit-verified)

Pinned SDK v23.4.0 mos-platform/common/c/string.c:

1. **strncat** (string.c:42): routes strlen(src) >= n through strncpy,
   which writes n bytes and NO terminator — C99 7.23.12.4 requires the
   appended NUL. Consequence: subsequent string operations can run past
   the intended end.
2. **strrchr** (string.c:104): `for (; *s; ++s)` stops BEFORE testing
   the terminator — strrchr(s, 0) must point at the final NUL
   (C99 7.23.12.7).
3. **strstr** (string.c:126): `while (*s1)` never enters for an empty
   haystack — strstr(s1, "") must return s1 (C99 7.23.12.8).

The audit reproduced all three on target (AX = 7,0 at every opt level);
positive search controls passed — the gaps are routine-specific, not a
backend miscompile. The defect is upstream (llvm-mos libc); the pin is
kept byte-identical (no SDK fork).

## Decision: override (not pin-fork, not caller burden)

Recorded 2026-12-17 as ACCEPT DEVIATION + RECORD (director disposition,
ADR 0003 discipline) while the defect sat upstream; the audit made
conformance mandatory. Mechanism (measured 2026-12-22, both -fno-lto
and -flto; decision record: header of lib/src/bbc-strings.c):

- **strncat/strrchr — WEAK in the platform libc.a** (string.c.obj):
  strong definitions in lib/src/bbc-strings.c win over the archive
  members at link time (strong-beats-weak; no duplicate-symbol error —
  the member is still extracted for the other routines a program uses).
- **strstr — STRONG (T) in libc.a**, and string.c.obj is ONE archive
  member: a program that also uses strlen/strchr/... extracts the
  member, and a strong strstr override then collides ("duplicate
  symbol: strstr" — lld, verified in BOTH LTO modes). A weak override
  would lose to the libc's strong one (the audit's caution). The
  working mechanism is the linker wrap: -Wl,--wrap=strstr rewrites
  every reference to __wrap_strstr (verified by disassembly in both
  modes) and leaves the libc definition untouched (no collision);
  __real_strstr remains available to reach the pinned implementation.

Alternatives rejected: forking/patching the pinned libc (pin kept
byte-identical; upstream defect); per-image caller wiring only (the
contract was opt-in — conformance depended on the consumer; retired by
the owner decision below); weak strstr override (loses to libc).

## Owner decision 2026-12-23: driver auto-wiring — conformance by default

The driver wires lib/src/bbc-strings.c + -Wl,--wrap=strstr into EVERY
link (FP-wiring precedent position: user link position, after inputs,
before the implicit platform libs; wrap is a symbol-level lld feature —
target/ROM-profile independent). Every default build is conformant;
programs referencing none of the routines dead-strip the object at zero
cost (--gc-sections; byte-identity gates hold — reloc identity leg).
Explicit wiring is redundant but still accepted: the driver dedupes the
input (same source twice = duplicate strong symbols) and a repeated
wrap flag is idempotent in lld. rt_build (tests/m2/run-m2-runtime.sh)
wires explicitly via raw clang and keeps working as-is.

Residual edge (recorded, not handled): dedupe is source-path-based; a
user passing a pre-built .o compiled from bbc-strings.c (old-contract
artifact) would not be deduped. The old contract is retired.

## Verification (2026-12-23, artifacts/aud3-post-wiring/)

- Identity goldens byte-identical (tests/reloc/run-reloc-impl.sh
  identity: model-b + master128 hello == golden; dead-strip proven).
- Default-conformance proof: PLAIN driver build (no explicit wiring) of
  the AUD3 fixture passes STRNCAT-OK AUD3-OK STRDONE f=0000 d=0000 on
  beebjit.
- Dedupe proof: driver build with lib/src/bbc-strings.c already in the
  input list + user -Wl,--wrap=strstr links (no duplicate symbols) and
  the image is byte-identical to the plain build.
- Matrix subset post-wiring: {-O0,-O2,-Os,-Oz} x {-fno-lto,-flto} = 8/8
  driver builds conformant on beebjit.
- Negative control (pinned libc, no overrides, raw clang): STRNCAT-FAIL
  f=0002 AUD3-FAIL f=0004 — the fixture detects the violation; the
  tests enforce, not the wiring alone.
- rt-str target section via tests/m2/run-m2-runtime.sh + host oracles
  7/7; m1 build runner PARTIAL (info.pl UNAVAILABLE only, zero FAIL);
  tube-6502 + .rom + -mrom-lang wiring verified by disassembly (jsr
  __wrap_strstr); m7-tube byte-identity + rom1 driver .rom gates pass.
- rt-str img delta (overrides linked): O0 13550->17369 B, O2-flto
  10354->12103 B (fixture AUD3 group + three routines; 05182ec record).