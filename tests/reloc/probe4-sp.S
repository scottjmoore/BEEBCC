; BeebCC self-relocation probe 4 — entry-state capture (recon §9-4).
;
; Runs as an .init.040 section: SORT_BY_INIT_PRIORITY(.init.* .init) in the
; SDK text-sections.ld places .init.040 before crt0's .init.050 (CLD), and
; _start = . falls at the head of the sorted block (decimal-probe.S pattern,
; M1 Q3 precedent) — so this code runs FIRST, at program entry, before any
; crt0 activity. It captures, into .noinit (not zeroed by crt0 — only
; SIZEOF(.bss) is memset):
;   - the entry hardware SP (TSX — NMOS-allowlisted, manifest cpu.list)
;   - page 0 (&0000-&00FF) — ARM p77: MOS 3.20 page-0 layout differs from
;     MOS 1.20 ("In previous BBC microcomputers this area contained various
;     pointers and flags for I/O operations. This is not the case with the
;     Master Series.")
;   - page 1 (&0100-&01FF) — hardware stack + error-message buffer (ARM
;     p77); the §5 hypothesis is "MOS 3.20 workspace uses more of page one
;     than MOS 1.20" — entry SP depth + page-1 content diff is the evidence.
; The C side (probe4-page1.c) prints the buffered snapshot after main starts.
;
; Stack discipline: no JSR/PHP — TSX/STX/LDA/STA only, hardware stack
; untouched, so the entry SP measured is exactly the caller's. Loop counter
; X wraps &FF->&00 (Z set) after exactly 256 iterations.
;
; Dialect: llvm-mos integrated assembler (absolute,X verified: bd/9d
; encodings); slash-star sequences stay out of comments.

        .section .init.040, "ax", @progbits
        .global __bbc_p4_entry
__bbc_p4_entry:
        tsx                   ; X = entry SP (caller's hardware stack pointer)
        stx p4_sp_save        ; 2 bytes, little-endian (abs store)
        ldx #$00
.Lpg0:
        lda $0000,x           ; page 0 byte X  (&0000+X)
        sta p4_pg0_save,x
        inx
        bne .Lpg0             ; 256 iterations (X wraps to 0)
        ldx #$00
.Lpg1:
        lda $0100,x           ; page 1 byte X  (&0100+X)
        sta p4_pg1_save,x
        inx
        bne .Lpg1             ; 256 iterations
        jmp __bbc_crt0_init   ; normal startup continues (.init.050 CLD)

        .section .noinit, "wa", @nobits
        .global p4_sp_save
p4_sp_save:
        .fill 2
        .global p4_pg0_save
p4_pg0_save:
        .fill 256
        .global p4_pg1_save
p4_pg1_save:
        .fill 256