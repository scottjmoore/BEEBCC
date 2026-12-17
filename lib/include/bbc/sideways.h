/* BeebCC — sideways RAM API (Master 128; PLAN §8 M5 notes 3-5, m5-plan D4).
 *
 * STATUS (M5-2): FILLED FROM MEASUREMENT. The OSWORD &42 / *SR* mapping was
 * established experimentally against the pinned MOS 3.20 + DFS SRAM 1.04
 * (recon §3 documentation-gap closure; evidence: tests/m5/run-m5-2.sh run
 * dir + tests/m5/sideways/sd-recon*.c fixtures v1-v13). Key measured facts:
 *   - OSBYTE &44 (presence) / &45 (pseudo-use): results in X (A echoes the
 *     call number) — read via osbyte16, low byte.
 *   - *SRDATA K allocates bank K for pseudo addressing. RE-ISSUING *SRDATA
 *     on an already-allocated bank KILLS the calling program (fatal MOS
 *     error) — bbc_sd_reserve() guards with the &45 mask and never re-issues.
 *   - OSWORD &42 parameter block (MEASURED layout — the MRM Part 1 typeset
 *     table "+1..+4 start / +5/+6 len / +7 romid / +8/+9 side" is a
 *     TYPESETTING ARTIFACT; measurement wins):
 *       +0 ctrl   bit7: 0=read-from-side / 1=write-to-side
 *                 bit6: 0=absolute / 1=pseudo; bits0-5 reserved (zero)
 *       +1/+2 main-memory start address, LE
 *       +3/+4 length, LE
 *       +5 rom id (pseudo: 0)
 *       +6/+7 sideways (pseudo) address, LE
 *       +8/+9 unused (zero)
 *     Success: A = &42 returned. MOS errors are FATAL to the caller (no
 *     resume) — every call is fully pre-validated so the MOS is never
 *     asked for something it will reject.
 *   - PSEUDO mode is the only functional read path (DFS SRAM 1.04 rejects
 *     absolute-mode reads in every combination measured: rid 04..07/&10-
 *     &13, sides &0000/&0100/&8000, with and without *SRROM allocation —
 *     v5/v6/v8/v12). Absolute mode is therefore NOT exposed by this API.
 *   - The pseudo window is bound to bank 4 (v13: *SRDATA 5-only and
 *     6-only => "Illegal parameter" at side &0010; bank 4 allocated =>
 *     round trip). Multi-bank pseudo addressing (&3FF0+ regions) is
 *     broken in DFS 1.04 (v7 H2, v10 Q3) — transfers target bank 4 only;
 *     banks 5-7 => BBC_SD_EBUSY.
 *   - Conservative usable window: [0x0010, 0x3F40) — skip the 16-byte
 *     ROM-header region at the chunk start (v5/v6: writes there corrupt;
 *     v7 H3: &0000 write does not round-trip) and stop at &3F40 (v9-v11:
 *     side >= &3F40 rejected for len > 1; len == 1 reaches &3F60 — the
 *     API stays conservative and uses &3F40 for all lengths).
 *   - Pseudo-directory quirk (dbg3..dbg6): after *SRDATA, the first
 *     transfer pair must be WRITE then READ at &0010 — write-only,
 *     read-only, or first-transfer-at-&0100+ leaves later offsets
 *     reading ZEROS silently (no MOS error, no self-heal).
 *     bbc_sd_reserve() primes with 1-byte W+R at &0010.
 *
 * CONVENTIONS (lib.h + PLAN §7 data model):
 *   - C99 freestanding; no heap, no stdio.
 *   - Physical bank IDs (ROM sockets 4-7) are kept SEPARATE from logical
 *     pseudo-addresses (offsets inside the selected 16 KiB window).
 *   - Every operation takes an explicit length and returns an error code;
 *     no bounds are assumed (checked API, note 5).
 */
#ifndef BBC_SIDEWAYS_H
#define BBC_SIDEWAYS_H

#include <stdint.h>
#include <stddef.h>

/* Physical bank IDs: ROM sockets 4..7 (each a 16 KiB sideways segment).
 * Bank mask bits: bit n (n = 0..3) refers to socket 4+n — the OSBYTE
 * &44/&45 convention (NAUG §6.3.1; measured v13). */
#define BBC_SD_BANK_MIN 4u
#define BBC_SD_BANK_MAX 7u
#define BBC_SD_BANK_BIT(b) ((uint8_t)(1u << ((b) - 4u)))
#define BBC_SD_BANK_KILOBYTES 16u
#define BBC_SD_BANK_SIZE ((uint16_t)16384u)

/* Pseudo-window limits (MEASURED — see header comment):
 *   offset >= BBC_SD_OFF_MIN  (16-byte ROM-header region excluded)
 *   offset + len <= BBC_SD_OFF_MAX  (conservative DFS 1.04 pseudo limit;
 *                                    len == 1 reaches &3F60 in practice,
 *                                    the API stays conservative) */
