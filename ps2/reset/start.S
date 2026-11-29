# Orion PS2 BIOS - reset entry, shared by the EE and the IOP.
# Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
#
# Both processors start here at 0xBFC00000. COP0 PRId tells them apart:
# the EE (R5900) reports implementation 0x2E, the IOP (R3000A) does not.
# This code is built for MIPS I so both can run it.
	.set	noreorder
	.set	noat
	.section .reset, "ax"
	.globl	_reset
_reset:
	mtc0	$zero, $12              # Status: interrupts off (BEV stays as reset set it)
	nop
	mfc0	$t0, $15                # PRId
	nop
	srl	$t0, $t0, 8
	andi	$t0, $t0, 0xFF
	li	$t1, 0x2E
	bne	$t0, $t1, 1f
	nop
	# EE: stack in uncached main RAM, 2 MB up
	lui	$sp, 0xA020
	j	ee_reset
	nop
1:	# IOP: stack in uncached IOP RAM, 64 KB up
	lui	$sp, 0xA001
	j	iop_reset
	nop
