/* BeebCC M2 — integer-formatting fixture (P4, PLAN §7:188 "integer
 * formatting"; design decision: minimal lib/ helper where a gap exists).
 *
 * GAP (measured, runner section I): the pinned libc provides integer
 * PARSING (atoi/strtol family) but NO fixed-width FORMATTING helper; the
 * only formatter is the printf family (≈ 4.8 KB linked — ~19% of the
 * &6300 payload budget). lib/ gap-fill provides itoa/utoa (32-bit,
 * no-printf). This fixture tests them on target.
 *
 * §9 independence: expected strings are EMBEDDED constants, hand-verified
 * on the host (gcc build of the same lib/ source; recorded in the runner
 * summary) — the implementation is never used to compute an expected
 * value. Width fact: int is 16-bit on this target, so int32 formatting
 * is the lib/ contribution (printf %d covers only the 16-bit domain).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   <<<RTFMT-BEGIN>>> FMT-OK | FMT-FAIL c=NN <<<RTFMT-END>>>
 * c = first failing case index (decimal, 2 digits).
 */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <bbc/mos.h>
#include <bbc/lib.h>

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void putdec2(uint8_t v)
{
    oswrch((uint8_t)('0' + (v / 10)));
    oswrch((uint8_t)('0' + (v % 10)));
}

static unsigned char buf[40];
static uint8_t case_id;
static uint8_t first_fail;

/* Compare out against the expected NUL-terminated string; record failure. */
static void check(const char *expected, size_t elen, size_t rlen)
{
    size_t i;
    if (rlen != elen) {
        if (first_fail == 0) first_fail = case_id;
        return;
    }
    for (i = 0; i < elen; ++i)
        if ((uint8_t)buf[i] != (uint8_t)expected[i]) {
            if (first_fail == 0) first_fail = case_id;
            return;
        }
}

int main(void)
{
    putstr("<<<RTFMT-BEGIN>>> ");

    /* ---- utoa base 10 ---- */
    case_id = 1;
    utoa(0u, (char *)buf, 10);        check("0", 1, strlen((char *)buf));
    case_id = 2;
    utoa(1u, (char *)buf, 10);        check("1", 1, strlen((char *)buf));
    case_id = 3;
    utoa(9u, (char *)buf, 10);        check("9", 1, strlen((char *)buf));
    case_id = 4;
    utoa(10u, (char *)buf, 10);       check("10", 2, strlen((char *)buf));
    case_id = 5;
    utoa(999999999u, (char *)buf, 10);
    check("999999999", 9, strlen((char *)buf));
    case_id = 6;
    utoa(4294967295u, (char *)buf, 10);   /* UINT32_MAX */
    check("4294967295", 10, strlen((char *)buf));

    /* ---- utoa base 2 ---- */
    case_id = 7;
    utoa(0u, (char *)buf, 2);         check("0", 1, strlen((char *)buf));
    case_id = 8;
    utoa(1u, (char *)buf, 2);         check("1", 1, strlen((char *)buf));
    case_id = 9;
    utoa(255u, (char *)buf, 2);       check("11111111", 8, strlen((char *)buf));
    case_id = 10;
    utoa(4294967295u, (char *)buf, 2);
    check("11111111111111111111111111111111", 32, strlen((char *)buf));

    /* ---- utoa base 16 ---- */
    case_id = 11;
    utoa(255u, (char *)buf, 16);      check("ff", 2, strlen((char *)buf));
    case_id = 12;
    utoa(49374u, (char *)buf, 16);    check("c0de", 4, strlen((char *)buf));

    /* ---- utoa base 36 ---- */
    case_id = 13;
    utoa(35u, (char *)buf, 36);       check("z", 1, strlen((char *)buf));
    case_id = 14;
    utoa(4294967295u, (char *)buf, 36);
    check("1z141z3", 7, strlen((char *)buf));

    /* ---- utoa invalid base: returns 0, writes NOTHING ---- */
    case_id = 15;
    buf[0] = 0x7E; buf[1] = 0x7E;
    {
        size_t r = utoa(5u, (char *)buf, 1);
        if (r != 0 || buf[0] != 0x7E || buf[1] != 0x7E) {
            if (first_fail == 0) first_fail = case_id;
        }
    }

    /* ---- itoa ---- */
    case_id = 16;
    itoa(0, (char *)buf);             check("0", 1, strlen((char *)buf));
    case_id = 17;
    itoa(-1, (char *)buf);            check("-1", 2, strlen((char *)buf));
    case_id = 18;
    itoa(42, (char *)buf);            check("42", 2, strlen((char *)buf));
    case_id = 19;
    itoa(-42, (char *)buf);           check("-42", 3, strlen((char *)buf));
    case_id = 20;
    itoa(2147483647, (char *)buf);    /* INT32_MAX */
    check("2147483647", 10, strlen((char *)buf));
    case_id = 21;
    itoa(-2147483647 - 1, (char *)buf);   /* INT32_MIN — written as an
                                           * expression (literal -2147483648
                                           * would parse as unary minus on a
                                           * 16-bit int literal) */
    check("-2147483648", 11, strlen((char *)buf));

    /* ---- return-value contract: length == strlen, NUL-terminated ---- */
    case_id = 22;
    {
        size_t r = utoa(1234567u, (char *)buf, 10);
        if (r != 7 || strcmp((char *)buf, "1234567") != 0) {
            if (first_fail == 0) first_fail = case_id;
        }
    }
    case_id = 23;
    {
        size_t r = itoa(-98765, (char *)buf);
        if (r != 6 || strcmp((char *)buf, "-98765") != 0) {
            if (first_fail == 0) first_fail = case_id;
        }
    }

    if (first_fail == 0) {
        putstr("FMT-OK <<<RTFMT-END>>>");
    } else {
        putstr("FMT-FAIL c=");
        putdec2(first_fail);
        putstr(" <<<RTFMT-END>>>");
    }
    return 0;
}