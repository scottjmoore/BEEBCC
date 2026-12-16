/* BeebCC M1 negative fixture — deliberate zero-page overflow (PLAN.md §5
 * acceptance item 6, §6 portable profile).
 *
 * The portable profile reserves exactly &70-&8F via __rc0..__rc31
 * (targets/platform/bbc/link.ld: zp MEMORY region ORIGIN = __rc31+1 = &90,
 * LENGTH = 0 — no spare scratch; ASSERT __rc31 == 0x8F; -mlto-zp=0 in
 * clang.cfg disables the compiler's LTO zp allocator). This fixture places
 * 16 bytes in the SDK's .zeropage section, which zp-noinit.ld assigns to
 * that same zero-length zp region — i.e. at &90-&9F, beyond the declared
 * budget. The link MUST fail nonzero with lld's region/excess report:
 *
 *   ld.lld: error: section '.zp' will not fit in region 'zp':
 *           overflowed by 16 bytes
 *
 * A SUCCESS here is a platform defect (an extra zp allocation slipped past
 * the declared profile). Run by tests/m1/run-neg.sh section A; evidence in
 * artifacts/m1/neg-zp-overflow/.
 */
#include <stdint.h>

/* Explicit placement beyond __rc31: .zeropage content lands in the
 * zero-length zp region (ORIGIN &90), which cannot hold it. */
__attribute__((section(".zeropage"))) volatile uint8_t neg_zp_hog[16];

volatile uint8_t probe_sink;

int main(void)
{
    probe_sink = neg_zp_hog[0];
    return 0;
}