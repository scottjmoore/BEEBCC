/* BeebCC M5-2 recon fixture v2 — OSWORD &42 CONFIRMATION against the
 * documented interface (MRM Part 1 G.7-7/G.7-8, owner-supplied source).
 * Runtime testing CONFIRMS the documented offsets + resolves the one
 * transcription ambiguity (start-address field +1..+4: LSB at +1, MSB
 * at +4, intermediate bytes +2/+3 — interpretation matrix T1-T5).
 *
 * Phase order = safe -> risky (BRK isolation): markers before each
 * sub-phase; a death truncates the stream at the last marker (evidence).
 *   P0  OSBYTE &44/&45 pre-state
 *   P1  *SRDATA 4, *SRDATA 5 (once per bank — v1 died re-allocating),
 *       &45 verify + *ROMS listing
 *   T1-T5  absolute round-trip matrix (bank 4; write main->side, read
 *          side->main, compare; post-block dump = "unchanged" check)
 *   Q1-Q3  pseudo round-trips + 16K-chunk crossing probe
 *   R1-R4  boundary/error probes (len=0, unallocated bank, bad romid,
 *          overflow) — LAST (BRK risk)
 */
#include <stdint.h>
#include <bbc/mos.h>

#define SRC 0x4000u
#define DST 0x4100u
#define PATLEN 256u

static void putstr(const char *s)
{
    while (*s)
        oswrch((uint8_t)*s++);
}

