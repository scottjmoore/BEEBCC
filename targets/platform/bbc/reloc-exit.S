; BeebCC — relocated-build exit override (-mrelocate; post-1.0 owner
; directive 2026-12-21). Design: docs/design/self-relocation.md §2 EXIT
; CONTRACT + owner library addition ("reset function ... that jumps to
; the machine's reset vector").
;
; Contract: a relocated program exits by SOFT RESET, NOT RTS. Rationale
; (design §2): the relocated footprint occupies MOS-owned live structures
; BY DESIGN (NMI workspace &0D00-&0DFF on both machines, etc.) and the
; standalone run leaves hardware in an unknown state — RTS-ing back to
; BASIC/MOS returns control with memory in an unsafe state (corrupted NMI
; workspace -> Break/NMI crash later; unknown VIA/VDU state). Reset =
; clean MOS re-initialisation, no residue. A relocated program is a
; RUN-AND-RESET artefact: it does not return to BASIC.
;
; Mechanism (RECORDED choice — "relocated-crt0 variant" per design §2):
; this file is an explicit link input ONLY for -mrelocate builds (the
; driver adds it next to reloc-stub.S). It defines __after_main (the
; .after_main fall-through target after `jsr main` returns) and _Exit —
; both tail-jump to bbc_reset() (lib/src/bbc-reset.S: jmp ($FFFC), the
; reset-vector fetch). Defining __after_main on the command line resolves
; common crt0.o's undefined reference BEFORE libc.a is searched, so
; exit-return.c.obj is never extracted (MEASURED: t-exit map — no
; exit-return member, no __exit_return symbol); the SDK exit machinery
; is simply not linked into relocated builds. Same for _Exit (the
; exit() path: exit.c runs _fini then _Exit -> reset; the main-return
; path skips _fini — recorded: reset-exit supersedes finalisation).
;
; Inclusion determinism: like stack.S/tube-crt0.S — the driver references
; this file by path only with -mrelocate; default builds never see it.

        .section .after_main, "ax", @progbits
        .global __after_main
__after_main:
        jmp bbc_reset                 ; main returned -> soft reset

        .section .text.reloc_exit, "ax", @progbits
        .global _Exit
_Exit:
        jmp bbc_reset                 ; exit()/_Exit -> soft reset
