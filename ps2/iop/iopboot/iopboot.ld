OUTPUT_ARCH(mips)
ENTRY(_start)
SECTIONS
{
	.text 0x001C0000 : { KEEP(*(.start)) *(.text .text.*) *(.rodata .rodata.*) *(.data .data.*) }
	. = ALIGN(16);
	_gp = . + 0x7FF0;
	.sdata : { *(.sdata .sdata.*) }
	_image_end = ALIGN(4);
	. = ALIGN(16);
	_bss_start = .;
	.bss (NOLOAD) : { *(.sbss .sbss.* .bss .bss.* COMMON) }
	. = ALIGN(16);
	_bss_end = .;
	. = . + 0x2000;
	_stack_top = .;
	/DISCARD/ : { *(.MIPS.abiflags) *(.reginfo) *(.comment) *(.pdr) *(.gnu.attributes) *(.mdebug*) }
}
