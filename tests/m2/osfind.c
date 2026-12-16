/* BeebCC M2 — OSFIND fixture (IMPL#5b deliverable 2; V30 in
 * mos-bindings.md §11). Binding: osfind/osfind_close in
 * targets/platform/bbc/bbc.S — &FFCE (FINDV &21C, stub JMP ($021C),
 * measured from os12.rom; mos-bindings.md §2.1/§2.2/§6.3).
 *
 * OPERATIONS (NAUG §16.1.6, 11245-11281, via mos-bindings.md §6.3):
 *   A=64  open for input; A=128 open for output (creates if absent);
 *   A=192 open for random access; A=0 close (Y=0 all files,
 *   Y=handle specific file). Open: X,Y = CR-terminated filename
 *   (X = LSB); the CALLER supplies the CR (oscli precedent).
 *   Return: A = file handle, 0 = could not open; X,Y preserved.
 *
 * RUN-1 FINDING THAT SHAPED THIS REVISION (evidence:
 * artifacts/m2/bjj-osfind-O0/): a SECOND open of a file that already
 * has a live handle is a FATAL DFS error path — run 1 did O128
 * (create, h=12), CLSALL, O64 (h=11, create confirmed), then O192 on
 * the SAME file with handle 11 still live: DFS printed "File open"
 * (composed from DFS fragments "File " @0x2E + "open" @0xF06 — no
 * contiguous string in any ROM) then "Bad program" (basic.rom @0x3EA2;
 * default BRKV = &B402 per the brkprobe runs) and the stream ENDED
 * (no re-boot banner; beebjit exit 0 at budget). Run 1 also PROVED
 * close-all works (O64 succeeded after CLSALL1) and that creation
 * works (O128 h=12 non-zero, then O64 opened the created file).
 * This revision therefore: (a) closes (close-all — the proven-safe
 * form) between every re-open of the same name; (b) moves the fatal
 * double-open input into a dedicated ARMED probe (DP) at the very end,
 * run through the rescue protocol, so the safe evidence is banked
 * first and the DP outcome (BRK+rescue vs death) is itself the
 * measurement; (c) issues close-specific once (CLS1) with its effect
 * recorded as a gap (verifying close needs OSGBPB reads — IMPL#5c).
 *
 * WHAT IS MEASURED (V30 scope, honest limits):
 *   1. Open variants 64/128/192 on the scratch disc — which work.
 *      Creation writes land in beebjit's in-memory image; the runner
 *      passes -writeable (beebjit default is write-protected) and
 *      builds a FRESH disc per invocation under artifacts/m2/
 *      scratch/ (write-test convention — never a recorded disc).
 *   2. Create-then-input-open: O128 on "OSFTST1" (absent) then, after
 *      a close-all, O64 on the same name: a non-zero handle proves
 *      the file actually came into existence (state evidence without
 *      OSGBPB).
 *   3. Missing file: O64 on "NOFILE" — documented A=0 (NAUG:11267-
 *      11272), NOT a BRK (well-formed missing name = plain failure).
 *   4. Bad-syntax BRK candidates (NAUG:11278-11281: "Not found
 *      error" BRK): EMPTY name (CR only) and digit-initial name
 *      ("1ABC"), each with the candidate handler ARMED (rescue
 *      protocol): a fired BRK is counted (brk_hit) and control is
 *      resumed, so the SYN tokens always emit; the "-BRK" suffix
 *      records the rescue. If neither triggers, that is recorded
 *      honestly (trigger remains unlocated; 5c may need another
 *      candidate).
 *   5. DP — the run-1 FATAL input reproduced with the handler armed:
 *      open OSFTST3 (create, close-all, input-open — clean state),
 *      then a SECOND open (op 192) of the file with a live handle,
 *      via brk_osfind_syntax (rescue protocol). Outcomes: "DP-BRK" =
 *      fatal path IS a trapable BRK and a handler can resume the
 *      program (the 5c design input); "DP-RET" = the call returned
 *      with our handler installed (differs from run 1's default-BRKV
 *      behaviour — recorded); token ABSENT = the fatal path is not
 *      BRK-rescuable (run terminated at DP — the absence is the
 *      evidence; the runner derives the verdict).
 *   6. Close: close-all measured (run 1 + this fixture's flow
 *      survives re-opens after it); close-specific ISSUED (CLS1) but
 *      its effect cannot be verified without OSGBPB (5c) — recorded
 *      gap, not a pass.
 *
 * Stream (single line, ASCII-only via oswrch, no osnewl):
 *   OSFND-BEGIN IFLAG=XX
 *   O128 h=XX CLSALL1 O64 h=XX CLSALL2 O192 h=XX CLSALL3
 *   O128B h=XX CLS1 h=XX CLSALL4 MISS h=XX CLSALL5
 *   SYN1 h=XX[ SYN1-BRK] SYN2 h=XX[ SYN2-BRK]
 *   DP1 h=XX DP2 h=XX DP h=XX[ DP-BRK|DP-RET]
 *   OSFND-DONE
 */
#include <stdint.h>
#include <bbc/mos.h>

