/* BeebCC M2 — string-routine correctness fixture (P2, PLAN §7:188
 * "Reuse TESTED ... string routines").
 *
 * WHAT IS MEASURED: the libc weak string routines (string.c.obj: strcpy,
 * strncpy, strcat, strncat, strcmp, strncmp, strchr, strrchr, strstr,
 * strspn, strcspn, strpbrk, strlen, strtok) as actually linked on target.
 * The availability audit (runner section I) records the provider per opt
 * level; the fixtures here test the routines the image really pulls.
 *
 * §9 / design-decision-2 depth: edge cases (empty, NUL boundary, exact
 * length, truncation) + seeded PRNG vectors with hand-written oracle
 * loops (the routine under test is NEVER used to compute an expected
 * value). Plain-char signedness is NOT relied upon: strcmp/memcmp-class
 * ordering is asserted as UNSIGNED-CHAR comparison per the C standard,
 * probed explicitly with 0x7F vs 0x80.
 *
 * PRNG: xorshift32, FIXED SEED 0x0C0FFEE1 (deterministic; §9 seed field).
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   <<<RTSTR-BEGIN>>> STRLEN-OK|FAIL STRCPY-OK|FAIL STRNCPY-OK|FAIL
 *   STRCMP-OK|FAIL STRNCMP-OK|FAIL STRCAT-OK|FAIL STRNCAT-OK|FAIL
 *   AUD3-OK|FAIL STRCHR-OK|FAIL STRSPN-OK|FAIL STRVEC-OK|FAIL STRDONE
 *   f=NNNN d=HHHH <<<RTSTR-END>>>
 * AUD3 = the three-bit audit fixture (BEEBCC-Audit-1.0.4 finding 3:
 * strncat sentinel, strrchr terminator, strstr empty needle) + the
 * exact-length / zero-count / empty / terminator / guarded-buffer
 * extension matrix. The image links lib/src/bbc-strings.c (strong
 * strncat/strrchr overrides + __wrap_strstr under -Wl,--wrap=strstr;
 * runner rt_build) — the pinned libc's three deviations are NOT
 * acceptable results here (STRNCAT-DEV is retired; decision record:
 * header of lib/src/bbc-strings.c).
 */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <bbc/mos.h>

static unsigned char buf1[32];
static unsigned char buf2[32];
static unsigned char sbuf[64];
static unsigned char tbuf[64];

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void puthex2(uint8_t v)
{
    static const char hx[] = "0123456789ABCDEF";
    oswrch((uint8_t)hx[v >> 4]);
    oswrch((uint8_t)hx[v & 0x0F]);
}

static void puthex4(uint16_t v)
{
    puthex2((uint8_t)(v >> 8));
    puthex2((uint8_t)v);
}

/* xorshift32, fixed seed */
static uint32_t prs = 0x0C0FFEE1u;
static uint32_t rnd(void)
{
    prs ^= prs << 13;
    prs ^= prs >> 17;
    prs ^= prs << 5;
    return prs;
}

static uint16_t fails;
static uint16_t digest;

static void bad(uint8_t a, uint8_t b)
{
    ++fails;
    digest ^= (uint16_t)a ^ ((uint16_t)b << 8);
}

/* ---- independent oracle loops (hand-written; never libc) ---- */
static size_t or_strlen(const unsigned char *s)
{
    size_t n = 0;
    while (s[n] != 0) ++n;
    return n;
}

/* unsigned-char ordering oracle (C standard: strcmp compares as unsigned char) */
static int or_strcmp(const unsigned char *a, const unsigned char *b)
{
    size_t i = 0;
    while (a[i] != 0 || b[i] != 0) {
        if (a[i] != b[i])
            return (a[i] < b[i]) ? -1 : 1;
        ++i;
    }
    return 0;
}

static void or_strcpy(unsigned char *d, const unsigned char *s)
{
    size_t i = 0;
    while (s[i] != 0) { d[i] = s[i]; ++i; }
    d[i] = 0;
}

static int sign_of(int v) { return (v < 0) ? -1 : (v > 0 ? 1 : 0); }

