/* BeebCC M2 — failed-init fixture (P1-2).
 *
 * Exit convention (design decision 1): 0 = success; 1 = refusal/error
 * class (the launcher refusal shape, LAUNCH2-measured: diagnostic +
 * side-effect absence + nonzero C return); 2 = failed init (this
 * fixture). MOS ignores A per the manifest rule — the convention is
 * caller-side and fixture-observable via the EFC-CLASS token.
 *
 * FORCED FAILURE, real MOS call (not a fake constant): the init step
 * checks for a required file "EFCNEED" which is ABSENT BY CONSTRUCTION
 * (never created on the scratch disc). OSFILE op 5 (catalogue read) on a
 * missing name is a MEASURED PLAIN path (BRK-trapable map: A=00 clean;
 * A=01 = found — osfile.c C5E/C5M). So the missing dependency forces the
 * failure branch deterministically without any BRK/death path.
 *
 * Reporting = oswrch diagnostic + nonzero A (launcher refusal shape:
 * diagnostic BEFORE any side effect — this fixture performs NO disc
 * writes at all; refusal precedes everything). Clean exit: return 2 ->
 * crt0 __exit_return -> RTS; no BRK storm (no 'Bad program' in the
 * stream is the evidence; the runner asserts absence).
 *
 * Stream:
 *   EFC-BEGIN EFC-CHK a=XX EFC-INITFAIL EFC-CLASS=02 EFC-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

static uint8_t blk[18];

static void blk_ptr(uint16_t p)          /* +0/+1: plain LE word */
{
    blk[0] = (uint8_t)(p & 0xFF);
    blk[1] = (uint8_t)(p >> 8);
}

static void blk_zero(void)               /* clear fields +2..+17 (op 5 needs only +0/+1) */
{
    uint8_t i;
    for (i = 2; i < 18; ++i)
        blk[i] = 0;
}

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

static const char need[] = "EFCNEED\r";  /* <=7 chars, uppercase, CR-terminated */

int main(void)
{
    uint8_t a;

    putstr("EFC-BEGIN");
    blk_ptr((uint16_t)need);
    blk_zero();
    a = osfile(5, blk);                  /* init check: required file present? */
    putstr(" EFC-CHK a=");
    puthex2(a);
    if (a != 1) {                        /* 1 = found (C5E); anything else = absent */
        putstr(" EFC-INITFAIL");         /* oswrch diagnostic (refusal shape) */
        putstr(" EFC-CLASS=02");         /* convention: 2 = failed init */
        putstr(" EFC-DONE");
        return 2;                        /* nonzero A: clean exit, caller ignores */
    }
    putstr(" EFC-UNEXPECTED");           /* required file present: not the forced path */
    putstr(" EFC-DONE");
    return 0;
}