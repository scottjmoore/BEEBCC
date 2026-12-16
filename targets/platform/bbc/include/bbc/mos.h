/* BeebCC — MOS service bindings (PLAN.md §5 step 3, §7 M2; SPEC.md §5).
 *
 * M1 set: OSWRCH (&FFEE), OSNEWL (&FFE7). M2 additions: OSBYTE (&FFF4) in
 * two forms — osbyte (uint8_t result = A) and osbyte16 (uint16_t result =
 * the X/Y result pair). Wrappers live in targets/platform/bbc/bbc.S.
 *
 * ABI (measured at -O0/-O2/-Os, artifacts/m0 + artifacts/m2; ABI.md §1/§3;
 * authoritative source: pinned llvm-mos MOSCallingConv.td, CC_MOS):
 *   - first argument in A; second in X; third in __rc2 (RC2); further
 *     8-bit arguments in __rc3..__rc15, then the stack. Y is NOT an
 *     argument slot — it is caller-saved scratch (the compiler happens to
 *     use it as a materialization temporary at the call site; do not rely
 *     on Y holding anything across a call).
 *   - 16-bit/32-bit/64-bit arguments are decomposed little-endian into
 *     8-bit slots: uint16 -> A (lo), X (hi); uint32 -> A, X, __rc2, __rc3;
 *     uint64 -> A, X, __rc2..__rc7 (measured, artifacts/m2/abi/).
 *   - return value: uint8_t in A; uint16_t in A (lo), X (hi); wider
 *     returns continue in __rc2.. (measured). Aggregates are passed by
 *     pointer and returned through an implicit hidden pointer (CC_MOS).
 *   - callees may clobber A, X, Y and __rc2..__rc19 (RS1-RS9,
 *     caller-saved). __rc0/__rc1 (software stack pointer) and
 *     __rc20..__rc31 (RS10-RS15) are callee-saved. The compiler spills
 *     live values around calls, so the wrappers need no preservation.
 *
 * OSBYTE call protocol (NAUG §6.3.1, references/New_Advanced_User_Guide.txt):
 *   Entry: A = call number, X = first parameter, Y = second parameter.
 *   Exit: A is PRESERVED (still the call number — it is NOT a result);
 *   the first returned value is in X, the second in Y; some calls also
 *   report status via the carry flag. Memory calls (&83 OSHWM, &84 HIMEM,
 *   &85 HIMEM-for-mode) return addresses with the LOW byte in X and the
 *   HIGH byte in Y (NAUG §6.6.3, §12.2).
 *
 * The wrappers call the documented entry address &FFF4 directly. The
 * BYTEV vector at &20A (OSBYTE interception, reported by OSBYTE &CE) is
 * NOT honoured — a limitation recorded for the M2 launcher design.
 *
 * Capture discipline (M0 finding, artifacts/m0/emulator/M0-RESULTS.txt):
 * OSNEWL emits CR+LF through OSWRCH; on the beebjit -terminal RS423 tap,
 * CR/LF are VDU cursor commands and produce artifacts at line ends.
 * Emit ASCII-only through oswrch (hex as characters, never raw control
 * bytes); assert printable bytes byte-exact; treat newlines separately.
 */
#ifndef BBC_MOS_H
#define BBC_MOS_H

#include <stdint.h>

/* MOS OSWRCH (&FFEE): write the character c to the current output stream. */
void oswrch(uint8_t c);

/* MOS OSNEWL (&FFE7): emit CR + LF (newline) via OSWRCH. */
void osnewl(void);

/* MOS OSBYTE (&FFF4): the general parameterised MOS call.
 * Entry: A = call number (a), X = first parameter (x), Y = second
 * parameter (y) — the C call passes y in __rc2; the wrapper loads Y from
 * there before the tail jump (Y is not a C argument slot).
 * Exit: A is PRESERVED by MOS — this returns the call number a, not a
 * result. Results come back in X/Y (and carry for some calls); use
 * osbyte16 for the X/Y result pair. Documented calls (NAUG):
 *   &83 (131) read OSHWM          &84 (132) read current HIMEM
 *   &85 (133) HIMEM for mode X    &00  version probe (undocumented
 *                                 result in the local NAUG transcription)
 * Clobbers A/X/Y and __rc2..__rc19 per the caller-saved ABI; the hardware
 * stack is untouched (tail jump). */
uint8_t osbyte(uint8_t a, uint8_t x, uint8_t y);

/* MOS OSBYTE with the 16-bit X/Y result: same entry setup as osbyte;
 * returns the result pair as one uint16_t — low byte = X, high byte = Y
 * (NAUG §6.6.3/§12.2 address convention for &83/&84/&85). The uint16_t
 * return follows the measured ABI (A = lo, X = hi). The carry flag left
 * by OSBYTE passes through the wrapper untouched, but it is NOT part of
 * the C contract (caller-saved, compiler-visible only via inline asm). */
uint16_t osbyte16(uint8_t a, uint8_t x, uint8_t y);

#endif /* BBC_MOS_H */