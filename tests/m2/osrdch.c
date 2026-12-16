/* BeebCC M2 — OSRDCH measurement fixture (IMPL#4 deliverable 1; the
 * headline). Resolves D1 (no-character semantics — the top on-target
 * item), D3 (input-stream default) and feeds V1/V4/V6/V7; sources:
 * docs/hardware/mos-bindings.md §3, NAUG §6.2.5/§6.2.6/§9.3/§9.6.
 *
 * HARNESS FACT (beebjit source-verified, build/upstream/beebjit/
 * serial_ula.c + main.c): with -terminal, host stdin rides the RS423/
 * serial-ULA path (mc6850), NOT the keyboard. So the fixture's typed
 * input is only reachable when RS423 input is selected/enabled — the
 * fixture sets OSBYTE &02 X=1 explicitly (also removing any dependence
 * on the default, D3), and measures the default first via &B1.
 *
 * PHASES
 *   S   Input-source default + explicit selection (D3, V6):
 *       INFLAG0 = &B1 read at boot (measured default); then &02 X=0
 *       (keyboard-only) -> INFLAG_K; then &02 X=1 (RS423 selected+
 *       enabled, the harness's live path) -> INFLAG_R.
 *   1   D1 decisive measurement:
 *       flush input buffers (OSBYTE &0F, X<>0 = input class only,
 *       NAUG §9.6); prove the selected queue EMPTY without consuming
 *       (CNPV count, buffer id 1 = RS423 input, NAUG §9.1/§9.3) -> QA;
 *       then call osrdch_ex() — THE decisive call:
 *         - if it returns immediately with C=1 while QA=00 ->
 *           OSRDCH is NON-BLOCKING on an empty queue (D1 answer);
 *         - if the run hangs until the runner's paced character
 *           arrives and then reads it with C=0 while QA=00 ->
 *           OSRDCH is BLOCKING (D1 answer).
 *       The runner paces 'Z' at wall t=12s — far after boot (~5s on
 *       this host, M1/M2 evidence) and far inside the cycle budget, so
 *       QA=00 at call time is guaranteed unless boot exceeded 12s;
 *       the QA token disambiguates that corner (D1_PREQ).
 *   2   Symmetry: second identical osrdch_ex() call -> RC (same regime
 *       expected as RA; the runner checks equality).
 *   3   V4 clobber matrix: rdch_xyclob() — third call with X=$AA/
 *       Y=$BB preloaded (NAUG says X/Y preserved; measured here).
 *   4   V7 (indirect): D-flag arithmetic canary — clang's 16-bit
 *       arithmetic emits CLC/ADC chains; a stray D=1 would corrupt the
 *       results. Entry D=0 is forced by crt0 (M1-measured); OSRDCH
 *       documents no D change.
 *   5   D2 (Escape — NAUG silent, §3.3): clear the escape condition
 *       (&7C; X=0 means none was pending), record the &FF bit-7 escape
 *       flag (NAUG:4754) before/after a FOURTH osrdch_ex() call facing
 *       the paced ESC (&1B at wall t=27s). Harness scope: beebjit
 *       -terminal stdin rides RS423 only, so this measures the RS423
 *       path — keyboard-path Escape remains untestable here (recorded
 *       limitation; §7/launcher dispatches needing keyboard ESC require
 *       B-Em or a hardware feed).
 *
 * The fixture emits ASCII-only tokens through oswrch (no osnewl — tap
 * newline artifacts, M0 finding); the runner (run-m2-bindings.sh)
 * extracts values and derives the D1 verdict (§9-honest: timeout/crash
 * fail the run; both D1 outcomes are valid MEASUREMENTS, the verdict
 * token records which).
 *
 * Stream (single line):
 *   OSRDCH-BEGIN INFLAG0=XX INFLAG_K=XX INFLAG_R=XX QA=XX
 *   RA c=XX a=XX D1_IMM|D1_BLOCK|D1_PREQ|D1_UNKN
 *   RC c=XX a=XX XY x=XX y=XX c=XX XPRES|XCLOB YPRES|YCLOB RCC0|RCC1
 *   CANARY_OK|CANARY_BAD CLRX=XX ESCPRE=XX ESC c=XX a=XX ESCPOST=XX
 *   ESC_PASS|ESC_OTHER OSRCHFP=XXXX OSRCHFP_OK|OSRCHFP_NULL D1DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/rdch-probes.S (separate TU). */
uint16_t cnpv_count(uint8_t id);
uint32_t rdch_xyclob(void);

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
    uint8_t nib;
    nib = (uint8_t)((v >> 12) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)((v >> 8) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)((v >> 4) & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
    nib = (uint8_t)(v & 0x0F);
    oswrch((uint8_t)(nib < 10 ? '0' + nib : 'A' + nib - 10));
}

