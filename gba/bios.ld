/* Orion GBA BIOS: everything is read-only and lives at $00000000-$00003FFF. */
SECTIONS {
  . = 0;
  .text : { cult/entrypoint.o(.text) *(.text*) *(.rodata*) }
  .data : { *(.data*) *(.bss*) *(COMMON) }
  /DISCARD/ : { *(.ARM.exidx*) *(.ARM.attributes) *(.comment) }
}
ASSERT(SIZEOF(.data) == 0, "the BIOS can't have writable data; use fixed RAM addresses")
ASSERT(SIZEOF(.text) <= 16384, "BIOS larger than 16 KB")
