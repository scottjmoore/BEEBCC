/* BeebCC — M2 runtime launcher (LAUNCH dispatch; PLAN §6:151 runtime half;
 * design authority: docs/launcher-design.md; contract: PLAN §6 +
 * targets/model-b/manifest.txt).
 *
 * WHAT IT IS
 * ----------
 * A BeebCC-controlled loader image (its own disc file, run via *RUN from the
 * !Boot chain BEFORE any payload). It receives the payload's intended load
 * base + length as BUILD-TIME BAKED CONSTANTS (tools/launcher/gen-launcher.sh
 * reads targets/model-b/manifest.txt + the built payload image), performs all
 * boundary checks, and EITHER refuses (diagnostic + load NOTHING + nonzero C
 * return) OR triggers the load via OSFILE op-255 and transfers control.
 *
 * The OS *RUN loader is OS-owned and cannot be modified — "an entry-point
 * check alone comes too late to protect the load" (PLAN §6) — so every check
 * here runs BEFORE any payload byte is written.
 *
 * FOOTPRINT DECLARATION (PLAN §6:165 — declared + checked with the same
 * rules as a payload; runner-verified each build):
 *   - Extent: &6400-&7BFF (6144 bytes), declared in launcher.ld + LAUNCH_BASE/
 *     LAUNCH_END below. Actual footprint (code+rodata+data+bss+2 KiB .noinit
 *     software stack) is asserted by tests/launcher/run-launcher.sh to end
 *     <= &7C00; link overflow fails the build with lld's region report.
 *   - Page one: __rc0..__rc31 = &70-&8F portable profile ONLY (platform
 *     rule). The MOS wrappers use __rc2/__rc3 from the caller-saved pool —
 *     runtime objects inspected, not just C symbols (the link script's
 *     zero-length zp region fails the link on any extra allocation; the
 *     runner asserts .zp.data/.zp.bss sizes are 0 and __rc31 == 0x8F).
 *   - Hardware stack (&0100-&01FF, MOS/interrupt-owned; manifest stack.hw):
 *     caller frames at the transfer point = entry JSR from *RUN (2 B) +
 *     crt0 'jsr main' (2 B) + 'jsr launch_tramp' (2 B) = 6 B, every JSR
 *     matched by RTS (balance proven at the transfer point — see TRANSFER
 *     below); MOS-internal usage is shared with the *RUN caller per the
 *     manifest note. No recursion, no indirect calls in the launcher.
 *   - Software stack: the platform 2 KiB .noinit budget (stack.S via the
 *     crt0 chain; declared, not re-budgeted here).
 *
 * BOOTSTRAP CAVEAT (docs/launcher-design.md §Budget — same pattern as M1
 * PART 1, one level up): the very first loader cannot check ITSELF. This
 * launcher's base (&7000) is fixed by the boot chain and must be honoured
 * by the following PRECONDITIONS of the launcher itself:
 *   (a) the disc directory records LAUNCH at load/exec &6400 (the *RUN
 *       loader writes the launcher there — nothing may overlap &6400-&7BFF
 *       before the launcher runs);
 *   (b) the boot chain establishes MODE 7 (the !Boot line '*BASIC / MODE 7'
 *       route — the M1 route): the launcher VERIFIES the mode (check 2) and
 *       REFUSES on mismatch; it does not establish it. OSCLI-establish is a
 *       documented fallback only (decision 4; *MODE return behaviour
 *       untested per IMPL#4 — deliberately not implemented);
 *   (c) the payload interval checked below starts at the baked load base —
 *       an outer authority (build-time generator + M1 linker checks) owns
 *       the launcher's own placement.
 *
 * DECISIONS TAKEN (brief left room — recorded per the report format):
 *   - Placement base: &6400 (brief-recommended high base — "e.g. &7000-ish,
 *     chosen + declared at build"; &7000 MEASURED-overflowed at -O0: the
 *     footprint is 5606 bytes vs the 3072-byte &7000 extent — lld region
 *     report recorded; &6400 gives a 6144-byte extent with 538 bytes
 *     margin, keeping the platform 2 KiB stack + the -O0 listing
 *     convention). Extent &6400-&7BFF. Max legitimate payload interval =
 *     [&1900, &6400) = 0x4B00 bytes; longer payloads are refused
 *     ("launcher extent").
 *   - Load trigger: OSFILE op-255 (resolved decision 1; 5c2 confirmed the
 *     load round-trip R=01). Block pattern copied from tests/m2/osfile.c —
 *     THE AUTHORITY (LD0 phase): load-address field + exec-lo=0 "use
 *     specified address" rule (NAUG:11056, measured), host-style 4-byte
 *     fields, start/len host-zero, end = base+len.
 *   - Presence + length source: OSFILE op-5 CATALOGUE probe BEFORE the load
 *     (MEASURED path: C5E a=01 on an existing file with the file length at
 *     blk+10..+11 LE; C5M a=00 on a missing name — plain return, NO BRK,
 *     re-confirmed by 5c2 runs 1-4). DEVIATION from the brief's check 6
 *     ("presence via the load itself"): op-255-missing behaviour is
 *     UNMEASURED (mos-bindings.md D6: mechanism undocumented; the bbc.S
 *     error-path rule warns load-class ops CAN DIE on DFS error paths), so
 *     the launcher never relies on it — the load is only attempted when the
 *     file is proven present with the baked length. The *INFO route
 *     (decision 3's probe target) is SKIPPED as unnecessary: op-5 returns
 *     the catalogue data in the control block, not via the output stream —
 *     the "*INFO output goes to VDU not the RS423 tap" observability
 *     problem does not apply. Cross-check verdict: SHIPPED (baked length
 *     vs disc-directory length via op-5), not a documented gap.
 *   - Transfer: JSR-via-trampoline (the brief allows JSR; "choose,
 *     document"). launch_tramp (generated, tools/launcher/) tail-jumps
 *     (JMP) to the baked exec base; the payload's exit (crt0
 *     __exit_return RTS) RETURNS TO THE LAUNCHER, which then returns to
 *     the MOS through the EXISTING crt0 exit (no new exit machinery —
 *     hard constraint; the formal exit/BRK dispatch is a later dispatch).
 *     Hardware-stack balance at the JMP site inside launch_tramp:
 *     [ret_MOS, ret_main, ret_tramp] — the payload's balanced JSR/RTS
 *     chain leaves exactly ret_tramp on top; its exit RTS pops it back
 *     into main. Chosen over the pure-JMP-from-main model because:
 *     (1) it is expressible in portable C (no inline-asm tail jump from
 *     main); (2) the round trip is observable ("BEEBCC DONE" proves the
 *     payload returned cleanly before the launcher exits); (3) balance is
 *     by construction, not by crt0-layout cascade. Declared precondition:
 *     the launcher's RAM must survive the payload's RUN phase — the extent
 *     check protects the load phase; the payload's runtime writes are the
 *     payload's contract (our test payload writes only inside its own
 *     interval). A hostile payload could corrupt the exit path — recorded
 *     risk, same class as the bootstrap caveat.
 *   - Mode: verify + refuse (resolved decision 4): &84 (current HIMEM)
 *     must equal &85 X=mode (intended-mode boundary) and must equal the
 *     baked manifest ceiling; &8000 (shadow) refused explicitly on model-b
 *     (shadow is not a model-b feature — IMPL#3 measurement).
 *   - Escape: DOCUMENTED GAP (resolved decision 5): EMU#3b VERDICT —
 *     synthetic X events DEAD in this harness (rootless Xwayland;
 *     artifacts/bem-keyboard/VERDICT.md). §7 escape coverage for the
 *     launcher's interactive path is out of scope; a real X session /
 *     hardware is needed. The B-Em harness is parameterised for a future
 *     positive control (see tests/launcher/run-launcher.sh).
 *
 * MEASURED FACTS RELIED ON (sources — do not re-derive):
 *   - OSHWM &1900 (== manifest load.base; the >= rule — equality HOLDS;
 *     IMPL#3, artifacts/m2/bjj-osbyte-*); HIMEM(mode 7) &7C00 via &85
 *     X=7 (X=&00/Y=&7C); current HIMEM &7C00 non-shadow; shadow &8000
 *     (IMPL#3).
 *   - memory.excl.low &0000-&18FF, memory.excl.high &7C00-&7FFF, capacity
 *     &6300 (manifest; IMPL#3 confirmed the exclusion interval).
 *   - OSFILE op-255 load pattern: tests/m2/osfile.c LD0 (authority).
 *   - op-5 catalogue: a=01 existing + length at +10..+11; a=00 missing
 *     plain (5b/5c2 C5E/C5M).
 *   - ABI: i8 args -> A; 16-bit pointers -> __rc2(lo)/__rc3(hi); the
 *     launcher's call shapes stay i8/pointer/return (wide non-pointer args
 *     are measured-negative/context-dependent — ABI.md §1). osbyte16 entry
 *     X=lo/Y=hi (IMPL#3); carry never used (checks use the X/Y pair only).
 *   - BYTEV limitation (IMPL#3 E-3): the landed osbyte/osbyte16 wrappers
 *     call &FFF4 DIRECTLY — BYTEV (&20A) interception is NOT honoured. On
 *     a system with BYTEV interception installed, the launcher's queries
 *     could differ from the real MOS view. Recorded limitation, no
 *     workaround in scope.
 *
 * INSTRUCTION SET / LANGUAGE: NMOS 6502 only (manifest cpu.rules; the
 * runner's allowlist scan covers the whole image incl. the generated
 * trampoline); C99 freestanding core, 8-bit byte / 16-bit short-int /
 * 32-bit long, 16-bit pointers, little endian; plain char signedness NOT
 * relied on (no char arithmetic — only uint8_t via oswrch and pointer
 * indexing of unsigned buffers).
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Generated baked constants (tools/launcher/gen-launcher.sh — manifest +
 * payload image; DO NOT EDIT the generated file). */
