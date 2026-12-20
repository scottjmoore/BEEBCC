/* BeebCC — shadow screen API (Master 128; PLAN §8 M5 note 2 + §8:199,
 * m5-plan D5). LYNNE: the 20 KiB shadow RAM at &3000-&7FFF.
 *
 * DESIGN AUTHORITY (documented, owner-supplied source — this closes the
 * shadow documentation gap; runtime testing CONFIRMS against MOS 3.20 on
 * both emulators, it does not discover):
 *   - ACCCON &FE34 bits (MRM Part 1 F.2-2/F.2-3, ~:9182/:10047;
 *     NAUG:6920-7030; ARM:1136-1190; recon §4):
 *       D=bit0 CRTC displays LYNNE (display side ONLY — CPU access
 *             is unaffected by D);
 *       E=bit1 VDU-driver-region (&C000-&DFFF code) accesses to
 *             &3000-&7FFF go to shadow instead of main;
 *       X=bit2 ALL &3000-&7FFF CPU accesses redirected to shadow;
 *       Y=bit3 HAZEL 8K private RAM paged over &C000-&DFFF (VDU driver
 *             code accessible when Y clear).
 *   - *SHADOW / OSBYTE &72 (MRM Part 1 C.5 ~:1236-1256, D.2-31 ~:2791):
 *     shadow mode ON (X=0) => MOS uses shadow RAM for the display on
 *     subsequent mode changes regardless of mode number (Model B+ style);
 *     OFF (X=1..255) => MOS selects main (modes 0-7) vs shadow (modes
 *     128-135) by mode number. Default: OFF (main map for 0-7).
 *   - OSBYTE &EF (MRM Part 1 D.2-78 ~:4853): read *SHADOW state.
 *     Entry X=0,Y=255; exit X=0 => shadow mode ON, X<>0 => OFF.
 *     CAVEAT (recon §4/§7-5): MOS 1.2 always returns 0 there — this
 *     profile pins MOS 3.20 (manifest mos=3.20; runner verifies ROM
 *     hashes), so &EF is valid in the supported configuration.
 *   - OSBYTE &6C (MRM Part 1 D.2-30 ~:2709): X=1 pages shadow into the
 *     main map (immediate, CPU-visible); X=0 pages main back.
 *   - OSBYTE &70/&71 (MRM Part 1 D.2-31 ~:2752-2790): VDU-driver write
 *     target / CRTC display target; X=0 per-mode default, 1 main, 2
 *     shadow; exit X = old setting. Independent of each other => the
 *     display/CPU-access separation (PLAN §8:199) is three independent
 *     knobs: &6C (CPU mapping), &70 (VDU write), &71/D (display).
 *   - Switching skeleton: MRM Part 1 E.4-8 (~:8560-8585) — preserve the
 *     memory map (LDA &FE34/PHA), switch, restore (PLA/AND/TSB). The MRM
 *     pattern uses TRB/TSB — CMOS-only instructions EXCLUDED from this
 *     target's cpu.list (manifest: NMOS subset). The NMOS-legal
 *     equivalents below preserve the documented semantics exactly for
 *     the fixed single-bit masks the pattern uses.
 *
 * SWITCHING CONSTRAINT (PLAN §8 M5 note 2 — binding):
 *   The switching routine, its callees, the active stack, data and
 *   interrupt dependencies must be accessible THROUGHOUT the transition.
 *   Consequences for callers (the API cannot enforce placement — the
 *   linker script owns it):
 *     - the hardware stack &0100-&01FF and zero page &0000-&00FF (only
 *       __rc0..__rc31 = &70-&8F) are always outside &3000-&7FFF: OK;
 *     - routine code, callees and any data MUST live below &3000 (the
 *       master128 profile loads at &1900; the manifest declares LYNNE
 *       "display-shadow, never app data in this profile"); tests assert
 *       symbol placement per fixture;
 *     - no function here calls MOS or touches anything inside
 *       &3000-&7FFF except the ACCCON register itself;
 *     - interrupt exposure: the ACCCON RMW writes back the upper bits
 *       exactly as read (IRR included). The RMW is IRQ-ATOMIC: guarded
 *       by PHP/SEI ... PLP in bbc_sh_acccon_clear/set (review fix
 *       2026-12-19 — PLP restores the caller's I-flag, NMOS-legal), so
 *       an IRQ between load and store cannot clobber ACCCON.
 *
 * CONVENTIONS (lib.h): C99 freestanding; no heap; no stdio; 8-bit
 * volatile register access only; no static data (nothing to place).
 */
