/* BeebCC — BBC Micro (Model B) provisional linker script.
 *
 * M0 / PLAN.md §6 portable profile. Provisional memory map: MODE 7 default
 * profile, load base &1900, display ceiling &7C00. Validated per-mode
 * manifests arrive in M1 (targets/); do not extend this script beyond the
 * provisional defaults.
 *
 * Zero page: __rc0..__rc31 mapped to &70-&8F via the SDK imag-regs
 * mechanism, with the endpoint assert. No other zero-page allocations: the
 * portable profile has no spare scratch, so the zp region is empty and the
 * compiler's LTO zp allocator is off (-mlto-zp=0, clang.cfg).
 *
 * Output: raw image loadable by a DFS at &1900 (no sim-style header);
 * disk metadata and !BOOT packaging are M1 (tools/). The ELF byproduct
 * (<output>.elf) is emitted automatically for probing.
 */

/* Imaginary (zero-page) registers — PLAN.md §6 portable profile. */
__rc0 = 0x70;
INCLUDE imag-regs.ld
ASSERT(__rc31 == 0x8F, "Inconsistent zero page map: __rc31 must be &8F.")

MEMORY {
    /* No zero page beyond __rc31: empty region by design. Any zp object the
     * runtime tried to place here would fail the link, proving the absence
     * of extra allocations. */
    zp : ORIGIN = __rc31 + 1, LENGTH = 0

    /* Provisional MODE 7 profile: &1900..&7BFF inclusive = 25,344 bytes
     * (PLAN.md §6 table). Overflow of this interval fails the link with the
     * failing region and excess bytes reported by lld. */
    ram (rw) : ORIGIN = 0x1900, LENGTH = 0x7C00 - 0x1900
}

REGION_ALIAS("c_readonly", ram)
REGION_ALIAS("c_writeable", ram)

SECTIONS { INCLUDE c.ld }

/* Raw image: the bytes that load at &1900. TRIM(ram) trims the image to the
 * used extent (apple2/c64/cx16 precedent); NOLOAD sections (BSS, .noinit
 * stack) are not part of the load image. */
OUTPUT_FORMAT { TRIM(ram) }