#include "launcher_baked.h"

/* B-Em debug sync markers (generated launcher-tramp.S): no-op call targets
 * whose label addresses are the dump points — lnch_refused_dump = refusal
 * diagnostic fully emitted; lnch_done_dump = pass-path output complete.
 * The runner breaks on these addresses (B-Em route; beebjit needs no
 * debugger sync). Declared here so C callers see them. */
void lnch_refused_dump(void);
void lnch_done_dump(void);

/* Generated transfer trampoline: JSR'd from main, tail-jumps (JMP) to the
 * baked exec base; the payload's exit RTS returns here-after. */
void launch_tramp(void);

/* Declared placement (bootstrap precondition (a) above). */
#define LAUNCH_BASE 0x6400u
#define LAUNCH_END  0x7C00u   /* exclusive */

/* ---- stream helpers (pattern: tests/m2/osfile.c — ASCII-only via oswrch;
 * hex as characters, never raw control bytes; M0 capture discipline) ---- */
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
    puthex2((uint8_t)(v >> 8));
    puthex2((uint8_t)(v & 0xFF));
}

/* ---- OSFILE control block (18 bytes; pattern + field map from
 * tests/m2/osfile.c — the D4-measured authority) ---- */
static uint8_t blk[18];

static void blk_ptr(uint16_t p)                    /* +0/+1: plain LE word */
{
    blk[0] = (uint8_t)(p & 0xFF);
    blk[1] = (uint8_t)(p >> 8);
}

