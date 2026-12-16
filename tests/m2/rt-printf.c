/* BeebCC M2 — console I/O fixture (P3, PLAN §7:188 "Add small console
 * I/O"; decision-3 matrix: %d %u %x %c %s minimum via the __putchar→
 * oswrch route landed in M0).
 *
 * WHAT IS MEASURED: the printf family as linked on target (printf.cc.obj
 * + stdio-minimal + putchar.c → __putchar → OSWRCH &FFEE). The minimum
 * matrix (decision 3) runs on target; the newline behavior is RECORDED
 * (M0 capture discipline: CR/LF through the RS423 tap are VDU cursor
 * commands producing artifacts at line ends — the fixture keeps the
 * literal-asserted stream newline-free and isolates the newline case).
 *
 * Width facts under test: int is 16-bit on this target (PLAN §7), so the
 * %d/%u boundary vectors are the 16-bit extremes (32767/-32768/65535).
 *
 * Stream (single line, ASCII-only, no osnewl in the asserted region):
 *   <<<RTPR-BEGIN>>> <D1 literal matrix> <<<RTPR-D1>>> <D2 newline case>
 *   <<<RTPR-D2>>> <<<RTPR-END>>>
 * D1 expected (byte-exact, runner-asserted via m1check):
 *   "042-4232767-32768 065535 0ffc0deaffff Az strrt 42 x ff% Q"
 *   (%d: 0,42,-42,32767,-32768 | %u: 0,65535 | %x: 0,ff,c0de,ffff |
 *    %c: A,z | %s: "str","","rt" | multi: "42 x ff" | %%: "%" | putchar: Q)
 */
#include <stdint.h>
#include <stdio.h>
#include <bbc/mos.h>

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

/* runtime-opaque string for the %s test (defeats constant folding) */
static const char rstr[] = "rt";
volatile const char *volatile rsp = rstr;

int main(void)
{
    putstr("<<<RTPR-BEGIN>>> ");

    /* ---- D1: the decision-3 minimum matrix, newline-free ---- */
    /* %d — 16-bit int boundaries */
    printf("%d", 0);            /* "0" */
    printf("%d", 42);           /* "42" */
    printf("%d", -42);          /* "-42" */
    printf("%d", 32767);        /* INT16_MAX */
    printf("%d", -32767 - 1);   /* INT16_MIN (written as an expression: the
                                 * literal -32768 would parse as unary minus
                                 * on a 16-bit int and become long) */
    putstr(" ");
    /* %u — unsigned 16-bit */
    printf("%u", 0);            /* "0" */
    printf("%u", 65535u);       /* UINT16_MAX (u-suffix keeps it unsigned) */
    putstr(" ");
    /* %x — hex, no leading zeros */
    printf("%x", 0);            /* "0" */
    printf("%x", 255);          /* "ff" */
    printf("%x", 49374u);       /* "c0de" (49374 = 0xC0DE; host-verified) */
    printf("%x", 65535u);       /* "ffff" */
    putstr(" ");
    /* %c — character */
    printf("%c", 'A');          /* "A" */
    printf("%c", 'z');          /* "z" */
    putstr(" ");
    /* %s — string (literal + runtime-opaque pointer) */
    printf("%s", "str");        /* "str" */
    printf("%s", "");           /* "" (empty) */
    printf("%s", rsp);          /* "rt" */
    putstr(" ");
    /* multi-argument + literal + escaped percent */
    printf("%d %s %x", 42, "x", 255);   /* "42 x ff" */
    printf("%%");                         /* "%" */
    putstr(" ");
    /* putchar — the direct __putchar route (single char) */
    putchar('Q');                         /* "Q" */
    putstr(" <<<RTPR-D1>>> ");

    /* ---- D2: newline behavior — RECORDED, not literal-asserted ----
     * printf("%d\n", 7) emits "7" then LF (0x0A) through __putchar→OSWRCH.
     * puts("pt") emits "pt" then LF. On the beebjit -terminal RS423 tap
     * the LF is a VDU cursor command (M0 capture discipline) — the bytes
     * between the markers are recorded as evidence, the tokens themselves
     * are asserted. */
    printf("%d\n", 7);           /* "7" + LF */
    puts("pt");                  /* "pt" + LF */
    putstr(" <<<RTPR-D2>>> <<<RTPR-END>>>");
    return 0;
}