/* BeebCC M0 Phase-A proof: hello world for the bbc profile (PLAN.md §4).
 *
 * Compiles and links to a raw DFS-loadable image for the provisional MODE 7
 * profile. Output routes through the platform __putchar -> oswrch wrapper
 * (MOS OSWRCH, &FFEE). Execution on hardware arrives with M0 step 4 / M1.
 */
#include <stdint.h>
#include <stdio.h>

static const char message[] = "Hello from BeebCC!";

int main(void)
{
    for (uint16_t i = 0; message[i] != '\0'; ++i)
        putchar((int)(unsigned char)message[i]);
    return 0;
}