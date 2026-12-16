/* BeebCC M2 launcher test — LEGITIMATE payload (LAUNCH dispatch, P2).
 *
 * The passing-case payload: linked at the manifest load/exec base &1900
 * (platform link.ld via the normal driver — the payload contract, targets/
 * model-b/manifest.txt entry/return rules), run via the launcher's OSFILE
 * op-255 load + JSR-via-trampoline transfer. Prints its marker via oswrch
 * (ASCII-only; M2 fixture convention: single stream, no osnewl) and exits
 * via the crt0 __exit_return path (the EXISTING exit machinery — no new
 * exit machinery; the launcher's JSR-via-trampoline model receives the
 * return).
 *
 * The trivial sum loop proves real execution (deterministic token S=37);
 * the marker tokens are the runner's assertions:
 *   PAYLOAD-RUN S=37 PAYLOAD-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void puthex2(uint8_t v)
{
    uint8_t nib;
    nib = (uint8_t)((v >> 4) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)(v & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
}

int main(void)
{
    uint16_t i;
    uint16_t sum;

    sum = 0;
    for (i = 1; i <= 10; ++i)
        sum = (uint16_t)(sum + i);

    putstr("PAYLOAD-RUN S=");
    puthex2((uint8_t)(sum & 0xFF));
    putstr(" PAYLOAD-DONE");
    return 0;
}