/* BeebCC M2 — stack direction/alignment probe (freeze-prep P2; ABI §1
 * "Stack direction / alignment" [P residual] row; PLAN §6:165 "Budget
 * page-one return addresses, nested MOS calls and interrupt headroom
 * separately from the RAM-based C stack. Measure both with debug
 * instrumentation").
 *
 * ADR 0003 discipline: the measurements below are the evidence; reference
 * claims (the 6502 architecture, the HWSP adjudication) are cited, not
 * assumed — divergences are recorded on both sides by the runner.
 *
 * Probes (fixture-local asm TU: tests/m2/stkprobe-asm.S):
 *   S01 DIRECTION — sentinel push/read-back (stk_hw_sent: $41/$42/$43
 *       pushed, SP read via TSX, the three bytes re-read at &0100+SP+1/
 *       +2/+3 — PHA stores at &0100+SP THEN decrements, so SP points
 *       BELOW the pushed bytes (run-1 measured the off-by-one: reading
 *       +0/+1/+2 found junk + the top two sentinels) — through an
 *       INDEPENDENT staged-pointer path): descending-LIFO ($43/$42/$41)
 *       confirms the push direction.
 *   S02 ADDR     — the same read-back: sentinel agreement proves the
 *       PHA/PLA storage location = &0100+SP (page-1 fixed; the read path
 *       is absolute-indirect via a staged &01xx pointer — it could only
 *       find the sentinels if PHA wrote them there). Page-1-only is the
 *       6502 architecture + docs/hwsp-adjudication.md §3 (page-0 descent
 *       geometrically impossible).
 *   S03 BALANCE  — SP before vs after stk_hw_sent (both stk_sp leaf
 *       readings, same shape): equality proves the 6xPHA/6xPLA sequence
 *       is hardware-stack-balanced on target (the "never assume it empty,
 *       balanced use is legal" requirement, bbc.S header).
 *   S04 ENTRY    — SP at main entry (HENTRY; the first hw probe call —
 *       the probe's own jsr push is the only added frame). Sanity range:
 *       HENTRY >= $C0 (stack top in the upper half of page 1 => >= 64 B
 *       headroom to the &0100 floor). Cross-reference NOTE (runner-side):
 *       run-4's reentr fixture measured HWSP=&F1 — a DIFFERENT fixture/
 *       chain, so equality is not expected; the delta is recorded, both
 *       sides (ADR 0003). beebjit's reset SP default is UNVERIFIED — the
 *       token records the cumulative entry state, not the reset value.
 *   S05 HWFRAMES — TSX at recursion depths 0..4: per-frame hardware cost
 *       (the JSR/RTS budget methodology; LAUNCH2 6-B caller-frames
 *       precedent, docs/exit-brk-design.md:79). Strict descent expected.
 *   S06 SWSTACK  — SWSP (__rc0/__rc1 = &70/&71) at entry (SENTRY) + the
 *       recursion depths 0..4 (reentr.c precedent: ~3 B/frame) + the
 *       __stack symbol address (stack.S .noinit region): the SENTRY-vs-
 *       __stack delta documents the crt0 init convention; strict descent
 *       confirms the software-stack direction.
 *   ALIGN        — parity of __stack + SWSP-entry + the per-frame span:
 *       the data model is PACKED (alignment 1, ABI §5 [M]) — NO alignment
 *       assumption is expected in generated code; the probe measures the
 *       parity as-is (the fixtures operate correctly at whatever parity
 *       the linker produced).
 *
 * Stream (single line; ASCII-only oswrch — no osnewl, M0 finding):
 *   STK-BEGIN SENTRY=XXXX HENTRY=XX
 *   HSENT SP=XX R0=XX R1=XX R2=XX
 *   PROBE-S01-DIRECTION PASS/FAIL PROBE-S02-ADDR PASS/FAIL
 *   HPOST=XX PROBE-S03-BALANCE PASS/FAIL PROBE-S04-ENTRY PASS/FAIL
 *   HD00=XX HD01=XX HD02=XX HD03=XX HD04=XX PROBE-S05-HWFRAMES PASS/FAIL
 *   SD00=XXXX SD01=XXXX SD02=XXXX SD03=XXXX SD04=XXXX PROBE-S06-SWSTACK PASS/FAIL
 *   STKADDR=XXXX ALIGN STKPARITY=X SWPARITY=X FRMPARITY=X STK-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/stkprobe-asm.S (separate TU). */
uint8_t stk_sp(void);
uint32_t stk_hw_sent(void);

/* stack.S .noinit region top (the crt0 software-stack init source). */
extern uint8_t __stack[];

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

static void putbit(uint8_t b)
{
    oswrch((uint8_t)(b ? '1' : '0'));
}

/* Software stack pointer = __rc0/__rc1 (&70/&71), little endian
 * (reentr.c precedent — the portable-profile zeropage slots). */
