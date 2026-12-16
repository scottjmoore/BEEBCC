/* BeebCC M1 — startup fixture (PLAN.md §5 step 2), separate from hello.
 *
 * Verifies at runtime, per the M1 dispatch deliverable 2:
 *   (a) multiple initialised objects keep their values:
 *       - ro_init: .rodata (const; in place in the raw image, LMA==VMA)
 *       - rw_init: .data   (non-const initialised; raw image LMA==VMA)
 *       - w16:     16-bit .rodata object; rw16: 16-bit .data object
 *   (b) zero-filled arrays are zero:
 *       - bss_buf: .bss (NOBITS — NOT in the load image; the runtime
 *         __do_zero_bss must clear it at startup).
 *
 * Clean-second-invocation design: after verifying bss_buf, main writes a
 * sentinel pattern into it. The .bss range is NOLOAD, so *RUN does not
 * reload it — RAM persists across invocations. On a second invocation,
 * __do_zero_bss must have cleared the sentinel BEFORE the check runs; if
 * BSS clearing is broken, the check reads the sentinel and reports BSS.
 * (Initialised objects are reloaded from disc each invocation, so they are
 * fresh by construction; BSS is the cross-invocation-sensitive region.)
 *
 * Optimisation-level disclosure (QA#2 D1, 2026-12-16): at -O2/-Os the
 * initialised-object checks (a) are constant-folded away by the compiler
 * (e.g. the O2 image's .data size is 0; no object bytes in rodata) —
 * runtime init-value verification is therefore effective at -O0 only.
 * The BSS check (b), startup chain, and clean completion hold at all
 * three levels; the ×2 double-invocation record exists at -O0 (typed
 * repeat). A non-foldable variant (volatile reads / external oracle) is
 * queued for the M3 test consolidation.
 *
 * Stream: one line — "STARTUP OK" or "STARTUP FAIL:<tags>" — then osnewl().
 * Clean RTS return via __exit_return (the documented M1 entry/return path).
 */
#include <stdint.h>
#include <bbc/mos.h>

/* (a) initialised objects — expected values duplicated as literals below,
 *     never as a second data object, so the oracle stays independent. */
static const uint8_t  ro_init[] = {0xDE, 0xAD, 0xBE, 0xEF};
static uint8_t        rw_init[] = {0x11, 0x22, 0x33, 0x44};
static const uint16_t w16       = 0x1234;
static uint16_t       rw16      = 0xABCD;

/* (b) zero-filled array — .bss, must be zero at main entry. */
static uint8_t bss_buf[32];

static void emit(const char* s)
{
    for (const char* p = s; *p != '\0'; ++p)
        oswrch((uint8_t)*p);
}

int main(void)
{
    uint8_t fail = 0;

    /* (a) initialised objects keep their values */
    if (ro_init[0] != 0xDE || ro_init[1] != 0xAD ||
        ro_init[2] != 0xBE || ro_init[3] != 0xEF)
        fail |= 1;                       /* .rodata bytes */
    if (rw_init[0] != 0x11 || rw_init[1] != 0x22 ||
        rw_init[2] != 0x33 || rw_init[3] != 0x44)
        fail |= 2;                       /* .data bytes */
    if (w16 != 0x1234)
        fail |= 4;                       /* 16-bit .rodata */
    if (rw16 != 0xABCD)
        fail |= 8;                       /* 16-bit .data */

    /* (b) BSS cleared to zero */
    for (uint8_t i = 0; i < 32; ++i) {
        if (bss_buf[i] != 0) {
            fail |= 16;
            break;
        }
    }

    if (fail == 0) {
        emit("STARTUP OK");
    } else {
        emit("STARTUP FAIL:");
        if (fail & 1)  emit("RO");
        if (fail & 2)  emit(" RW");
        if (fail & 4)  emit(" W16");
        if (fail & 8)  emit(" RW16");
        if (fail & 16) emit(" BSS");
    }
    osnewl();

    /* Sentinel: makes the second invocation's BSS check meaningful. */
    for (uint8_t i = 0; i < 32; ++i)
        bss_buf[i] = 0xA5;

    return 0;
}