#ifndef BBC_SHADOW_H
#define BBC_SHADOW_H

#include <stdint.h>

/* Geometry (manifest memory.decl.lynne = 0x3000-0x7FFF). */
#define BBC_SH_BASE   0x3000u   /* LYNNE window start (variable per mode) */
#define BBC_SH_SIZE   20480u    /* 20 KiB: &3000-&7FFF */
#define BBC_SH_TOP    (BBC_SH_BASE + BBC_SH_SIZE - 1u) /* 0x7FFF */

/* ACCCON &FE34 Master bits (MRM Part 1 F.2-2). */
#define BBC_SH_ACCCON 0xFE34u
#define BBC_SH_BIT_D  0x01u     /* CRTC displays shadow (display only) */
#define BBC_SH_BIT_E  0x02u     /* VDU-driver-region access redirect */
#define BBC_SH_BIT_X  0x04u     /* all &3000-&7FFF CPU access redirect */
#define BBC_SH_BIT_Y  0x08u     /* HAZEL &C000-&DFFF paged over VDU area */
#define BBC_SH_BITS   0x0Fu     /* the four Master shadow bits */

/* Error returns (checked API; on error NO state is changed). */
enum {
    BBC_SH_OK   =  0,
    BBC_SH_EARG = -1   /* argument outside the documented domain */
};

/* ---- ACCCON direct access (independent assembly-reference level) --------
 * NMOS-legal equivalents of the MRM E.4-8 TRB/TSB pattern (TRB/TSB are
 * CMOS-only; manifest cpu.list excludes them):
 *   TRB m, A (clear bits): M <- M & ~A   => LDA m / AND #~A / STA m
 *   TSB m, A (set bits):   M <- M | A    => LDA m / ORA  A  / STA m
 * Each is a read-modify-write of the FULL byte: upper bits (ITU/IFJ/TST/
 * IRR) are written back exactly as read — same exposure as the
 * documented pattern. */
uint8_t bbc_sh_acccon(void);
void    bbc_sh_acccon_clear(uint8_t mask); /* M &= ~mask (TRB equiv) */
void    bbc_sh_acccon_set(uint8_t mask);   /* M |=  mask (TSB equiv) */

/* ---- MOS shadow controls (documented calls above) ---------------------- */

/* Gates on MOS version FIRST: OSBYTE &00 (X=1) returns the version
 * enumeration in X — X >= 3 (OS 3.2/3.5 Master) is shadow-capable;
 * on MOS 1.20 (X < 3) there is no shadow hardware/API and &EF would
 * return 0 (a false ON), so the function safely returns 0 instead.
 * Then OSBYTE &EF (entry X=0, Y=255) reads the *SHADOW state: exit
 * X=0 => shadow ON (1), X<>0 => OFF (0). BBC_SH_EARG is never
 * returned. */
uint8_t bbc_sh_mode_on(void);

/* OSBYTE &72 — set *SHADOW state (on=1 => X=0 shadow ON; on=0 => X=1
 * OFF). Affects SUBSEQUENT mode changes only; does not re-map the
 * current screen. */
void bbc_sh_set_mode_on(uint8_t on);

/* OSBYTE &6C — page shadow (on=1, X=1) into / main (on=0) over the main
 * map &3000-&7FFF. IMMEDIATE: CPU accesses to &3000-&7FFF see shadow
 * while paged in. Display (D) is untouched. */
void bbc_sh_page(uint8_t on);

/* OSBYTE &70 — VDU-driver write target until the next mode change:
 * sel=0 per-mode default, 1 main map, 2 shadow. Returns the OLD
 * setting (0/1/2) in X per MRM D.2-31; BBC_SH_EARG for sel > 2 (no
 * call made). */
uint8_t bbc_sh_vdu_sel(uint8_t sel);

/* OSBYTE &71 — CRTC display target (immediate): sel=0 per-mode default,
 * 1 main map, 2 shadow (= ACCCON D bit via MOS). Returns the OLD
 * setting; BBC_SH_EARG for sel > 2 (no call made). */
uint8_t bbc_sh_disp_sel(uint8_t sel);

#endif /* BBC_SHADOW_H */
