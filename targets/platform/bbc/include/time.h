/* BeebCC — platform time.h (BBC Micro).
 *
 * rp6502 pattern (mos-platform/rp6502/time.h): define the platform rate,
 * then #include_next into the common time.h stub (mos-bbc.cfg puts this
 * directory on -isystem FIRST, the common include after — verified).
 *
 * WHAT THIS PROVIDES (a deliberate subset of C time.h):
 *   - clock() / clock_t / CLOCKS_PER_SEC = 100: the BBC system clock —
 *     the 100 Hz (centisecond) tick counter behind BASIC's TIME, read
 *     via MOS OSWORD &01 (targets/platform/bbc/clock.c; NAUG §19.1,
 *     references/New_Advanced_User_Guide.txt ~16046-16063;
 *     docs/hardware/mos-bindings.md §7 "Clock family"). It starts at 0
 *     on power-up and *TIME / OSWORD &02 writes are reflected (same
 *     counter). NOT a wall clock and NOT process time in any hosted
 *     sense — elapsed RUNTIME at 100 Hz.
 *   - Wall-clock time() is NOT provided: the battery CMOS RTC is
 *     Master-series only (OSWORD &0E/&0F, NAUG §19.4) — out of scope
 *     for the Model B profile; no portable fallback exists. The stub's
 *     other declarations (time_t/mktime/gmtime/...) remain declarations
 *     with no implementation — do not call them.
 */
#ifndef _BBC_PLATFORM_TIME_H_
#define _BBC_PLATFORM_TIME_H_

#define CLOCKS_PER_SEC 100UL

typedef long clock_t;   /* the stub defines no clock_t — no collision */

#include_next <time.h>

#endif /* not _BBC_PLATFORM_TIME_H_ */
