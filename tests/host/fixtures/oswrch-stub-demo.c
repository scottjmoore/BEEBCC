/* BeebCC M3 — host oracle: oswrch-stub console pattern (infra/language).
 *
 * The runtime-core pattern: the fixture emits via oswrch (the target
 * console primitive) and is #included into a harness that stubs oswrch
 * with fputc(stdout) — harness-stub.c. This fixture proves the pattern
 * byte-exactly (cmp against oswrch-stub.expected); M3-2/3 extend it to
 * the rt-* runtime fixtures (stubbed console + glibc comparison where
 * the routine is standard).
 *
 * ASCII-only here; the CR/LF byte-order nuance (osnewl LF CR on tap vs
 * explicit CR LF, M0/M1 findings) belongs to the runtime fixtures —
 * recorded, not asserted by this demo.
 */
#include <stdint.h>

int main(void)
{
    static const char msg[] = "BEEBCC HOST ORACLE\n";
    unsigned i;
    for (i = 0; msg[i] != '\0'; ++i)
        oswrch((uint8_t)msg[i]);
    oswrch((uint8_t)'O');
    oswrch((uint8_t)'K');
    oswrch((uint8_t)'\n');
    return 0;
}