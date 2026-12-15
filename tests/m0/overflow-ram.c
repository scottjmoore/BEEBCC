/* BeebCC M0 negative fixture: deliberate RAM overflow (PLAN.md §5/§6).
 *
 * The provisional ram region is &1900-&7BFF (25,344 bytes, targets/platform/
 * bbc/link.ld). This LOADED array (26,000 bytes of .rodata/.data routed
 * through the c_readonly region alias) exceeds it: the link MUST fail
 * nonzero with lld's failing-region and excess-bytes report.
 *
 * Build at -O0 (the optimizer must not shrink the array):
 *   mos-bbc-clang -O0 tests/m0/overflow-ram.c -o /tmp/overflow.img
 *
 * Expected outcome: link failure. A SUCCESS here is a platform defect.
 */
#include <stdint.h>

static const uint8_t big[26000] = { 7 };

volatile uint8_t probe_sink;

int main(void)
{
    probe_sink = big[0];
    return 0;
}