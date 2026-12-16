/* BeebCC M2 — OSBYTE-0 version probe (IMPL#4 deliverable 3; VERPROB
 * backlog item — M0 P3 hex-emission variant; mos-bindings.md D13).
 *
 * NAUG semantics confirmed by targeted grep of
 * references/New_Advanced_User_Guide.txt ("OSBYTE &00 - Read OS version
 * number", section 24.4 area, lines ~19534-19555):
 *   A=&00; X=0    -> execute BRK, print OS version   (NEVER issued here)
 *   A=&00; X<>0   -> RTS with the OS version returned in X
 *   Exit enumeration: X=0 OS 1.00 (early BBC B/Electron), X=1 OS 1.20
 *   or American OS, X=2 OS 2.00 (BBC B+), X=3 OS 3.2/3.5 (Master 128),
 *   X=4 OS 4.0 (Master Econet Terminal), X=5 OS 5.0 (Master Compact);
 *   "A and Y are preserved; C is undefined".
 * MRM agrees for the Model A/B family (references/Master_Reference_Manual.txt,
 * "OSBYTE/FX 0 - Read/Display MOS version (with BRK if X=0)").
 *
 * M0 context: verprobe.asm (tests/m0/) executed OSBYTE 0 but its raw
 * control-byte emission was unrecoverable through the VDU path (M0-RESULTS
 * P3: "raw result bytes are NOT recoverable from this capture"). This
 * fixture emits the raw result bytes A/X/Y as ASCII hex through oswrch —
 * the deferred hex-emission variant. Deterministic output; the runner
 * asserts count-based tokens.
 *
 * Cross-checks feeding D13 (ROM identity):
 *   - OSBYTE &81 machine type (entry X=0, Y=&FF; NAUG: Model B OS 1.0/1.2
 *     -> X=&FF) — MTYPE token.
 *   - Runtime MOS string at &E825 (ROM file offset 0x2825 of os12.rom,
 *     director-verified in M0; M0 emitted "OS 1.20") — MOSSTR token.
 *
 * Expected on this machine (PLAN §2 Model B, M0-measured "OS 1.20"):
 *   VER0X=01 -> VER_120; MTYPE=FF; MOSSTR contains "OS 1.20".
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   VERP-BEGIN VER0A=XX VER0X=XX VER0Y=XX VER_120|VER_100|VER_OTHER
 *   MTYPE=XX MOSSTR=<printable run> VERP-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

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

int main(void)
{
    uint8_t a;
    uint16_t v;
    uint16_t mt;
    const char *s;
    uint8_t i;

    putstr("VERP-BEGIN ");

    /* OSBYTE 0, X=1 (non-zero -> RTS path; X=0 would BRK — never).
     * Read-only and idempotent; issued twice because osbyte() returns
     * the preserved A while osbyte16() returns the X/Y pair. */
    a = osbyte(0x00, 1, 0);              /* A preserved = call number */
    v = osbyte16(0x00, 1, 0);            /* X = version enumeration, Y preserved */

    putstr("VER0A=");
    puthex2(a);
    putstr(" VER0X=");
    puthex2((uint8_t)(v & 0xFF));
    putstr(" VER0Y=");
    puthex2((uint8_t)(v >> 8));
    putstr((v & 0xFF) == 1 ? " VER_120"
          : ((v & 0xFF) == 0 ? " VER_100" : " VER_OTHER"));

    /* Machine type: entry X=0, Y=&FF (NAUG §24.x / OSBYTE &81). */
    mt = osbyte16(0x81, 0, 0xFF);
    putstr(" MTYPE=");
    puthex2((uint8_t)(mt & 0xFF));

    /* Runtime MOS string at &E825, printable bytes only (M0 pattern). */
    s = (const char *)0xE825;
    putstr(" MOSSTR=");
    for (i = 0; i < 16; ++i) {
        uint8_t c = (uint8_t)s[i];
        if (c < 0x20 || c > 0x7E)
            break;
        oswrch(c);
    }

    putstr(" VERP-DONE");
    return 0;
}