#define BBC_SD_OFF_MIN ((uint16_t)0x0010u)
#define BBC_SD_OFF_MAX ((uint16_t)0x3F40u)

/* Error returns (checked API). All functions return BBC_SD_OK (0) on
 * success or a negative BBC_SD_E* code; on error NO bytes are touched
 * (restoration-after-errors contract, note 5 — enforced by full
 * pre-validation: a rejected call never reaches the MOS). */
enum {
    BBC_SD_OK      =   0, /* success */
    BBC_SD_EARG    =  -1, /* bad argument: bank outside 4..7, NULL pointer */
    BBC_SD_EPRESENT=  -2, /* bank not present (OSBYTE &44 bit clear) */
    BBC_SD_EALLOC  =  -3, /* bank not allocated for pseudo use (OSBYTE &45
                           * bit clear — call bbc_sd_reserve first), or
                           * already allocated to another owner (note 3:
                           * never assume all four disposable; re-issuing
                           * *SRDATA on an allocated bank is FATAL) */
    BBC_SD_EOVER   =  -4, /* explicit range rejected: offset outside the
                           * [0x0010, 0x3F40) window or offset + len
                           * beyond it (crossing the window/bank edge) */
    BBC_SD_EMOS    =  -5, /* MOS call failed / unusable result */
    BBC_SD_EBUSY   =  -6  /* bank present but pseudo addressing not
                           * available: DFS SRAM 1.04 pseudo window is
                           * bound to bank 4 (multi-bank pseudo broken —
                           * measured v7/v10/v13); banks 5-7 => EBUSY */
};

/* Discovery (OSBYTE &44 / &45 — NAUG §6.3.1; measured v12/v13):
 * bbc_sd_present(): bit n set => socket 4+n has sideways RAM present.
 * bbc_sd_alloc():   bit n set => socket 4+n is allocated for pseudo
 *                   (data) addressing via *SRDATA; clear => paged-ROM
 *                   reservation or free. Callers MUST respect the
 *                   existing owner: treat set bits as busy. */
uint8_t bbc_sd_present(void);
uint8_t bbc_sd_alloc(void);

/* Allocate bank b for pseudo addressing (OSCLI *SRDATA — the only
 * allocation route; there is no assembly equivalent, MRM G.7).
 *   - bank outside 4..7            => BBC_SD_EARG
 *   - bank not present (&44 clear) => BBC_SD_EPRESENT
 *   - bank already pseudo-allocated (&45 set) => BBC_SD_EALLOC
 *     (NEVER re-issued: re-issuing *SRDATA on an allocated bank kills
 *      the calling program — measured v1)
 *   - success: *SRDATA executed, the &45 bit verified set, and (when
 *     the window bank 4 is allocated) the pseudo directory primed with
 *     a 1-byte write at &0010 — DFS SRAM 1.04 requires the FIRST
 *     pseudo write at &0010 or later transfers at other offsets read
 *     back ZEROS silently (measured dbg3/dbg4); command did not take
 *     effect => BBC_SD_EMOS.
 * Allocation is per-run state: it resets on power-up / CTRL-BREAK. */
int bbc_sd_reserve(uint8_t b);

/* Mapping operations (OSWORD &42 pseudo mode — measured layout above):
 * bank = physical socket id (4..7; only 4 functional — 5..7 => EBUSY);
 * offset = pseudo-address within the bank-4 window; len = explicit count.
 *   - zero length: BBC_SD_OK, nothing touched (boundary test).
 *   - offset in [BBC_SD_OFF_MIN, BBC_SD_OFF_MAX) and
 *     offset + len <= BBC_SD_OFF_MAX required; outside => BBC_SD_EOVER.
 *   - bank requires &44 presence + &45 pseudo allocation (else
 *     EPRESENT / EALLOC); bbc_sd_reserve() first.
 *   - final-byte case (measured maximum): offset = 0x3F3F, len = 1 OK;
 *     offset = 0x3FFF is REJECTED by DFS 1.04 => EOVER by contract.
 * Errors never leave partial state (restoration contract). */
int bbc_sd_read(uint8_t bank, uint16_t offset, uint8_t *dst, uint16_t len);
int bbc_sd_write(uint8_t bank, uint16_t offset, const uint8_t *src, uint16_t len);
/* Block copy inside the pseudo window: both banks must be 4 (else
 * EBUSY); ranges validated independently (EOVER); len == 0 => OK.
 * Ranges MUST NOT OVERLAP (documented contract — chunked transfer via
 * an internal scratch buffer). */
int bbc_sd_copy(uint8_t dst_bank, uint16_t dst_off,
                uint8_t src_bank, uint16_t src_off, uint16_t len);

#endif /* BBC_SIDEWAYS_H */