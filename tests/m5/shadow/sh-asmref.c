/* BeebCC M5-3 — assembly-reference fixture (PLAN §8 M5 note 6: a small
 * independent assembly reference per mapping operation). The switching
 * operation here goes through tests/m5/shadow/sh-asmref.S (hand-written
 * NMOS, MRM Part 1 E.4-8 skeleton) — NOT through the lib C helpers and
 * NOT through OSBYTE &6C — so the two mapping routes (MOS call vs
 * direct ACCCON assembly) are proven to agree on observable behaviour.
 *
 * PLACEMENT CONTRACT (note 2): whole image + stack reservation below
 * &3000 (no lib/ formatting dependency — same reason as sh-main.c; the
 * runner asserts every symbol via llvm-nm).
 *
 * Telemetry (short lines, MODE 7 screen-safe):
 *   M5-3 AS AC=NN   ACCCON baseline (recorded; agreement diff)
 *   M5-3 ASM OK | M5-3 ASM FAIL c=N   (verdict, post-restoration)
 *
 * Marker symbol asm_done: B-Em debugger break address. */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/shadow.h>

/* sh-asmref.S entry points (independent assembly reference). */
void sh_asm_switch_in(void);
void sh_asm_switch_out(void);

static volatile uint8_t *const as_base = (volatile uint8_t *)BBC_SH_BASE;

static uint8_t fail_idx;

static void putstr(const char *s)
{
    for (; *s != '\0'; ++s)
        oswrch((uint8_t)*s);
}

static void putline(const char *s)
{
    putstr(s);
    osnewl();
}

static void puthex8(uint8_t v)
{
    static const char hx[] = "0123456789abcdef";
    oswrch((uint8_t)hx[(v >> 4) & 0xFu]);
    oswrch((uint8_t)hx[v & 0xFu]);
}

static uint8_t pat_ok(uint8_t seed, uint8_t n)
{
    uint8_t i;
    for (i = 0; i < n; ++i)
        if (as_base[i] != (uint8_t)(seed ^ i))
            return 0;
    return 1;
}

#define CHECK(cond, idx) \
    do { if (!(cond) && fail_idx == 0) fail_idx = (uint8_t)(idx); } while (0)

void asm_done(void);

int main(void)
{
    uint8_t ac0, ef0, ok;
    uint8_t i;

    fail_idx = 0;
    ac0 = bbc_sh_acccon();
    ef0 = bbc_sh_mode_on();
    putstr("M5-3 AS AC=");
    puthex8(ac0);
    putline("");
    CHECK(ef0 == 0, 1);              /* MOS 3.20 default: shadow OFF */

    /* main pattern */
    for (i = 0; i < 32; ++i)
        as_base[i] = (uint8_t)(0x5Au ^ i);
    CHECK(pat_ok(0x5Au, 32), 2);

    /* assembly switch-in: shadow paged in (ACCCON X set) */
    sh_asm_switch_in();
    CHECK((bbc_sh_acccon() & BBC_SH_BIT_X) != 0, 3);
    for (i = 0; i < 32; ++i)
        as_base[i] = (uint8_t)(0x3Cu ^ i);
    ok = (uint8_t)(pat_ok(0x3Cu, 32) != 0);
    CHECK(ok != 0, 4);

    /* assembly switch-out: saved map restored (E.4-8 second half) */
    sh_asm_switch_out();
    ok = (uint8_t)(ok && pat_ok(0x5Au, 32) != 0
                   && bbc_sh_acccon() == ac0);
    CHECK(ok != 0, 5);

    /* post-restoration MOS health (§8:199) */
    CHECK(bbc_sh_mode_on() == ef0, 6);

    if (fail_idx == 0)
        putline("M5-3 ASM OK");
    else {
        putstr("M5-3 ASM FAIL c=");
        puthex8(fail_idx);
        putline("");
    }
    asm_done();
    return 0;
}

/* asm_done: B-Em break marker — lives in sh-asmref.S (see sh-main.c). */
