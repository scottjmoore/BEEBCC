/* BeebCC M0 step-3 probe 3/4: pointer-copy loop (PLAN.md §4.3).
 * 16-bit pointers and size_t (SPEC.md §2), byte-wise loop with a known
 * checksum result. Provides real .data (src, initialised) AND .bss (dst,
 * zero) for the TRIM(ram) image-extent re-check.
 * Expected: dst[15] == src[15] == 16.
 */
#include <stdint.h>
#include <stddef.h>

volatile uint8_t probe_sink;

static uint8_t src[16] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
static uint8_t dst[16];

static void probe_copy(uint8_t *d, const uint8_t *s, size_t n)
{
    size_t i;
    for (i = 0; i < n; ++i)
        d[i] = s[i];
}

int main(void)
{
    probe_copy(dst, src, sizeof src);
    probe_sink = dst[15];
    return 0;
}