static void blk_addr(uint8_t off, uint16_t v)       /* 4-byte host field */
{
    blk[off]     = (uint8_t)(v & 0xFF);
    blk[off + 1] = (uint8_t)(v >> 8);
    blk[off + 2] = 0xFF;
    blk[off + 3] = 0xFF;
}

static void blk_zero(void)                          /* clear fields +2..+17 */
{
    uint8_t i;
    for (i = 2; i < 18; ++i)
        blk[i] = 0;
}

/* ---- refusal tail: diagnostic prefix is emitted by the caller, then the
 * B-Em sync marker, then osnewl; the C return is nonzero (the MOS ignores
 * A — manifest return rule; image-level evidence = diagnostic present +
 * payload marker absent). ---- */
static uint8_t refuse(const char *reason, uint8_t code)
{
    putstr("BEEBCC LOAD REFUSED: ");
    putstr(reason);
    lnch_refused_dump();
    osnewl();
    return code;
}

int main(void)
{
    uint16_t oshwm;
    uint16_t himem_int;
    uint16_t himem_cur;
    uint32_t pend;          /* payload interval end (exclusive) */
    uint8_t a;
    uint16_t disc_len;

    /* header line — baked facts (evidence anchor; ASCII-only) */
    putstr("BEEBCC LAUNCH v1 NAME=");
    putstr(BAKE_PAYLOAD_NAME_TXT);
    putstr(" BASE=");
    puthex4(BAKE_LOAD_BASE);
    putstr(" LEN=");
    puthex4(BAKE_PAYLOAD_LEN);
    osnewl();

    /* CHECK 1 — OSHWM (OSBYTE &83; measured &1900 = manifest load.base).
     * Rule: load_base >= OSHWM — the check MUST be >=, not >: EQUALITY
     * HOLDS at &1900 (IMPL#3 finding). */
    oshwm = osbyte16(0x83, 0, 0);
    if ((uint32_t)BAKE_LOAD_BASE < (uint32_t)oshwm)
        return refuse("below OSHWM", 1);

    /* CHECK 2 — mode verify (decision 4: verify + refuse; the M1 boot route
     * establishes MODE 7 — the launcher verifies, it does not establish).
     * &85 X=mode -> intended-mode boundary (measured &85 X=7 -> &7C00);
     * &84 -> current HIMEM (measured &7C00 non-shadow); &8000 = shadow ->
     * REFUSED on model-b (shadow is not a model-b feature). */
    himem_int = osbyte16(0x85, BAKE_MODE, 0);
    himem_cur = osbyte16(0x84, 0, 0);
    if (himem_cur == 0x8000u)
        return refuse("shadow HIMEM", 2);
    if (himem_int != (uint16_t)BAKE_CEILING)
        return refuse("mode ceiling", 3);
    if (himem_cur != himem_int)
        return refuse("mode mismatch", 4);

    /* measured-boundary evidence line (all four test cases pass checks 1-2,
     * so this line is present in every stream — it banks the &83/&84/&85
     * values measured on the launcher route) */
    putstr("BEEBCC LNCH MEAS OSHWM=");
    puthex4(oshwm);
    putstr(" HIMEM=");
    puthex4(himem_cur);
    putstr(" MODE=");
    puthex4(himem_int);
    osnewl();

    /* CHECK 3 — HIMEM bound: load_base + payload_length <= HIMEM(intended
     * mode) (&85 result; verified == baked ceiling by check 2). 32-bit
     * arithmetic — no 16-bit wrap (the generator bounds the baked length;
     * the cast makes the comparison explicit). */
    pend = (uint32_t)BAKE_LOAD_BASE + (uint32_t)BAKE_PAYLOAD_LEN;
    if (pend > (uint32_t)himem_int)
        return refuse("exceeds HIMEM", 5);

    /* CHECK 4 — payload interval vs manifest memory.excl.* (baked) + the
     * launcher's OWN declared extent (self-overlap = refusal; the extent is
     * checked because the payload load writes [&1900, &1900+len) WHILE the
     * launcher is running). Interval overlap: [s, e) vs [S, E) iff s < E
     * && S < e. */
    if ((uint32_t)BAKE_LOAD_BASE <= (uint32_t)BAKE_EXCL_LO_END)
        return refuse("OS workspace", 6);
    if (pend > (uint32_t)BAKE_EXCL_HI_START)
        return refuse("display RAM", 7);
    if ((uint32_t)BAKE_LOAD_BASE < LAUNCH_END && (uint32_t)LAUNCH_BASE < pend)
        return refuse("launcher extent", 8);

    /* CHECKS 5+6 — presence + length cross-check via OSFILE op-5 (see the
     * decision header: measured C5E/C5M path; the load is only attempted
     * when the file is proven present with the baked length — the unmeasured
     * op-255-missing path is never relied on). */
    blk_ptr((uint16_t)BAKE_PAYLOAD_NAME);
    blk_zero();
    a = osfile(5, blk);
    if (a == 0u)
        return refuse("file missing", 9);
    if (a != 1u) {
        /* unexpected catalogue status (e.g. A=2 = directory — NAUG table):
         * refuse with the value (no interpretation beyond the table). */
        putstr("BEEBCC LOAD REFUSED: catalog a=");
        puthex2(a);
        lnch_refused_dump();
        osnewl();
        return 10;
    }
    disc_len = (uint16_t)((uint16_t)blk[10] | ((uint16_t)blk[11] << 8));
    if (disc_len != (uint16_t)BAKE_PAYLOAD_LEN) {
        putstr("BEEBCC LOAD REFUSED: length mismatch dir=");
        puthex4(disc_len);
        putstr(" baked=");
        puthex4(BAKE_PAYLOAD_LEN);
        lnch_refused_dump();
        osnewl();
        return 11;
    }

    /* LOAD TRIGGER — OSFILE op 255 (decision 1). Block pattern: the LD0
     * phase of tests/m2/osfile.c verbatim in shape — load-address field =
     * baked base; exec field all-zero (exec-lo=0 -> "use specified
     * address" rule, NAUG:11056, measured R=01 round-trip); start/len
     * host-style zero; end = base+len (LD0's "end field safe" pattern).
     * ERROR-PATH RULE (bbc.S): the binding does NOT assume a return from a
     * DFS error path — the op-5 probe above is why the load is attempted
     * only on a proven-present file; no BRK handler is installed (the
     * exit/BRK dispatch is a LATER dispatch — hard constraint). */
    putstr("BEEBCC LOAD OK");
    osnewl();
    blk_ptr((uint16_t)BAKE_PAYLOAD_NAME);
    blk_zero();
    blk_addr(2, (uint16_t)BAKE_LOAD_BASE);
    blk_addr(6, 0);
    blk_addr(10, 0);
    blk_addr(14, (uint16_t)pend);
    osfile(255, blk);
    osfind_close(0);                    /* CLS1 hygiene (LD0 pattern) */
    putstr("BEEBCC LOADED");
    osnewl();

    /* TRANSFER — JSR-via-trampoline (decision header): launch_tramp JMPs to
     * the baked exec base; the payload runs; its exit RTS returns here;
     * hardware stack balanced (see header). */
    launch_tramp();

    putstr("BEEBCC DONE");
    lnch_done_dump();
    osnewl();
    return 0;
}