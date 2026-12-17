/* BeebCC M3 — host-oracle stub: rt-fmt runtime fixture wiring (M3-2).
 *
 * Same pattern as host-rtmem-stub.c, plus the lib/ gap-fill sources:
 * oswrch stubbed with fputc(stdout); the ACTUAL tests/m2/rt-fmt.c and
 * lib/src/bbc-lib.c (utoa/itoa — the very sources the target image
 * links) are wired READ-ONLY via #include. Compile with
 * -I targets/platform/bbc/include -I lib/include.
 *
 * Independence: the fixture's expected strings are EMBEDDED constants,
 * hand-verified on the host (gcc build of the same lib/ sources —
 * recorded in the fixture header + runner section IV note). This oracle
 * pins that hand-verification on host gcc: fixed-width (uint32/int32)
 * arithmetic only — valid on host (the fixture never asserts the target's
 * 16-bit int width; it tests the 32-bit lib/ domain, which IS host-wide).
 *
 * Expected stream: rt-fmt.expected (byte-exact; the fixture emits NO
 * trailing newline).
 */
#include <stdio.h>
#include <stdint.h>

void oswrch(uint8_t c) { fputc(c, stdout); }

int main(void);

#include "../../lib/src/bbc-lib.c"
#include "../../m2/rt-fmt.c"