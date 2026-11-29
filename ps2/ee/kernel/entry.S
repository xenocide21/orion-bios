# Orion PS2 BIOS - EE kernel exception vectors and context switching.
# Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
#
# Every exception (syscall, interrupt, TLB miss...) comes through exc_common.
# A top-level exception (kdepth == 0) saves the interrupted thread's whole
# context into its TCB (cur_ctx); a nested one (a syscall made by an interrupt
# handler or by a syscall implementation) saves onto the current kernel stack.
# The C side then runs with EXL clear and interrupts masked, so syscalls can
# nest, and returns the context to resume.

#include "kernel.h"

	.set	noreorder
	.set	noat

	.section .vec_tlb, "ax"
	.globl	vec_tlb
vec_tlb:
	lui	$k0, %hi(exc_common)
	addiu	$k0, $k0, %lo(exc_common)
	jr	$k0
	nop

	.section .vec_perf, "ax"
vec_perf:
	sync.p
	eret

	.section .vec_debug, "ax"
vec_debug:
	lui	$k0, %hi(exc_common)
	addiu	$k0, $k0, %lo(exc_common)
	jr	$k0
	nop

	.section .vec_common, "ax"
vec_common:
	lui	$k0, %hi(exc_common)
	addiu	$k0, $k0, %lo(exc_common)
	jr	$k0
	nop

	.section .vec_intr, "ax"
vec_intr:
	lui	$k0, %hi(exc_common)
	addiu	$k0, $k0, %lo(exc_common)
	jr	$k0
	nop

	.text

#define SAVE(r)  sq $r, (CTX_GPR + 16 * r)($k0)
#define LOAD(r)  lq $r, (CTX_GPR + 16 * r)($k0)
#define SAVEF(r) swc1 $f##r, (CTX_FPR + 4 * r)($k0)
#define LOADF(r) lwc1 $f##r, (CTX_FPR + 4 * r)($k0)

	.globl	exc_common
exc_common:
	lui	$k1, %hi(kdepth)
	lw	$k1, %lo(kdepth)($k1)
	bnez	$k1, 1f
	nop
	lui	$k0, %hi(cur_ctx)
	b	2f
	lw	$k0, %lo(cur_ctx)($k0)
1:	addiu	$k0, $sp, -(CTX_SIZE + 32)     # nested: a frame below the stack
	srl	$k0, $k0, 4
	sll	$k0, $k0, 4
2:	SAVE(1);  SAVE(2);  SAVE(3);  SAVE(4);  SAVE(5);  SAVE(6);  SAVE(7)
	SAVE(8);  SAVE(9);  SAVE(10); SAVE(11); SAVE(12); SAVE(13); SAVE(14); SAVE(15)
	SAVE(16); SAVE(17); SAVE(18); SAVE(19); SAVE(20); SAVE(21); SAVE(22); SAVE(23)
	SAVE(24); SAVE(25); SAVE(28); SAVE(29); SAVE(30); SAVE(31)
	mfhi	$k1
	sd	$k1, CTX_HI($k0)
	mflo	$k1
	sd	$k1, CTX_LO($k0)
	mfhi1	$k1
	sd	$k1, CTX_HI1($k0)
	mflo1	$k1
	sd	$k1, CTX_LO1($k0)
	mfsa	$k1
	sw	$k1, CTX_SA($k0)
	mfc0	$k1, $14                        # EPC
	sw	$k1, CTX_EPC($k0)
	mfc0	$k1, $12                        # Status, without EXL
	li	$at, ~2
	and	$k1, $k1, $at
	sw	$k1, CTX_STATUS($k0)
	SAVEF(0);  SAVEF(1);  SAVEF(2);  SAVEF(3);  SAVEF(4);  SAVEF(5);  SAVEF(6);  SAVEF(7)
	SAVEF(8);  SAVEF(9);  SAVEF(10); SAVEF(11); SAVEF(12); SAVEF(13); SAVEF(14); SAVEF(15)
	SAVEF(16); SAVEF(17); SAVEF(18); SAVEF(19); SAVEF(20); SAVEF(21); SAVEF(22); SAVEF(23)
	SAVEF(24); SAVEF(25); SAVEF(26); SAVEF(27); SAVEF(28); SAVEF(29); SAVEF(30); SAVEF(31)
	cfc1	$k1, $31
	sw	$k1, CTX_FCR31($k0)

	# kernel stack: the top for a top-level exception, below the frame otherwise
	lui	$t1, %hi(kdepth)
	lw	$t0, %lo(kdepth)($t1)
	bnez	$t0, 3f
	move	$sp, $k0
	lui	$sp, %hi(kstack_top)
	addiu	$sp, $sp, %lo(kstack_top)