int main(void)
{
    uint8_t i, n;

    putstr("<<<RTSTR-BEGIN>>> ");

    /* ---- 1. STRLEN: empty / 1 / boundary / embedded-NUL stop ---- */
    {
        uint16_t gf = fails;
        /* "" -> 0 */
        buf1[0] = 0;
        if (strlen((char *)buf1) != 0) bad(0, 1);
        /* "A" -> 1 */
        buf1[0] = 'A'; buf1[1] = 0;
        if (strlen((char *)buf1) != 1) bad('A', 2);
        /* 8 chars -> 8 (exact buffer boundary) */
        for (i = 0; i < 8; ++i) buf1[i] = (uint8_t)('a' + i);
        buf1[8] = 0;
        if (strlen((char *)buf1) != 8) bad(8, 3);
        /* embedded NUL: strlen stops at the FIRST NUL */
        buf1[0] = 'X'; buf1[1] = 0; buf1[2] = 'Y'; buf1[3] = 0;
        if (strlen((char *)buf1) != 1) bad(1, 4);
        /* 31 chars in a 32 buffer -> 31 */
        for (i = 0; i < 31; ++i) buf1[i] = (uint8_t)('0' + (i % 10));
        buf1[31] = 0;
        if (strlen((char *)buf1) != 31) bad(31, 5);
        if (fails == gf) putstr("STRLEN-OK ");
        else { putstr("STRLEN-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 2. STRCPY: exact copy, 1 char, empty source ---- */
    {
        uint16_t gf = fails;
        /* empty source */
        buf1[0] = 0x7E;                 /* sentinel overwritten by the NUL */
        buf1[1] = 0x7E;
        sbuf[0] = 0;
        strcpy((char *)buf1, (const char *)sbuf);
        if (buf1[0] != 0 || buf1[1] != 0x7E) bad(0, buf1[0]);
        /* 1 char */
        sbuf[0] = 'Z'; sbuf[1] = 0;
        buf1[0] = 0x7E; buf1[1] = 0x7E; buf1[2] = 0x7E;
        strcpy((char *)buf1, (const char *)sbuf);
        if (buf1[0] != 'Z' || buf1[1] != 0) bad('Z', buf1[0]);
        /* 16-char copy vs oracle */
        for (i = 0; i < 16; ++i) sbuf[i] = (uint8_t)(0x20 + i);
        sbuf[16] = 0;
        or_strcpy(buf2, sbuf);
        strcpy((char *)buf1, (const char *)sbuf);
        for (i = 0; i <= 16; ++i)
            if (buf1[i] != buf2[i]) bad(buf2[i], buf1[i]);
        if (fails == gf) putstr("STRCPY-OK ");
        else { putstr("STRCPY-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 3. STRNCPY: C99 padding / exact / truncation ---- */
    {
        uint16_t gf = fails;
        /* source shorter than n: padded with NULs up to n */
        sbuf[0] = 'A'; sbuf[1] = 'B'; sbuf[2] = 0;
        for (i = 0; i < 8; ++i) buf1[i] = 0x7E;
        strncpy((char *)buf1, (const char *)sbuf, 8);
        for (i = 0; i < 8; ++i) {
            uint8_t want = (i < 2) ? (uint8_t)('A' + i) : 0;
            if (buf1[i] != want) bad(want, buf1[i]);
        }
        /* source length == n: no NUL written within n */
        for (i = 0; i < 4; ++i) sbuf[i] = (uint8_t)('a' + i);
        for (i = 0; i < 4; ++i) buf1[i] = 0x7E;
        strncpy((char *)buf1, (const char *)sbuf, 4);
        for (i = 0; i < 4; ++i)
            if (buf1[i] != (uint8_t)('a' + i)) bad((uint8_t)('a' + i), buf1[i]);
        /* source longer than n: truncated, NO NUL terminator.
         * Sentinel note: the padding subcase's memset zeroed buf1[2..7];
         * the sentinel MUST be re-established at buf1[4] here (prefill 5
         * bytes), otherwise the "byte 4 untouched" check tests a stale
         * premise. (An earlier revision prefilled only buf1[0..3] and the
         * on-target run failed with exactly f=0001 on this check.) */
        for (i = 0; i < 6; ++i) sbuf[i] = (uint8_t)('x' + i);
        for (i = 0; i < 5; ++i) buf1[i] = 0x7E;
        strncpy((char *)buf1, (const char *)sbuf, 4);
        for (i = 0; i < 4; ++i)
            if (buf1[i] != (uint8_t)('x' + i)) bad((uint8_t)('x' + i), buf1[i]);
        if (buf1[4] != 0x7E) bad(0x7E, buf1[4]);   /* byte 4 untouched */
        if (fails == gf) putstr("STRNCPY-OK ");
        else { putstr("STRNCPY-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 4. STRCMP: equality / order / unsigned-char probe ---- */
    {
        uint16_t gf = fails;
        /* equal */
        for (i = 0; i < 8; ++i) { sbuf[i] = (uint8_t)('m' + i); tbuf[i] = (uint8_t)('m' + i); }
        sbuf[8] = 0; tbuf[8] = 0;
        if (strcmp((char *)sbuf, (char *)tbuf) != 0) bad(0, 1);
        /* empty vs non-empty: "" < "A" */
        sbuf[0] = 0; tbuf[0] = 'A'; tbuf[1] = 0;
        if (strcmp((char *)sbuf, (char *)tbuf) >= 0) bad(0, 2);
        /* prefix: "AB" < "ABC" */
        sbuf[0] = 'A'; sbuf[1] = 'B'; sbuf[2] = 0;
        tbuf[0] = 'A'; tbuf[1] = 'B'; tbuf[2] = 'C'; tbuf[3] = 0;
        if (strcmp((char *)sbuf, (char *)tbuf) >= 0) bad(1, 3);
        /* unsigned-char ordering: 0x7F... < 0x80... (C: unsigned char) */
        sbuf[0] = 0x7F; sbuf[1] = 0;
        tbuf[0] = 0x80; tbuf[1] = 0;
        if (strcmp((char *)sbuf, (char *)tbuf) >= 0) bad(0x7F, 0x80);
        /* oracle agreement on a seeded pair set */
        for (n = 0; n < 16; ++n) {
            uint8_t la = (uint8_t)(rnd() & 7);
            uint8_t lb = (uint8_t)(rnd() & 7);
            for (i = 0; i < la; ++i) sbuf[i] = (uint8_t)(0x20 + (rnd() & 0x5F));
            sbuf[la] = 0;
            for (i = 0; i < lb; ++i) tbuf[i] = (uint8_t)(0x20 + (rnd() & 0x5F));
            tbuf[lb] = 0;
            if (sign_of(strcmp((char *)sbuf, (char *)tbuf)) != sign_of(or_strcmp(sbuf, tbuf)))
                bad(sbuf[0], tbuf[0]);
        }
        if (fails == gf) putstr("STRCMP-OK ");
        else { putstr("STRCMP-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 5. STRNCMP: prefix / NUL boundary / difference at n ---- */
    {
        uint16_t gf = fails;
        /* equal prefixes */
        for (i = 0; i < 8; ++i) { sbuf[i] = (uint8_t)('q' + i); tbuf[i] = (uint8_t)('q' + i); }
        sbuf[8] = 0; tbuf[8] = 0;
        if (strncmp((char *)sbuf, (char *)tbuf, 8) != 0) bad(0, 1);
        /* difference exactly at position n: tbuf[7] incremented ->
         * sbuf < tbuf -> the result MUST be negative. (An earlier revision
         * asserted the opposite sign and misfired; the on-target run that
         * exposed it failed with exactly f=0001.) */
        tbuf[7] = (uint8_t)(tbuf[7] + 1);
        if (strncmp((char *)sbuf, (char *)tbuf, 8) >= 0) bad(sbuf[7], tbuf[7]);
        /* NUL boundary: "AB" vs "AB\0X" with n=3 -> compares the NULs -> equal */
        sbuf[0] = 'A'; sbuf[1] = 'B'; sbuf[2] = 0; sbuf[3] = 'X';
        tbuf[0] = 'A'; tbuf[1] = 'B'; tbuf[2] = 0;
        if (strncmp((char *)sbuf, (char *)tbuf, 3) != 0) bad(2, 3);
        if (fails == gf) putstr("STRNCMP-OK ");
        else { putstr("STRNCMP-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 6. STRCAT: append at boundaries (strict C conformance) ---- */
    {
        uint16_t gf = fails;
        /* append to "" */
        buf1[0] = 0;
        sbuf[0] = 'H'; sbuf[1] = 'i'; sbuf[2] = 0;
        strcat((char *)buf1, (const char *)sbuf);
        if (buf1[0] != 'H' || buf1[1] != 'i' || buf1[2] != 0) bad('H', buf1[0]);
        /* append at mid-position (NUL at 3 of a 6-char buffer) */
        for (i = 0; i < 6; ++i) buf1[i] = (uint8_t)('0' + i);
        buf1[3] = 0; buf1[4] = 0x7E; buf1[5] = 0x7E;
        sbuf[0] = 'Z'; sbuf[1] = 0;
        strcat((char *)buf1, (const char *)sbuf);
        if (buf1[3] != 'Z' || buf1[4] != 0 || buf1[5] != 0x7E) bad('Z', buf1[3]);
        if (fails == gf) putstr("STRCAT-OK ");
        else { putstr("STRCAT-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 6b. STRNCAT: append at most n chars + ALWAYS a terminating NUL
     * (C99 7.23.12.4) — STRICT since the audit-3 fix (BEEBCC-Audit-1.0.4
     * finding 3): the pinned libc's no-NUL deviation (strlen(src) >= n
     * routed through strncpy) is RETIRED — the image links the conformant
     * lib/src/bbc-strings.c override; STRNCAT-DEV is no longer emitted.
     * Cases: short-src / truncated-src (the old deviation signature, now
     * required) / zero-count / exact-length / empty-src / empty-dst, each
     * with a guarded sentinel byte past the write region. */
    {
        uint16_t gf = fails;
        /* strlen(src) < n: append all + NUL, sentinel untouched */
        for (i = 0; i < 8; ++i) buf1[i] = (uint8_t)('a' + i);
        buf1[4] = 0;
        sbuf[0] = 'P'; sbuf[1] = 'Q'; sbuf[2] = 0;
        strncat((char *)buf1, (const char *)sbuf, 8);
        /* buf1[4..5]="PQ", buf1[6]=NUL, buf1[7]='h' untouched */
        if (buf1[4] != 'P' || buf1[5] != 'Q' || buf1[6] != 0 || buf1[7] != 'h')
            bad('P', buf1[4]);
        /* strlen(src) >= n: truncate at n + MANDATORY NUL (the retired
         * deviation signature — the pinned libc left buf1[6] = 'g') */
        for (i = 0; i < 12; ++i) buf1[i] = (uint8_t)('a' + i);
        buf1[4] = 0;
        sbuf[0] = 'P'; sbuf[1] = 'Q'; sbuf[2] = 'R'; sbuf[3] = 'S'; sbuf[4] = 0;
        strncat((char *)buf1, (const char *)sbuf, 2);
        /* conformant: buf1[4..5]="PQ", buf1[6]=NUL, buf1[7]='h' untouched */
        if (buf1[4] != 'P' || buf1[5] != 'Q' || buf1[6] != 0 || buf1[7] != 'h')
            bad('P', buf1[6]);
        /* zero count: only the terminating NUL is written; src untouched
         * beyond the read of s2[0]; sentinel at buf1[2] untouched */
        for (i = 0; i < 4; ++i) buf1[i] = (uint8_t)('a' + i);
        buf1[1] = 0; buf1[2] = 0x7E;
        sbuf[0] = 'X'; sbuf[1] = 'Y'; sbuf[2] = 0;
        strncat((char *)buf1, (const char *)sbuf, 0);
        if (buf1[0] != 'a' || buf1[1] != 0 || buf1[2] != 0x7E)
            bad('a', buf1[1]);
        /* exact length (strlen(src) == n): all n copied + NUL, sentinel
         * at buf1[4] untouched */
        for (i = 0; i < 6; ++i) buf1[i] = (uint8_t)('a' + i);
        buf1[2] = 0; buf1[3] = 0x7E;
        sbuf[0] = 'P'; sbuf[1] = 'Q'; sbuf[2] = 0;
        strncat((char *)buf1, (const char *)sbuf, 2);
        if (buf1[2] != 'P' || buf1[3] != 'Q' || buf1[4] != 0 || buf1[5] != 'f')
            bad('P', buf1[3]);
        /* empty src: dst keeps its content + NUL appended at the end */
        buf1[0] = 'A'; buf1[1] = 0; buf1[2] = 0x7E;
        sbuf[0] = 0;
        strncat((char *)buf1, (const char *)sbuf, 3);
        if (buf1[0] != 'A' || buf1[1] != 0 || buf1[2] != 0x7E)
            bad('A', buf1[1]);
        /* empty dst: src appended from position 0 + NUL */
        buf1[0] = 0; buf1[1] = 0x7E;
        sbuf[0] = 'Z'; sbuf[1] = 0;
        strncat((char *)buf1, (const char *)sbuf, 5);
        if (buf1[0] != 'Z' || buf1[1] != 0 || buf1[2] != 0x7E)
            bad('Z', buf1[0]);
        if (fails == gf) putstr("STRNCAT-OK ");
        else { putstr("STRNCAT-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 6c. AUD3: the three-bit audit fixture (BEEBCC-Audit-1.0.4
     * finding 3) + the extension matrix (exact-length / zero-count /
     * empty / terminator / guarded-buffer) for strncat/strrchr/strstr,
     * against the lib/src/bbc-strings.c overrides linked in (runner
     * rt_build: strong strncat/strrchr + __wrap_strstr under
     * -Wl,--wrap=strstr). Bit 1: append one byte of "bc" to "a" — byte
     * 2 must be zero. Bit 2: strrchr("bc", 0) must point at the final
     * NUL. Bit 3: strstr(empty, empty) must return the first argument.
     * The pinned libc fails all three bits (reproduced pre-fix); the
     * conformant result is REQUIRED (STRNCAT-DEV retired; decision
     * record: header of lib/src/bbc-strings.c). */
    {
        uint16_t gf = fails;
        /* bit 1: strncat("a", "bc", 1) -> "ab" + NUL at index 2. s1 is a
         * TERMINATED string ("a\0"); the sentinel guards byte 2+ (the
         * fixture's first revision left s1 unterminated — the end-scan
         * ran into BSS zeros; the host oracle reproduced the same
         * f=0002/d=0003 signature before the target run, caught here). */
        buf1[0] = 'a'; buf1[1] = 0; buf1[2] = 0x7E; buf1[3] = 0x7E;
        sbuf[0] = 'b'; sbuf[1] = 'c'; sbuf[2] = 0;
        strncat((char *)buf1, (const char *)sbuf, 1);
        if (buf1[0] != 'a' || buf1[1] != 'b' || buf1[2] != 0 || buf1[3] != 0x7E)
            bad('b', buf1[2]);
        /* bit 1 extension: zero-count copies NOTHING from src — the
         * terminator stays at index 1, the sentinel at 2 untouched */
        buf1[0] = 'a'; buf1[1] = 0; buf1[2] = 0x7E;
        strncat((char *)buf1, (const char *)sbuf, 0);
        if (buf1[0] != 'a' || buf1[1] != 0 || buf1[2] != 0x7E)
            bad('a', buf1[1]);
        /* bit 2: strrchr("bc", 0) -> the final NUL (index 2) */
        sbuf[0] = 'b'; sbuf[1] = 'c'; sbuf[2] = 0;
        if (strrchr((const char *)sbuf, 0) != (const char *)sbuf + 2)
            bad(2, 1);
        /* bit 2 extension: empty string — the terminator IS index 0 */
        sbuf[0] = 0;
        if (strrchr((const char *)sbuf, 0) != (const char *)sbuf)
            bad(0, 2);
        /* bit 2 extension: last occurrence wins ('b' in "abcba" -> idx 3,
         * not idx 0); absent non-NUL char -> NULL */
        sbuf[0]='a'; sbuf[1]='b'; sbuf[2]='c'; sbuf[3]='b'; sbuf[4]='a'; sbuf[5]=0;
        if (strrchr((const char *)sbuf, 'b') != (const char *)sbuf + 3)
            bad(3, 3);
        if (strrchr((const char *)sbuf, 'z') != NULL) bad(0, 4);
        /* bit 3: strstr("", "") -> the FIRST argument */
        sbuf[0] = 0;
        tbuf[0] = 0;
        if (strstr((const char *)sbuf, (const char *)tbuf) != (const char *)sbuf)
            bad(0, 5);
        /* bit 3 extension: empty needle in a non-empty haystack -> s1;
         * empty haystack + non-empty needle -> NULL */
        sbuf[0]='a'; sbuf[1]='b'; sbuf[2]='c'; sbuf[3]=0;
        if (strstr((const char *)sbuf, (const char *)tbuf) != (const char *)sbuf)
            bad(0, 6);
        tbuf[0] = 0;
        if (strstr((const char *)tbuf, (const char *)sbuf) != NULL)
            bad(0, 7);
        /* bit 3 extension: middle occurrence; needle longer than
         * haystack -> NULL; guarded sentinel past the haystack untouched
         * (strstr must not write) */
        sbuf[3] = 0x7E;
        tbuf[0]='b'; tbuf[1]='c'; tbuf[2]=0;
        if (strstr((const char *)sbuf, (const char *)tbuf) != (const char *)sbuf + 1)
            bad(1, 8);
        tbuf[0]='a'; tbuf[1]='b'; tbuf[2]='c'; tbuf[3]='d'; tbuf[4]=0;
        if (strstr((const char *)sbuf, (const char *)tbuf) != NULL)
            bad(0, 9);
        if (sbuf[3] != 0x7E) bad(0x7E, sbuf[3]);
        if (fails == gf) putstr("AUD3-OK ");
        else { putstr("AUD3-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 7. STRCHR / STRRCHR / STRSTR: found / absent / NUL search ---- */
    {
        uint16_t gf = fails;
        /* "ABCDEF": find 'A' (head), 'D' (middle), absent 'Z' */
        sbuf[0]='A'; sbuf[1]='B'; sbuf[2]='C'; sbuf[3]='D'; sbuf[4]='E'; sbuf[5]='F'; sbuf[6]=0;
        if (strchr((char *)sbuf, 'A') != (char *)sbuf) bad('A', 0);
        if (strchr((char *)sbuf, 'D') != (char *)sbuf + 3) bad('D', 0);
        if (strchr((char *)sbuf, 'Z') != NULL) bad('Z', 1);
        /* NUL search: strchr(s, '\0') -> pointer to the terminator */
        if (strchr((char *)sbuf, '\0') != (char *)sbuf + 6) bad(6, 2);
        /* strrchr last occurrence: "ABBA" -> the LAST 'A' is index 3
         * (an earlier revision expected index 2 — miscounted; the
         * on-target run that exposed it failed with exactly f=0001) */
        tbuf[0]='A'; tbuf[1]='B'; tbuf[2]='B'; tbuf[3]='A'; tbuf[4]=0;
        if (strrchr((char *)tbuf, 'A') != (char *)tbuf + 3) bad(3, 3);
        /* strstr: "" found at head; "CD" at middle; absent "YZ" */
        if (strstr((char *)sbuf, "") != (char *)sbuf) bad(0, 4);
        if (strstr((char *)sbuf, "CD") != (char *)sbuf + 2) bad(2, 5);
        if (strstr((char *)sbuf, "YZ") != NULL) bad(0, 6);
        /* strstr with needle longer than haystack -> absent */
        if (strstr((char *)sbuf, "ABCDEFX") != NULL) bad(0, 7);
        if (fails == gf) putstr("STRCHR-OK ");
        else { putstr("STRCHR-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 8. STRSPN / STRCSPN / STRPBRK: membership classes ---- */
    {
        uint16_t gf = fails;
        /* "aaabccc" with accept "a":
         * strspn  = initial segment WITH chars from accept  -> 3 ('aaa')
         * strcspn = initial segment WITHOUT chars from accept -> 0
         *          (s[0]='a' IS in the accept set; C99 7.23.13.6. An
         *          earlier revision expected the complement value 3 and
         *          misfired — one of the two f=0002 failures on target.) */
        sbuf[0]='a'; sbuf[1]='a'; sbuf[2]='a'; sbuf[3]='b'; sbuf[4]='c'; sbuf[5]='c'; sbuf[6]='c'; sbuf[7]=0;
        tbuf[0]='a'; tbuf[1]=0;
        if (strspn((char *)sbuf, (char *)tbuf) != 3) bad(3, 0);
        if (strcspn((char *)sbuf, (char *)tbuf) != 0) bad(0, 1);
        /* strpbrk: first char in "bc" -> index 3 */
        tbuf[0]='b'; tbuf[1]='c'; tbuf[2]=0;
        if (strpbrk((char *)sbuf, (char *)tbuf) != (char *)sbuf + 3) bad(3, 2);
        /* empty accept string: strspn = 0; strcspn = WHOLE string length
         * (no character is "in" the empty set, so all 7 chars qualify —
         * an earlier revision expected 0 and misfired — the other
         * f=0002 failure on target); strpbrk = NULL */
        tbuf[0] = 0;
        if (strspn((char *)sbuf, (char *)tbuf) != 0) bad(0, 3);
        if (strcspn((char *)sbuf, (char *)tbuf) != 7) bad(7, 4);
        if (strpbrk((char *)sbuf, (char *)tbuf) != NULL) bad(0, 5);
        if (fails == gf) putstr("STRSPN-OK ");
        else { putstr("STRSPN-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    /* ---- 9. seeded vectors: strlen/strcmp/strcpy vs oracle loops ---- */
    {
        uint16_t gf = fails;
        for (n = 0; n < 64; ++n) {
            uint8_t len = (uint8_t)(rnd() & 15);          /* 0..15 */
            for (i = 0; i < len; ++i) {
                uint32_t r = rnd();
                /* printable + occasional high byte (unsigned ordering) */
                sbuf[i] = (uint8_t)((r & 0x40) ? (0x20 + (r & 0x5F)) : (0x80 + (r & 0x7F)));
            }
            sbuf[len] = 0;
            /* strlen vs oracle */
            if (strlen((char *)sbuf) != or_strlen(sbuf))
                bad((uint8_t)len, (uint8_t)strlen((char *)sbuf));
            /* second string, strcmp sign vs oracle */
            uint8_t len2 = (uint8_t)(rnd() & 15);
            for (i = 0; i < len2; ++i) tbuf[i] = (uint8_t)(0x20 + (rnd() & 0x5F));
            tbuf[len2] = 0;
            if (sign_of(strcmp((char *)sbuf, (char *)tbuf)) != sign_of(or_strcmp(sbuf, tbuf)))
                bad(sbuf[0], tbuf[0]);
            /* strcpy vs oracle copy */
            for (i = 0; i < 32; ++i) buf1[i] = 0x7E;
            or_strcpy(buf2, sbuf);
            strcpy((char *)buf1, (const char *)sbuf);
            for (i = 0; i <= len; ++i)
                if (buf1[i] != buf2[i]) bad(buf2[i], buf1[i]);
        }
        if (fails == gf) putstr("STRVEC-OK ");
        else { putstr("STRVEC-FAIL f="); puthex4((uint16_t)(fails - gf)); putstr(" "); }
    }

    putstr("STRDONE f=");
    puthex4(fails);
    putstr(" d=");
    puthex4(digest);
    putstr(" <<<RTSTR-END>>>");
    return 0;
}