/* BeebCC M4-1 — multi-TU link fixture (D2 passthrough: separate
 * compilation = multi-TU link, §3:65 minimum reading). See
 * multitu-add.c for the other TU. */
#include <stdint.h>
#include <bbc/mos.h>

uint16_t add(uint16_t a, uint16_t b);

int main(void)
{
    uint16_t r = add(20, 22);
    oswrch((uint8_t)('0' + (r / 10) % 10));
    oswrch((uint8_t)('0' + r % 10));
    osnewl();
    return 0;
}