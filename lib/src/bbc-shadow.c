/* BeebCC — shadow screen API implementation (M5-3; PLAN §8 M5 note 2 +
 * §8:199, m5-plan D5). Built on the DOCUMENTED ACCCON / *SHADOW contract
 * (MRM Part 1: F.2-2 bits, C.5 *SHADOW, D.2-30/31 OSBYTE &6C/&70/&71/
 * &72, D.2-78 &EF, E.4-8 switching skeleton); runtime testing against
 * the pinned MOS 3.20 on both emulators CONFIRMS, it does not discover.
 * See lib/include/bbc/shadow.h for the full citation map and the
 * switching-constraint consequences.
 *
 * No static data, no heap, no MOS calls inside the ACCCON helpers (the
 * switching constraint: nothing inside &3000-&7FFF, no callees beyond
 * the volatile register access itself). */
#include <bbc/shadow.h>
#include <bbc/mos.h>

static volatile uint8_t *const sh_acccon = (volatile uint8_t *)BBC_SH_ACCCON;

/* ---- ACCCON direct (NMOS TRB/TSB equivalents, see header) -------------- */

uint8_t bbc_sh_acccon(void)
{
    return *sh_acccon;
}

void bbc_sh_acccon_clear(uint8_t mask)
{
    /* TRB equiv: M <- M & ~A. Full-byte RMW: upper bits as read. */
    *sh_acccon = (uint8_t)(*sh_acccon & (uint8_t)~mask);
}

void bbc_sh_acccon_set(uint8_t mask)
{
    /* TSB equiv: M <- M | A. Full-byte RMW: upper bits as read. */
    *sh_acccon = (uint8_t)(*sh_acccon | mask);
}

/* ---- MOS shadow controls ------------------------------------------------ */

uint8_t bbc_sh_mode_on(void)
{
    /* OSBYTE &EF: entry X=0, Y=255; exit X=0 => shadow ON, X<>0 => OFF. */
    uint16_t r = osbyte16(0xEF, 0, 255);
    return (uint8_t)((r & 0xFFu) == 0u) ? 1u : 0u;
}

void bbc_sh_set_mode_on(uint8_t on)
{
    /* OSBYTE &72: X=0 => shadow mode ON (*SHADOW 0); X=1 => OFF. */
    (void)osbyte16(0x72, on ? 0u : 1u, 0);
}

void bbc_sh_page(uint8_t on)
{
    /* OSBYTE &6C: X=1 page shadow in; X=0 page main back (immediate). */
    (void)osbyte16(0x6C, on ? 1u : 0u, 0);
}

uint8_t bbc_sh_vdu_sel(uint8_t sel)
{
    /* OSBYTE &70: 0 default / 1 main / 2 shadow; exit X = old setting. */
    if (sel > 2u)
        return (uint8_t)BBC_SH_EARG;
    return (uint8_t)(osbyte16(0x70, sel, 0) & 0xFFu);
}

uint8_t bbc_sh_disp_sel(uint8_t sel)
{
    /* OSBYTE &71: 0 default / 1 main / 2 shadow; exit X = old setting. */
    if (sel > 2u)
        return (uint8_t)BBC_SH_EARG;
    return (uint8_t)(osbyte16(0x71, sel, 0) & 0xFFu);
}
