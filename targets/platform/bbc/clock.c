/* BeebCC — platform clock(): the BBC system clock via MOS OSWORD &01.
 *
 * Pre-M7 SDK surface (owner directive 2026-12-18: "basic time.h that uses
 * the built in OSWORD &01 100Hz timer"). PLAN.md §7 SDK surface; the
 * <time.h> platform header (include/time.h) supplies CLOCKS_PER_SEC = 100
 * and clock_t; the common time.h stub declares long clock(void) — this
 * file is its implementation for the bbc platform (putchar.c precedent:
 * a platform MOS mapping lives in targets/platform/bbc/, NOT lib/).
 *
 * MOS contract (NAUG §19.1, references/New_Advanced_User_Guide.txt
 * ~16046-16063; docs/hardware/mos-bindings.md §7 "Clock family"):
 *   OSWORD &01 (A=1) reads the system clock — the 100 Hz (centisecond)
 *   tick counter behind BASIC's TIME. X,Y point to a 5-byte parameter
 *   block; the value is returned IN MEMORY at XY+0..+4, +0 = LEAST
 *   significant byte (little endian). Entry/exit go through the osword()
 *   wrapper (targets/platform/bbc/bbc.S, tail jump &FFF1) — MOS-routine
 *   only, never the &28D dual-clock storage directly: the ROM keeps two
 *   copies incremented alternately (§19.3) and OSWORD &01 reads the
 *   current copy safely (mos-bindings.md §7). All Acorn-BBC models have
 *   the call, so it is Tube-portable (owner principle: keep host
 *   hardware addresses out of platform services).
 *
 * Semantics and caveats:
 *   - The system clock starts at 0 on power-up and counts 100 Hz while
 *     the machine runs. *TIME / OSWORD &02 can WRITE it — clock() then
 *     reflects the new value (documented, not a bug: it is the same
 *     counter BASIC's TIME reads).
 *   - The counter is 40 bits (5 bytes); clock() returns the LOW 32 bits
 *     as a long. Uptime wrap: 2^32 centiseconds ≈ 497 days of continuous
 *     runtime. clock_t arithmetic in user code should treat deltas, not
 *     absolute values, across a wrap.
 *   - The (long) cast of the assembled uint32_t is implementation-defined
 *     for values > LONG_MAX; the pinned clang wraps two's complement
 *     (recorded here — a negative long after ~248 days of uptime is the
 *     documented behaviour, not a defect).
 *   - No 64-bit arithmetic (feature-table discipline: 64-bit helpers are
 *     a measured cost driver); no heap; no stdio/lib.h dependency — C99
 *     freestanding core, -O2 clean.
 */

#include <stdint.h>
#include <time.h>
#include <bbc/mos.h>

long clock(void)
{
    uint8_t b[5];

    osword(1, b);          /* A=1, X/Y = block (wrapper: __rc2/__rc3) */

    /* Low 32 bits of the 5-byte LE value (byte +0 = least significant).
     * Byte 4 (the top 8 bits of the 40-bit counter) is deliberately
     * dropped: long is 32-bit on this target. */
    return (long)((uint32_t)b[0] | ((uint32_t)b[1] << 8) |
                  ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24));
}
