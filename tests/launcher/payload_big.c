/* BeebCC M2 launcher test — OVERSIZED payload (LAUNCH dispatch, P1 refusal
 * case).
 *
 * Filler sized so the built image length EXCEEDS the manifest capacity
 * (0x6300): the launcher's baked length (generator reads the ACTUAL image
 * length) makes the payload interval [&1900, &1900+len) exceed the MODE 7
 * HIMEM ceiling &7C00 -> runtime refusal "exceeds HIMEM" (check 3), with
 * the payload NEVER written (all checks precede any payload write; the
 * load trigger is never reached).
 *
 * The payload is never executed in the refusal case — it is a disc image
 * whose LENGTH is the tested property. The filler is kept alive against
 * --gc-sections by the checksum reference; the range-designator
 * initializer forces .rodata (PROGBITS) emission so the length is real.
 *
 * Token convention (if it ever DID run — it must not): PAYLOAD-BIG-RUN.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* 0x6400 = 25,600 bytes > capacity 0x6300 (25,344) — image length lands
 * above the ceiling once the small code extent is added. */
#define FILLER_N 0x6400u

static const uint8_t filler[FILLER_N] = { [0 ... FILLER_N - 1] = 0x5A };

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static uint16_t checksum(void)
{
    uint16_t s;
    uint16_t i;
    s = 0;
    for (i = 0; i < FILLER_N; ++i)
        s = (uint16_t)(s + (uint16_t)filler[i]);
    return s;
}

int main(void)
{
    putstr("PAYLOAD-BIG-RUN");
    /* checksum kept for execution proof only — never reached in the
     * refusal case (the refusal is the verdict). */
    checksum();
    return 0;
}