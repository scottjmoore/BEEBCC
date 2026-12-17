/* BeebCC M5-3 — shadow screen separation + restoration fixture
 * (PLAN §8 M5 note 2 + §8:199; m5-plan D5). Built on lib/src/bbc-shadow.c
 * (documented ACCCON / *SHADOW API).
 *
 * PLACEMENT CONTRACT (note 2 switching constraint — binding): the
 * switching routine, its callees, the active software stack (locals),
 * data and the hardware stack &0100-&01FF must be accessible THROUGHOUT
 * the transition. This fixture therefore carries NO lib/ formatting
 * dependency (no utoa/__udivsi3/__umodsi3/__memset — those landed ABOVE
 * &3000 in the first build and were removed: the whole image, stack
 * reservation included, must sit below &3000; the runner asserts every
 * symbol via llvm-nm). Output helpers are hand-written shift/mask only.
 *
 * PROVES (guest-observable, serial capture, ASCII-only via oswrch):
 *   1. distinct main/shadow patterns over &3000-&7FFF (note 2);
 *   2. CPU access (OSBYTE &6C page-in/out AND direct ACCCON X-bit RMW)
 *      is independent of the CRTC display selection (D bit / &71):
 *      with D set, CPU reads/writes still hit the mapped area;
 *   3. MOS VDU-driver access (&70 write target + OSWRSC screen write)
 *      routes to shadow while the CPU main view is untouched — and the
 *      display (D) stays clear throughout (§8:199 separation);
 *   4. full restoration (ACCCON == baseline, &70/&71 default) and MOS
 *      calls STILL WORK after restoration (§8:199): &EF re-read + the
 *      verdict itself is emitted via MOS services post-restoration.
 *
 * Telemetry (one short line each, <= 20 chars — MODE 7 screen is 20
 * cols; M5-1 E2 screen-dump route on B-Em needs short lines):
 *   M5-3 EF=N   &EF shadow-mode readback (expect 0 = OFF, MOS 3.20 default)
 *   M5-3 AC=NN  ACCCON baseline (hex, recorded — emulator reset values
 *               may differ; the agreement diff compares, mismatch recorded)
 *   M5-3 PG=N   page-in write pattern ok + page-out main intact (1/0)
 *   M5-3 DP=N   display-independence (D set: CPU still main; readback)
 *   M5-3 XR=N   direct ACCCON X set -> shadow visible, clear -> main
 *   M5-3 VD=N   OSWRSC via &70=2 lands in shadow, main view untouched
 *   M5-3 RS=N   restoration exact (ACCCON == baseline, &EF unchanged)
 *   M5-3 SHADOW OK | M5-3 SHADOW FAIL c=N   (verdict, post-restoration)
 *
 * Marker symbol sh_done: B-Em debugger break address (M5-1 qual_done
 * pattern) — called AFTER all output, so the screen dump at the break
 * shows the full telemetry + the restored &3000 state (m 3000 dump).
 */
#include <stdint.h>
#include <bbc/mos.h>
#include <bbc/shadow.h>

/* OSWRSC (&FFB3) screen-write wrapper — platform mos.h (read-only tree)
 * does not expose it; tests/m5/shadow/sh-vdu.S provides the probe
 * (established pattern: tests/m2/osword-probes.S). */
uint8_t sh_wrsC(uint8_t c);

static volatile uint8_t *const sh_base = (volatile uint8_t *)BBC_SH_BASE;
static volatile uint8_t *const sh_vdu = (volatile uint8_t *)0x7C00u; /* MODE 7 */

static uint8_t fail_idx;   /* placement asserted < &3000 by the runner */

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

/* hand-written hex output (no division — placement contract above) */
static void puthex8(uint8_t v)
{
    static const char hx[] = "0123456789abcdef";
    oswrch((uint8_t)hx[(v >> 4) & 0xFu]);
    oswrch((uint8_t)hx[v & 0xFu]);
}

/* pattern check: sh_base[i] == seed ^ i for i < n */
static uint8_t pat_ok(uint8_t seed, uint8_t n)
{
    uint8_t i;
    for (i = 0; i < n; ++i)
        if (sh_base[i] != (uint8_t)(seed ^ i))
            return 0;
    return 1;
}

#define CHECK(cond, idx) \
    do { if (!(cond) && fail_idx == 0) fail_idx = (uint8_t)(idx); } while (0)

void sh_done(void);                 /* B-Em break marker (defined below) */

