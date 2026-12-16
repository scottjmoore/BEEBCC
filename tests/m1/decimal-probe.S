; BeebCC M1 — decimal-entry measurement (Q3): what D state does MOS 1.20
; leave at program entry, BEFORE crt0's CLD?
;
; Method: this fixture adds a .init.040 section. SORT_BY_INIT_PRIORITY
; (SDK text-sections.ld) sorts .init.* by priority, so .init.040 lands
; before crt0's .init.050 (cld) and _start = . at the head of the block
; makes _start fall here. The probe reads the D flag with PHP/PLA (PHP
; pushes the status register, PLA pulls it into A; D is bit 3, $08),
; emits 'D' followed by '0' (D=0 at entry) or '1' (D=1 at entry) via
; oswrch, then jmp __bbc_crt0_init to continue normal startup.
;
; Correctness notes:
;  - the probe is D-independent (no ADC/SBC), so the measurement is valid
;    for either entry state;
;  - PHP/PLA is hardware-stack-balanced (one byte pushed, one popped) and
;    interrupt-safe: an IRQ/NMI landing between them is itself stack-
;    balanced on MOS, so the pushed byte stays in its slot;
;  - the explicit jmp (rather than relying on section adjacency) makes the
;    fall-through into the normal chain robust; static checks in
;    tests/m1/run-neg.sh section E verify _start == probe and
;    probe < __bbc_crt0_init, so the ordering is proven, not assumed.
;
; Residual risk (recorded): if the hardware stack were exactly full
; (SP = &0100), PHP would wrap into &00FF (MOS workspace). On a healthy
; BASIC *RUN entry this does not occur (M0 fixtures ran identically).
; (No "slash-star" sequences inside comments: the integrated assembler
; tokenizes them as C-comment openers even inside ';' comments.)

        .section .init.040, "ax", @progbits
        .global __bbc_decimal_probe
__bbc_decimal_probe:
        php             ; push status register (D = bit 3 of the pushed byte)
        pla             ; A = status
        and #$08        ; isolate the decimal flag
        beq .Ldzero
        lda #$44        ; 'D'
        jsr oswrch
        lda #$31        ; '1' -> D was 1 at entry
        jmp .Lemit
.Ldzero:
        lda #$44        ; 'D'
        jsr oswrch
        lda #$30        ; '0' -> D was 0 at entry
.Lemit:
        jsr oswrch
        jmp __bbc_crt0_init   ; normal startup continues (cld at .init.050)