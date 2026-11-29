# Orion PS2 BIOS - IOPBOOT entry. Copyright (c) 2026 Frank Gallucci - MIT License
#
# Entered at the first byte of the IOPBOOT file in ROM, both from the reset
# code and from MODLOAD when the IOP reboots (it calls the file's start as
# a function): a0 = RAM size in MB, a1 = boot mode (0 hard, 1 soft,
# 2 update with a command line), a2 = command line. This stub runs from
# ROM, copies the image to its link address in RAM and continues there.
	.set	noreorder
	.set	noat
	.section .start, "ax"
	.globl	_start
_start:
	mtc0	$zero, $12
	bal	1f                      # ra = address of 1: (in ROM)
	nop
1:	addiu	$t0, $ra, -12           # t0 = image start in ROM
	lui	$t1, %hi(_start)        # t1 = image start in RAM
	addiu	$t1, $t1, %lo(_start)
	lui	$t2, %hi(_image_end)
	addiu	$t2, $t2, %lo(_image_end)
2:	lw	$t3, 0($t0)
	addiu	$t0, $t0, 4
	sw	$t3, 0($t1)
	addiu	$t1, $t1, 4
	sltu	$t4, $t1, $t2
	bnez	$t4, 2b
	nop
	lui	$t0, %hi(entry)
	addiu	$t0, $t0, %lo(entry)
	jr	$t0
	nop

entry:
	lui	$sp, %hi(_stack_top)
	addiu	$sp, $sp, %lo(_stack_top)
	lui	$gp, %hi(_gp)
	addiu	$gp, $gp, %lo(_gp)
	lui	$t0, %hi(_bss_start)
	addiu	$t0, $t0, %lo(_bss_start)
	lui	$t1, %hi(_bss_end)
	addiu	$t1, $t1, %lo(_bss_end)
3:	sltu	$t2, $t0, $t1
	beqz	$t2, 4f
	nop
	sw	$zero, 0($t0)
	b	3b
	addiu	$t0, $t0, 4
4:	j	iopboot_main            # a0-a2 still hold the arguments
	nop
