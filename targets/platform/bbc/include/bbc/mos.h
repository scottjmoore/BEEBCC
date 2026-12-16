/* BeebCC — MOS service bindings (PLAN.md §5 step 3, §7 M2; SPEC.md §5).
 *
 * M1 set: OSWRCH (&FFEE), OSNEWL (&FFE7). M2 additions: OSBYTE (&FFF4) in
 * two forms — osbyte (uint8_t result = A) and osbyte16 (uint16_t result =
 * the X/Y result pair); IMPL#4 adds OSRDCH (&FFE0) in two forms (osrdch,
 * osrdch_ex) and OSCLI (&FFF7). Wrappers live in targets/platform/bbc/bbc.S.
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

/* MOS OSRDCH (&FFE0): read one character from the currently selected
 * input stream (NAUG §6.2.6). Entry: none. Exit: A = the character;
 * C=0 = valid character read; C=1 = "a character has not been read due
 * to an error" (NAUG:4252-4254 — the no-character-queue semantics are
 * AMBIGUOUS in NAUG; measured on target by tests/m2/osrdch.c, see
 * docs/hardware/mos-bindings.md D1); X and Y preserved; N/V/Z undefined;
 * interrupt status preserved (may be enabled during the call).
 * The carry flag is caller-saved and NOT part of the C contract, so the
 * plain form DISCARDS it — use osrdch_ex whenever status matters.
 * Clobbers A/X/Y per the caller-saved ABI; hardware stack untouched
 * (tail jump). */
uint8_t osrdch(void);

/* OSRDCH with status (carry visibility design decision): same MOS call,
 * but C is converted into the HIGH byte of the uint16_t return —
 * low byte = the character (A), high byte = 1 if C=1 (not read due to
 * an error), 0 if C=0 (valid read). Rationale: the carry flag cannot
 * cross the C contract (caller-saved; inline-asm only), and a sentinel
 * value (e.g. bit 7 of the character, or 0xFF) would collide with
 * legitimate 8-bit character values; packing C into the return's high
 * byte per the measured uint16_t return convention (A = lo, X = hi)
 * preserves both values losslessly. The wrapper converts C by branch
 * (bcs), never by arithmetic on the character; pha/pla balanced.
 * Clobbers A/X/Y per the caller-saved ABI. */
uint16_t osrdch_ex(void);

/* MOS OSCLI (&FFF7): pass a *command to the command line interpreter —
 * "the effects are the same as if the command had been issued from the
 * keyboard" (NAUG §6.5.1). Entry: X and Y contain the address of the
 * command string (X = LSB); the string MUST be terminated by a
 * carriage return, &0D (NAUG:4548).
 * CR-termination design decision: the CALLER supplies the CR (the
 * wrapper does not scan for the string end and does not append — no
 * strlen dependency, no write to the caller's buffer, exact control at
 * the call site; fixtures write e.g. "*FX2,1\r"). The 16-bit pointer
 * argument arrives in __rc2 (lo) / __rc3 (hi) — MEASURED at -O0/-Os call
 * sites (IMPL#4: tests/m2/oscli.c listing; the ABI draft's "uint16 ->
 * A/X" slot rule does NOT hold for 16-bit arguments — recorded for the
 * ABI promotion); the wrapper sets X = lo, Y = hi (NAUG: X = LSB) and
 * tail-jumps to &FFF7.
 * EXIT CAVEAT (NAUG:4550-4552): ALL registers and status flags are
 * undefined after the call, and "return to the calling routine may not
 * occur in all cases" — never inspect flags after oscli(); the C
 * return is void and carries no information; use only commands known
 * to return (safe-inventory testing: tests/m2/oscli.c, D9). Hardware
 * stack untouched (tail jump). */
void oscli(const char *cmd);

/* MOS OSFIND (&FFCE): open or close a disc file by name — the handle
 * source for OSGBPB (NAUG §16.1.6, 11245-11281; mos-bindings.md
 * §2.1/§2.2/§6.3; entry measured from os12.rom: stub JMP ($021C),
 * FINDV &21C — the vector is NOT honoured, same recorded limitation as
 * the other wrappers). Operations (op):
 *   0   close — see osfind_close (use THAT, not this form)
 *   64  open for input
 *   128 open for output (creates the file if absent; existing file ->
 *       pointer at start; DFS default length 16K per mos-bindings §6.3)
 *   192 open for random access
 * Open operations: name MUST be CR-terminated — the CALLER supplies
 * the CR (oscli design precedent: the wrapper does not scan or
 * append). DFS name rules: <=7 characters, uppercase convention.
 * The 16-bit pointer argument arrives in __rc2 (lo) / __rc3 (hi) —
 * the measured pointer rule (IMPL#4 oscli precedent); the wrapper sets
 * X = lo, Y = hi (NAUG: X = LSB) and tail-jumps to &FFCE.
 * Return: uint8_t = A = the file handle on success, 0 if the file
 * could not be opened (NAUG:11267-11272). The uint16 A(lo)/X(hi)
 * return convention does NOT apply here: OSFIND PRESERVES X,Y from
 * entry (the filename bytes for an open), so X carries no result
 * information. Flags: undocumented (NAUG) — never inspect them after
 * the call.
 * BRK caveat (NAUG:11278-11281): a syntactically incorrect filename or
 * a non-existent directory MAY execute a BRK with "Not found error"
 * INSTEAD of returning. Whether such a BRK is trapable/resumable on
 * the target DFS/MOS pair — and what a DFS file error does to a
 * running program generally — is measured by tests/m2/brkprobe.c,
 * brkprobe2.c and the osfind.c syntax phase (IMPL#5b); do not assume
 * a return from the bad-syntax path.
 * Clobbers A/X/Y + caller-saved zp per the ABI; hardware stack
 * untouched (tail jump). */
uint8_t osfind(uint8_t op, const char *name);

/* OSFIND close (op 0): y = the handle to close, or 0 to close ALL
 * open files (NAUG via mos-bindings.md §6.3). Wrapper: TAY (y -> Y),
 * LDA #0 (op = close), tail-jump to &FFCE; X is don't-care for op 0.
 * Return value: NOT documented as meaningful for close (the handle/0
 * contract is the open path) — the uint8_t return exists for ABI
 * uniformity; fixtures must not interpret it. Same BRK caveat and
 * caller-saved register notes as osfind. Effect verification (a
 * closed handle really released) needs OSGBPB reads — IMPL#5c. */
uint8_t osfind_close(uint8_t y);

#endif /* BBC_MOS_H */