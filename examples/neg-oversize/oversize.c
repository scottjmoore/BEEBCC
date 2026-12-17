/* BeebCC M4 negative fixture — deliberately oversized build
 * (PLAN.md §8:198 element 6 "a deliberately oversized build fails
 * clearly"; §6:153 file size vs runtime footprint).
 *
 * The hog array reserves 26,000 bytes of .bss (NOLOAD: the raw load
 * image stays a few hundred bytes — the M1 neg-footprint.c pattern).
 * The runtime footprint (code + data + .bss + 2 KiB software stack)
 * therefore exceeds EVERY mode budget in the §6 capacity table:
 *   MODE 2 ceiling &3000 = 5,888 B  -> the M4 acceptance mode (this
 *     fixture is the -mmode=2 negative leg). MEASURED product path
 *     (director 2026-12-17, m42-director; run-m4-2.sh leg C): lld
 *     rejects against the provisional MODE 7 link geometry FIRST —
 *     report excess 2,864 B (.noinit top contributor, .bss 815); the
 *     mode-2 ceiling check never runs because the link fails earlier.
 *     (An earlier "~20 KB excess" note here was contradicted by
 *     measurement — corrected, evidence not claims.)
 *   MODE 7 ceiling &7C00 = 25,344 B -> still exceeded (26,000 B bss
 *     alone > 25,344), so the CURRENT provisional platform link.ld
 *     (MODE 7 profile) rejects it at link time today — the direct-
 *     build proof recorded in the M4-2a report.
 *
 * Expected outcome: link failure (exit nonzero) with lld's failing
 * region + excess report, and NO runnable artifact produced. A
 * SUCCESS here is a platform defect. Product-path diagnostics
 * (failing interval / excess bytes / largest contributors via the
 * driver memory report, §6:153) belong to M4-1 + the M4-2b/M4-3
 * wiring; this fixture proves the link-time rejection, clearly.
 * Run pattern: tests/m1/run-neg.sh sections A-C precedent.
 */
#include <stdint.h>

/* .bss — NOLOAD: runtime footprint only, never in the load image. */
static uint8_t hog[26000];

volatile uint8_t probe_sink;

int main(void)
{
    probe_sink = hog[0];
    return 0;
}