/* BeebCC — sideways RAM API implementation (M5-2; PLAN §8 M5 notes 3-5,
 * m5-plan D4). FILLED FROM THE MEASURED OSWORD &42 / *SR* mapping (recon
 * §3 closure — evidence: tests/m5/run-m5-2.sh run dir, sd-recon*.c v1-v13).
 *
 * Design contract (header comment has the full measurement record):
 *   - pseudo-first: OSWORD &42 pseudo mode is the only functional read
 *     path in DFS SRAM 1.04 (absolute reads rejected in every combination
 *     measured — v5/v6/v8/v12); absolute mode is NOT exposed.
 *   - the pseudo window is bound to bank 4 (v13); banks 5-7 => EBUSY.
 *   - conservative window [0x0010, 0x3F40): skip the 16-byte ROM-header
 *     region, stop at the measured DFS 1.04 pseudo limit.
 *   - full pre-validation: MOS errors are FATAL to the caller, so a
 *     rejected call must NEVER reach the MOS (restoration contract).
 */
#include <bbc/sideways.h>
#include <bbc/mos.h>

/* DFS SRAM 1.04 pseudo-directory quirk (measured dbg3..dbg18):
 *  1. after *SRDATA, the first transfer pair must be a WRITE then a READ
 *     at &0010 (first data byte, len>=1 — a len-0 read does NOT count,
 *     dbg18). Write-only, read-only, or a first transfer at &0100+
 *     leaves later offsets reading ZEROS silently (no MOS error, no
 *     self-heal). A single prime after two *SRDATA commands fails even
 *     with high buffers (dbg12 A5) — re-prime on EVERY reserve.
 *  2. INHERENT (threshold-proven, dbg17): a prime buffer below ~&4900
 *     (W-src &4800 fails / &5000 passes; R-dst low also triggers,
 *     dbg11 V1) makes the directory flip window/bank state on the
 *     FIRST page>=1 user read — ZEROS/garbage once, then self-heal
 *     (instrumented trace sd-libdbg2). The library's buffers are
 *     necessarily .bss/stack (low); >= &5000 is user memory. 10 absorb
 *     variants + len-0 prime all measured to fail (dbg12/13/15/18).
 *     sd-bound W3/X2 record this; failing checks preserved. Follow-up:
 *     model the directory state machine from dfs.rom (~$3108-$3168,
 *     latch $FE30/$F4 sites) — see report PART 3. */
static uint8_t sd_prime_byte;

/* OSWORD &42 pseudo transfer — MEASURED block layout (header comment).
 * ctrl: 0xC0 = write-to-side pseudo, 0x40 = read-from-side pseudo. */
static int sd_xfer(uint8_t ctrl, uint16_t offset, const void *buf, uint16_t len);

/* ---- discovery (OSBYTE &44/&45 — results in X; A echoes the call no) --- */

uint8_t bbc_sd_present(void)
{
    /* osbyte16: low byte = X result (measured v12/v13: pres=0F, use bits). */
    return (uint8_t)(osbyte16(0x44, 0, 0) & 0xFFu);
}

uint8_t bbc_sd_alloc(void)
{
    return (uint8_t)(osbyte16(0x45, 0, 0) & 0xFFu);
}

/* ---- allocation (OSCLI *SRDATA — the only route; no asm equivalent) ---- */

int bbc_sd_reserve(uint8_t b)
{
    static char cmd[11];
    uint8_t mask;

    if (b < BBC_SD_BANK_MIN || b > BBC_SD_BANK_MAX)
        return BBC_SD_EARG;
    mask = BBC_SD_BANK_BIT(b);
    if (bbc_sd_alloc() & mask)
        return BBC_SD_EALLOC;   /* re-issuing *SRDATA here is FATAL (v1) */
    if (!(bbc_sd_present() & mask))
        return BBC_SD_EPRESENT;

    cmd[0] = '*'; cmd[1] = 'S'; cmd[2] = 'R'; cmd[3] = 'D';
    cmd[4] = 'A'; cmd[5] = 'T'; cmd[6] = 'A'; cmd[7] = ' ';
    cmd[8] = (char)('4' + (b - BBC_SD_BANK_MIN));   /* '4'..'7' */
    cmd[9] = '\r';
    cmd[10] = '\0';
    oscli(cmd);

    if (!(bbc_sd_alloc() & mask))
        return BBC_SD_EMOS;     /* command did not take effect */
    /* Prime the pseudo directory (see sd_prime_byte): 1-byte W+R at &0010.
     * Only when the window bank (4) is allocated — the &0010 window is
     * unresolvable otherwise (fatal MOS error). Re-prime on every reserve
     * (a later *SRDATA may reset the directory; a single prime after two
     * *SRDATA fails even with high buffers — dbg12 A5).
     * LIMITATION (measured INHERENT, dbg10-dbq18; sd-bound W3/X2 = the
     * visible symptom): the prime buffers are necessarily LOW (.bss —
     * the library cannot place data >= &5000 without colliding with the
     * user program). A prime buffer below ~&4900 (W-src &4800 FAILS,
     * &5000 passes — dbg17; R-dst low also triggers — dbg11 V1) makes
     * the DFS SRAM 1.04 pseudo-directory flip its window/bank state on
     * the FIRST page>=1 user read (instrumented trace sd-libdbg2: reads
     * return ZEROS/garbage from a stale window; writes land, later
     * reads self-heal; B-Em diverges — guest death). Exhausted escape
     * routes, ALL measured to fail: 10 absorb/dummy/disarm variants
     * (dbg12 A0-A3, dbg13 B0-B3, dbg15 V0-V2: page-0 pairs, &0100
     * W/R/R dummies, two-page pairs, 1-byte dummies), len-0 read prime
     * (dbg18 — fails even with HIGH buffers: the directory demands a
     * real len>=1 read), high-memory prime buffers (user-memory
     * collision — unsafe). Follow-up: model the DFS 1.04 directory
     * state machine from the ROM (latch $FE30 / $F4 write sites at
     * dfs.rom ~$3108-$3168) — out of M5-2 scope. Failing checks
     * preserved, never weakened. */
    if (bbc_sd_alloc() & BBC_SD_BANK_BIT(BBC_SD_BANK_MIN)) {
        if (sd_xfer(0xC0u, 0x0010u, &sd_prime_byte, 1u) != BBC_SD_OK)
            return BBC_SD_EMOS;
        if (sd_xfer(0x40u, 0x0010u, &sd_prime_byte, 1u) != BBC_SD_OK)
            return BBC_SD_EMOS;
    }
    return BBC_SD_OK;
}

