; BeebCC — M1 startup addition (PLAN.md §5 step 2): decimal flag.
;
; The bbc platform's crt0 chain (CMakeLists.txt merge + common pieces), in
; link order after _start (SORT_BY_INIT_PRIORITY(.init.* .init) in the SDK's
; text-sections.ld places the .init.* sections first, so _start falls
; through them):
;
;   .init.050  cld                     <- this file (M1 addition)
;   .init.100  __do_init_stack         (__rc0/__rc1 = __stack; hw-SP save)
;   .init.200  __do_copy_data          (on demand: initialised data)
;   .init.200  __do_zero_bss           (on demand: BSS)
;   .call_main jsr main
;   .after_main __exit_return          (_fini; RTS to the caller)
;
; Decimal-flag decision (M1 dispatch, §5.2; MEASURED 2026-12-16): MOS 1.20
; leaves D=0 at program entry on the tested route — measured with an
; .init.040 PHP/PLA probe before this CLD (ordering proof: _start == probe
; < __bbc_crt0_init; evidence artifacts/m1/decimal-*). The 6502 ABI requires
; D=0 for any arithmetic — clang-generated code assumes it (no BCD emitted)
; — so startup forces CLD here unconditionally, making the contract
; independent of caller state. Cost: 1 byte, no side effects. M0 fixtures
; (control.asm, zp-mos.c) ran without CLD only because they performed no
; D-sensitive arithmetic; that is consistent with the measurement.
;
; Inclusion is deterministic: clang.cfg carries -Wl,-u,__bbc_crt0_init, so
; lld always pulls this member from libc.a — the section does not depend on
; compiler marker emission.

        .section .init.050, "ax", @progbits
        .global __bbc_crt0_init
__bbc_crt0_init:
        cld