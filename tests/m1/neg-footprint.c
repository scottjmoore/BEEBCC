/* BeebCC M1 negative fixture — runtime-footprint overflow (PLAN.md §5
 * acceptance item 7, §6 link-time rules).
 *
 * The declared MODE 7 capacity is &1900..&7BFF = 25,344 bytes (manifest
 * capacity = 0x6300). This fixture keeps the LOAD IMAGE small (no large
 * initialised data — the raw image stays a few hundred bytes) but reserves
 * 25,000 bytes of .bss (NOLOAD: not part of the image) on top of the 2 KiB
 * software stack. The runtime footprint (code + data + BSS + stack) exceeds
 * the capacity, so the link MUST fail even though the file size looks fine:
 *
 *   §6: "Count each byte once within each address space ... Report file
 *   size separately from runtime footprint. ... Print the failing interval,
 *   excess bytes and largest contributors on overflow."
 *
 * Expected outcome: link failure (exit nonzero) with lld's failing-section
 * / region + excess report. A SUCCESS here is a platform defect.
 * Run by tests/m1/run-neg.sh section C; evidence in artifacts/m1/neg-footprint/.
 */
#include <stdint.h>

/* .bss — NOLOAD: runtime footprint only, never in the load image. */
static uint8_t bss_hog[25000];

volatile uint8_t probe_sink;

int main(void)
{
    probe_sink = bss_hog[0];
    return 0;
}