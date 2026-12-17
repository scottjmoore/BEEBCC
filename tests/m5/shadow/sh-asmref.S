/* BeebCC M5-3 — independent assembly reference for the shadow switching
 * operation (PLAN §8 M5 note 6: "Keep a small independent assembly
 * reference for each mapping operation").
 *
 * Source: MRM Part 1 E.4-8 switching skeleton (~:8560-8585), rewritten
 * for the NMOS subset — the manifest cpu.list EXCLUDES TRB/TSB
 * (CMOS-only), so the documented read-modify-write uses the NMOS-legal
 * equivalents, semantics preserved exactly for the fixed single-bit
 * masks the pattern uses:
 *
 *   TRB m (clear bits of A):  M <- M & ~A   :=  LDA m / AND #~A / STA m
 *   TSB m (set bits of A):    M <- M | A    :=  LDA m / ORA  A  / STA m
 *
 * TWO DOCUMENTED-PATTERN DEVIATIONS, both forced and both recorded:
 *
 * 1. SAVE SLOT — the MRM skeleton keeps PHA ... PLA inside ONE routine
 *    ("(your code)" inline between them). Splitting save/restore across
 *    C calls CANNOT use the hardware stack: a PHA that outlives its RTS
 *    makes the caller's RTS pop the leaked byte as the return PCL
 *    (measured 2026-12-17, beebjit MOS 3.20: PHA-leak routine killed the
 *    run; balanced PHA/PLA and PHA-free routines were fine). The save
 *    therefore goes to an absolute one-byte slot below &3000 (this
 *    section's .data — the switching constraint requires data accessible
 *    throughout the transition; the runner asserts every symbol < &3000).
 *
 * 2. RESTORE DIRECTION — the MRM pattern's TSB-only restore
 *    (PLA/AND/TSB) is correct because its switch UNCONDITIONALLY CLEARS
 *    the bit (TRB). This reference's switch SETS bit 2 (X = page shadow
 *    in), so the restore must go BOTH ways: saved=1 -> set (TSB
 *    direction), saved=0 -> clear (TRB direction). The BEQ shortcut is
 *    kept for the set path; the clear path is the NMOS TRB equivalent.
 *
 * Interrupt exposure: identical to the documented TRB/TSB pattern — the
 * RMW writes the upper ACCCON bits back exactly as read (IRR included).
 *
 * Switching constraint (PLAN §8 note 2): no zero page (the portable
 * profile reserves only __rc0..__rc31 = &70-&8F), no hardware-stack
 * interaction, no callees; code + the save slot below &3000 (runner
 * asserts placement).
 */
        .section .text.shasm, "ax", @progbits
        .section .data.shasm, "aw", @progbits
        .global sh_asm_switch_in, sh_asm_switch_out
        .global sh_asm_page_in, sh_asm_page_out
        .global sh_asm_save
        .global asm_done

sh_asm_save:
        .byte 0                   /* saved ACCCON (absolute slot < &3000) */

        .text
/* E.4-8 skeleton, shadow flavor: save the memory map, then SET the
 * X bit (bit 2) — page shadow RAM over &3000-&7FFF for CPU access
 * (TSB direction, NMOS equiv): */
sh_asm_switch_in:
        LDA $FE34
        STA sh_asm_save           /* preserve current memory map (E.4-8) */
        LDA $FE34
        ORA #$04                  /* NMOS TSB equiv: M |= 0x04 (set X) */
        STA $FE34
        RTS

/* E.4-8 second half: restore bit 2 to the saved value — both directions
 * (deviation 2 above; NMOS TRB/TSB equivalents): */
sh_asm_switch_out:
        LDA sh_asm_save
        AND #$04
        BEQ so_off                /* saved X=0: clear (TRB direction) */
        LDA $FE34
        ORA #$04                  /* saved X=1: set (TSB direction) */
        STA $FE34
        RTS
so_off:
        LDA $FE34
        AND #$FB                  /* NMOS TRB equiv: M &= ~0x04 */
        STA $FE34
        RTS

/* Standalone fixed-mask forms (no save interaction) for direct
 * page-in / page-out without the save/restore pair: */
sh_asm_page_in:
        LDA $FE34
        ORA #$04
        STA $FE34
        RTS
sh_asm_page_out:
        LDA $FE34
        AND #$FB                  /* ~0x04 */
        STA $FE34
        RTS

/* B-Em break marker (assembly — never elided at -Os; a C marker was
 * optimized away, measured 2026-12-17). Called after all output. */
asm_done:
        RTS
