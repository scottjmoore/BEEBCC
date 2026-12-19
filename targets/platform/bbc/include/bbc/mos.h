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
 * The wrappers call the documented entry address &FFF4 directly.
 * ERRATUM (2026-12-19, external review wave 2 — bytes:
 * docs/hardware/mos-vector-table.md): &FFF4 = JMP ($020A) on BOTH
 * os12 and MOS 3.20 — the BYTEV vector (OSBYTE &CE interception) IS
 * honoured at entry dispatch on both ROMs; the earlier "NOT honoured"
 * was wrong as a MOS-dispatch claim. What survives: the wrappers do
 * not INSPECT vector state (launcher caveat — intercepted queries may
 * diverge from the MOS's view).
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
 * Escape-key caveat (decision 0015 option (b), 2026-12-19): what OSRDCH
 * does when the Escape key is pressed is UNDOCUMENTED ([TBD-T], V5 —
 * docs/hardware/mos-bindings.md §3.3); the escape-condition flag is
 * &FF bit 7 (SET via OSBYTE &7D, CLEARED via &7C — NOT &7E) and
 * __getchar does not manage it. On the measured RS423 path 0x1B
 * arrives as ordinary data (D2). No contract change (0015 PROPOSAL).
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
 * FINDV &21C — honoured at entry on os12; MOS 3.20 &FFCE = absolute
 * JMP $FA1B (vector bypassed at entry) — per-ROM bytes:
 * docs/hardware/mos-vector-table.md (erratum 2026-12-19, review wave 2).
 * Operations (op):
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

/* ---------------------------------------------------------------------
 * ERROR-PATH CONTRACT — optional BRK-handler/resume (IMPL#5b/5c).
 *
 * The file-service bindings (osfile, osgpbp/osgpbp_ex, and the error
 * paths of osfind/osfind_close) MUST NOT be written assuming a
 * return: MEASURED on model-b + DFS-0.9 (IMPL#5b, commit 2f60ab6,
 * evidence dirs artifacts/m2/bjj-brkprob-* and bjj-osfind-O0-*),
 * LOAD-class OSFILE
 * operations and the DFS double-open path can TERMINATE the program
 * instead of returning — a DFS message ("File not found", "File
 * open") followed by "Bad program" (basic.rom @&BEA2) and the
 * termination path. Well-formed plain failures (A=5 on a missing
 * name, OSFIND on a missing name) DO return plainly (measured:
 * A=5 -> a=00, no BRK; OSFIND -> h=0).
 *
 * HANDLER-DEPENDENCE (IMPL#CLOSE, measured): the double-open input
 * with the BRK handler INSTALLED returned PLAINLY (no BRK, no
 * message) while the SAME input shape UNARMED is FATAL ("File
 * open") — an armed-vs-default flip whose mechanism is UNRESOLVED
 * (DFS should not branch on BRKV). Bindings must assume NEITHER
 * outcome: the handler's presence can itself change the result.
 *
 * The proven rescue mechanism (tests/m2/files-probes.S brk_handler;
 * clean trigger proof: IMPL#5c brk_osfind_name/syn1rep — empty-name
 * BRK 4/5 + rescue via the raw-entry probe; 5b P2 proves A=5 fires
 * no BRK even armed; QA#7 D1: 5b's DP/SYN2 trigger attributions
 * were wrapper-clobber contaminated — mechanism stands, clean
 * re-measurement of the remaining conditions queued):
 *   1. Before a risky call: save SP (TSX/STX) and set a resume
 *      address = the post-call point;
 *   2. Install the handler at BRKV (&0202, RAM): SEI; count the hit;
 *      restore SP (TXS); JMP (resume) — longjmp back to the post-call
 *      point with the stack at probe entry;
 *   3. Make BRK trapable: BRK traps ONLY when I=0 (entry I=0
 *      measured on this stack; CLI when I=1);
 *   4. Arm the handler gate around the call only; disarm after.
 * On rescue, A/X/Y are NOT preserved (rescue semantics: control
 * returns; register values are garbage — never inspect them).
 * Restore BRKV and the I state afterwards; expect DFS state to be
 * dirty after a rescue (the fixtures bank all safe disc evidence
 * BEFORE any armed phase). Do NOT expect the documented 'Not found
 * error' message (NAUG:11278) — QA#7: absent from EVERY capture on
 * these paths.
 *
 * DESIGN DECISION (error exposure): the platform does NOT install or
 * own a handler — the binding tail-jumps and never assumes return.
 * Which calls to wrap, where to resume, and whether a death is
 * acceptable is CALLER policy; the mechanism above is the exposure
 * point. The fixture-local probes (brk_osfile_op, brk_osgpbp_op,
 * brk_osfind_name in files-probes.S) call the MOS entries DIRECTLY
 * (raw $FFDD/$FFD1/$FFCE) — never through the C wrappers — because
 * the wrappers move X/Y from __rc2/__rc3 and would clobber a probe's
 * register setup (IMPL#5c finding on 5b's brk_osfind_syntax).
 * ------------------------------------------------------------------- */

/* MOS OSFILE (&FFDD): whole-file load/save through the 18-byte
 * control block (NAUG §16.1.1/§16.1.2, 11002-11074; mos-bindings.md
 * §5). Entry: A = operation (0 save, 1 catalogue write, 2 load-addr
 * write, 3 exec-addr write, 4 attribute write, 5 catalogue read,
 * 6 delete, 7 create-defined-size [Master series; model-b support
 * measured — D8], 255 load); X,Y = control-block address (X = LSB).
 * Block (D4-derived; field map measured on target by tests/m2/
 * osfile.c): +0/+1 filename pointer (CR terminated — the CALLER
 * supplies the CR), +2..+5 load address, +6..+9 execution address,
 * +10..+13 start/length, +14..+17 end/attributes (attribute byte at
 * +14); 4-byte fields LSB first; host addresses lo/hi + &FF &FF top
 * bytes. The 16-bit pointer argument arrives in __rc2 (lo) / __rc3
 * (hi) — the measured pointer rule; the wrapper sets X = lo, Y = hi
 * and tail-jumps.
 * Return: uint8_t = A — MEANINGFUL ONLY AFTER OP 5 (0 = file not
 * found, 1 = file found, 2 = directory found, &FF = attribute set —
 * ADFS only); for every other op A is UNDEFINED (NAUG:11064-11074) —
 * the uint8_t return exists for ABI uniformity and must not be
 * interpreted. X,Y are preserved by MOS; other registers undefined;
 * interrupts may be enabled. Some operations UPDATE the block
 * (length/attributes after save; catalogue info after op 5) — the
 * fixture dumps the block around each op.
 * ERROR PATHS: do not assume a return (see the ERROR-PATH CONTRACT
 * above; LOAD-class ops can die — IMPL#5b measured). */
uint8_t osfile(uint8_t op, const void *block);

/* MOS OSGBPB (&FFD1): handle-based block I/O (NAUG §16.1.5,
 * 11175-11242; mos-bindings.md §6). Entry: A = action (1 = write at
 * the specified sequential pointer, 2 = append at the current
 * pointer, 3 = read from a specified position, 4 = read from the
 * current position; 5-8 Master/NFS/catalogue — not M2); X,Y =
 * 13-byte control-block address (X = LSB). THE FILE HANDLE IS AT
 * XY+0 OF THE BLOCK — NOT in a register (NAUG:11184); the handle
 * comes from osfind (64/128/192). Block: +0 handle, +1..+4 memory
 * address (4 bytes LSB first; host lo/hi + &FF &FF), +5..+8 byte
 * count (4 bytes), +9..+12 sequential pointer (4 bytes).
 * The 16-bit pointer argument arrives in __rc2 (lo) / __rc3 (hi);
 * the wrapper sets X = lo, Y = hi and tail-jumps.
 * Return: A, X, Y are PRESERVED by MOS (A still = the action — NOT
 * a result); C=0 = transfer completed, C=1 = NOT completed. The
 * carry is caller-saved and NOT part of the C contract: the plain
 * form DISCARDS it (its uint8_t return is the preserved action
 * number — ABI uniformity, not a result). On C=1 the block is
 * UPDATED: +5..+8 = bytes NOT transferred, +1..+4 = next memory
 * address due, +9..+12 = next-pointer value (NAUG:11232-11242;
 * EOF-vs-error semantics measured by tests/m2/osgpbp.c — D10).
 * ERROR PATHS: do not assume a return (ERROR-PATH CONTRACT above). */
uint8_t osgpbp(uint8_t op, const void *block);

/* OSGBPB with status (carry-visibility design — osrdch_ex
 * precedent): same MOS call, but C is converted into the HIGH byte
 * of the uint16_t return — lo = A (the preserved action number, NOT
 * a result), hi = 1 when C=1 (transfer incomplete; the block was
 * updated) or 0 when C=0 (complete). The wrapper converts C by
 * branch (bcs), never by register arithmetic; pha/pla balanced.
 * Use this form whenever the C=1 result matters (short/EOF
 * transfers are real results, not errors — D10). */
uint16_t osgpbp_ex(uint8_t op, const void *block);

/* MOS OSWORD (&FFF1): the general parameterised MOS call (NAUG §6.3.2,
 * 4493-4521; mos-bindings.md §7). Entry: A = call number (op), X,Y =
 * parameter-block address (X = LSB); the 16-bit pointer argument
 * arrives in __rc2 (lo) / __rc3 (hi) — the measured pointer rule
 * (IMPL#4 oscli / IMPL#5b precedent); the wrapper sets X = lo, Y = hi
 * and tail-jumps. The WORDV vector &20C (stub JMP ($020C)) IS honoured
 * at entry on BOTH ROMs (erratum 2026-12-19, review wave 2 — bytes:
 * docs/hardware/mos-vector-table.md); the wrappers do not inspect
 * vector state (launcher caveat).
 * Return: parameters come back IN MEMORY at the same block address;
 * register/flag preservation is NOT documented (NAUG:4508-4509) —
 * measured on target by tests/m2/osword.c + osword-probes.S (IMPL#
 * OSWORD dispatch; the A/X/Y/carry table feeds ABI.md §1). The uint8_t
 * return is ABI-uniform and is NOT a result (post-call A undocumented
 * for the measured calls) — do not interpret it. The MRM "preserved
 * registers all" claim is the 80186 second-processor OSWORD, NOT this
 * call — do not transfer it.
 * Unknown calls: &E0-&FF -> USERV (&200); other unknown -> paged-ROM
 * service call with A=&08 (entry A/X/Y stored at &EF/&F0/&F1). DFS
 * 0.90 (model B only) intercepts unknown OSWORDs > &80 as OSBYTE &7F.
 * The carry is caller-saved and NOT part of the C contract: the plain
 * form DISCARDS it — use osword_ex whenever C matters. */
uint8_t osword(uint8_t op, const void *block);

/* OSWORD &00 (read line) — the documented input call with explicit
 * Escape semantics (NAUG §6.2.8, 4276-4311). Block (5 bytes used):
 * +0/+1 buffer address (LSB first), +2 max line length, +3 min
 * acceptable character, +4 max acceptable character — only characters
 * >= +3 and <= +4 are accepted. DELETE (&7F) deletes the previous
 * character; CTRL-U (&15) deletes the entire line; characters after
 * the max line length are ignored and a BEL is output. Exit: C=0 =
 * terminated by RETURN, C=1 = terminated by an ESCAPE condition,
 * Y = line length INCLUDING the CR if used. The escape condition is
 * the machinery of mos-bindings.md §8: OSBYTE &7C clears it, &7D sets
 * it (simulated press; no event — the keyboard-free measurement
 * route), &FF bit 7 is the escape flag. NOTE: Y (the line length) is
 * NOT returned by either binding form — capture it with a fixture-
 * local probe or inline asm (tests/m2/osword-probes.S wrd_osword_cy
 * shows the pattern: call osword_ex, then read Y). */

/* OSWORD with status (carry-visibility design — osgpbp_ex/osrdch_ex
 * precedent): same MOS call, but C is converted into the HIGH byte of
 * the uint16_t return — lo = post-call A (undocumented — NOT a
 * result), hi = 1 when C=1, 0 when C=0. For &00: hi = 1 ->
 * ESCAPE-terminated, hi = 0 -> RETURN-terminated (NAUG §6.2.8). The
 * wrapper converts C by branch (bcs), never by register arithmetic;
 * pha/pla balanced; jsr/rts balanced (hardware stack shared with MOS —
 * net zero). The line length (Y) is NOT part of the return — see the
 * &00 note above. Use this form whenever the C=1 verdict matters. */
uint16_t osword_ex(uint8_t op, const void *block);

#endif /* BBC_MOS_H */