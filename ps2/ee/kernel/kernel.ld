/* Orion PS2 BIOS - EE kernel layout. Runs from kernel RAM (0x80000000);
 * 0x80074000-0x8007FFFF is left free for ps2sdk's kernel patches. */
OUTPUT_ARCH(mips:5900)
ENTRY(_start)
SECTIONS
{
	. = 0x80000000;
	.vec_tlb    0x80000000 : { KEEP(*(.vec_tlb)) }
	.vec_perf   0x80000080 : { KEEP(*(.vec_perf)) }
	.vec_debug  0x80000100 : { KEEP(*(.vec_debug)) }
	.vec_common 0x80000180 : { KEEP(*(.vec_common)) }
	.vec_intr   0x80000200 : { KEEP(*(.vec_intr)) }
	.systab_ptr 0x800002F0 : { KEEP(*(.systab_ptr)) }
	.systab     0x80000400 (NOLOAD) : { *(.systab) }
	.start      0x80001000 : { KEEP(*(.start)) }
	.text : { *(.text .text.*) }
	.rodata : { *(.rodata .rodata.* .rodata1) }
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
	.kstack (NOLOAD) : { *(.kstack) }
	. = ALIGN(16);
	_end = .;
	ASSERT(_end <= 0x80074000, "kernel overlaps the ps2sdk patch area")
	/DISCARD/ : { *(.MIPS.abiflags) *(.reginfo) *(.comment) *(.pdr) *(.gnu.attributes) }
}
