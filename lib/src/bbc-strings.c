/* BeebCC — lib/ libc string overrides (audit BEEBCC-Audit-1.0.4 finding 3,
 * 2026-12-22). This header IS the decision record: override-vs-pin
 * decision, measured weak/strong link mechanism, integration contract.
 *
 * The pinned SDK (v23.4.0, mos-platform/common/c/string.c) ships three
 * C99-violating string routines; the audit reproduced all three in linked
 * BBC binaries at -O0/-O2/-Os/-Oz with -fno-builtin:
 *
 *   1. strncat (string.c:42): routes strlen(src) >= n through strncpy,
 *      which writes n bytes and NO terminator — C99 7.23.12.4 requires
 *      the appended NUL. (Recorded pre-fix as STRNCAT-DEV in
 *      docs/feature-table.md note 2; disposition: ACCEPT DEVIATION.)
 *   2. strrchr (string.c:104): `for (; *s; ++s)` stops BEFORE testing the
 *      terminator — strrchr(s, 0) must point at the final NUL
 *      (C99 7.23.12.7), so the loop must test it.
 *   3. strstr (string.c:126): `while (*s1)` never enters for an empty
 *      haystack — strstr(s1, "") must return s1 (C99 7.23.12.8; the
 *      audit's bit 3 is strstr("", "") == s1).
 *
 * MECHANISM (measured 2026-12-22, both -fno-lto and -flto):
 *   - strncat/strrchr are WEAK in the platform libc.a (string.c.obj), so
 *     the strong definitions here win over the archive members at link
 *     time (strong-beats-weak; no duplicate-symbol error — the member is
 *     still extracted for the other routines the program uses).
 *   - strstr is STRONG (T) in libc.a and string.c.obj is one archive
 *     member: any program that also uses strlen/strchr/... extracts the
 *     member, and a strong strstr here then collides ("duplicate symbol:
 *     strstr" — lld, verified in BOTH LTO modes). A weak override would
 *     lose to the libc's strong one (the audit's caution). The working
 *     mechanism is therefore the linker wrap: link this file together
 *     with -Wl,--wrap=strstr; lld rewrites every reference to strstr to
 *     __wrap_strstr (verified by disassembly: jsr __wrap_strstr in both
 *     modes) and leaves the libc definition untouched (no collision).
 *     __real_strstr remains available to reach the pinned implementation.
 *
 * INTEGRATION CONTRACT (owner decision 2026-12-23 — CONFORMANCE BY
 * DEFAULT): the DRIVER auto-wires this file into EVERY link —
 * driver/beebcc.py adds lib/src/bbc-strings.c to the link inputs (FP-
 * wiring precedent position) AND -Wl,--wrap=strstr to the link opts for
 * all targets/ROM profiles. Every default beebcc build is therefore
 * conformant; programs referencing none of the three routines dead-strip
 * the object at zero cost (--gc-sections; byte-identity gates hold).
 * Explicit wiring is REDUNDANT but still accepted: the driver dedupes
 * the input (same source compiled twice = duplicate strong symbols) and
 * a repeated wrap flag is idempotent in lld; tests/m2/run-m2-runtime.sh
 * rt_build wires explicitly via raw clang and keeps working as-is.
 * Without the wrap flag __wrap_strstr is dead code and the pinned strstr
 * stays in effect — the flag is part of the contract, not an option
 * (the driver always passes it). Cost: three small routines; the object
 * is pulled per-symbol-reference like every lib/src TU (bbc-lib.c
 * pattern).
 *
 * CONVENTIONS (lib/include/bbc/lib.h): C99 freestanding; no heap, no
 * stdio, no libc dependency beyond <stddef.h>/<string.h> types — the
 * routines are hand-rolled (no strlen/strncpy calls) so the overrides
 * pull nothing beyond themselves. 16-bit size_t/pointers per the data
 * model; the loops are byte-indexed and width-agnostic.
 */
#include <stddef.h>
#include <string.h>

/* C99 7.23.12.4: append not more than n characters from s2 to the end of
 * s1, then ALWAYS a terminating NUL; return s1. (The pinned libc's
 * strncpy-routed branch omits the NUL when strlen(s2) >= n.) */
char *strncat(char *restrict s1, const char *restrict s2, size_t n)
{
    char *p = s1;
    size_t i = 0;

    while (*p != '\0')
        ++p;                      /* end of s1 (strlen inlined — no libc pull) */
    while (i < n && s2[i] != '\0') {
        p[i] = s2[i];
        ++i;
    }
    p[i] = '\0';                  /* the mandatory terminator */
    return s1;
}

/* C99 7.23.12.7: last occurrence of c in s, INCLUDING the terminating
 * NUL when c == 0 (the pinned libc's loop stops before testing it). */
char *strrchr(const char *s, int c)
{
    char ch = (char)c;
    const char *last = NULL;

    for (;; ++s) {
        if (*s == ch)
            last = s;
        if (*s == '\0')
            return (char *)last;  /* the terminator itself is testable */
    }
}

/* C99 7.23.12.8: first occurrence of s2 in s1; an empty needle yields
 * s1 — even for an empty haystack (the pinned libc's outer loop never
 * enters then). Reached as strstr via -Wl,--wrap=strstr (see header). */
char *__wrap_strstr(const char *s1, const char *s2)
{
    if (*s2 == '\0')
        return (char *)s1;        /* empty needle: the match is at the head */
    for (; *s1 != '\0'; ++s1) {
        const char *p1 = s1;
        const char *p2 = s2;

        while (*p2 != '\0' && *p1 == *p2) {
            ++p1;
            ++p2;
        }
        if (*p2 == '\0')
            return (char *)s1;
    }
    return NULL;
}