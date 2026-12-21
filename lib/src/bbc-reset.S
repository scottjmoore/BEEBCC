; BeebCC — lib/ soft-reset function (owner addition 2026-12-21: "add a
; reset function to the library in the appropriate header file that jumps
; to the machine's reset vector"). Header: lib/include/bbc/lib.h.
;
; MECHANISM (RECORDED choice — small .S, not volatile-C): the reset vector
; lives at &FFFC/&FFFD (the 6502 reset vector, inside the MOS ROM on the
; BBC — little-endian: lo at &FFFC, hi at &FFFD). The function performs
; the hardware reset FETCH in software: PC <- the 16-bit value stored AT
; &FFFC/&FFFD — i.e. `jmp ($FFFC)`, absolute indirect. It is NOT a jump
; to &FFFC itself (that address holds ROM data, not code). The vector is
; read at RUNTIME — nothing about the reset handler's address is
; hardcoded, so the same code works on os12 (MOS 1.20) and MOS 3.20.
;
; Instruction set: documented NMOS 6502 only (JMP absolute indirect —
; legal; the NMOS page-boundary quirk does not apply: &FFFC -> &FFFD are
; the same page). No D-flag-sensitive arithmetic, no stack use.
;
; Subtleties (RECORDED):
;  - Hardware reset also sets the I flag and runs the CPU's internal
;    reset sequence; this software jump enters the SAME MOS reset handler
;    code without those side effects. The MOS reset entry initialises
;    interrupts itself, so the observable difference is the interrupt
;    state in the window before that initialisation — negligible for the
;    run-and-reset contract, recorded for completeness.
;  - The function NEVER returns (the machine re-boots). Callers must not
;    place live state after the call.
;  - This is the canonical soft-reset mechanism for the relocated
;    run-and-reset exit contract (design §2): targets/platform/bbc/
;    reloc-exit.S tail-jumps here for -mrelocate builds; any program may
;    call it directly (lib convention: compile lib/src/bbc-reset.S into
;    the link explicitly, as for bbc-lib.c/bbc-shadow.c).

        .section .text.bbc_reset, "ax", @progbits
        .global bbc_reset
bbc_reset:
        jmp ($FFFC)                   ; PC <- [reset vector] — soft reset
