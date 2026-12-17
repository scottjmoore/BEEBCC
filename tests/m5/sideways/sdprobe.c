/* BeebCC M5-2 sideways probe fixture — SKELETON (files-first).
 * Filled per brief: experimental &42 mapping + boundary suite.
 * RS423 output via *FX2,1/*FX3,5 boot chain (M5-1 pattern). */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/sideways.h>

static void putstr(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

int main(void)
{
    putstr("M5-2 SD SKELETON\r\n");
    return 0;
}