static uint16_t swsp(void)
{
    return *(volatile uint16_t *)0x0070;
}

/* Recursion: hardware SP at depth n (the leaf stk_sp call is the only
 * frame added at each level; -O0 — no tail calls, jsr push + frame). */
static uint8_t hw_at(uint8_t n)
{
    if (n == 0)
        return stk_sp();
    return hw_at((uint8_t)(n - 1));
}

/* Recursion: software SP at depth n (reentr.c deep() precedent). */
static uint16_t sw_at(uint8_t n)
{
    if (n == 0)
        return swsp();
    return sw_at((uint8_t)(n - 1));
}

static uint8_t probe_ok;
static void probe_begin(void) { probe_ok = 1; }
static void probe_fail(void)  { probe_ok = 0; }
static void probe_end(const char *name)
{
    putstr("PROBE-");
    putstr(name);
    putstr(probe_ok ? " PASS " : " FAIL ");
}

int main(void)
{
    uint8_t k;
    uint8_t hpre, hpost, hentry;
    uint8_t r0, r1, r2;
    uint16_t sentry, saddr;
    uint32_t s;
    uint16_t sd[5];

    putstr("STK-BEGIN ");

    /* --- entry state: software SP (first statement) + hardware SP
     * (first hw probe call — the probe's own jsr push is the only
     * added frame). --- */
    sentry = swsp();
    hentry = stk_sp();
    putstr("SENTRY=");
    puthex4(sentry);
    putstr(" HENTRY=");
    puthex2(hentry);

    /* --- S01/S02: direction + addressing (one measurement, two claims) */
    s = stk_hw_sent();
    putstr(" HSENT SP=");
    puthex2((uint8_t)(s & 0xFF));
    putstr(" R0=");
    puthex2((uint8_t)((s >> 8) & 0xFF));
    putstr(" R1=");
    puthex2((uint8_t)((s >> 16) & 0xFF));
    putstr(" R2=");
    puthex2((uint8_t)((s >> 24) & 0xFF));
    r0 = (uint8_t)((s >> 8) & 0xFF);
    r1 = (uint8_t)((s >> 16) & 0xFF);
    r2 = (uint8_t)((s >> 24) & 0xFF);

    probe_begin();
    if (r0 != 0x43 || r1 != 0x42 || r2 != 0x41) probe_fail();
    probe_end("S01-DIRECTION");

    probe_begin();
    /* Same read-back, different claim: the staged &0100+SP read found
     * the PHA-stored sentinels => PHA storage location = &0100+SP. */
    if (r0 != 0x43 || r1 != 0x42 || r2 != 0x41) probe_fail();
    probe_end("S02-ADDR");

    /* --- S03: hardware-stack balance across the sentinel sequence --- */
    hpre = hentry;              /* entry reading (first call) */
    hpost = stk_sp();           /* post-sequence reading (same shape) */
    putstr(" HPOST=");
    puthex2(hpost);
    probe_begin();
    if (hpost != hpre) probe_fail();
    probe_end("S03-BALANCE");

    /* --- S04: entry SP sanity range (>= $C0: stack top in the upper
     * half of page 1 => >= 64 B headroom to the &0100 floor). Equality
     * with run-4's reentr HWSP=&F1 is NOT expected (different fixture/
     * chain); the runner records the delta as a cross-reference note. --- */
    probe_begin();
    if (hentry < 0xC0) probe_fail();
    probe_end("S04-ENTRY");

    /* --- S05: hardware SP at recursion depths (per-frame cost) --- */
    for (k = 0; k <= 4; ++k) {
        putstr(" HD");
        puthex2(k);
        putstr("=");
        puthex2(hw_at(k));
    }
    probe_begin();
    for (k = 0; k < 4; ++k)
        if (hw_at((uint8_t)k) <= hw_at((uint8_t)(k + 1))) probe_fail();
    probe_end("S05-HWFRAMES");

    /* --- S06: software SP at entry + recursion depths --- */
    for (k = 0; k <= 4; ++k) {
        sd[k] = sw_at(k);
        putstr(" SD");
        puthex2(k);
        putstr("=");
        puthex4(sd[k]);
    }
    probe_begin();
    for (k = 0; k < 4; ++k)
        if (sd[k] <= sd[k + 1]) probe_fail();
    probe_end("S06-SWSTACK");

    /* --- ALIGN: parity record (measured as-is; packed data model =>
     * no alignment assumption in generated code). --- */
    saddr = (uint16_t)__stack;
    putstr(" STKADDR=");
    puthex4(saddr);
    putstr(" ALIGN STKPARITY=");
    putbit((uint8_t)(saddr & 1));
    putstr(" SWPARITY=");
    putbit((uint8_t)(sentry & 1));
    putstr(" FRMPARITY=");
    putbit((uint8_t)((sd[0] - sd[4]) & 1));

    putstr(" STK-DONE");
    return 0;
}