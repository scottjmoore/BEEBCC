/* BeebCC M7 tube-6502 negative fixture — deliberately oversized build
 * (PLAN.md §8 M7 element: "a deliberately oversized build fails clearly";
 * §6:153 failing interval + excess + contributors).
 *
 * The hog array reserves 60,000 bytes of .bss (NOLOAD: the raw load image
 * stays a few hundred bytes) with EXTERNAL linkage — the M4 fixture
 * (examples/neg-oversize/oversize.c) uses a STATIC hog that clang
 * -Os+LTO may eliminate entirely (MEASURED M7 WP3: the tube leg linked
 * it at a 2,257 B footprint — hog gone; the M4 report's ".bss 815"
 * contributor was the same effect, corrected in that fixture's comments).
 * External linkage guarantees retention: 60,000 B bss alone exceeds the
 * code+data budget of the tube-6502 region (owner map 2026-12-20:
 * &0800..&F7FF = 61,440 B region = 0xE800 = 59,392 B code+data +
 * 0x800 stack), so with code+stack on top the link MUST fail with
 * lld's region-overflow report and the driver must promote ONLY the
 * OVERFLOW memory report (§3:65 / §6:153).
 *
 * Expected outcome: nonzero driver exit, lld failing region + excess
 * report, NO runnable artifact. A SUCCESS here is a platform defect.
 */
#include <stdint.h>

/* External linkage + used attribute: retention GUARANTEED. MEASURED M7
 * WP3: plain external linkage is NOT enough — the pinned clang's LTO
 * (platform default -flto; the driver's default path) folds hog[0] to
 * the known-zero bss constant and drops the array entirely (footprint
 * 2,257 B — the same effect as the M4 fixture's static hog; its report
 * showed ".bss 815", not 26,000). __attribute__((used)) forces
 * emission under LTO. Size updated 2026-12-20 (owner directive: region
 * &0800..&F7FF = 61,440 B — 26,000 B would FIT the new region). */
__attribute__((used)) uint8_t hog[60000];

volatile uint8_t probe_sink;

int main(void)
{
    probe_sink = hog[0];
    return 0;
}
