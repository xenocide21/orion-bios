OUTPUT_ARCH(m68k)
SECTIONS { . = 0xFF0000; .text : { *(.text) *(.rodata) } /DISCARD/ : { *(.comment) *(.note*) } }
