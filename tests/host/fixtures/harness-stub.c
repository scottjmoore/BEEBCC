/* BeebCC M3 — host-oracle harness stub (runtime-core pattern).
 *
 * Stubs the target console primitive oswrch with fputc(stdout), then
 * #includes the fixture (which defines main). Compile THIS file, not the
 * fixture:  gcc -O0 -o case.bin harness-stub.c  (fixture #included by
 * relative path — keep both in tests/host/fixtures/).
 */
#include <stdio.h>
#include <stdint.h>

void oswrch(uint8_t c) { fputc(c, stdout); }

int main(void);

#include "oswrch-stub-demo.c"