/* BeebCC M1 — decimal-entry measurement program body (Q3).
 *
 * Linked with decimal-probe.S (.init.040 probe, which runs BEFORE crt0's
 * CLD at .init.050). main() proves the normal startup chain completed and
 * the program returned cleanly: emits "DECIMAL OK" + newline and returns 0.
 *
 * Capture ordering is the evidence: the probe's 'D0'/'D1' marker appears
 * BEFORE "DECIMAL OK" (probe runs at .init.040, main after the full init
 * chain). run-neg.sh section E asserts the marker appears exactly once,
 * the opposite marker zero times (negative control), and "DECIMAL OK" once.
 *
 * Disc: DECIMAL (7-char DFS name), !Boot route (a): *BASIC / MODE 7 /
 * *RUN DECIMAL (same as hello/startup).
 */
#include <stdint.h>
#include <bbc/mos.h>

int main(void)
{
    static const char msg[] = "DECIMAL OK";

    for (uint8_t i = 0; msg[i] != '\0'; ++i)
        oswrch((uint8_t)msg[i]);
    osnewl();
    return 0;
}