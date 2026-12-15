; BeebCC — BBC Micro software stack definition.
;
; The C software stack (pointed to by __rc0/__rc1) is initialised from the
; __stack symbol by common-init-stack at startup and grows downward. It is
; separate from the hardware stack at &0100-&01FF, which JSR/RTS, MOS and
; interrupts own (PLAN.md §6 budgets them separately).
;
; cpm65 pattern: the stack is reserved in .noinit so the linker places it
; after code/data/BSS inside the ram region and fails the link on overflow.
;
; Provisional size: 2 KiB (cpm65 precedent). The M1 per-mode manifests fix
; the real budget — MODE 2's 5,888-byte capacity may warrant less.

.global __stack

.section .noinit, "wa", @nobits
stack_start:
	.fill 2*1024
__stack: