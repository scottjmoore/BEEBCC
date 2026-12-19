/* FP §13.1 Phase 0 — Plan A stub for the override/linkage test ONLY.
 * Throwaway: defines __addsf3 with a DISTINGUISHABLE marker body
 * (lda #$5A / ldx #$A5 / rts) — NOT float arithmetic, NOT runnable as
 * a correct result. Exists purely to verify which archive wins
 * symbol resolution under -flto and -fno-lto (PLAN :469-484).
 * Legal NMOS 6502; 4 bytes; identifiable in map + disassembly.
 */
        .global __addsf3
        .text
__addsf3:
        lda #$5A            /* marker A */
        ldx #$A5            /* marker X */
        rts
