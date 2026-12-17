/* BeebCC M2 — memory-routine correctness fixture (P2, PLAN §7:188
 * "Reuse TESTED memory and string routines").
 *
 * WHAT IS MEASURED: the libc weak memory routines (mem.c.obj: memcpy,
 * memmove, memset, memcmp, memchr) as actually linked on target. At
 * -O0/-Os the fixture calls have RUNTIME lengths, so clang emits external
 * calls and the image pulls the libc members (the availability audit,
 * runner section I, records the provider per opt level).
 *
 * §9 / design-decision-2 depth:
 *   - memset: EXHAUSTIVE byte-level domain — all 256 fill values × 3
 *     lengths (PLAN §9 "all 256 input values for unary byte operations").
 *   - memcpy/memmove/memcmp/memchr: seeded PRNG vectors + edge cases
 *     (empty, NUL boundary, length boundaries 0/1/15/16/17/31/32/63/64,
 *     overlap classes for memmove).
 *   - Independent oracles: hand-written byte loops (the routine under
 *     test is NEVER used to compute an expected value); memmove checks
 *     compare against a pre-move snapshot.
 *
 * PRNG: xorshift32, FIXED SEED 0x1234ABCD (deterministic — the run is
 * reproducible given the same image; §9 seed field = the in-source seed).
 * Plain-char signedness is NOT relied upon: all buffers are unsigned char.
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl — M0 capture
 * discipline):
 *   <<<RTMEM-BEGIN>>> MEMSET-OK|FAIL[d=HHHH f=NN] MEMCPY-OK|FAIL MEMMOV-OK|FAIL
 *   MEMCMP-OK|FAIL MEMCHR-OK|FAIL MEMDONE f=NNNN <<<RTMEM-END>>>
 * f = total mismatch count (0 = all pass); d = mismatch digest (hex).
 */
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <bbc/mos.h>

/* ---- buffers (bss; NEVER &1900 — that is running code) ---- */
static unsigned char src[64];
static unsigned char dst[64];
static unsigned char ref[64];      /* pre-move snapshot (memmove oracle) */
static unsigned char work[160];   /* overlap work area (case (c) touches
                                   * work[0 .. 2*64+1] for len=64) */

/* ---- output helpers (M1/M2 precedent) ---- */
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

/* ---- deterministic PRNG: xorshift32, fixed seed ---- */
static uint32_t prs = 0x1234ABCDu;   /* in-source seed (§9) */
static uint32_t rnd(void)
{
    prs ^= prs << 13;
    prs ^= prs >> 17;
    prs ^= prs << 5;
    return prs;
}

/* ---- mismatch accounting ---- */
static uint16_t fails;
static uint16_t digest;

static void bad(uint8_t a, uint8_t b)
{
    ++fails;
    digest ^= (uint16_t)a ^ ((uint16_t)b << 8);
}

