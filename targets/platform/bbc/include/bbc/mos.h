/* BeebCC — MOS service bindings, first set (PLAN.md §5 step 3, SPEC.md §5).
 *
 * OSWRCH (&FFEE) and OSNEWL (&FFE7) per the M1 dispatch. Wrappers live in
 * targets/platform/bbc/bbc.S as bare tail jumps (jmp $FFEE / jmp $FFE7).
 *
 * ABI (measured at -O0, artifacts/m0/platform-build.txt; ABI.md §1/§3):
 *   - first argument in A (low byte); second in X; return value in A;
 *   - callees may clobber A/X/Y and the zero-page __rc workspace (&70-&8F);
 *     the compiler spills live values around calls (caller-saved zp regs),
 *     so the tail-jump wrappers need no register preservation.
 *
 * Capture discipline (M0 finding, artifacts/m0/emulator/M0-RESULTS.txt):
 * OSNEWL emits CR+LF through OSWRCH; on the beebjit -terminal RS423 tap,
 * CR/LF are VDU cursor commands and produce artifacts at line ends.
 * Assert printable bytes byte-exact; treat newline emission separately.
 */
#ifndef BBC_MOS_H
#define BBC_MOS_H

#include <stdint.h>

/* MOS OSWRCH (&FFEE): write the character c to the current output stream. */
void oswrch(uint8_t c);

/* MOS OSNEWL (&FFE7): emit CR + LF (newline) via OSWRCH. */
void osnewl(void);

#endif /* BBC_MOS_H */