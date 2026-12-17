/* BeebCC M3 — host-oracle stub: rt-mem runtime fixture wiring (M3-2).
 *
 * The runtime-core pattern, made permanent: stub the target console
 * primitive oswrch with fputc(stdout), then #include the ACTUAL target
 * fixture — tests/m2/rt-mem.c is wired READ-ONLY (no mirror, no drift
 * possible between fixture and oracle). This is the exact discipline
 * that caught 6 fixture bugs pre-target in runtime-core (M2 log,
 * 2026-12-16/17): each recorded incident (memmove wrong-buffer oracle,
 * memcmp short-circuit misfire, ...) was caught before any beebjit run.
 *
 * The fixture includes <bbc/mos.h> — declarations only (host-safe);
 * compile with -I targets/platform/bbc/include. glibc supplies the mem*
 * routines; the fixture's own hand-written oracle loops remain
 * independent (the routine under test is never used to compute an
 * expected value). The expected stream pins the ALL-PASS outcome
 * (every group -OK, MEMDONE f=0000); the fixture emits NO trailing
 * newline — rt-mem.expected matches byte-exactly.
 *
 * Host-oracle validity: fixed-width arithmetic + unsigned-char ordering
 * only; the fixture never asserts sizeof/alignment/plain-char
 * signedness (its header documents the same discipline as harness.sh).
 */
#include <stdio.h>
#include <stdint.h>

void oswrch(uint8_t c) { fputc(c, stdout); }

int main(void);

#include "../../m2/rt-mem.c"