/* BeebCC M4-1 — MODE 2 ceiling-overflow fixture (§6 table: MODE 0-2
 * exclusive ceiling &3000 = 5,888 B capacity).
 *
 * Design: footprint > 5,888 B but < the link region (&7C00 - &1900,
 * provisional MODE 7 geometry in targets/platform/bbc/link.ld), so lld
 * ACCEPTS the link and the DRIVER-SIDE mode-ceiling check produces the
 * §6:153 diagnostics (complementary to the lld-region overflow path —
 * tests/m0/overflow-ram.c covers the linker-rejection side).
 *
 * 6,000 B .bss + 2,048 B stack + code > 5,888 B; referenced so LTO keeps
 * it at -O0. Expected: beebcc exits 1, memory-report.json status
 * OVERFLOW, no artifacts promoted.
 */
#include <stdint.h>
#include <bbc/mos.h>

static uint8_t big[6000];

int main(void)
{
    big[0] = 1;
    oswrch((uint8_t)('0' + big[0]));
    osnewl();
    return 0;
}