3:	addiu	$t0, $t0, 1
	sw	$t0, %lo(kdepth)($t1)
	addiu	$sp, $sp, -32
	move	$a0, $k0
	mfc0	$a1, $13                        # Cause

	# leave exception level with interrupts masked: syscalls may nest
	mfc0	$t1, $12
	li	$t2, ~3                         # EXL, IE
	and	$t1, $t1, $t2
	mtc0	$t1, $12
	sync.p
	lui	$gp, %hi(_gp)
	jal	exception_c
	addiu	$gp, $gp, %lo(_gp)
	move	$a0, $v0

	# resume the context in a0
	.globl	resume_ctx
resume_ctx:
	move	$k0, $a0
	mfc0	$k1, $12                        # back to exception level first
	ori	$k1, $k1, 2
	mtc0	$k1, $12
	sync.p
	lw	$k1, CTX_STATUS($k0)
	ori	$k1, $k1, 2
	mtc0	$k1, $12
	sync.p
	lw	$k1, CTX_EPC($k0)
	mtc0	$k1, $14
	ld	$k1, CTX_HI($k0)
	mthi	$k1
	ld	$k1, CTX_LO($k0)
	mtlo	$k1
	ld	$k1, CTX_HI1($k0)
	mthi1	$k1
	ld	$k1, CTX_LO1($k0)
	mtlo1	$k1
	lw	$k1, CTX_SA($k0)
	mtsa	$k1
	lw	$k1, CTX_FCR31($k0)
	ctc1	$k1, $31
	LOADF(0);  LOADF(1);  LOADF(2);  LOADF(3);  LOADF(4);  LOADF(5);  LOADF(6);  LOADF(7)
	LOADF(8);  LOADF(9);  LOADF(10); LOADF(11); LOADF(12); LOADF(13); LOADF(14); LOADF(15)
	LOADF(16); LOADF(17); LOADF(18); LOADF(19); LOADF(20); LOADF(21); LOADF(22); LOADF(23)
	LOADF(24); LOADF(25); LOADF(26); LOADF(27); LOADF(28); LOADF(29); LOADF(30); LOADF(31)
	LOAD(1);  LOAD(2);  LOAD(3);  LOAD(4);  LOAD(5);  LOAD(6);  LOAD(7)
	LOAD(8);  LOAD(9);  LOAD(10); LOAD(11); LOAD(12); LOAD(13); LOAD(14); LOAD(15)
	LOAD(16); LOAD(17); LOAD(18); LOAD(19); LOAD(20); LOAD(21); LOAD(22); LOAD(23)
	LOAD(24); LOAD(25); LOAD(28); LOAD(29); LOAD(30); LOAD(31)
	sync.l
	sync.p
	eret
	nop

# int call_handler(void *fn, u32 a0, u32 a1, u32 a2)
# Calls a user handler with its own $gp (from call_gp); the kernel's $gp is
# restored after.
	.globl	call_handler
call_handler:
	addiu	$sp, $sp, -32
	sd	$ra, 0($sp)
	sd	$gp, 8($sp)
	lui	$t9, %hi(call_gp)
	lw	$t0, %lo(call_gp)($t9)
	move	$t9, $a0
	move	$a0, $a1
	move	$a1, $a2
	move	$a2, $a3
	jalr	$t9
	move	$gp, $t0
	ld	$ra, 0($sp)
	ld	$gp, 8($sp)
	jr	$ra
	addiu	$sp, $sp, 32

	.section .kstack, "aw", @nobits      # not cleared with .bss (in use then)
	.align	4
	.space	0x4000
	.globl	kstack_top
kstack_top:
	.space	64

# ---- syscall table address at 0x800002F0 / 0x800002F8 -------------------
# Programs read the immediates of these two instructions to find the table
# (ps2sdk GetSyscallHandler, kernel-mode __syscall). Never executed.
	.section .systab_ptr, "ax"
	.set	push
	.set	noreorder
	lui	$k0, %hi(syscall_table)
	nop
	addiu	$k0, $k0, %lo(syscall_table)
	nop
	.set	pop
