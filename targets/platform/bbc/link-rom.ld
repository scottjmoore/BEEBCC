/* BeebCC — BBC Micro linker script, ROM PROFILE (§13.3 Phase 1; decision
 * 0012 §4: "load base &8000 + header emission — a sibling of the current
 * link.ld disc raw-image configuration"). Target-independent per 0007 (the
 * image FORMAT is the same for every target; code legality NMOS/CMOS stays
 * target-derived per the manifest — §5 allowlist scans apply).
 *
 * The paged-ROM image is a flat 16KB blob mapped &8000-&BFFF when selected
 * (MRM P1:10277; NAUG §17.1): NAUG §17.1 header at offset 0, then code/data.
 * mkrom.py emits the header and places the payload at the header end; this
 * script links the payload at that same base so absolute addresses resolve:
 * the driver passes --defsym=__bbc_load_base=<0x8000 + payload offset> and
 * --defsym=__bbc_display_ceiling=<0xC000> (for the ROM profile the "ceiling"
 * is the ROM-window end &C000 — the manifest MODE-ceiling table governs main
 * RAM only; the ROM window is outside it). The defaults below assume a
 * 16-byte header (the minimum realistic NAUG §17.1 header); the driver ALWAYS
 * overrides with the exact offset computed from the header parameters
 * (tools/mkrom.py header_layout — one source of truth).
 *
 * Script selection: the platform wrapper adds -Tlink.ld automatically (the
 * disc raw-image config); for .rom output the driver stages this file as
 * link.ld in a private directory and passes -Wl,-L<stage> FIRST so the
 * auto-added -Tlink.ld resolves here (user -L paths precede platform ones —
 * measured). Never both scripts in one link: duplicate MEMORY regions error.
 *
 * BANK-AGNOSTIC (decision 0012 §1): nothing here encodes a bank number —
 * the image is placeable in any bank (*SRLOAD 8000 <rom-id>, rom-id 4-7;
 * owner-hardware-facts.md §13.3). The zero page / crt0 / stack structure is
 * the link.ld portable profile unchanged (__rc0..__rc31 = &70-&8F, 2 KiB
 * .noinit software stack, heap disabled).
 */

/* Payload base: driver --defsym override (0x8000 + header end); default =
 * 16-byte-header assumption for direct clang use. */
PROVIDE(__bbc_load_base = 0x8010);

/* ROM-window end (exclusive): driver --defsym override (0xC000); default
 * matches (the image maps &8000-&BFFF = 16KB). */
PROVIDE(__bbc_display_ceiling = 0xC000);

/* Imaginary (zero-page) registers — PLAN.md §6 portable profile (unchanged
 * from link.ld): __rc0..__rc31 at &70-&8F with the endpoint assert. */
__rc0 = 0x70;
INCLUDE imag-regs.ld
ASSERT(__rc31 == 0x8F, "Inconsistent zero page map: __rc31 must be &8F.")

MEMORY {
    /* No zero page beyond __rc31: empty region by design (as link.ld). */
    zp : ORIGIN = __rc31 + 1, LENGTH = 0

    /* The ROM window interval: __bbc_load_base..__bbc_display_ceiling
     * exclusive. The payload (code/data + the .noinit software stack placed
     * by the linker after them) must fit between the header end and &C000;
     * overflow fails the link with the failing region + excess bytes (lld,
     * §6:153 discipline — the driver surfaces it; mkrom.py re-checks the
     * final extent at the read-back gate). */
    ram (rw) : ORIGIN = __bbc_load_base, LENGTH = __bbc_display_ceiling - __bbc_load_base

    /* EPROM-safe sibling (decision 0016 option (a), owner 2026-12-19): with
     * -mrom-workspace=<base>:<size> the driver stages link-rom-ws.ld
     * INSTEAD of this file — the writable sections' VMAs (.data/.bss/stack)
     * move to a main-RAM workspace entirely below the window, so the image
     * carries only ROM-resident bytes and works in an EPROM/socket. This
     * script (own-page layout: writable sections share the window) is
     * SIDEWAYS RAM only (0014 edge case; the driver warns loudly when it
     * stages this file for a .rom build). Two scripts, not one parameterised
     * script: lld rejects overlapping MEMORY regions, so the default cannot
     * alias c_writeable to a region coinciding with ram. */
}

REGION_ALIAS("c_readonly", ram)
REGION_ALIAS("c_writeable", ram)

SECTIONS { INCLUDE c.ld }

/* Raw payload image: the bytes that follow the NAUG §17.1 header at
 * __bbc_load_base. TRIM(ram) trims to the used extent (link.ld precedent);
 * NOLOAD sections (BSS, .noinit stack) are not part of the load image.
 * mkrom.py prepends the header and pads to 16KB (0xFF, blank-EPROM). */
OUTPUT_FORMAT { TRIM(ram) }
