/* BeebCC M2 launcher test — MID-SIZED payload (LAUNCH dispatch: the
 * launcher-extent refusal — the check that protects the RUNNING launcher
 * from the payload load).
 *
 * Filler sized so the built image length lands BETWEEN (LAUNCH_BASE -
 * load.base) = 0x4B00 and the capacity 0x6300: the payload interval
 * [&1900, &1900+len) FITS under the HIMEM ceiling &7C00 (check 3 passes)
 * but OVERLAPS the launcher's declared extent [&7000, &7C00) -> runtime
 * refusal "launcher extent" (check 4), payload NEVER written. This is the
 * placement-protection case from the brief: without the extent check, a
 * load of this length would overwrite the running launcher mid-OSFILE-call.
 *
 * The payload is never executed in the refusal case. Filler kept alive
 * against --gc-sections by the checksum reference; the range-designator
 * initializer forces .rodata (PROGBITS) emission so the length is real.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* 0x4C00 filler -> image ~= 0x4Cxx-0x4Dxx: &1900 + that = &65xx-&66xx
 * (> &6400 launcher base, <= &7C00 ceiling) — inside HIMEM, overlapping
 * the launcher extent. */
#define FILLER_N 0x4C00u

static const uint8_t filler[FILLER_N] = { [0 ... FILLER_N - 1] = 0xA5 };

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
    putstr("PAYLOAD-MID-RUN");
    checksum();
    return 0;
}