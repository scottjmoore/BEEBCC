/* BeebCC self-relocation fixture (-mrelocate) — design §6 test plan.
 *
 * Built with -mrelocate=0x0400 (model-b; L=&1900) or the master128 leg
 * (L=&0E00): the image is LINKED at E=&0400 and LOADED at L; the .init.000
 * stub copies L->E and resumes the crt0 chain at E. This fixture proves
 * the relocation at runtime, MOS-free apart from OSWRCH output (the
 * footprint stays above &0400 — the floor discipline; page-0/1 MOS
 * workspace untouched):
 *
 *   R1-START  — the program runs (E-linked code executing at E).
 *   R1-BYTES:<16 hex> — the first 8 bytes AT E (__reloc_dst, the link
 *               symbol = E): the stub's own head bytes, copied from L.
 *               The runner compares them against the built image's
 *               first 8 bytes — a match proves the copy landed at E.
 *   R1-DONE   — main completed.
 *
 * EXIT = the contract under test: main returns -> the relocated crt0's
 * __after_main (reloc-exit.S) -> bbc_reset() -> jmp ($FFFC) -> SOFT
 * RESET (run-and-reset artefact — the machine RE-BOOTS; the boot chain
 * re-runs, *RUN echo count >= 2). There is NO return to BASIC.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* The relocation destination base E — a link symbol (link.ld:
 * __reloc_dst = __bbc_load_base = E for -mrelocate builds). Declared as
 * an array exactly like the SDK's own copy-data.c does with
 * __data_start (absolute-symbol array precedent). */
extern uint8_t __reloc_dst[];

static void puts_(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

static void puthex8(uint8_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t)H[v >> 4]);
    oswrch((uint8_t)H[v & 15]);
}

int main(void)
{
    puts_("R1-START ");
    puts_("R1-BYTES:");
    for (int i = 0; i < 8; ++i)
        puthex8(__reloc_dst[i]);
    puts_(" R1-DONE");
    /* DRAIN DELAY (reset-direct.c precedent, measured 2026-12-21): the
     * reset transition discards pending VDU output — drain first so the
     * markers (incl. the R1-BYTES line the runner byte-compares) land. */
    for (volatile uint32_t i = 0; i < 20000u; ++i)
        ;
    return 0;   /* relocated exit: __after_main -> bbc_reset -> soft reset */
}