int main(void)
{
    uint8_t i, n;
    uint16_t v;

    putstr("<<<RTMEM-BEGIN>>> ");

    /* ---- 1. MEMSET: exhaustive 256 fill values × lengths {1,8,16} ----
     * (v is uint16_t: a uint8_t counter can never reach 256) */
    {
        uint16_t group_fails = fails;
        for (v = 0; v < 256; ++v) {
            /* length 1 */
            dst[0] = 0xA5;
            memset(dst, v, 1);
            if (dst[0] != v) bad(v, dst[0]);
            /* length 8 */
            for (i = 0; i < 8; ++i) dst[i] = 0x3C;
            memset(dst, v, 8);
            for (i = 0; i < 8; ++i)
                if (dst[i] != v) bad(v, dst[i]);
            /* length 16 */
            for (i = 0; i < 16; ++i) dst[i] = 0x96;
            memset(dst, v, 16);
            for (i = 0; i < 16; ++i)
                if (dst[i] != v) bad(v, dst[i]);
        }
        if (fails == group_fails)
            putstr("MEMSET-OK ");
        else {
            putstr("MEMSET-FAIL d=");
            puthex4(digest);
            putstr(" f=");
            puthex4((uint16_t)(fails - group_fails));
            putstr(" ");
        }
    }

    /* ---- 2. MEMCPY: length boundaries × patterns, disjoint buffers ---- */
    {
        uint16_t group_fails = fails;
        static const unsigned char lens[] = {0, 1, 2, 3, 7, 8, 15, 16, 17,
                                             31, 32, 63, 64};
        for (n = 0; n < (uint8_t)sizeof(lens); ++n) {
            uint8_t len = lens[n];
            /* pattern 0: ramp */
            for (i = 0; i < len; ++i) src[i] = (uint8_t)(i * 7u + 3u);
            for (i = 0; i < 64; ++i) dst[i] = 0xDE;
            memcpy(dst, src, len);
            for (i = 0; i < len; ++i)
                if (dst[i] != (uint8_t)(i * 7u + 3u)) bad(src[i], dst[i]);
            /* pattern 1: PRNG bytes */
            for (i = 0; i < len; ++i) src[i] = (uint8_t)rnd();
            for (i = 0; i < len; ++i) ref[i] = src[i];
            for (i = 0; i < 64; ++i) dst[i] = 0xDE;
            memcpy(dst, src, len);
            for (i = 0; i < len; ++i)
                if (dst[i] != ref[i]) bad(ref[i], dst[i]);
            /* pattern 2: all-0xFF (NUL-boundary adjacent: len-1 vs len) */
            for (i = 0; i < len; ++i) src[i] = 0xFF;
            for (i = 0; i < 64; ++i) dst[i] = 0x00;
            memcpy(dst, src, len);
            for (i = 0; i < len; ++i)
                if (dst[i] != 0xFF) bad(0xFF, dst[i]);
            /* pattern 3: alternating 0x55/0xAA */
            for (i = 0; i < len; ++i)
                src[i] = (uint8_t)((i & 1) ? 0xAA : 0x55);
            for (i = 0; i < 64; ++i) dst[i] = 0x00;
            memcpy(dst, src, len);
            for (i = 0; i < len; ++i)
                if (dst[i] != ((i & 1) ? 0xAA : 0x55)) bad(src[i], dst[i]);
        }
        if (fails == group_fails)
            putstr("MEMCPY-OK ");
        else {
            putstr("MEMCPY-FAIL d=");
            puthex4(digest);
            putstr(" f=");
            puthex4((uint16_t)(fails - group_fails));
            putstr(" ");
        }
    }

    /* ---- 3. MEMMOVE: overlap classes vs pre-move snapshot ---- */
    {
        uint16_t group_fails = fails;
        static const unsigned char lens[] = {0, 1, 4, 8, 15, 16, 32, 64};
        for (n = 0; n < (uint8_t)sizeof(lens); ++n) {
            uint8_t len = lens[n];
            /* (a) forward overlap: dst = src + 4 within work (dst > src).
             * Oracle = the SOURCE bytes: after the move, work[4+i] must
             * equal the PRE-move work[i] for every i. (An earlier revision
             * snapshotted work[i+4] here — wrong buffer; the on-target run
             * that exposed it failed with f = the sum of all lens.) */
            for (i = 0; i < 128; ++i) work[i] = (uint8_t)(i * 11u + 5u);
            for (i = 0; i < len; ++i) ref[i] = work[i];
            memmove(work + 4, work, len);
            for (i = 0; i < len; ++i)
                if (work[i + 4] != ref[i]) bad(ref[i], work[i + 4]);
            /* (b) backward overlap: dst = src - 4 (dst < src) */
            for (i = 0; i < 128; ++i) work[i] = (uint8_t)(i * 13u + 7u);
            for (i = 0; i < len; ++i) ref[i] = work[i + 8];
            memmove(work + 4, work + 8, len);
            for (i = 0; i < len; ++i)
                if (work[i + 4] != ref[i]) bad(ref[i], work[i + 4]);
            /* (c) adjacent, no overlap: dst = src + len */
            for (i = 0; i < 2 * len + 2; ++i) work[i] = (uint8_t)(i * 17u);
            for (i = 0; i < len; ++i) ref[i] = work[i];
            memmove(work + len, work, len);
            for (i = 0; i < len; ++i)
                if (work[len + i] != ref[i]) bad(ref[i], work[len + i]);
            /* (d) one-byte overlap: dst = src + len - 1 */
            if (len > 0) {
                for (i = 0; i < len + 1; ++i) work[i] = (uint8_t)(i * 19u + 1u);
                for (i = 0; i < len; ++i) ref[i] = work[i];
                memmove(work + len - 1, work, len);
                for (i = 0; i < len; ++i)
                    if (work[len - 1 + i] != ref[i]) bad(ref[i], work[len - 1 + i]);
            }
        }
        if (fails == group_fails)
            putstr("MEMMOV-OK ");
        else {
            putstr("MEMMOV-FAIL d=");
            puthex4(digest);
            putstr(" f=");
            puthex4((uint16_t)(fails - group_fails));
            putstr(" ");
        }
    }

    /* ---- 4. MEMCMP: equality / first-middle-last diff / NUL-vs-0x01 ---- */
    {
        uint16_t group_fails = fails;
        /* equal buffers */
        for (i = 0; i < 32; ++i) src[i] = ref[i] = (uint8_t)(i + 1);
        if (memcmp(src, ref, 32) != 0) bad(0, 1);
        /* length 0 */
        if (memcmp(src, ref, 0) != 0) bad(0, 2);
        /* Each probe below isolates ONE difference: memcmp short-circuits
         * at the FIRST differing byte, so every earlier edit must be
         * restored before the next probe. (An earlier revision left ref[0]
         * modified while probing ref[16] — the comparison short-circuited
         * at byte 0 and the probe misfired; the on-target run that exposed
         * it failed with exactly f=0001.) */
        /* first-byte difference */
        ref[0] = (uint8_t)(src[0] + 1);
        if (memcmp(src, ref, 32) >= 0) bad(src[0], ref[0]);   /* src < ref */
        ref[0] = src[0];
        /* middle difference */
        ref[16] = (uint8_t)(src[16] - 1);
        if (memcmp(src, ref, 32) <= 0) bad(src[16], ref[16]); /* src > ref */
        ref[16] = src[16];
        /* last-byte difference */
        ref[31] = (uint8_t)(src[31] ^ 0x80);
        if (memcmp(src, ref, 32) >= 0) bad(src[31], ref[31]); /* src < ref */
        ref[31] = src[31];
        /* unsigned-char ordering: 0x80-high byte compares GREATER than any
         * low byte regardless of plain-char signedness */
        {
            unsigned char a2[2], b2[2];
            a2[0] = 0x7F; a2[1] = 0x42;
            b2[0] = 0x80; b2[1] = 0x01;
            if (memcmp(a2, b2, 2) >= 0) bad(0x7F, 0x80);      /* a < b unsigned */
        }
        if (fails != group_fails) {
            putstr("MEMCMP-FAIL f=");
            puthex4((uint16_t)(fails - group_fails));
            putstr(" ");
        } else {
            putstr("MEMCMP-OK ");
        }
    }

    /* ---- 5. MEMCHR: found head/middle/tail, absent, NUL search ---- */
    {
        uint16_t group_fails = fails;
        for (i = 0; i < 32; ++i) src[i] = (uint8_t)(i + 1);   /* no NULs inside */
        src[31] = 0x00;
        /* found at head */
        if (memchr(src, 1, 32) != src) bad(1, 0);
        /* found at middle */
        if (memchr(src, 16, 32) != src + 15) bad(16, 0);
        /* found at tail (the NUL itself) */
        if (memchr(src, 0, 32) != src + 31) bad(0, 0);
        /* absent within length */
        if (memchr(src, 0xFF, 32) != NULL) bad(0xFF, 0);
        /* NUL beyond the searched length is NOT found */
        if (memchr(src, 0, 31) != NULL) bad(0, 1);
        if (fails != group_fails) {
            putstr("MEMCHR-FAIL f=");
            puthex4((uint16_t)(fails - group_fails));
            putstr(" ");
        } else {
            putstr("MEMCHR-OK ");
        }
    }

    putstr("MEMDONE f=");
    puthex4(fails);
    putstr(" <<<RTMEM-END>>>");
    return 0;
}