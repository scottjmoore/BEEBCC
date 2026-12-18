/* M6-era regression fixture — printf specifier emission on master128
 * two-stage ADFS (owner-probe root cause: mkadfs container layout put a
 * track-straddling file's tail in the track-0 upper-head gap; the guest
 * read zeros and the printf code/rodata never reached RAM).
 *
 * The printf family pulls the image to ~4.8 KB = 19 sectors; with !Boot at
 * sector 7 the payload starts at sector 8 and MUST straddle the 16-sector
 * track boundary to exercise the bug class. Tokens are distinctive
 * (boot/capture noise cannot fake them). Expected stream token:
 *   PCT-START 42-OK-END
 */
#include <stdio.h>

int main(void)
{
    printf("PCT-START %d-%s-END\r", 42, "OK");
    return 0;
}
