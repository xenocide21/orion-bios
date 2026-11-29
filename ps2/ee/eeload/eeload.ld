OUTPUT_ARCH(mips:5900)
ENTRY(_start)
SECTIONS
{
	.start 0x00082000 : { KEEP(*(.start)) }
	.text : { *(.text .text.*) }
	.rodata : { *(.rodata .rodata.*) }
	.data : { *(.data .data.*) }
	. = ALIGN(16);
	_gp = . + 0x7FF0;
	.sdata : { *(.sdata .sdata.*) }
	. = ALIGN(16);
	_bss_start = .;
	.sbss (NOLOAD) : { *(.sbss .sbss.* .scommon) }
	.bss (NOLOAD) : { *(.bss .bss.* COMMON) }
	. = ALIGN(16);
	_bss_end = .;
	ASSERT(_bss_end <= 0x000A0000, "EELOAD too large")
	/DISCARD/ : { *(.MIPS.abiflags) *(.reginfo) *(.comment) *(.pdr) *(.gnu.attributes) }
}
