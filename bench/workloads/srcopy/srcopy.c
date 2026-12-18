/* BeebCC bench — M6-4a platform workload: sideways copies via the M5
 * library (PLAN §10, docs/m6-plan.md D2 "sideways copies (M5 lib)", D3).
 *
 * TARGET master128 + beebjit -master (runner WB_BJJ_EXTRA); lib
 * lib/src/bbc-sideways.c (READ-ONLY — runner WB_EXTRA_SRC) pseudo-mode,
 * bank 4 window [0x0010, 0x3F40) (M5-2 measured contract; DFS SRAM 1.04).
 *
 * USER BUFFERS AT >= &5000 (brief; M5-2c W3/X2): the W3/X2 quirk is the
 * INHERENT DFS SRAM 1.04 directory state-machine limitation (prime buffer
 * below ~&4900 flips window/bank state — M5-2c PROVEN INHERENT, library
 * code unchanged, failing checks preserved). The FAILING REGION (buffers
 * below &5000) is NOT tested — exclusion recorded in meta/notes; this
 * workload stays entirely in >= &5000 user memory (sd-bound.c precedent:
 * SRC/DST defines at &5000/&5100).
 *
 * SETUP (D3, brief: "bank discovery/pseudo-enable separately"):
 *   bbc_sd_present()/bbc_sd_alloc() discovery + bbc_sd_reserve(4)
 *   (*SRDATA + prime, the only allocation route) + pattern fill + seed
 *   write of the source region — ALL outside the window.
 * MEASURED WINDOW: bbc_sd_copy(bank 4, dst &2000 <- src &0010, N bytes) —
 * the sideways copy itself (chunked 256 B W+R via the lib's internal
 * scratch). Metric: cycles per byte copied.
 * VERIFY (outside the bracket, D3 checksum rule): read the dst region
 * back into the >= &5000 dst buffer, sum it, emit SRCOPY-CK=<observed sum>
 * (runner compares vs oracle). The lib return code is emitted as
 * SRCOPY-RC=<hex2> (informational; nonzero rc => unverified dst => CK
 * mismatch => REJECT, never masked).
 *
 * PATTERN: pat(i) = (0x2B + 17*i + 5*(i >> 8)) & 0xFF — deterministic;
 * oracle expected-gen.py OFF-TARGET (independent code path).
 * WIDTHS (§9): uint16_t index/accumulator; uint8_t payload bytes.
 * TIMING BOUNDARIES (D3): SRCOPY-SETUP / SRCOPY-BEGIN / SRCOPY-DONE.
 * OUTPUT (oswrch only): SRCOPY-SETUP\r SRCOPY-BEGIN\r SRCOPY-DONE\r
 * SRCOPY-RC=<hex2> SRCOPY-CK=<hex4>\r — GATE: &FEE2 write last.
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/sideways.h>

#ifndef WB_N
#define WB_N 4096
#endif

/* User buffers >= &5000 (W3/X2 exclusion — the failing region below
 * &5000 is NOT tested; M5-2c inherent-quirk record). &5000+&1000 = &6000,
 * &6000+&1000 = &7000 < &7C00 (MODE 7 ceiling — manifest). */
#define SRCBUF 0x5000u
#define DSTBUF 0x6000u

/* Sideways pseudo-window offsets (bank 4; both inside [0x0010, 0x3F40),
 * non-overlapping: src &0010..&100F, dst &2000..&2FFF). */
#define SD_SRC_OFF 0x0010u
#define SD_DST_OFF 0x2000u

/* Deterministic pattern (mirrored by expected-gen.py). WIDTH-EXPLICIT
 * (M6-4a lesson — the driver's unsigned int wraps at 16 bits on this
 * target): (i & 0xFF) keeps every intermediate <= 4453 — no overflow at
 * any integer width. BYTE-IDENTICAL to the exact formula
 * (0x2B + 17i + 5*(i>>8)) & 0xFF because 17*i mod 256 = 17*(i mod 256)
 * mod 256 (17*256*k == 0 mod 256); the oracle sums the same bytes. */
