OUTPUT_ARCH(m68k)
SECTIONS { . = 0x6000; .text : { *(.text) *(.rodata) *(.data) } /DISCARD/ : { *(.comment) *(.note*) } }
