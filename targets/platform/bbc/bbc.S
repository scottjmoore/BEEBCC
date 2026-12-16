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