static uint8_t pat(uint16_t i)
{
    return (uint8_t)(0x2Bu + 17u * (uint16_t)(i & 0xFFu)
                     + 5u * (uint16_t)(i >> 8));
}

static void emit(const char *s)
{
    while (*s) { oswrch((uint8_t) *s++); }
}

static void emit_hex2(uint8_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t) H[(v >> 4) & 0x0F]);
    oswrch((uint8_t) H[ v & 0x0F]);
}

static void emit_hex4(uint16_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t) H[(v >> 12) & 0x0F]);
    oswrch((uint8_t) H[(v >> 8) & 0x0F]);
    oswrch((uint8_t) H[(v >> 4) & 0x0F]);
    oswrch((uint8_t) H[ v & 0x0F]);
}

int main(void)
{
    volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRCBUF;
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DSTBUF;
    uint16_t i;
    uint16_t sum;
    int rc;

    emit("SRCOPY-SETUP\r");

    /* --- setup (OUTSIDE the window): discovery + pseudo-enable + seed --- */
    (void) bbc_sd_present();             /* discovery (OSBYTE &44) */
    (void) bbc_sd_alloc();               /* discovery (OSBYTE &45) */
    rc = bbc_sd_reserve(BBC_SD_BANK_MIN);   /* *SRDATA 4 + prime (bank 4) */
    (void) rc;                           /* nonzero => reserve failed; the
                                          * CK below then mismatches => REJECT */
    for (i = 0; i < WB_N; i++) {
        src[i] = pat(i);
    }
    /* Seed the sideways source region — CHUNKED 256 B per bbc_sd_write.
     * M6-4a MEASURED: a SINGLE 4096 B pseudo transfer (one OSWORD &42
     * call) does NOT land under beebjit -master + DFS SRAM 1.04 — the
     * copy completed (rc=0) but the read-back was ALL ZEROS (CK=0000).
     * The 256 B chunk size matches bbc_sd_copy's internal chunking and
     * the sd-bound W-test proven surface; root-cause depth (directory
     * state machine / transfer length cap) is the D7 follow-up. */
    rc = BBC_SD_OK;
    for (i = 0; i < WB_N; i = (uint16_t)(i + 256u)) {
        rc = bbc_sd_write(BBC_SD_BANK_MIN, (uint16_t)(SD_SRC_OFF + i),
                          (const uint8_t *)(uintptr_t)(SRCBUF + i), 256u);
        if (rc != BBC_SD_OK)
            break;
    }

    emit("SRCOPY-BEGIN\r");

    /* --- measured region (D3 bracket): the sideways copy itself --- */
    rc = bbc_sd_copy(BBC_SD_BANK_MIN, SD_DST_OFF,
                     BBC_SD_BANK_MIN, SD_SRC_OFF, WB_N);
    /* --- end of measured region --- */

    emit("SRCOPY-DONE\r");

    /* Verification + checksum OUTSIDE the bracket (D3): read the dst region
     * back — CHUNKED 256 B (same measured surface as the seed write above;
     * a single 4096 B read is NOT proven), sum it, emit the OBSERVED sum
     * (runner vs oracle) + the copy rc. */
    emit("SRCOPY-RC=");
    emit_hex2((uint8_t) (uint16_t) rc);
    emit("\r");                          /* CR separator (M6-4a: keeps
                                          * runner greps unambiguous) */
    rc = BBC_SD_OK;
    for (i = 0; i < WB_N; i = (uint16_t)(i + 256u)) {
        rc = bbc_sd_read(BBC_SD_BANK_MIN, (uint16_t)(SD_DST_OFF + i),
                         (uint8_t *)(uintptr_t)(DSTBUF + i), 256u);
        if (rc != BBC_SD_OK)
            break;
    }
    sum = 0;
    for (i = 0; i < WB_N; i++) {
        sum = (uint16_t) (sum + dst[i]);
    }
    emit("SRCOPY-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}