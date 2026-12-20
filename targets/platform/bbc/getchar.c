/* BeebCC — console input for the BBC Micro platform.
 *
 * The llvm-mos libc calls __getchar (declared in <stdio.h>) for console
 * input; route it to MOS OSRDCH (&FFE0) via the M2-measured osrdch()
 * binding (targets/platform/bbc/bbc.S tail jump; ABI.md §6 osrdch row;
 * docs/hardware/mos-bindings.md §3). Pre-M7 SDK surface (clock.c
 * precedent — owner directive 2026-12-19 "we need input"): a platform
 * MOS mapping lives in targets/platform/bbc/, NOT lib/, and is pulled
 * on demand from libc.a when a user references the stdio input side
 * (getchar/fgetc/fgets live in stdio-minimal.c.obj, which carries
 * U __getchar — the feature-table gap row this file closes).
 *
 * LIBC CONTRACT (measured from the pinned SDK's bitcode, 2026-12-19):
 *   getchar() = ungetc-buffer check + __to_ascii(NULL, wrapper), where
 *   the default __to_ascii is a PURE passthrough (char-conv.c.obj) —
 *   so getchar() returns __getchar() unchanged. fgetc() = getchar().
 *   fgets() loops getchar(), stores each byte, stops AFTER a '\n'
 *   (stored, included in the buffer) or after size-1 bytes, then
 *   NUL-terminates — it has NO EOF branch (a -1 from __getchar would
 *   be stored as 0xFF and the loop would never end).
 *
 * SEMANTICS DECISION (this is the documented contract):
 *   Blocking console input has NO end-of-input. This __getchar returns
 *   (unsigned char)char as int — the full 0..255 range — and NEVER
 *   returns EOF (-1). Key edge case: an input byte 0x00 returns 0,
 *   NOT -1. Consequences: stdio getchar/fgetc never signal EOF from
 *   the console, and fgets is bounded only by '\n' or size (measured
 *   above — well-defined, no EOF exit). Any end-of-input on this
 *   platform is a caller-level convention, not a libc one.
 *
 * MOS contract (ABI.md §6 osrdch row; M2-measured, bjj-osrdch-*):
 *   osrdch() is a tail jump to &FFE0; uint8_t = A = char; D1 = the
 *   call BLOCKS on an empty queue; X/Y preserved by MOS; N/V/Z
 *   undefined; interrupts may be enabled; the carry is DISCARDED in
 *   the plain form (C=1 is the documented error signal; on the
 *   measured RS423 path every valid read returned C=0 — D1/D2).
 *   D2 = ESC passes through as data on RS423. D3 = input-stream
 *   default RS423. The PLAIN form is deliberate: a sentinel for C=1
 *   would collide with a legitimate 8-bit character (the osrdch_ex
 *   rationale, mos.h), and blocking input offers no error regime to
 *   report — there is simply no value to return but the character.
 *
 * ESCAPE caveat (0015 option (b), owner-confirmed 2026-12-20;
 * [TBD-T] measured on MOS 3.20 — docs/hardware/tbd-t-verdict.md):
 * on the KEYBOARD path, a pending escape condition (&FF bit7, set
 * via &7D / the escape key / &99) makes OSRDCH return &1B
 * IMMEDIATELY with C=1 (error carry — discarded here), so
 * getchar() delivers 0x1B as ordinary data, and the condition is
 * STICKY: repeated calls keep returning 0x1B until &7C clears it
 * (a getchar loop on 0x1B persists; &FF bit7 stays set — distinct
 * latches). The review's "&7E" reference is not documented; the
 * mechanism is &FF bit7 via &7D/&7C. The RS423 path (D2 above) is
 * a different mechanism — not to be conflated.
 *
 * Scope: model-b/master128 primary. tube-6502 shares this platform:
 * the client MOS copy has its own OSRDCH (host-forwarded — M7 WP3
 * measured "OSRDCH &FFE0 -> Tube read"); the same wrapper serves
 * both, no special case (owner portability principle: MOS routines
 * only, never host-hardware addresses).
 */

#include <stdint.h>
#include <stdio.h>
#include <bbc/mos.h>

/* Console input: one character from the currently selected input
 * stream, blocking. Never EOF — see the SEMANTICS DECISION above. */
int __getchar(void)
{
    return (int)(unsigned char)osrdch();
}
