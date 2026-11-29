# Orion PS2 BIOS - EELOAD entry (loaded at 0x82000 by the kernel).
# Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
#
# The layout matches the original EELOAD where emulators look at it:
# PCSX2 reads the word at 0x8209C and expects "jal main" there, then
# breaks at main() to start a disc directly. a0/a1 (argc/argv) come from
# the kernel and must reach main untouched.
	.set	noreorder
	.section .start, "ax"
	.globl	_start
_start:
	lui	$gp, %hi(_gp)
	addiu	$gp, $gp, %lo(_gp)
	lui	$t0, %hi(_bss_start)
	addiu	$t0, $t0, %lo(_bss_start)
	lui	$t1, %hi(_bss_end)
	addiu	$t1, $t1, %lo(_bss_end)
1:	sltu	$t2, $t0, $t1
	beqz	$t2, 2f
	nop
	sq	$zero, 0($t0)
	b	1b
	addiu	$t0, $t0, 16
2:	b	3f
	nop
	.org	0x9C
3:	jal	main
	nop
	move	$a0, $v0
	li	$v1, 4                  # Exit
	syscall
	nop