int main(void)
{
    uint8_t ac0, ef0;
    uint8_t i;
    uint16_t j;
    uint8_t snap[256];              /* stack local — placement asserted */
    uint8_t chg, mchg, pg, dp, xr, vd, rs;

    fail_idx = 0;

    /* --- baseline state (recorded, not asserted: emulator reset values) */
    ac0 = bbc_sh_acccon();
    ef0 = bbc_sh_mode_on();
    putstr("M5-3 EF="); puthex8(ef0); putline("");
    putstr("M5-3 AC="); puthex8(ac0); putline("");
    CHECK(ef0 == 0, 1);             /* MOS 3.20 default: shadow OFF */

    /* --- 1. distinct main pattern over &3000-&7FFF (note 2) */
    for (i = 0; i < 32; ++i)
        sh_base[i] = (uint8_t)(0xA5u ^ i);
    CHECK(pat_ok(0xA5u, 32), 2);

    /* --- 2. page shadow in (OSBYTE &6C), write distinct pattern,
     *        page main back: the main pattern must be intact */
    bbc_sh_page(1);
    for (i = 0; i < 32; ++i)
        sh_base[i] = (uint8_t)(0xC3u ^ i);
    pg = (uint8_t)(pat_ok(0xC3u, 32) != 0);
    bbc_sh_page(0);
    pg = (uint8_t)(pg && pat_ok(0xA5u, 32));
    CHECK(pg != 0, 3);
    putstr("M5-3 PG="); puthex8(pg); putline("");

    /* --- 3. display independence: set D (ACCCON bit 0, NMOS RMW),
     *        CPU access still hits the mapped (main) area; readback */
    bbc_sh_acccon_set(BBC_SH_BIT_D);
    dp = (uint8_t)(pat_ok(0xA5u, 32) != 0
                   && (bbc_sh_acccon() & BBC_SH_BIT_D) != 0);
    bbc_sh_acccon_clear(BBC_SH_BIT_D);
    dp = (uint8_t)(dp && (bbc_sh_acccon() & BBC_SH_BIT_D) == 0);
    CHECK(dp != 0, 4);
    putstr("M5-3 DP="); puthex8(dp); putline("");

    /* --- 4. direct ACCCON X-bit path (independent of OSBYTE &6C):
     *        set X -> shadow visible; clear X -> main visible */
    bbc_sh_acccon_set(BBC_SH_BIT_X);
    xr = (uint8_t)(pat_ok(0xC3u, 32) != 0);
    bbc_sh_acccon_clear(BBC_SH_BIT_X);
    xr = (uint8_t)(xr && pat_ok(0xA5u, 32));
    CHECK(xr != 0, 5);
    putstr("M5-3 XR="); puthex8(xr); putline("");

    /* --- 5. MOS VDU-driver access separation (§8:199):
     *        &70=2 (VDU writes shadow) + shadow paged in (X=1):
     *        OSWRSC screen write lands in the SHADOW view of the MODE 7
     *        area (&7C00-&7FFF); the main view is untouched; the
     *        display (D) stays clear throughout. */
    for (j = 0; j < 256; ++j)
        snap[j] = sh_vdu[j];        /* main view (X=0) */
    (void)bbc_sh_vdu_sel(2);        /* old setting is a MOS state detail
                                     * (measured: 1 = main-per-mode), not
                                     * part of the separation proof */
    bbc_sh_page(1);
    (void)sh_wrsC((uint8_t)'Z');
    chg = 0;
    for (j = 0; j < 256; ++j)
        if (sh_vdu[j] != snap[j]) { chg = 1; break; }   /* shadow view */
    bbc_sh_page(0);
    mchg = 0;
    for (j = 0; j < 256; ++j)
        if (sh_vdu[j] != snap[j]) { mchg = 1; break; }   /* main view */
    vd = (uint8_t)(chg != 0 && mchg == 0);
    (void)bbc_sh_vdu_sel(0);        /* restore &70 default */
    CHECK(vd != 0, 6);
    putstr("M5-3 VD="); puthex8(vd); putline("");

    /* --- 6. full restoration: ACCCON bits back to baseline, &71 default */
    (void)bbc_sh_disp_sel(0);
    if ((ac0 & BBC_SH_BIT_D) != 0) bbc_sh_acccon_set(BBC_SH_BIT_D);
    else                           bbc_sh_acccon_clear(BBC_SH_BIT_D);
    if ((ac0 & BBC_SH_BIT_E) != 0) bbc_sh_acccon_set(BBC_SH_BIT_E);
    else                           bbc_sh_acccon_clear(BBC_SH_BIT_E);
    if ((ac0 & BBC_SH_BIT_X) != 0) bbc_sh_acccon_set(BBC_SH_BIT_X);
    else                           bbc_sh_acccon_clear(BBC_SH_BIT_X);
    if ((ac0 & BBC_SH_BIT_Y) != 0) bbc_sh_acccon_set(BBC_SH_BIT_Y);
    else                           bbc_sh_acccon_clear(BBC_SH_BIT_Y);
    rs = (uint8_t)(bbc_sh_acccon() == ac0 && bbc_sh_mode_on() == ef0);
    CHECK(rs != 0, 7);
    putstr("M5-3 RS="); puthex8(rs); putline("");

    /* --- 7. verdict — printed AFTER restoration, entirely via MOS
     *        services (§8:199: MOS calls still work after restoration) */
    if (fail_idx == 0) {
        putline("M5-3 SHADOW OK");
    } else {
        putstr("M5-3 SHADOW FAIL c=");
        puthex8(fail_idx);
        putline("");
    }
    sh_done();
    return 0;
}

/* sh_done: B-Em break marker — lives in sh-vdu.S (assembly is never
 * elided; a C marker — even with a volatile local — was optimized away
 * at -Os, measured: llvm-nm shows no symbol/call). */
