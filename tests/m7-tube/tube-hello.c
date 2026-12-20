/* BeebCC M7 tube-6502 known-good fixture — build+fit leg (run-m7-tube.sh
 * section C). PLAN §8 M7: "Verify filing-system load and execution address
 * encoding with a small known-good binary."
 *
 * Model-b hello.c pattern (PLAN §5 verbatim message shape), Tube variant:
 * the message goes to the HOST display via OSWRCH through the Tube (the
 * client has no local display — decision 0006). Entry/exit contract:
 * model-b inherited (JSR entry, RTS return) + the Tube identity probe at
 * .init.060 (targets/tube-6502/tube-crt0.S — driver-added for this target).
 *
 * Build:  python3 driver/beebcc.py -mtarget=tube-6502 -Os tube-hello.c \
 *             -o hello.ssd
 * Fit:    payload must stay within the owner-map budget — code+data+BSS
 *         <= 0xE800 (owner directive 2026-12-20, 0006 amended; was
 *         0x3000 — stack_start <= &F000; the fixed 0x800 stack then
 *         occupies the window top, below the &F800 MOS copy).
 */
#include <stdint.h>
#include <bbc/mos.h>

static const char message[] = "Hello from the 6502 second processor!";

int main(void)
{
    for (uint8_t i = 0; message[i] != '\0'; ++i)
        oswrch((uint8_t)message[i]);

    osnewl();
    return 0;
}
