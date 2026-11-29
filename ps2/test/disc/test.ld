OUTPUT_ARCH(mips:5900)
ENTRY(_start)
/* Two program segments, like many retail programs: a tiny one holding the
 * entry stub, then the program 48 KB further up. The second starts inside
 * the loader's first read chunk, which LOADFILE must handle. */
PHDRS
{
	stub PT_LOAD;
	main PT_LOAD;
}
SECTIONS
{
	.start 0x00200000 : { KEEP(*(.start)) } :stub
	.text 0x0020C000 : { *(.text .text.*) } :main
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
	ASSERT(_bss_end <= 0x01E00000, "test program too large")
	/DISCARD/ : { *(.MIPS.abiflags) *(.reginfo) *(.comment) *(.pdr) *(.gnu.attributes) }
}
