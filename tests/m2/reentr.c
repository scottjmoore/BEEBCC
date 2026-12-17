/* BeebCC M2 — reentrancy stack-budget probe (P5-c, scoped subset).
 *
 * Design decision 4 scope — (c) both stacks:
 *   - Hardware stack (&0100-&01FF, stack.hw claim): HWSP measured at the
 *     brk_sp probe call inside main (TSX; the probe's jsr push is the
 *     only frame added). LAUNCH2 precedent: 6-byte caller frames at the
 *     transfer point (entry JSR + crt0 jsr main + jsr tramp) — the
 *     headroom methodology. The runner computes headroom = the SP
 *     INDEX (bytes from the stack top &0100+SP down to the &0100
 *     floor); the SP is an 8-bit index, NOT an absolute address — the
 *     old HWSP-&0100 formula was the runner-formula artifact
 *     adjudicated in docs/hwsp-adjudication.md §5.3 (stack top =
 *     &0100+&F1 = &01F1, IN RANGE; manifest claim stands).
 *   - Software stack (.noinit 2 KiB, stack.S; manifest stack.ram): SWSP
 *     read from __rc0/__rc1 (&70/&71 — the portable-profile zeropage
 *     slots; the linker keeps the C software stack pointer there) at
 *     entry and at recursion depths 0..8. Per-frame bytes = (D0-D8)/8.
 *     The runner extracts the stack region from the link map and
 *     computes headroom = SWSP(entry) - stack base.
 *
 * NOT probed here (honest record):
 *   (a) BRK/IRQ landing inside a wrapper call — UNAVAILABLE in this
 *       harness: beebjit 0.9.8 has no IRQ/BRK injection control
 *       (--help verified: only -debug, no injection flag); the 100 Hz
 *       sysVIA timer fires asynchronously and cannot be aimed inside a
 *       wrapper call deterministically. Recorded as UNAVAILABLE, not a
 *       pass (§9). Context banked: MOS is NOT reentrant during its own
 *       calls (error paths never return cleanly — measured); the V3
 *       divergence candidate (scan rides sysVIA IRQ, I=1 blocks it,
 *       EMU#3b) remains a documented open item.
 *   (b) compiler statics — single-instance, non-reentrant by the C
 *       language model (documented fact, no probe needed).
 *   (d) imaginary registers — wrappers preserve NOTHING across an
 *       interrupt; measured precedent: MOS clobbers X/Y across &00
 *       (OSWORD2 preservation table). Interrupt-sensitive code =
 *       assembly wrappers first (PLAN §7:191).
 *   (e) bank restoration — none claimed (tube disabled; display bank
 *       via CRTC reg12); documented: "none claimed; if claimed, restore".
 *
 * Stream:
 *   REN-BEGIN HWSP=XX SWSP=XXXX D00=XXXX D01=XXXX ... D08=XXXX REN-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* New probe (tests/m2/exitbrk-probes.S). */
uint8_t brk_sp(void);

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void puthex2(uint8_t v)
{
    uint8_t nib;
    nib = (uint8_t)((v >> 4) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)(v & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
}

static void puthex4(uint16_t v)
{
    uint8_t i;
    for (i = 0; i < 4; ++i) {
        uint8_t nib = (uint8_t)((v >> (12 - 4 * i)) & 0x0F);
        oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    }
}

/* Software stack pointer = __rc0/__rc1 (&70/&71), little endian. */
static uint16_t swsp(void)
{
    return *(volatile uint16_t *)0x0070;
}

/* Recursion: depth n frames of deep() below the caller (O0 — no tail
 * call; each level = jsr push + frame). The leaf reads the live SWSP. */
static uint16_t deep(uint8_t n)
{
    if (n == 0)
        return swsp();
    return deep((uint8_t)(n - 1));
}

int main(void)
{
    uint8_t k;

    putstr("REN-BEGIN HWSP=");
    puthex2(brk_sp());
    putstr(" SWSP=");
    puthex4(swsp());
    for (k = 0; k <= 8; ++k) {
        putstr(" D");
        puthex2(k);
        putstr("=");
        puthex4(deep(k));
    }
    putstr(" REN-DONE");
    return 0;
}