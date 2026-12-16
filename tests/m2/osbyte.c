/* BeebCC M2 — OSBYTE measurement fixture (PLAN.md §7 M2; launcher input for
 * the §6:151 boundary checks — design: artifacts/m1/neg-contract-drafts.txt
 * PART 3).
 *
 * Reads on target, via the M2 bindings (targets/platform/bbc/bbc.S):
 *   OSBYTE &83 (131) — OSHWM: first unallocated byte of main RAM (NAUG
 *                      §6.6.3); result X=lo, Y=hi.
 *   OSBYTE &84 (132) — current HIMEM: bottom of display RAM (NAUG §12.2);
 *                      &8000 if a shadow screen is active.
 *   OSBYTE &85 (133, X=7) — HIMEM for MODE 7 (NAUG §12.2).
 *   osbyte() A-preservation check: OSBYTE exit PRESERVES A (NAUG §6.3.1) —
 *   osbyte(&83,...) must return 0x83, proving the documented exit state.
 *
 * Expected relationships (MODE 7, non-shadow Model B, route (a)):
 *   - OSHWM <= &1900 (payload load base is above the OS high-water mark;
 *     the launcher rule load_base >= OSHWM holds for this configuration)
 *   - HIMEM == &7C00 and HIMEM(mode 7) == &7C00 (PLAN §6 table, MODE 7 row;
 *     non-shadow => not &8000)
 *   - HIMEM == HIMEM(mode 7) (current mode is MODE 7 — the !Boot chain set it)
 *
 * Output discipline: ASCII-only via oswrch (hex as characters, never raw
 * control bytes); no osnewl (tap newline artifacts — M0 finding). The
 * runner (tests/m2/run-m2.sh) extracts the values and asserts the verdict
 * tokens byte-exactly (tools/m1check.py counting).
 *
 * Stream (single line):
 *   OSHWM=XXXX HIMEM=XXXX HIMEM7=XXXX AP83=XX BASE_OK|BASE_BAD
 *   HIMEM_MATCH|HIMEM_DIFF CEILING_7C00|CEILING_OTHER NO_SHADOW|SHADOWED
 *   OSBYTE_DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

#define LOAD_BASE 0x1900   /* manifest load.base — the declared payload base */

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void puthex4(uint16_t v)
{
    uint8_t nib;
    /* four explicit nibbles, high first */
    nib = (uint8_t)((v >> 12) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)((v >> 8) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)((v >> 4) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)(v & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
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
    uint16_t oshwm;
    uint16_t himem;
    uint16_t himem7;
    uint8_t apres;

    oshwm  = osbyte16(0x83, 0, 0);   /* read OSHWM          (X=lo, Y=hi) */
    himem  = osbyte16(0x84, 0, 0);   /* read current HIMEM  (X=lo, Y=hi) */
    himem7 = osbyte16(0x85, 7, 0);   /* HIMEM for MODE 7   (entry X=7) */
    apres  = osbyte(0x83, 0, 0);     /* A-preservation check (tail-jump form) */

    putstr("OSHWM=");
    puthex4(oshwm);
    putstr(" HIMEM=");
    puthex4(himem);
    putstr(" HIMEM7=");
    puthex4(himem7);
    putstr(" AP83=");
    puthex2(apres);

    /* verdict tokens — opposite tokens are negative controls (must be 0) */
    putstr(oshwm <= LOAD_BASE ? " BASE_OK" : " BASE_BAD");
    putstr(himem == himem7 ? " HIMEM_MATCH" : " HIMEM_DIFF");
    putstr(himem7 == 0x7C00 ? " CEILING_7C00" : " CEILING_OTHER");
    putstr(himem != 0x8000 ? " NO_SHADOW" : " SHADOWED");
    putstr(" OSBYTE_DONE");
    return 0;
}