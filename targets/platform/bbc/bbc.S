; BeebCC — minimal MOS service wrappers (M0 set).
;
; Calling convention (measured, artifacts/m0/platform-build.txt):
;  - arguments: A = low byte of first arg, X = low byte of second arg;
;  - return value: A (16-bit results use A/X or the stack — see ABI tests);
;  - callees may clobber A/X/Y and the zero-page __rc registers; the caller
;    saves live values around calls, so wrappers need not preserve them;
;  - the hardware stack (&0100-&01FF) is shared with MOS — wrappers must not
;    assume it is empty on entry.

.section .text.oswrch, "ax", @progbits
.global oswrch

; MOS OSWRCH (&FFEE): write the character in A to the current output stream.
; Tail jump: OSWRCH's RTS returns to our caller directly.
oswrch:
	jmp $FFEE

.section .text.osnewl, "ax", @progbits
.global osnewl

; MOS OSNEWL (&FFE7): emit CR + LF (newline) via OSWRCH (M1, PLAN.md §5
; step 3). Same tail-jump pattern as oswrch; same caller-saved ABI.
; Capture note: on the beebjit -terminal RS423 tap CR/LF are VDU cursor
; commands with known end-of-line artifacts (M0 finding) — see mos.h.
osnewl:
	jmp $FFE7

; M2 (PLAN.md §7): OSBYTE bindings. Entry address &FFF4 (NAUG §6.3.1);
; the BYTEV vector at &20A is NOT honoured (interception not checked —
; recorded limitation for the launcher design). C ABI (CC_MOS, pinned
; MOSCallingConv.td + measured call sites at -O0/-O2/-Os):
;   arg1 -> A, arg2 -> X, arg3 -> __rc2 (RC2). Y is caller-saved scratch,
;   NOT an argument slot — so the wrapper MUST load Y from __rc2 before
;   the MOS call (MOS expects parameters in A/X/Y).
.zeropage __rc2
.zeropage __rc3

.section .text.osbyte, "ax", @progbits
.global osbyte

; uint8_t osbyte(uint8_t a, uint8_t x, uint8_t y):
;   entry A=a, X=x, __rc2=y -> MOS: A=number, X=param1, Y=param2.
;   MOS exit PRESERVES A (NAUG §6.3.1) — the C uint8_t return is the call
;   number; results come back in X/Y. Use osbyte16 for those.
;   Tail jump: OSBYTE's RTS returns to our caller directly; hardware stack
;   untouched. Clobbers A/X/Y + caller-saved zp — per the ABI.
osbyte:
	ldy __rc2
	jmp $FFF4

.section .text.osbyte16, "ax", @progbits
.global osbyte16

; uint16_t osbyte16(uint8_t a, uint8_t x, uint8_t y):
;   same entry setup; returns the X/Y result pair as one uint16_t
;   (low byte = X, high byte = Y — NAUG §6.6.3/§12.2 for &83/&84/&85).
;   uint16_t return per the measured ABI: A = lo, X = hi.
;   __rc3 is scratch (caller-saved RC2/RC3 pool — legal to clobber).
;   jsr/rts pair is hardware-stack balanced; OSBYTE's own exit flags
;   (carry) pass through untouched but are not part of the C contract.
osbyte16:
	ldy __rc2
	jsr $FFF4
	sty __rc3
	txa
	ldx __rc3
	rts

