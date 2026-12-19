/* BeebCC M2 — console INPUT runtime fixture (rt-in; feature-table gap
 * row "console input (getchar/fgetc/fgets): stdio.h wraps undefined
 * __getchar" — the platform getchar.c gap-fill, owner directive
 * 2026-12-19 "we need input"). Complements rt-printf.c (output side):
 * this fixture measures the INPUT side as linked on target —
 * getchar/fgets -> stdio-minimal.c.obj -> __getchar (targets/platform/
 * bbc/getchar.c) -> osrdch tail jump -> OSRDCH &FFE0.
 *
 * HARNESS FACT (inherited from the M2 osrdch fixture, run-m2-bindings.sh):
 * beebjit -terminal host stdin rides the RS423/serial-ULA path
 * (serial_ula.c source-verified), so the fixture selects RS423
 * explicitly (OSBYTE &02 X=1 — the D3 default is RS423, but the
 * fixture does not depend on it) and flushes the input buffers first
 * (OSBYTE &0F X<>0 = input class only, NAUG §9.6). The runner paces
 * the injected characters over stdin (same brace-group mechanism as
 * bjj-osrdch-*): 'A','B','C' for G; a NUL byte for Z; ESC for E;
 * "Hi\n" for F.
 *
 * PHASES
 *   G   multi-char round trip: three getchar() reads ('A','B','C'
 *       paced) recorded as hex — input -> getchar -> oswrch output.
 *       A putchar('Q') before G proves the stdio OUTPUT path coexists.
 *   Z   the 0x00-vs-EOF edge: getchar() on an injected NUL must
 *       return 0, NOT -1 (the platform __getchar NEVER returns EOF —
 *       see targets/platform/bbc/getchar.c SEMANTICS DECISION).
 *       ZOK (c==0) / ZEOF (c==-1 — would falsify the contract) /
 *       ZOTH (any other value — recorded).
 *   E   ESC pass-through consistency with M2 D2 (RS423 ESC = data):
 *       getchar() on the paced ESC (&1B) -> EOK (a=1B) / EOTH.
 *   F   fgets inheritance: fgets(buf, 8, stdin) on the paced
 *       "Hi\rABCDEFG" must store the first 7 chars (SIZE-1 stop —
 *       libc fgets stops AFTER '\n' or at size-1, no EOF branch;
 *       pinned-SDK bitcode measured) and NUL-terminate: FOK
 *       (n=7, h=48690D41424344 — puthex2 emits uppercase) / FOTH
 *       (values recorded). Two
 *       measurements ride here: CR is DATA for fgets (not a line
 *       terminator — the 3rd byte 0d is stored, the read continues);
 *       and the '\n' stop is UNTESTABLE on this harness — beebjit
 *       serial_ula.c:282-285 REWRITES every stdin 0x0A to 0x0D
 *       ("Rewrite \n to \r for BBC style input"), so the guest can
 *       never receive a LF via -terminal stdin (run 3 measured the
 *       consequence: the LF-terminated expectation blocked fgets
 *       until budget exhaustion — harness fact, not a product
 *       defect; recorded per §9).
 *
 * The fixture emits ASCII-only tokens through oswrch (no osnewl — tap
 * newline artifacts, M0 finding); the runner (run-m2-rtin.sh) extracts
 * values and derives the verdicts (§9-honest: timeout/crash/missing
 * output fail the run).
 *
 * Stream (single line; note "QQ" = literal marker Q + putchar('Q'),
 * "G41" = putstr(" G") + puthex2 with no separating space):
 *   RTIN-BEGIN QQ G41 42 43 GOK|GOTH Z a=XX ZOK|ZEOF|ZOTH
 *   E a=XX EOK|EOTH F n=XX h=... FOK|FOTH RTIN-END
 */
#include <stdint.h>
#include <stdio.h>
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
    int c1;
    int c2;
    int c3;
    int cz;
    int ce;
    char buf[8];
    int fn;
    int i;

    /* Setup: flush input buffers, select RS423 explicitly (harness
     * path — beebjit -terminal stdin; the D3 default is RS423 but the
     * fixture does not depend on it). */
    osbyte(0x0F, 1, 0);
    osbyte(0x02, 1, 0);

    putstr("RTIN-BEGIN Q");
    putchar('Q');                    /* stdio output path coexists */

    /* --- G: multi-char round trip via getchar() --- */
    c1 = getchar();
    c2 = getchar();
    c3 = getchar();
    putstr(" G");
    puthex2((uint8_t)c1);
    putstr(" ");
    puthex2((uint8_t)c2);
    putstr(" ");
    puthex2((uint8_t)c3);
    putstr((c1 == 'A' && c2 == 'B' && c3 == 'C') ? " GOK" : " GOTH");

    /* --- Z: the 0x00-vs-EOF edge --- */
    cz = getchar();
    putstr(" Z a=");
    puthex2((uint8_t)cz);
    putstr(cz == 0 ? " ZOK" : (cz == -1 ? " ZEOF" : " ZOTH"));

    /* --- E: ESC pass-through (M2 D2 consistency) --- */
    ce = getchar();
    putstr(" E a=");
    puthex2((uint8_t)ce);
    putstr(ce == 0x1B ? " EOK" : " EOTH");

    /* --- F: fgets read (size-1 stop; CR is data; see header) --- */
    fn = 0;
    (void)fgets(buf, sizeof buf, stdin);
    /* fgets returns buf (never NULL on this path — no EOF branch);
     * recover the length by scanning for the NUL (bounded). */
    while (fn < (int)sizeof buf && buf[fn] != '\0')
        ++fn;
    putstr(" F n=");
    puthex2((uint8_t)fn);
    putstr(" h=");
    for (i = 0; i < fn; ++i)
        puthex2((uint8_t)buf[i]);
    putstr((fn == 7 && (uint8_t)buf[0] == 'H' && (uint8_t)buf[1] == 'i' &&
            (uint8_t)buf[2] == '\r' && (uint8_t)buf[3] == 'A' &&
            (uint8_t)buf[4] == 'B' && (uint8_t)buf[5] == 'C' &&
            (uint8_t)buf[6] == 'D')
               ? " FOK" : " FOTH");

    putstr(" RTIN-END");
    return 0;
}
