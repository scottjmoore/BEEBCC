/* BeebCC M2 — normal-exit fixture (P1-1) + repeated-execution target (P4-9).
 *
 * Exit contract (design decision 1, manifest rules): main returns -> crt0
 * `__exit_return` (_fini; RTS to the caller) -> the *RUN caller resumes.
 * The manifest rule "exit status in A (caller ignores it)" makes the
 * convention: 0 = success (this fixture returns 0; exitfail.c returns 2).
 *
 * WHAT IS MEASURED:
 *   - EXN-BEGIN + entry IFLAG (php/pla; entry measured IFLAG=30, I=0).
 *   - EXN-RET=00 token: the fixture's declared return class (0 = success).
 *   - EXN-DONE then `return 0` — the clean-exit path.
 *   - Round-trip evidence (the LAUNCH2 pattern): the runner feeds "XYZ\r"
 *     over RS423 at t=8s (AFTER the payload exits — boot+payload takes
 *     ~2-4s wall); the resumed interpreter processes it and answers
 *     "Mistake" + "Bad program" + the '>' prompt (the deterministic
 *     residual-input response measured by OSWORD runs 5/6). 'Bad program'
 *     MUST appear only AFTER EXN-DONE — a BRK storm would place it before.
 *
 * Stream (ASCII-only via oswrch):
 *   EXN-BEGIN IFLAG=XX EXN-RET=00 EXN-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Established probe (tests/m2/files-probes.S — linked in, unchanged). */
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

int main(void)
{
    uint8_t iflag0;

    iflag0 = brk_iflag();
    putstr("EXN-BEGIN IFLAG=");
    puthex2(iflag0);
    putstr(" EXN-RET=00");   /* convention: 0 = success */
    putstr(" EXN-DONE");
    return 0;
}