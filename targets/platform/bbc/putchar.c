/* BeebCC — console output for the BBC Micro platform.
 *
 * The llvm-mos libc calls __putchar (declared in <stdio.h>) for console
 * output; route it to MOS OSWRCH (&FFEE). OSNEWL (&FFE7) and the rest of
 * the MOS API arrive with M1 (lib/, include/bbc/).
 *
 * ABI notes (measured — artifacts/m0/platform-build.txt):
 *  - first argument in A (low byte), second in X; return value in A;
 *  - zero-page __rc registers are caller-saved across calls: the compiler
 *    spills live values around calls, so a bare tail-jump wrapper is
 *    correct even though OSWRCH may clobber A/X/Y and zero page;
 *  - MOS zero-page usage versus our &70-&8F claim is unverified until the
 *    M0 step-4 hardware probe — see the platform risk list.
 */

#include <stdint.h>
#include <stdio.h>

/* MOS OSWRCH: write the character in A to the current output stream.
 * Implemented in bbc.S as a tail jump to &FFEE. */
extern void oswrch(uint8_t c);

void __putchar(char c) {
  oswrch((uint8_t)c);
}