static void puthex(uint16_t v)
{
    static const char hx[] = "0123456789ABCDEF";
    char buf[5];
    int i;
    for (i = 0; i < 4; ++i)
        buf[i] = hx[(v >> (12 - 4 * i)) & 0xF];
    buf[4] = '\0';
    putstr(buf);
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

static void mark(const char *tag)
{
    putstr(tag);
    putstr("\r\n");
}

/* &42 parameter block (10 B per MRM G.7-7) */
struct sd42 {
    uint8_t ctrl;    /* +0: bit7 dir (0=read-from-side,1=write-to-side),
                     * bit6 mode (0=abs,1=pseudo), bits0-5 = 0 */
    uint8_t sa0;     /* +1 start LSB */
    uint8_t sa1;     /* +2 */
    uint8_t sa2;     /* +3 */
    uint8_t sa3;     /* +4 start MSB */
    uint8_t len0;    /* +5 length LSB */
    uint8_t len1;    /* +6 length MSB */
    uint8_t romid;   /* +7 (absolute only) */
    uint8_t sd0;     /* +8 sideways LSB */
    uint8_t sd1;     /* +9 sideways MSB */
};

static void blk_set(struct sd42 *b, uint8_t ctrl, uint16_t start,
                    uint16_t len, uint8_t romid, uint16_t side,
                    int startenc)
{
    b->ctrl = ctrl;
    /* startenc: 0 = LE32 (lo,hi,0,0); 1 = lo,0,0,hi; 2 = lo,lo,lo,hi */
    b->sa0 = (uint8_t)(start & 0xFF);
    b->sa1 = (startenc == 0) ? (uint8_t)(start >> 8) : 0u;
    b->sa2 = 0u;
    b->sa3 = (startenc == 1 || startenc == 2) ? (uint8_t)(start >> 8)
                                              : 0u;
    if (startenc == 2)
        b->sa1 = b->sa0;
    b->len0 = (uint8_t)(len & 0xFF);
    b->len1 = (uint8_t)(len >> 8);
    b->romid = romid;
    b->sd0 = (uint8_t)(side & 0xFF);
    b->sd1 = (uint8_t)(side >> 8);
}

static void blk_dump(const struct sd42 *b)
{
    const uint8_t *p = (const uint8_t *)b;
    int i;
    putstr(" blk=");
    for (i = 0; i < 10; ++i)
        puthex2(p[i]);
}

static void fill_pat(uint16_t addr, uint16_t n)
{
    volatile uint8_t *p = (volatile uint8_t *)(uintptr_t)addr;
    uint16_t i;
    for (i = 0; i < n; ++i)
        p[i] = (uint8_t)(i ^ 0x5A);
}

/* Round trip: write SRC..SRC+n to sideways, read back to DST, compare.
 * Returns via stream: "TAG a-w=AA a-r=BB cks=CCCC rds=DDDD mism=MM". */
static void roundtrip(const char *tag, uint8_t ctrl_w, uint8_t ctrl_r,
                      uint16_t start, uint16_t len, uint8_t romid,
                      uint16_t side, int startenc)
{
    struct sd42 b;
    uint8_t aw, ar;
    volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRC;
    volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DST;
    uint16_t i, cks = 0, rds = 0, mism = 0;

    fill_pat(SRC, len);
    blk_set(&b, ctrl_w, start, len, romid, side, startenc);
    aw = osword(0x42, &b);
    blk_set(&b, ctrl_r, DST, len, romid, side, startenc);
    ar = osword(0x42, &b);
    for (i = 0; i < len; ++i) {
        cks = (uint16_t)(cks + src[i]);
        rds = (uint16_t)(rds + dst[i]);
        if (src[i] != dst[i])
            ++mism;
    }
    putstr(tag);
    putstr(" aw=");
    puthex2(aw);
    putstr(" ar=");
    puthex2(ar);
    putstr(" cks=");
    puthex(cks);
    putstr(" rds=");
    puthex(rds);
    putstr(" mism=");
    puthex(mism);
    putstr("\r\n");
}

int main(void)
{
    uint8_t b44, b45;
    struct sd42 b;

    mark("SDR V2");

    /* P0 pre-state */
    b44 = (uint8_t)osbyte16(0x44, 0, 0);
    b45 = (uint8_t)osbyte16(0x45, 0, 0);
    mark("P0");
    putstr(" PRES=");
    puthex2(b44);
    putstr(" ALLOC=");
    puthex2(b45);
    putstr("\r\n");

    /* P1 allocation: *SRDATA once per bank (v1: re-allocate killed run) */
    mark("P1 SRDATA4");
    oscli("*SRDATA 4\r");
    b45 = (uint8_t)osbyte16(0x45, 0, 0);
    putstr(" ALLOC=");
    puthex2(b45);
    putstr("\r\n");
    mark("P1 SRDATA5");
    oscli("*SRDATA 5\r");
    b45 = (uint8_t)osbyte16(0x45, 0, 0);
    putstr(" ALLOC=");
    puthex2(b45);
    putstr("\r\n");
    mark("P1 ROMS");
    oscli("*ROMS\r");

    /* T1-T5: absolute matrix (bank 4). ctrl: 0x80=write-to-side,
     * 0x00=read-from-side; bit6 clear=absolute. */
    mark("T1 le32");
    roundtrip("T1", 0x80, 0x00, SRC, PATLEN, 4, 0x0000, 0);
    mark("T2 lo-hi-at-4");
    roundtrip("T2", 0x80, 0x00, SRC, PATLEN, 4, 0x0000, 1);
    mark("T3 side-8000");
    roundtrip("T3", 0x80, 0x00, SRC, PATLEN, 4, 0x8000, 0);
    mark("T4 romid-10");
    roundtrip("T4", 0x80, 0x00, SRC, PATLEN, 0x10, 0x0000, 0);
    mark("T5 ditto");
    roundtrip("T5", 0x80, 0x00, SRC, PATLEN, 4, 0x0000, 2);

    /* Post-block-unchanged check (MRM: "parameter block remains
     * unchanged") — one write call, dump after. */
    mark("U1 unchanged");
    blk_set(&b, 0x80, SRC, 16, 4, 0x0000, 0);
    (void)osword(0x42, &b);
    blk_dump(&b);
    putstr("\r\n");

    /* Q1-Q3: pseudo mode (banks 4+5 allocated). ctrl bit6=1. */
    mark("Q1 pseudo-0");
    roundtrip("Q1", 0xC0, 0x40, SRC, PATLEN, 0, 0x0000, 0);
    mark("Q2 pseudo-3ff0");
    roundtrip("Q2", 0xC0, 0x40, SRC, PATLEN, 0, 0x3FF0, 0);
    mark("Q3 pseudo-cross");
    /* 64 B at pseudo &3FE0: crosses the bank4/bank5 chunk boundary. */
    fill_pat(SRC, 64);
    blk_set(&b, 0xC0, SRC, 64, 0, 0x3FE0, 0);
    putstr("Q3 aw=");
    puthex2(osword(0x42, &b));
    putstr("\r\n");
    /* Read the two halves back and report each checksum. */
    blk_set(&b, 0x40, DST, 16, 0, 0x3FE0, 0);
    (void)osword(0x42, &b);
    blk_set(&b, 0x40, (uint16_t)(DST + 16), 48, 0, 0x3FF0, 0);
    (void)osword(0x42, &b);
    {
        volatile uint8_t *src = (volatile uint8_t *)(uintptr_t)SRC;
        volatile uint8_t *dst = (volatile uint8_t *)(uintptr_t)DST;
        uint16_t i, m16 = 0, m48 = 0;
        for (i = 0; i < 16; ++i)
            if (src[i] != dst[i])
                ++m16;
        for (i = 16; i < 64; ++i)
            if (src[i] != dst[i + 16])
                ++m48;
        putstr("Q3 mism16=");
        puthex(m16);
        putstr(" mism48=");
        puthex(m48);
        putstr("\r\n");
    }

    /* R1-R4: boundary/error probes — LAST (BRK risk). */
    mark("R1 len0");
    blk_set(&b, 0x80, SRC, 0, 4, 0x0000, 0);
    putstr("R1 aw=");
    puthex2(osword(0x42, &b));
    putstr("\r\n");
    mark("R3 unalloc-bank6");
    blk_set(&b, 0x80, SRC, 16, 6, 0x0000, 0);
    putstr("R3 aw=");
    puthex2(osword(0x42, &b));
    putstr("\r\n");
    mark("R2 bad-romid9");
    blk_set(&b, 0x80, SRC, 16, 9, 0x0000, 0);
    putstr("R2 aw=");
    puthex2(osword(0x42, &b));
    putstr("\r\n");
    mark("R4 overflow-len");
    blk_set(&b, 0x80, SRC, 0x00, 4, 0x0000, 0); /* len=0x4000 */
    b.len0 = 0x00;
    b.len1 = 0x40;
    putstr("R4 aw=");
    puthex2(osword(0x42, &b));
    putstr("\r\n");

    mark("SDR END");
    return 0;
}
