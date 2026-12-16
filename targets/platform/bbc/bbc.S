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