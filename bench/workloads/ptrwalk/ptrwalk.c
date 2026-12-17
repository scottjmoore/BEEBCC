/* BeebCC bench — M6-3a data-movement workload: pointer traversal (PLAN §10).
 *
 * Fixed-index chain walk: WB_NODES nodes, each {uint16 val; node *next}.
 * The chain is built at startup OUTSIDE the measured window with a
 * deterministic STEP-step cyclic order (next index = (c + WB_STEP) mod
 * WB_NODES). WB_STEP=7 is coprime with WB_NODES=256 -> a SINGLE FULL CYCLE
 * over all 256 nodes (oracle asserts this). The walk starts at the head and
 * terminates on head revisit (do-while) — 256 hops, every node visited
 * exactly once.
 *
 * INPUT (D3): WB_NODES=256, WB_STEP=7 (meta WB_DEFS). Node values
 * val[i] = (uint16)(i * 37 + 11) — no wrap (max 255*37+11 = 9446 < 65536).
 * Deterministic; no host input, no randomness. Chain build + value fill are
 * startup fixture (outside the bracket).
 *
 * WIDTHS (§9): uint16_t values/pointers/accumulator (native 6502 width,
 * explicit casts — no host-width promotion). Pointers are 16-bit RAM
 * addresses; comparisons are 16-bit equality.
 *
 * RESULTS (notes.md): results = 256 nodes = 256 hops (ONE hop per node —
 * cycles/node == cycles/hop by construction; noted, not separately
 * measured).
 * CHECKSUM: wrapping uint16 sum of visited node values, emitted OUTSIDE the
 * bracket (D3). A broken chain (missing/duplicate node) changes the sum ->
 * REJECT (§10 incorrect results); an infinite walk is stopped by the
 * -cycles budget -> timeout FAIL (§9).
 *
 * TIMING BOUNDARIES (D3): PTRWALK-BEGIN immediately before the walk,
 * PTRWALK-DONE immediately after; window excludes boot, disc I/O, startup
 * chain build and checksum output.
 *
 * OUTPUT (oswrch only): PTRWALK-BEGIN \r PTRWALK-DONE \r PTRWALK-CK=<hex4> \r
 * COMPLETION GATE: &FEE2 write last (beebjit -test-map; inert elsewhere —
 * correctness does NOT depend on it).
 * INTERRUPT POLICY: as MOS leaves them (no bench-generated interrupts).
 */
#include <stdint.h>
#include <bbc/mos.h>

#ifndef WB_NODES
#define WB_NODES 256
#endif
#ifndef WB_STEP
#define WB_STEP 7
#endif

typedef struct node {
    uint16_t val;
    struct node *next;
} node_t;

static node_t nodes[WB_NODES];   /* bss; chain + values built at startup */

static void emit(const char *s)
{
    while (*s) { oswrch((uint8_t) *s++); }
}

static void emit_hex4(uint16_t v)
{
    static const char H[] = "0123456789ABCDEF";
    oswrch((uint8_t) H[(v >> 12) & 0x0F]);
    oswrch((uint8_t) H[(v >> 8) & 0x0F]);
    oswrch((uint8_t) H[(v >> 4) & 0x0F]);
    oswrch((uint8_t) H[ v & 0x0F]);
}

/* Startup chain build — NOT part of the measured computation (D3). */
static void build_chain(void)
{
    for (uint16_t i = 0; i < WB_NODES; i++) {
        nodes[i].val = (uint16_t) (i * 37 + 11);   /* no wrap: max 9446 */
    }
    uint16_t c = 0;
    for (uint16_t j = 0; j < WB_NODES; j++) {
        uint16_t nxt = (uint16_t) ((c + WB_STEP) & (WB_NODES - 1));
        nodes[c].next = &nodes[nxt];
        c = nxt;
    }
    /* cyclic: the last chain node points back to the head; the walk
     * terminates on head revisit. */
}

int main(void)
{
    build_chain();                                /* fixture setup: startup */
    emit("PTRWALK-BEGIN\r");

    /* --- measured region (D3 bracket) --- */
    node_t *p = &nodes[0];
    uint16_t sum = 0;
    do {
        sum = (uint16_t) (sum + p->val);          /* visit node value */
        p = p->next;                              /* pointer hop */
    } while (p != &nodes[0]);                     /* 256 hops, full cycle */
    /* --- end of measured region --- */

    emit("PTRWALK-DONE\r");

    /* Checksum OUTSIDE the bracket (D3): sum of visited node values. */
    emit("PTRWALK-CK=");
    emit_hex4(sum);
    emit("\r");

    *(volatile uint8_t *) 0xFEE2 = 0xA5;      /* gate (inert elsewhere) */
    for (;;) { }
    return 0;
}
