/* BeebCC M2 — OSCLI fixture (IMPL#4 deliverable 2; mos-bindings.md §4,
 * NAUG §6.5/§6.5.1).
 *
 * Binding: oscli(const char *cmd) in targets/platform/bbc/bbc.S —
 * &FFF7 (CLIV &208); the 16-bit pointer argument arrives in __rc2 (lo)
 * / __rc3 (hi) — MEASURED at -O0/-Os call sites (IMPL#4; the run-1
 * wrapper read A/X and passed a garbage pointer -> "Bad string", the
 * recorded failure mode). The wrapper moves __rc2 -> X, __rc3 -> Y
 * (NAUG §6.5: X = LSB).
 * The CR terminator is supplied BY THE FIXTURE (design decision: the
 * wrapper does not scan or append — recorded in mos.h; NAUG:4548 makes
 * the CR mandatory).
 *
 * Exit caveat (NAUG:4550-4552): ALL registers and flags are undefined
 * after OSCLI and "return may not occur in all cases" — this fixture
 * NEVER inspects flags; the wrapper's C return is void and carries no
 * information. Per D9 (non-return cases undocumented on model B), only
 * commands from the SAFE INVENTORY below are issued:
 *
 *   1. *FX2,1 — known-returning: a plain FX call (no disc I/O, no mode
 *      change, loads nothing). NAUG §6.2.5 maps *FX2,1 <-> OSBYTE &02
 *      X=1 exactly, so the effect is verifiable by reading the input-
 *      source flag back with &B1: pre = 0 (keyboard-only, set via
 *      &02), post = 1 proves the CLI actually executed the command.
 *   2. *HELP DFS — known-returning: M0 measured it at the prompt with
 *      output containing "DFS 0.90" (artifacts/m0/emulator/M0-RESULTS.txt
 *      P3); the runner asserts that substring in the capture.
 *
 * NOT tested here (recorded gaps): a bad command (non-return risk
 * unquantified — D9); a non-CR-terminated string (the CLI would scan
 * memory for a &0D byte — unsafe to run); *GO-style takeover (Master
 * only). The page-boundary string case (V9) is recorded as a measured
 * fact (CRISS token): whether the command buffer crosses a 256-byte
 * page boundary — forcing a crossing needs linker address control,
 * which this profile does not expose; recorded, not asserted.
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   CLI-BEGIN PRE=XX POST=XX CLI_EFFECT_OK|CLI_EFFECT_BAD CLI_GOOD_OK
 *   CMDADDR=XXXX CRISS=X CLI_DONE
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
    uint16_t pre;
    uint16_t post;

    putstr("CLI-BEGIN ");

    /* Pre-state: keyboard-only input source; &B1 reads the flag back.
     * Read form X=0, Y=$FF: NAUG:4227's generic RMW formula
     * NEW = (OLD AND Y) EOR X predicts a zeroing write for Y=0 (which
     * would zero the POST reading even after *FX2,1 succeeded and
     * clobber the flag); Y=$FF is the identity read under the formula
     * and a pure read under a bypass handler. Same form as osrdch.c. */
    osbyte(0x02, 0, 0);
    pre = osbyte16(0xB1, 0, 0xFF);
    putstr("PRE=");
    puthex2((uint8_t)(pre & 0xFF));

    /* Command 1 (safe inventory): *FX2,1 — CR-terminated (fixture
     * supplies the &0D; the wrapper does not append). */
    static const char cmd_fx[] = "*FX2,1\r";
    oscli(cmd_fx);

    post = osbyte16(0xB1, 0, 0xFF);
    putstr(" POST=");
    puthex2((uint8_t)(post & 0xFF));
    putstr((pre & 0xFF) == 0 && (post & 0xFF) == 1
           ? " CLI_EFFECT_OK" : " CLI_EFFECT_BAD");
    putstr(" CLI_GOOD_OK");

    /* Command 2 (safe inventory): *HELP DFS — M0-measured output
     * contains "DFS 0.90"; the runner asserts the substring. */
    static const char cmd_help[] = "*HELP DFS\r";
    oscli(cmd_help);

    /* Page-crossing fact for the command string (V9, measured not
     * asserted): cmd_fx is 7 content bytes + CR; the last byte read is
     * cmd_fx+6, so the string crosses a page iff (addr & 0xFF) + 6
     * reaches &100. */
    {
        uint16_t addr = (uint16_t)cmd_fx;
        putstr(" CMDADDR=");
        puthex4(addr);
        putstr(" CRISS=");
        oswrch(((addr & 0xFF) + 6 >= 0x100) ? '1' : '0');
    }

    putstr(" CLI_DONE");
    return 0;
}