; M2 (IMPL#4): OSRDCH bindings — read a character from the currently
; selected input stream. Entry address &FFE0 (NAUG §6.2.6; RDCHV vector
; &210 — the stub indirects through it, same direct-stub convention as
; oswrch/osnewl/osbyte). Exit: A = character; C=0 valid read, C=1
; "not read due to an error"; X/Y preserved; N/V/Z undefined; interrupt
; status preserved (may be enabled during the call).
;
; DESIGN — carry visibility: C is the documented error signal, but the
; carry flag is caller-saved and NOT part of the C contract (reachable
; only via inline asm). Two forms are therefore provided:
;   osrdch()    — tail jump; returns A only; carry is discarded. For
;                 callers that treat the input stream as a plain
;                 character source (and know its error mode).
;   osrdch_ex() — jsr/rts pair; converts C into the HIGH byte of a
;                 uint16_t return (A = lo = character, X = hi = 1 when
;                 C=1 else 0). No sentinel value: a bit-7 sentinel would
;                 collide with a legitimate 8-bit character; the return
;                 pair carries both values losslessly. pha/pla balanced
;                 (hardware stack is shared with MOS — net zero).
.section .text.osrdch, "ax", @progbits
.global osrdch

osrdch:
	jmp $FFE0

.section .text.osrdch_ex, "ax", @progbits
.global osrdch_ex

osrdch_ex:
	jsr $FFE0
	pha
	bcs .osrdch_ex_err
	pla
	ldx #0
	rts
.osrdch_ex_err:
	pla
	ldx #1
	rts

; M2 (IMPL#4): OSCLI binding — command line interpreter. Entry &FFF7
; (CLIV vector &208). NAUG §6.5: X and Y contain the address of the
; command string (X = LSB); the string MUST be terminated by CR (&0D).
; DESIGN — CR placement: the CALLER supplies the CR terminator; the
; wrapper does not scan or append (no strlen dependency, no side effect
; on the caller's buffer, exact control at the call site — recorded in
; mos.h). C argument: 16-bit pointer -> __rc2 = lo, __rc3 = hi
; (MEASURED at -O0/-Os call sites, IMPL#4 — the ABI draft A1 "uint16 ->
; A(lo)/X(hi)" slot rule does NOT hold for 16-bit arguments; the first
; run's "Bad string" from the CLI was exactly this mismatch: the wrapper
; read A/X and passed a garbage pointer). The wrapper moves __rc2 -> X
; (LSB per NAUG §6.5) and __rc3 -> Y, then tail-jumps.
; EXIT CAVEAT (NAUG:4550-4552): ALL registers and flags are undefined
; after OSCLI and "return may not occur in all cases" — the wrapper
; cannot guarantee anything post-call; C callers must never inspect
; flags after oscli() and must use only commands known to return.
.section .text.oscli, "ax", @progbits
.global oscli

oscli:
	lda __rc2
	tax
	ldy __rc3
	jmp $FFF7

; M2 (IMPL#5b): OSFIND bindings — open/close a disc file by name (the
; handle source for OSGBPB). Entry &FFCE (NAUG §16.1.6, 11245-11281;
; mos-bindings.md §2.1/§2.2/§6.3: FINDV vector &21C, stub JMP ($021C)
; — measured from os12.rom; the direct-entry convention matches
; oswrch/osbyte/oscli: the vector is NOT honoured, recorded limitation).
; Operations (A): 0 = close (Y=0 all files, Y=handle specific file);
; 64 = open for input; 128 = open for output (creates if absent);
; 192 = open for random access. Open: X,Y = CR-terminated filename
; address (X = LSB); the CALLER supplies the CR (oscli precedent — the
; wrapper does not scan or append).
; Return: A = file handle; A = 0 if the file could not be opened
; (NAUG:11267-11272). X,Y are PRESERVED — i.e. they still hold the
; ENTRY values (the filename bytes for an open), so X carries NO
; result information: the uint16 A(lo)/X(hi) return convention must NOT
; be applied here; both C forms return uint8_t (A = handle / close
; status). Flags: undocumented (NAUG) — never inspect after the call.
; BRK caveat (NAUG:11278-11281): a syntactically incorrect filename or
; a non-existent directory MAY execute a BRK with "Not found error"
; instead of returning — whether such a BRK is trapable/resumable on
; the target DFS/MOS pair is measured by tests/m2/brkprobe*.c and the
; osfind.c syntax phase (IMPL#5b); do not assume a return from that
; path. Hardware stack untouched (tail jump); A/X/Y + caller-saved zp
; clobbered per the ABI.
.section .text.osfind, "ax", @progbits
.global osfind

; uint8_t osfind(uint8_t op, const char *name):
;   arg1 (uint8) -> A (op already in A at entry — measured slot rule);
;   arg2 (16-bit pointer) -> __rc2 (lo) / __rc3 (hi) — the measured
;   pointer rule (IMPL#4 oscli precedent; verified against the
;   -fno-lto -S call-site listing, IMPL#5b runner section O).
;   Wrapper moves __rc2 -> X (LSB per NAUG), __rc3 -> Y, tail-jumps.
osfind:
	ldx __rc2
	ldy __rc3
	jmp $FFCE

; uint8_t osfind_close(uint8_t y): close operation (A=0) with the close
;   parameter in Y — y=0 closes ALL open files, y=handle closes that
;   file (NAUG via mos-bindings.md §6.3; effect verification needs
;   OSGBPB — IMPL#5c). arg1 (uint8) -> A = y; wrapper TAY (y -> Y),
;   LDA #0 (op = close), tail-jumps. X is don't-care for op 0.
.section .text.osfind_close, "ax", @progbits
.global osfind_close

osfind_close:
	tay
	lda #0
	jmp $FFCE