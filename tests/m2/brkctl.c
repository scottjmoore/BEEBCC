/* BeebCC M2 — unarmed clean-name double-open CONTROL (P2-5).
 *
 * CLOSE open question 1 — the flip attribution experiment (design test
 * scope, folded into this dispatch). CLOSE measured a HANDLER-DEPENDENT
 * FLIP on the same input shape (clean name, first disc phase, pristine
 * state): ARMED (handler installed + brk_armed=1 during the call, raw
 * probe) -> PLAIN RETURN (DP-RET, deterministic, close-out run 2);
 * UNARMED (default BRKV, plain wrapper) -> FATAL ("File open" +
 * "Bad program" + termination — 5b run 1). Mechanism UNRESOLVED: DFS
 * should not branch on BRKV; candidates = 5b run-1's never-committed
 * pre-fix binary/workspace differences vs handler state.
 *
 * THIS FIXTURE isolates the variable: CURRENT binary, NO handler (pristine
 * BRKV recorded at entry), CLEAN name pointer via the PLAIN wrapper (the
 * designed C-call path — NOT the clobbered-probe path that contaminated
 * 5b's attribution), faithful 5b run-1 input shape:
 *   create OSCTST1 (op 128) -> close-all -> input-open (op 64, live
 *   handle) -> SECOND open (op 192) on the file with the live handle.
 *
 * VERDICTS (runner logic; either way is banked):
 *   PLAIN-UNARMED ("DP a=" + "CTL-DONE" present): the double-open returns
 *     cleanly with NO handler — 5b run-1's FATAL was NOT reproduced on
 *     the current binary -> the flip is binary/workspace-dependent, NOT
 *     handler-state (the handler-presence variable is exonerated).
 *   FATAL-UNARMED (stream dies at DP + 'File open'/'Bad program'): 5b
 *     run-1's verdict STANDS on the current binary -> the flip IS
 *     handler-state (armed->plain vs unarmed->fatal on identical input).
 *   Neither: stream died before/at the DP phase (death point recorded).
 *
 * Stream:
 *   CTL-BEGIN IFLAG=XX BRKV=XXXX DP1 h=XX DP2 h=XX DP a=XX CTL-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

uint8_t brk_iflag(void);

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

static void puthex4(uint16_t v)
{
    uint8_t i;
    for (i = 0; i < 4; ++i) {
        uint8_t nib = (uint8_t)((v >> (12 - 4 * i)) & 0x0F);
        oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    }
}

static const char name_dp[] = "OSCTST1\r";   /* <=7 chars, uppercase, CR-terminated */

int main(void)
{
    uint8_t iflag0;
    uint8_t h;
    uint16_t brkv0;
    uint8_t *const brkv = (uint8_t *)0x0202;

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);
    putstr("CTL-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" BRKV=");
    puthex4(brkv0);          /* proof: NO handler installed at entry */

    /* Prep via the PLAIN wrapper calls (designed C-call path): create,
     * close-all, input-open — one live handle (the clean single-handle
     * state; close-out DP-phase ordering: FIRST disc phase, pristine). */
    h = osfind(128, name_dp);
    putstr(" DP1 h=");
    puthex2(h);
    osfind_close(0);
    h = osfind(64, name_dp);
    putstr(" DP2 h=");
    puthex2(h);

    /* THE double-open input: second open (op 192) of the file with a live
     * handle — plain wrapper, UNARMED, clean name, current binary. */
    h = osfind(192, name_dp);
    putstr(" DP a=");
    puthex2(h);
    putstr(" CTL-DONE");
    return 0;
}