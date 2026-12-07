/* Orion-CD-Bios main CPU image: boot ROM at $000000, 128 KB */
OUTPUT_ARCH(m68k)
SECTIONS
{
  . = 0;
  .text : { *(.text) }
  .rodata : { *(.rodata) }
  _rom_end = .;
  /DISCARD/ : { *(.comment) *(.note*) *(.data) *(.bss) }
}
ASSERT(_rom_end <= 0x20000, "boot ROM is larger than 128 KB")
