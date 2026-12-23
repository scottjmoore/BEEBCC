/* BeebCC — public library header (lib/ tree; PLAN §7:188 runtime core,
 * M2 runtime dispatch; design decision 1: lib/ = gap-fill reusable
 * routines + public header, SDK mos-platform layout precedent).
 *
 * GAP-FILL RATIONALE (measured — artifacts/m2 runtime audit + runner §IV;
 * division-free rewrite = review wave 3.3, owner-accepted trade-off):
 *   - The pinned libc provides integer PARSING (atoi/strtol family) but
 *     NO fixed-width integer FORMATTING helper. The only formatter is the
 *     printf family, measured at ≈ 4.9 KB linked (≈ 19% of the &6300
 *     25,344-byte MODE 7 payload budget). lib/ provides itoa/utoa WITHOUT
 *     the printf/stdio machinery.
 *   - Division-free rewrite (wave 3.3): bases 2/16 use mask+shift; every
 *     other base (incl. 10) shares one shift-subtract divmod_small — NO
 *     32-bit division helper (__udivsi3/__umodsi3) is ever pulled in by
 *     lib formatting (the PRE-rewrite cost was 3,903 B combined WITH the
 *     shared 876 B div-infra — recorded, ADR 0003). Os shipping config:
 *     dec −216 B (−12.2%), hex-only −349 B (−29.9%). Accepted trade-off:
 *     O0 grows +19–35% (structural backend verbosity); decimal conversion
 *     is slower per digit (~320 divmod iterations vs the old
 *     divide-helper path — no bench workload measures utoa/itoa).
 *   - Everything else in the §7:188 surface (memory routines, console
 *     I/O via __putchar→OSWRCH) is provided by the pinned libc /
 *     platform and is reused as-is (tested by tests/m2/).
 *   - EXCEPTION (audit BEEBCC-Audit-1.0.4 finding 3; override-vs-pin
 *     decision + measured weak/strong link mechanism: header of
 *     lib/src/bbc-strings.c): three pinned-libc string routines
 *     violate C99 — strncat (no NUL when strlen(src) >= n), strrchr
 *     (terminator never tested), strstr (empty haystack never
 *     matches). lib/src/bbc-strings.c provides conformant overrides:
 *     strong strncat/strrchr + __wrap_strstr (the pinned strstr is
 *     STRONG and collides with a direct redefinition, so it is reached
 *     via -Wl,--wrap=strstr). OWNER DECISION 2026-12-23: CONFORMANCE
 *     BY DEFAULT — the driver auto-wires the file + the wrap flag into
 *     EVERY link (programs not referencing them dead-strip at zero
 *     cost); explicit wiring is redundant but still accepted (driver
 *     dedupes the input). The wrap flag remains part of the contract:
 *     WITHOUT it the link still succeeds and __wrap_strstr is
 *     gc-sectioned as unreferenced, so the pinned strstr silently stays
 *     in effect (silent failure — hence contract, not option; the
 *     driver always passes it).
 *
 * CONVENTIONS:
 *   - C99 freestanding; no heap, no stdio dependency, no libc dependency
 *     beyond <stdint.h> types.
 *   - 32-bit width per the data model (uint32_t/int32_t; PLAN §7 row
 *     "32-bit long"). 64-bit formatting is NOT provided (the 64-bit
 *     division helpers __divdi3/__udivdi3 are a measured cost driver —
 *     wider-arithmetic row, feature table).
 *   - No bounds checking: the CALLER guarantees capacity (documented per
 *     function). This matches the freestanding style of the platform
 *     bindings (targets/platform/bbc/include/bbc/mos.h).
 */
#ifndef BBC_LIB_H
#define BBC_LIB_H

#include <stdint.h>
#include <stddef.h>

/* utoa — write `value` in base 2..36 as lowercase ASCII digits
 * ('0'-'9', 'a'-'z'; the printf %x convention), NUL-terminate, and
 * return the number of digits written (excluding the NUL).
 *
 * value == 0 writes "0" (one digit). Invalid base (< 2 or > 36) writes
 * NOTHING (not even the NUL) and returns 0 — caller-visible failure.
 *
 * Capacity required: 33 bytes worst case (base 2: 32 digits + NUL).
 * No bounds checking — the caller must provide the capacity above.
 */
size_t utoa(uint32_t value, char *out, unsigned base);

/* itoa — write `value` as signed decimal (base 10), '-' prefix for
 * negative values, NUL-terminate, return the number of characters
 * written (excluding the NUL), including the sign when present.
 *
 * INT32_MIN is handled: the magnitude is computed in the unsigned
 * domain (0u - (uint32_t)value), so no signed-overflow UB (PLAN §9
 * "avoid undefined signed overflow"). INT32_MIN writes "-2147483648"
 * (11 characters).
 *
 * Capacity required: 12 bytes worst case (11 chars + NUL: "-2147483648").
 * No bounds checking.
 */
size_t itoa(int32_t value, char *out);

/* bbc_reset — SOFT RESET: jump to the machine's reset vector.
 *
 * Reads the 16-bit value stored AT &FFFC/&FFFD (the 6502 reset vector,
 * inside the MOS ROM on the BBC — lo at &FFFC, hi at &FFFD) and jumps
 * THERE (the hardware reset fetch in software: PC <- [reset vector]).
 * It is NOT a jump to &FFFC itself — that address holds ROM data, not
 * code. The vector is read at runtime; nothing is hardcoded, so the
 * same call works on MOS 1.20 (os12) and MOS 3.20.
 *
 * NEVER returns — the machine re-boots through the MOS reset handler.
 * Do not place live state after the call. Hardware-reset equivalence
 * caveat: a true CPU reset also sets the I flag; this software jump
 * enters the same handler code (which initialises interrupts itself),
 * with only that pre-entry window differing (lib/src/bbc-reset.S).
 *
 * This is the canonical soft-reset mechanism for the relocated
 * run-and-reset exit contract (design §2 — docs/design/self-relocation.md):
 * -mrelocate builds tail-jump here at exit instead of RTS-ing to the
 * corrupted MOS state. Any program may call it directly — lib/
 * convention: compile lib/src/bbc-reset.S into the link explicitly. */
void bbc_reset(void);

#endif /* BBC_LIB_H */