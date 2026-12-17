/* BeebCC M5-2 absolute-mode probe (director note 2 — B-Em differential).
 * Absolute write (rid=04, side=&0000, len=16) then absolute read.
 * beebjit -master measured (v5/v6/v8/v12): write aw=42, read FATAL
 * "Illegal address". B-Em runs the SAME ROM bytes (mos320.rom slot 9 ==
 * beebjit dfs.rom, dea28edb — verified), so a difference would isolate
 * emulator window/paging hardware, not ROM version.
 * B-Em breakpoint marker: sd_abs_done (reached only if the read survives).
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u

volatile uint8_t sd_abs_spin;
void sd_abs_done(void)
{
    sd_abs_spin = 1;
    while (sd_abs_spin) { }
}

static void putstr(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

static void puthex2(uint8_t v)
{
    static const char hx[] = "0123456789ABCDEF";
    char buf[3];
    buf[0] = hx[v >> 4];
    buf[1] = hx[v & 0xF];
    buf[2] = '\0';
    putstr(buf);
}

struct sd42 { uint8_t b[10]; };

int main(void)
{
    struct sd42 w, r;
    uint8_t aw;
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *q = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i;
    int ok = 1;

    putstr("SD-ABS\r\n");
    for (i = 0; i < 16; ++i)
        p[i] = (uint8_t)(i ^ 0x5Au);

    /* absolute write: ctrl=0x80 (write, absolute), rid=04, side=&0000 */
    w.b[0] = 0x80;
    w.b[1] = 0x00; w.b[2] = 0x40;          /* start &4000 */
    w.b[3] = 0x10; w.b[4] = 0x00;          /* len 16 */
    w.b[5] = 0x04;                          /* rom id 4 */
    w.b[6] = 0x00; w.b[7] = 0x00;          /* side &0000 */
    w.b[8] = 0; w.b[9] = 0;
    aw = osword(0x42, &w);
    putstr("ABS W aw=");
    puthex2(aw);
    putstr("\r\n");

    /* absolute read: ctrl=0x00 (read, absolute) */
    r.b[0] = 0x00;
    r.b[1] = 0x00; r.b[2] = 0x41;          /* dst &4100 */
    r.b[3] = 0x10; r.b[4] = 0x00;
    r.b[5] = 0x04;
    r.b[6] = 0x00; r.b[7] = 0x00;
    r.b[8] = 0; r.b[9] = 0;
    aw = osword(0x42, &r);
    putstr("ABS R aw=");
    puthex2(aw);
    putstr("\r\n");
    for (i = 0; i < 16; ++i)
        if (p[i] != q[i]) {
            ok = 0;
            break;
        }
    putstr(ok ? "ABS MATCH\r\n" : "ABS DIFF\r\n");
    putstr("SD-ABS END\r\n");
    sd_abs_done();
    return 0;
}