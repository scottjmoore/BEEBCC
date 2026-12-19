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
; Size: __bbc_stack_size bytes. External code review wave 3 (P2) parameterised
; the previously hardcoded 2*1024 reserve:
;   - The driver's -mstack-size=<bytes> flag passes -D__bbc_stack_size=<bytes>
;     and compiles THIS file into the link, so the reserve follows the flag.
;   - The #ifndef below is the overridable default (the spirit of a linker
;     PROVIDE): it applies to direct clang use and to the precompiled libc.a
;     copy (bootstrap compiles this file with no -D), both of which therefore
;     keep the 0x800 = 2 KiB budget the manifests declare (stack.ram).
;   - An out-of-range / absurd size is rejected by the driver before compiling;
;     a size that cannot fit the manifest ram region still fails the link (the
;     .noinit reserve sits inside the region, §6:153 — no silent overlap).

.global __stack

#ifndef __bbc_stack_size
#define __bbc_stack_size 0x800
#endif

.section .noinit, "wa", @nobits
stack_start:
	.fill __bbc_stack_size
__stack:
