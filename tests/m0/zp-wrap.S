// BeebCC M0 step-4 — assembly wrappers around MOS calls (PLAN.md §4 step 4).
//
// Linked into the zp-mos C image (same assembler dialect as the platform's
// bbc.S/stack.S), so lld resolves the symbols directly — no fixed-address
// trampoline and no hand-placed code inside the compiler's image.
//
// ABI (measured, artifacts/m0/platform-build.txt): first argument in A;
// return value in A; callees may clobber A/X/Y and the zero-page __rc
// registers (&70-&8F) — callers save live values around calls, so these
// wrappers need not preserve them. zp_zptest deliberately clobbers the
// sentinel area, which is exactly the experiment's subject.

        .text

        .global zp_osnewl

// void zp_osnewl(void) — tail jump to MOS OSNEWL (&FFE7): writes CR/LF.
zp_osnewl:
        jmp $FFE7

        .global zp_zptest

// uint8_t zp_zptest(void) — zero-page sentinel experiment around a MOS call:
//   1. write P[i] = $5A ^ i to $70+i (i = 0..31)
//   2. one MOS OSWRCH call (emit '.')
//   3. verify every byte; return 0 if all intact, 1 on first clobber.
zp_zptest:
        ldx #0
.wloop:
        txa
        eor #$5A
        sta $70,x
        inx
        cpx #32
        bne .wloop
        lda #$2E
        jsr $FFEE
        ldx #0
.cloop:
        txa
        eor #$5A
        cmp $70,x
        bne .clobber
        inx
        cpx #32
        bne .cloop
        lda #0
        rts
.clobber:
        lda #1
        rts