/* BeebCC M3 — host-oracle stub: rt-str runtime fixture wiring (M3-2).
 *
 * Same pattern as host-rtmem-stub.c: oswrch stubbed with fputc(stdout),
 * the ACTUAL tests/m2/rt-str.c wired READ-ONLY via #include. The
 * fixture includes <bbc/mos.h> — declarations only (host-safe);
 * compile with -I targets/platform/bbc/include.
 *
 * TARGET-ONLY DEVIATION (recorded, NOT masked — ADR 0003): group 6b
 * (strncat) reports STRNCAT-DEV on target — the pinned llvm-mos libc
 * appends NO NUL when strlen(src) >= n (string.ll IR + on-target
 * streams, 2026-12-16; runner section II records it as RECORDED, not
 * a pass). Host glibc IS conformant (appends the NUL), so this oracle
 * pins the CONFORMANT stream (STRNCAT-OK). The conformant expectation
 * stays in the fixture; the target deviation is a recorded finding on
 * the target side — the host oracle neither asserts nor hides it.
 *
 * Expected stream: rt-str.expected (byte-exact; the fixture emits NO
 * trailing newline).
 */
#include <stdio.h>
#include <stdint.h>

void oswrch(uint8_t c) { fputc(c, stdout); }

int main(void);

#include "../../m2/rt-str.c"