/* Fixture-local probes — tests/m2/files-probes.S (separate TU). */
uint8_t brk_iflag(void);
uint8_t brk_osfind_syntax(uint8_t op);
void brk_cli(void);
void brk_sei(void);
void brk_handler(void);
extern uint8_t brk_armed;
extern uint8_t brk_hit;
extern uint16_t brk_syn_name;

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
    uint8_t iflag0;
    uint8_t h;
    uint8_t hit_pre;
    uint8_t hit_post;
    uint16_t brkv0;
    uint16_t haddr;
    uint8_t *const brkv = (uint8_t *)0x0202;   /* BRKV vector (RAM) */

    /* CR-terminated DFS names (<=7 characters, uppercase convention). */
    static const char name_tst[] = "OSFTST1\r";
    static const char name_miss[] = "NOFILE\r";
    static const char name_tst3[] = "OSFTST3\r";
    static const char syn_empty[] = "\r";
    static const char syn_digit[] = "1ABC\r";

    iflag0 = brk_iflag();
    brkv0 = (uint16_t)brkv[0] | ((uint16_t)brkv[1] << 8);

    putstr("OSFND-BEGIN IFLAG=");
    puthex2(iflag0);

    /* --- Phase 1: create (output-open an absent name) --- */
    h = osfind(128, name_tst);
    putstr(" O128 h=");
    puthex2(h);

    /* --- Phase 2: close-all (proven-safe form; run 1) --- */
    osfind_close(0);
    putstr(" CLSALL1");

    /* --- Phase 3: input-open the created file — creation evidence --- */
    h = osfind(64, name_tst);
    putstr(" O64 h=");
    puthex2(h);

    /* --- Phase 4: close-all, then random-access open --- */
    osfind_close(0);
    putstr(" CLSALL2");
    h = osfind(192, name_tst);
    putstr(" O192 h=");
    puthex2(h);

    /* --- Phase 5: close-all, then re-open output on the existing file --- */
    osfind_close(0);
    putstr(" CLSALL3");
    {
        uint8_t h2 = osfind(128, name_tst);
        putstr(" O128B h=");
        puthex2(h2);

        /* --- close-specific: ISSUED here (Y=handle per mos-bindings
         * §6.3); effect unverifiable without OSGBPB — recorded gap.
         * If it does NOT release, the handle stays live; no later
         * phase re-opens OSFTST1 (DP uses OSFTST3), so the flow is
         * protected either way. --- */
        osfind_close(h2);
        putstr(" CLS1 h=");
        puthex2(h2);
    }

    /* --- Phase 6: missing file, well-formed name — documented A=0 --- */
    osfind_close(0);
    putstr(" CLSALL4");
    h = osfind(64, name_miss);
    putstr(" MISS h=");
    puthex2(h);

    /* --- Phase 7: final close-all hygiene (clean DFS state) --- */
    osfind_close(0);
    putstr(" CLSALL5");

    /* --- Phase 8 (risky, LAST): armed probes. Install the candidate
     * handler + make BRK trapable (BRK traps only when I=0). --- */
    haddr = (uint16_t)brk_handler;
    brkv[0] = (uint8_t)(haddr & 0xFF);
    brkv[1] = (uint8_t)(haddr >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_cli();

    /* Bad-syntax candidates: empty name, then digit-initial name. */
    hit_pre = brk_hit;
    brk_syn_name = (uint16_t)syn_empty;
    brk_armed = 1;
    h = brk_osfind_syntax(64);
    brk_armed = 0;
    hit_post = brk_hit;
    putstr(" SYN1 h=");
    puthex2(h);
    if (hit_post != hit_pre)
        putstr(" SYN1-BRK");

    hit_pre = brk_hit;
    brk_syn_name = (uint16_t)syn_digit;
    brk_armed = 1;
    h = brk_osfind_syntax(64);
    brk_armed = 0;
    hit_post = brk_hit;
    putstr(" SYN2 h=");
    puthex2(h);
    if (hit_post != hit_pre)
        putstr(" SYN2-BRK");

    /* DP — the run-1 FATAL input (second open of a file with a live
     * handle) reproduced with the rescue protocol. Prep: create
     * OSFTST3, close-all, input-open (clean single-handle state) —
     * then the armed second open (op 192). */
    h = osfind(128, name_tst3);
    putstr(" DP1 h=");
    puthex2(h);
    osfind_close(0);
    h = osfind(64, name_tst3);
    putstr(" DP2 h=");
    puthex2(h);
    hit_pre = brk_hit;
    brk_syn_name = (uint16_t)name_tst3;
    brk_armed = 1;
    h = brk_osfind_syntax(192);     /* THE fatal input, armed */
    brk_armed = 0;
    hit_post = brk_hit;
    putstr(" DP h=");
    puthex2(h);
    if (hit_post != hit_pre)
        putstr(" DP-BRK");          /* BRK fired + handler rescued */
    else
        putstr(" DP-RET");          /* returned with handler installed */

    /* Restore BRKV + I state. No disc operations after the armed
     * phases (a rescue may have left DFS state dirty). */
    brkv[0] = (uint8_t)(brkv0 & 0xFF);
    brkv[1] = (uint8_t)(brkv0 >> 8);
    if ((iflag0 & 0x04) != 0)
        brk_sei();

    putstr(" OSFND-DONE");
    return 0;
}