/* BeebCC — BBC Micro linker script (model-b + master128 flat profile +
 * tube-6502 client profile).
 *
 * M0 / PLAN.md §6 portable profile. LOAD BASE IS MANIFEST-GOVERNED (§2:28):
 * the driver passes -Wl,--defsym=__bbc_load_base=<manifest load.base> on
 * every link; the PROVIDE below is the default for direct clang use
 * (model-b convention &1900; master128 manifest declares &E00 — owner
 * directive 2026-12-18; tube-6502 manifest declares &0800 — owner map
 * 2026-12-20; 0006 owner-override note).
 *
 * The exclusive ceiling is MANIFEST-GOVERNED too (M7 WP3): the driver
 * passes -Wl,--defsym=__bbc_display_ceiling=<manifest display.ceiling>;
 * the PROVIDE default &7C00 keeps direct clang use on the model-b MODE 7
 * convention. model-b/master128: &7C00 (unchanged — byte-identical builds,
 * tests/m7-tube/run-m7-tube.sh regression gate). tube-6502: &F800 — for
 * that target the ceiling is the SOFTWARE STACK TOP, not a display
 * boundary (display is host-owned; the client MOS copy starts at &F800 —
 * 0006). The ram region therefore spans load base..ceiling for every
 * target; the .noinit software stack (stack.S, 2 KiB) is placed by the
 * linker after code/data/BSS inside it (worst-case tube position: the
 * 0006 &F000-&F7FF window — see the tube manifest stack.ram note).
 *
 * Zero page: __rc0..__rc31 mapped to &70-&8F via the SDK imag-regs
 * mechanism, with the endpoint assert. No other zero-page allocations: the
 * portable profile has no spare scratch, so the zp region is empty and the
 * compiler's LTO zp allocator is off (-mlto-zp=0, clang.cfg).
 *
 * Output: raw image loadable by a DFS/ADFS at __bbc_load_base (no sim-style
 * header); disk metadata and !BOOT packaging are M1 (tools/). The ELF
 * byproduct (<output>.elf) is emitted automatically for probing.
 */

/* Manifest-governed load base (§2:28): driver --defsym overrides; default
 * = model-b convention &1900 for direct clang use. */
PROVIDE(__bbc_load_base = 0x1900);

/* Manifest-governed exclusive ceiling (M7 WP3): driver --defsym overrides
 * (model-b/master128 &7C00 — unchanged; tube-6502 &F800 = software stack
 * top, display host-owned — 0006). Default = model-b MODE 7 convention
 * &7C00 for direct clang use. */
PROVIDE(__bbc_display_ceiling = 0x7C00);

/* Imaginary (zero-page) registers — PLAN.md §6 portable profile. */
__rc0 = 0x70;
INCLUDE imag-regs.ld
ASSERT(__rc31 == 0x8F, "Inconsistent zero page map: __rc31 must be &8F.")

MEMORY {
    /* No zero page beyond __rc31: empty region by design. Any zp object the
     * runtime tried to place here would fail the link, proving the absence
     * of extra allocations. */
    zp : ORIGIN = __rc31 + 1, LENGTH = 0

    /* Manifest-governed interval: __bbc_load_base..__bbc_display_ceiling
     * exclusive (model-b &1900..&7C00 = 25,344 B; master128 &E00..&7C00 =
     * 28,160 B — owner directive 2026-12-18; tube-6502 &0800..&F800 =
     * 61,440 B = 0xE800 code+data + 0x800 stack — owner map 2026-12-20;
     * 0006). The .noinit
     * software stack (stack.S) is placed inside this region after
     * code/data/BSS. Overflow of this interval fails the link with the
     * failing region and excess bytes reported by lld. */
    ram (rw) : ORIGIN = __bbc_load_base, LENGTH = __bbc_display_ceiling - __bbc_load_base
}

REGION_ALIAS("c_readonly", ram)
REGION_ALIAS("c_writeable", ram)

SECTIONS { INCLUDE c.ld }

/* Raw image: the bytes that load at __bbc_load_base. TRIM(ram) trims the image to the
 * used extent (apple2/c64/cx16 precedent); NOLOAD sections (BSS, .noinit
 * stack) are not part of the load image. */
OUTPUT_FORMAT { TRIM(ram) }