/* Orion-CD-Bios sub CPU program: loaded into PRG-RAM at $000000 */
OUTPUT_ARCH(m68k)
SECTIONS
{
  . = 0;
  .text : { *(.text) *(.rodata) }
  .bss (NOLOAD) : { *brm.o(.bss) *(COMMON) *(.bss) }
  /DISCARD/ : { *(.comment) *(.note*) *(.data) }
}
/* keep code, data and at least 1 KB of stack below the system area at $5E80 */
ASSERT(_bss_end <= 0x5A00, "sub CPU program runs into its stack / system area")
