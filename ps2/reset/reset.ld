OUTPUT_ARCH(mips)
ENTRY(_reset)
SECTIONS
{
	.text 0xBFC00000 : { KEEP(*(.reset)) *(.text .text.*) *(.rodata .rodata.*) }
	.rom2000 0xBFC02000 : { KEEP(*(.rom2000)) }
	.data : { *(.data .sdata .bss .sbss) }
	ASSERT(SIZEOF(.data) == 0, "reset code must not use writable data")
	/DISCARD/ : { *(.MIPS.abiflags) *(.reginfo) *(.comment) *(.pdr) *(.gnu.attributes) *(.mdebug*) }
}
