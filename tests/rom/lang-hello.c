/* BeebCC §13.3 WP3 test — minimal LANGUAGE ROM from C (bbc-rom convention;
 * decision 0014 §WP3.3). Built end-to-end: driver -mrom-lang -> mkrom ->
 * beebjit (*ROMS enumeration + OSBYTE &8E entry evidence).
 *
 * bbc-rom hook contract (docs/wp3-language-rom-recipe.md):
 *   - bbc_rom_lang — the language entry. The MOS JMPs here with A=1
 *     (NAUG §17.3.1); it NEVER returns (it reinitialises the stack and
 *     takes over as the current language). crt0 does NOT run for it: no
 *     .data copy, no .bss zero, no software-stack init — the entry must
 *     be self-contained (this fixture: immediates + .rodata only).
 *   - The driver resolves the symbol from the link (llvm-nm) and feeds
 *     it to mkrom --lang-entry; type bit 6 derives (0xC2 with the
 *     default payload service entry).
 *
 * WP2 probe rules applied (contract §10 errata + wp2-verdicts-v2 §9):
 *   - initialise BRKV (&0202) BEFORE any BRK (default BRKV &B278 lands
 *     in ROM padding and never returns);
 *   - BRK-terminate, never self-loop the entry (a self-loop loses
 *     pre-BRK OSWRCH output before the cycle-limit stop);
 *   - the quiet handler is the WP2 brkQ pattern: TXS + self-loop, emits
 *     nothing; the run ends at the beebjit cycle limit.
 *
 * Emit discipline: ASCII-only through oswrch (OSNEWL CR/LF artifacts on
 * the beebjit RS423 tap — mos.h capture note); the marker is compared
 * byte-exact. NMOS discipline: legal NMOS mnemonics only (jsr/rts/lda/
 * sta/cmp/bne/iny + the inline brk/txs/jmp) — inside the tests/m1
 * NMOS_WHL allowlist; no undocumented opcodes.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Quiet BRK termination handler — WP2 brkQ: TXS (NAUG §8.13 stack reset)
 * + self-loop; emits nothing. static (internal); the B-Em cross-leg
 * breaks here (address via the link map). */
static void rom_brk_quiet(void)
{
    __asm volatile (
        "txs\n"
        "1:\tjmp 1b\n"
    );
}

/* THE language entry (bbc_rom_lang — required hook; driver-resolved). */
void bbc_rom_lang(void)
{
    static const char msg[] = "BCC LANG OK";
    const char *p;

    for (p = msg; *p; p++) {
        oswrch((uint8_t)*p);
    }
    /* WP2 rule: BRKV initialised before the BRK. */
    *(volatile uint16_t *)0x0202 = (uint16_t)rom_brk_quiet;
    __asm volatile ("brk");
    /* Unreachable: BRK -> handler -> quiet loop until the cycle limit. */
    for (;;) {
    }
}

/* crt0 references main (.call_main) — it is linked but NEVER runs on the
 * language path (the entry JMP bypasses _start/crt0 entirely). */
int main(void)
{
    return 0;
}
