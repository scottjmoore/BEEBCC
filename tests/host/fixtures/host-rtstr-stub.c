/* BeebCC M3 — host-oracle stub: rt-str runtime fixture wiring (M3-2).
 *
 * Same pattern as host-rtmem-stub.c: oswrch stubbed with fputc(stdout),
 * the ACTUAL tests/m2/rt-str.c wired READ-ONLY via #include. The
 * fixture includes <bbc/mos.h> — declarations only (host-safe);
 * compile with -I targets/platform/bbc/include.
 *
 * AUDIT-3 FIX (BEEBCC-Audit-1.0.4 finding 3; decision record: header
 * of lib/src/bbc-strings.c): the three
 * pinned-libc string deviations (strncat missing NUL, strrchr skipping
 * the terminator, strstr empty-needle) are FIXED on target via the
 * lib/src/bbc-strings.c overrides + -Wl,--wrap=strstr (runner rt_build).
 * The STRNCAT-DEV recorded finding is retired — the conformant result
 * is REQUIRED on both sides. Host glibc is conformant natively, so this
 * oracle pins the conformant stream (STRNCAT-OK + AUD3-OK); the target
 * legs assert the same stream against the linked overrides.
 *
 * Expected stream: rt-str.expected (byte-exact; the fixture emits NO
 * trailing newline).
 */
#include <stdio.h>
#include <stdint.h>

void oswrch(uint8_t c) { fputc(c, stdout); }

int main(void);

#include "../../m2/rt-str.c"