; BeebCC M2 negative fixture — hand-written-assembly zero-page
; over-allocation (PLAN.md §6 portable profile: "The 32 bytes leave no
; spare space for independent scratch"; §7: catch incompatible target
; metadata at link time).
;
; The portable profile maps exactly __rc0..__rc31 (&70-&8F); link.ld's zp
; region is zero-length (ORIGIN &90, LENGTH 0) and the compiler's LTO zp
; allocator is off (-mlto-zp=0). This fixture places 20 bytes in the SDK's
; .zeropage section — beyond the declared budget — proving that even
; HAND-WRITTEN assembly cannot smuggle a zp allocation past the linker.
; The link MUST fail nonzero with lld's region/excess report:
;
;   ld.lld: error: section '.zp' will not fit in region 'zp':
;           overflowed by 20 bytes
;
; A success here is a platform defect. Distinct from the M1 C-attribute
; fixture (tests/m1/neg-zp-overflow.c): this exercises the interop/asm
; authoring path. The companion C file (neg-zp-asm-main.c) references the
; symbols — without a reference the platform's default --gc-sections link
; would drop the section (measured 2026-12-16).
; Run by tests/m2/run-m2.sh section E; evidence artifacts/m2/neg-zp-asm/.

        .section .text.negzp, "ax", @progbits
        .global negzp_func
negzp_func:
        lda #0
        rts

        .section .zeropage, "wa", @progbits
        .global negzp_hog
negzp_hog:
        .fill 20