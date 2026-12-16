/* BeebCC M1 — the PLAN.md §5 hello program, VERBATIM (§5 steps 3-4).
 *
 * #include <stdint.h> / <bbc/mos.h>; oswrch loop; osnewl(); return 0.
 * Built at -O0/-O2/-Os by tests/m1/run-m1.sh; packaged into a classic DFS
 * disc at load/exec &1900 by tools/mkssd.py; !Boot chain establishes
 * language + MODE 7 explicitly (MRM:7931; see the M1 report for the route
 * decision).
 */
#include <stdint.h>
#include <bbc/mos.h>

static const char message[] = "Hello from BeebCC!";

int main(void)
{
    for (uint8_t i = 0; message[i] != '\0'; ++i)
        oswrch((uint8_t)message[i]);

    osnewl();
    return 0;
}