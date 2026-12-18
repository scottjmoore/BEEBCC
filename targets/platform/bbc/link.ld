/* BeebCC — BBC Micro linker script (model-b + master128 flat profile).
 *
 * M0 / PLAN.md §6 portable profile. MODE 7 default profile, display ceiling
 * &7C00. LOAD BASE IS MANIFEST-GOVERNED (§2:28): the driver passes
 * -Wl,--defsym=__bbc_load_base=<manifest load.base> on every link; the
 * PROVIDE below is the default for direct clang use (model-b convention
 * &1900; master128 manifest declares &E00 — owner directive 2026-12-18).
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

/* Imaginary (zero-page) registers — PLAN.md §6 portable profile. */
__rc0 = 0x70;
INCLUDE imag-regs.ld
ASSERT(__rc31 == 0x8F, "Inconsistent zero page map: __rc31 must be &8F.")

MEMORY {
    /* No zero page beyond __rc31: empty region by design. Any zp object the
     * runtime tried to place here would fail the link, proving the absence
     * of extra allocations. */
    zp : ORIGIN = __rc31 + 1, LENGTH = 0

    /* MODE 7 profile: __bbc_load_base..&7BFF inclusive (manifest-governed;
     * model-b &1900 = 25,344 B, master128 &E00 = 28,160 B — owner directive
     * 2026-12-18). Overflow of this interval fails the link with the
     * failing region and excess bytes reported by lld. */
    ram (rw) : ORIGIN = __bbc_load_base, LENGTH = 0x7C00 - __bbc_load_base
}

REGION_ALIAS("c_readonly", ram)
REGION_ALIAS("c_writeable", ram)

SECTIONS { INCLUDE c.ld }

/* Raw image: the bytes that load at __bbc_load_base. TRIM(ram) trims the image to the
 * used extent (apple2/c64/cx16 precedent); NOLOAD sections (BSS, .noinit
 * stack) are not part of the load image. */
OUTPUT_FORMAT { TRIM(ram) }