/* ---- internal: validation + transfer (pre-validated calls only) ------- */

/* Full contract check for a len > 0 transfer on `bank` at `offset`.
 * Returns BBC_SD_OK or the error code; never touches the MOS. */
static int sd_check(uint8_t bank, uint16_t offset, uint16_t len)
{
    if (bank != BBC_SD_BANK_MIN)
        return BBC_SD_EBUSY;    /* multi-bank pseudo broken (v7/v10/v13) */
    if (!(bbc_sd_present() & BBC_SD_BANK_BIT(bank)))
        return BBC_SD_EPRESENT;
    if (!(bbc_sd_alloc() & BBC_SD_BANK_BIT(bank)))
        return BBC_SD_EALLOC;
    if (offset < BBC_SD_OFF_MIN || offset >= BBC_SD_OFF_MAX)
        return BBC_SD_EOVER;    /* header region / past the window edge */
    if (len > (uint16_t)(BBC_SD_OFF_MAX - offset))
        return BBC_SD_EOVER;    /* window overflow (no wrap: offset < MAX) */
    return BBC_SD_OK;
}

/* OSWORD &42 pseudo transfer — MEASURED block layout (header comment).
 * ctrl: 0xC0 = write-to-side pseudo, 0x40 = read-from-side pseudo.
 * Caller has passed sd_check(); success => A == &42. */
static int sd_xfer(uint8_t ctrl, uint16_t offset, const void *buf, uint16_t len)
{
    struct { uint8_t b[10]; } blk;
    uint16_t addr = (uint16_t)(uintptr_t)buf;

    blk.b[0] = ctrl;
    blk.b[1] = (uint8_t)(addr & 0xFFu);
    blk.b[2] = (uint8_t)(addr >> 8);
    blk.b[3] = (uint8_t)(len & 0xFFu);
    blk.b[4] = (uint8_t)(len >> 8);
    blk.b[5] = 0u;              /* rom id — pseudo mode */
    blk.b[6] = (uint8_t)(offset & 0xFFu);
    blk.b[7] = (uint8_t)(offset >> 8);
    blk.b[8] = 0u;
    blk.b[9] = 0u;
    return (osword(0x42, &blk) == 0x42u) ? BBC_SD_OK : BBC_SD_EMOS;
}

/* ---- public transfers -------------------------------------------------- */

int bbc_sd_read(uint8_t bank, uint16_t offset, uint8_t *dst, uint16_t len)
{
    int rc;

    if (bank < BBC_SD_BANK_MIN || bank > BBC_SD_BANK_MAX)
        return BBC_SD_EARG;
    if (len == 0)
        return BBC_SD_OK;       /* zero length: nothing touched */
    if (dst == NULL)
        return BBC_SD_EARG;
    rc = sd_check(bank, offset, len);
    if (rc != BBC_SD_OK)
        return rc;
    return sd_xfer(0x40u, offset, dst, len);
}

int bbc_sd_write(uint8_t bank, uint16_t offset, const uint8_t *src, uint16_t len)
{
    int rc;

    if (bank < BBC_SD_BANK_MIN || bank > BBC_SD_BANK_MAX)
        return BBC_SD_EARG;
    if (len == 0)
        return BBC_SD_OK;       /* zero length: nothing touched */
    if (src == NULL)
        return BBC_SD_EARG;
    rc = sd_check(bank, offset, len);
    if (rc != BBC_SD_OK)
        return rc;
    return sd_xfer(0xC0u, offset, src, len);
}

int bbc_sd_copy(uint8_t dst_bank, uint16_t dst_off,
                uint8_t src_bank, uint16_t src_off, uint16_t len)
{
    static uint8_t scratch[256];
    uint16_t i;
    int rc;

    if (dst_bank < BBC_SD_BANK_MIN || dst_bank > BBC_SD_BANK_MAX
        || src_bank < BBC_SD_BANK_MIN || src_bank > BBC_SD_BANK_MAX)
        return BBC_SD_EARG;
    if (len == 0)
        return BBC_SD_OK;       /* zero length: nothing touched */
    rc = sd_check(dst_bank, dst_off, len);
    if (rc != BBC_SD_OK)
        return rc;
    rc = sd_check(src_bank, src_off, len);
    if (rc != BBC_SD_OK)
        return rc;
    for (i = 0; i < len; i = (uint16_t)(i + sizeof scratch)) {
        uint16_t n = (uint16_t)(len - i);
        if (n > sizeof scratch)
            n = (uint16_t)sizeof scratch;
        rc = sd_xfer(0x40u, (uint16_t)(src_off + i), scratch, n);
        if (rc != BBC_SD_OK)
            return rc;
        rc = sd_xfer(0xC0u, (uint16_t)(dst_off + i), scratch, n);
        if (rc != BBC_SD_OK)
            return rc;
    }
    return BBC_SD_OK;
}