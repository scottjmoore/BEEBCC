/* BeebCC M4 example — minimal MODE 2 VDU sprite demo (D4).
 *
 * Embedded 16x16 sprite pattern (byte array, NO external assets)
 * rendered through the MOS VDU pipeline only: oswrch-issued VDU
 * control codes (NAUG §13.1.3/§13.1.4) — NO direct screen-memory
 * poking, no banking. This is §2:32's "Add MODE 2 to expose tight
 * memory budgets" probe: the linked image + .bss + 2 KiB software
 * stack must FIT the MODE 2 capacity 5,888 B (ceiling &3000, §6
 * table). Shrink the sprite, never the check.
 *
 * VDU sequence (NAUG table citations):
 *   22,2      select screen MODE 2            (§13.1.3 dec 22)
 *   12        clear text area                 (§13.1.3 dec 12)
 *   16        clear graphics area             (§13.1.3 dec 16)
 *   18,1,0    define graphics colour fg/bg    (§13.1.3 dec 18, 2 bytes;
 *             MODE 2 logical colour = full 4-bit field, NAUG palette
 *             section — 1 = text foreground, 0 = background defaults)
 *   25,64,x,y PLOT 64 = single point plotting (§13.1.4 plot numbers
 *             64-71; X/Y are two-byte values, MOS LSB-first order —
 *             the NAUG BASIC-style transcription is ambiguous, the
 *             LSB-first choice follows the MOS block convention used
 *             everywhere else in this SDK; recorded as an assumption)
 *
 * Coordinates: x = 16 + 8*col, y = 16 + 4*row (max 136 x, 76 y —
 * valid under BOTH candidate PLOT spaces: the modes 0-4 internal
 * 1280x1024 system and the NAUG MODE 2 literal 160x256 graphics
 * grid; both keep the sprite on screen). Sprite occupies text rows
 * 0-3 (< 80 chars) never overlap the plotted region on the &3000
 * screen.
 *
 * Output: ASCII-only single line via oswrch AFTER all VDU traffic
 * (M1-proven; no osnewl — CR/LF are VDU cursor commands on the
 * RS423 tap, M0 capture finding). Streamcheck-capturable:
 * <<<BC-START>>>/<<<BC-END>>> markers (tools/streamcheck.py).
 * PX= is the runtime popcount of the pattern (deterministic: 144).
 *
 * Disk contract: .bin raw image (PLAN §3:60 form) packaged onto a
 * fresh disc by the runner (mkssd, !Boot route (a): *BASIC / MODE 7
 * / *RUN SPRITE — the program switches to MODE 2 itself via VDU
 * 22,2). Load/exec base &1900.
 */
#include <stdint.h>
#include <bbc/mos.h>

/* B-Em break marker for the dual-emulator leg (non-static so it
 * survives as an ELF symbol; M2 launcher/filedemo convention). */
void sprite_end(void) {}

/* 16x16 diamond, MSB of each 16-bit row = leftmost column.
 * Popcount = 144 (2+4+6+8+10+12+14+16, doubled). */
static const uint16_t spr[16] = {
    0x0180, 0x03C0, 0x07E0, 0x0FF0,
    0x1FF8, 0x3FFC, 0x7FFE, 0xFFFF,
    0xFFFF, 0x7FFE, 0x3FFC, 0x1FF8,
    0x0FF0, 0x07E0, 0x03C0, 0x0180,
};

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void putdec3(uint8_t v)
{
    oswrch((uint8_t)('0' + v / 100));
    v = (uint8_t)(v % 100);
    oswrch((uint8_t)('0' + v / 10));
    oswrch((uint8_t)('0' + v % 10));
}

/* PLOT 64 (single point, absolute): VDU 25, k=64, x lo/hi, y lo/hi. */
static void vdu_plot64(uint16_t x, uint16_t y)
{
    oswrch(25);
    oswrch(64);
    oswrch((uint8_t)(x & 0xFF));
    oswrch((uint8_t)(x >> 8));
    oswrch((uint8_t)(y & 0xFF));
    oswrch((uint8_t)(y >> 8));
}

int main(void)
{
    uint8_t r;
    uint8_t c;
    uint8_t px;

    /* MODE 2 + clears + graphics colour (VDU, not screen memory). */
    oswrch(22);
    oswrch(2);
    oswrch(12);
    oswrch(16);
    oswrch(18);
    oswrch(1);
    oswrch(0);

    px = 0;
    for (r = 0; r < 16; ++r) {
        for (c = 0; c < 16; ++c) {
            if ((spr[r] >> (15 - c)) & 1) {
                vdu_plot64((uint16_t)(16 + 8 * c), (uint16_t)(16 + 4 * r));
                ++px;
            }
        }
    }

    putstr("<<<BC-START>>> SPRITE MODE 2 VDU 16x16 PX=");
    putdec3(px);
    putstr(" DONE <<<BC-END>>>");
    sprite_end();                             /* B-Em break point */
    return 0;
}