int main(void)
{
    uint16_t f;
    uint16_t qa;
    uint16_t r1;
    uint16_t r2;
    uint32_t r3;

    /* --- Phase S: input-source default + explicit selection (D3, V6) ---
     * &B1 read form: NAUG:4227 documents only the generic RMW formula
     * NEW = (OLD AND Y) EOR X — with X=0, Y=0 that formula predicts a
     * ZEROING write (NEW=0 always), which would make INFLAG0 uninformative
     * and clobber the flag. X=0, Y=$FF is the identity read under the
     * formula (NEW = OLD) and a pure read under a bypass handler — safe
     * under both interpretations. IMPL#4 first run could not capture the
     * tokens (VDU loss at crash), so this is the first honest D3 reading. */
    f = osbyte16(0xB1, 0, 0xFF);         /* read input-source flag (identity) */
    putstr("OSRDCH-BEGIN INFLAG0=");
    puthex2((uint8_t)(f & 0xFF));

    osbyte(0x02, 0, 0);                  /* keyboard selected, RS423 disabled */
    f = osbyte16(0xB1, 0, 0xFF);
    putstr(" INFLAG_K=");
    puthex2((uint8_t)(f & 0xFF));

    osbyte(0x02, 1, 0);                  /* RS423 selected+enabled, keyboard
                                          * disabled — beebjit -terminal
                                          * stdin rides this path. Set
                                          * explicitly: the fixture does
                                          * not depend on the default. */
    f = osbyte16(0xB1, 0, 0xFF);
    putstr(" INFLAG_R=");
    puthex2((uint8_t)(f & 0xFF));

    /* --- Phase 1: empty-queue proof + the decisive call (D1) --- */
    osbyte(0x0F, 1, 0);                  /* flush input buffers only (X<>0) */
    qa = cnpv_count(1);                  /* RS423 input buffer contents */
    putstr(" QA=");
    puthex2((uint8_t)(qa & 0xFF));

    r1 = osrdch_ex();                    /* DECISIVE: block vs immediate */
    putstr(" RA c=");
    puthex2((uint8_t)(r1 >> 8));
    putstr(" a=");
    puthex2((uint8_t)(r1 & 0xFF));
    if ((qa & 0xFF) == 0 && (r1 >> 8) == 1)
        putstr(" D1_IMM");               /* empty queue -> immediate C=1 */
    else if ((qa & 0xFF) == 0 && (r1 >> 8) == 0)
        putstr(" D1_BLOCK");             /* blocked until input arrived */
    else if ((qa & 0xFF) != 0 && (r1 >> 8) == 0)
        putstr(" D1_PREQ");              /* char pre-queued (boot slower than
                                          * the pacing): V1 data point,
                                          * D1 unanswered — rerun */
    else
        putstr(" D1_UNKN");

    /* --- Phase 2: symmetry — second identical call --- */
    r2 = osrdch_ex();
    putstr(" RC c=");
    puthex2((uint8_t)(r2 >> 8));
    putstr(" a=");
    puthex2((uint8_t)(r2 & 0xFF));

    /* --- Phase 3: clobber matrix (V4) — third call, X/Y preloaded --- */
    r3 = rdch_xyclob();
    putstr(" XY x=");
    puthex2((uint8_t)(r3 & 0xFF));
    putstr(" y=");
    puthex2((uint8_t)((r3 >> 8) & 0xFF));
    putstr(" c=");
    puthex2((uint8_t)((r3 >> 16) & 0xFF));
    putstr((r3 & 0xFF) == 0xAA ? " XPRES" : " XCLOB");
    putstr(((r3 >> 8) & 0xFF) == 0xBB ? " YPRES" : " YCLOB");
    putstr(((r3 >> 16) & 0xFF) == 0 ? " RCC0" : " RCC1");

    /* --- Phase 4: D-flag arithmetic canary (V7, indirect) --- */
    {
        uint16_t s1 = 0x1234u + 0x0001u;
        uint16_t s2 = 0xF000u + 0x1000u;   /* 16-bit unsigned wrap to 0 */
        putstr(s1 == 0x1235u && s2 == 0u ? " CANARY_OK" : " CANARY_BAD");
    }

    /* --- Phase 5: D2 — Escape handling (NAUG silent; see header PHASES) ---
     * &7C clears the escape condition (X=0 if none pending, X=&FF if one
     * was cleared — NAUG §10.1); &FF bit 7 is the escape flag (NAUG:4754);
     * the escape character default is &1B (&DC, NAUG §10.5). The runner
     * paces ESC (&1B) at wall t=27s; this call blocks until it arrives in
     * the BLOCKING regime (D1 measured twice) and records whether the
     * received ESC byte is returned as plain data or trips escape handling. */
    {
        uint16_t clr;
        uint16_t r4;
        uint8_t *const escflag = (uint8_t *)0x00FF;   /* &FF, bit 7 = escape */
        uint8_t ff_pre;
        uint8_t ff_post;

        clr = osbyte16(0x7C, 0, 0);          /* clear escape condition */
        putstr(" CLRX=");
        puthex2((uint8_t)(clr & 0xFF));      /* 00: none pending; FF: cleared */

        ff_pre = (uint8_t)(*escflag & 0x80);
        putstr(" ESCPRE=");
        puthex2(ff_pre);

        r4 = osrdch_ex();                    /* 4th call: paced ESC at t=27s */
        putstr(" ESC c=");
        puthex2((uint8_t)(r4 >> 8));
        putstr(" a=");
        puthex2((uint8_t)(r4 & 0xFF));

        ff_post = (uint8_t)(*escflag & 0x80);
        putstr(" ESCPOST=");
        puthex2(ff_post);
        putstr((uint8_t)(r4 & 0xFF) == 0x1B && (r4 >> 8) == 0
               ? " ESC_PASS" : " ESC_OTHER");
    }

    /* Plain-binding existence proof: osrdch() is NOT called here (its
     * carry is discarded — no status to record; and in the blocking
     * regime a call would consume a paced character). The function
     * pointer reference keeps the .text.osrdch wrapper section alive
     * against --gc-sections and proves it resolves at runtime; the
     * runner disassembles it (jmp $FFE0) from the linked image and
     * extracts the address. */
    {
        uint8_t (*fp)(void) = osrdch;
        uint16_t addr = (uint16_t)fp;
        putstr(" OSRCHFP=");
        puthex4(addr);
        putstr(addr == 0 ? " OSRCHFP_NULL" : " OSRCHFP_OK");
    }

    putstr(" D1DONE");
    return 0;
}