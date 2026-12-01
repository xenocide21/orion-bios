/* Orion PS2 BIOS - EE kernel: exception dispatch and the syscall table.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * The table holds plain function pointers, called with the syscall's
 * arguments (a0-a3, t0-t3) and returning v0, like the original. Programs
 * read and patch it: SetSyscall() changes an entry, and the instructions at
 * 0x800002F0/0x800002F8 hold its address (lui/ori), which ps2sdk's
 * GetSyscallHandler() and some games decode. */
#include "kernel.h"

typedef s32 (*rawsys_t)(u32, u32, u32, u32, u32, u32, u32, u32);
u32 syscall_table[256] __attribute__((section(".systab")));
ctx_t *cur_ctx;
static u8 unhandled_seen[32];
int kdepth;
void *call_gp;

extern s32 sys_SetAlarm();
extern s32 sys_ReleaseAlarm();
#define sys_SetAlarm_ sys_SetAlarm
#define sys_ReleaseAlarm_ sys_ReleaseAlarm

static s32 sys_unhandled(void)
{
	return -1;
}

void sys_set(int n, void *f)
{
	syscall_table[n & 0xFF] = (u32)f;
}

/* ---- exception entry from entry.S ---------------------------------------- */
ctx_t *exception_c(ctx_t *c, u32 cause)
{
	u32 code = (cause >> 2) & 31;
	if (code == 8) {                                   /* syscall */
		s32 n = (s32)REG32(c, R_V1);
		u32 idx = (u32)(n < 0 ? -n : n) & 0xFF;
		rawsys_t fn = (rawsys_t)syscall_table[idx];
		s32 r;
		c->epc += 4;
		if (!fn) {
			/* An empty slot: someone wrote 0 into the table. Say how much
			 * of it is gone (a program overwriting kernel memory shows as
			 * many zeroed slots), and keep the alarm calls working. */
			int i, zero = 0;
			for (i = 0; i < 256; i++)
				zero += !syscall_table[i];
			kprintf("# kernel: syscall %d slot is empty (called at %x; %d empty slots)\n", n, c->epc - 4, zero);
			if (idx >= 0xFC) {
				syscall_table[idx] = (u32)(idx < 0xFE ? (void *)sys_SetAlarm_ : (void *)sys_ReleaseAlarm_);
				fn = (rawsys_t)syscall_table[idx];
			} else
				fn = (rawsys_t)sys_unhandled;
		}
		/* Syscall 8, once a kernel patch has installed it, is the
		 * patch's ResumeIntrDispatch: the end of a user-mode callback
		 * started from a patched interrupt handler. It never returns
		 * here: it jumps back into that handler, which is still inside
		 * the interrupt this kernel is handling. Drop this level now. */
		if (idx == 8 && fn != (rawsys_t)sys_unhandled)
			kdepth--;
		/* diagnostics: name the first call to each syscall this kernel lacks */
		if (fn == (rawsys_t)sys_unhandled && !(unhandled_seen[idx >> 3] & (1 << (idx & 7)))) {
			unhandled_seen[idx >> 3] |= 1 << (idx & 7);
			kprintf("# kernel: syscall %d not implemented (called from %x, a0 %x)\n", n, REG32(c, R_RA),
			        ARG(c, 0));
		}
		r = fn(ARG(c, 0), ARG(c, 1), ARG(c, 2), ARG(c, 3),
		       ARGT(c, 0), ARGT(c, 1), ARGT(c, 2), ARGT(c, 3));
		SETRET(c, r);
	} else if (code == 0) {                            /* interrupt */
		interrupt_dispatch();
	} else {
		u32 badv;
		__asm__ volatile("mfc0 %0, $8" : "=r"(badv));
		kprintf("# EE exception %d at %x (badvaddr %x, ra %x, thread %d)\n", code,
		        c->epc, badv, REG32(c, R_RA), current - threads);
		kprintf("#   a0 %x a1 %x a2 %x a3 %x  v0 %x v1 %x  sp %x gp %x  status %x\n", ARG(c, 0), ARG(c, 1),
		        ARG(c, 2), ARG(c, 3), REG32(c, R_V0), REG32(c, R_V1), REG32(c, R_SP), REG32(c, R_GP), c->status);
		kpanic("unhandled exception");
	}
	kdepth--;
	if (kdepth == 0)
		return schedule();
	return c;
}

/* ---- misc syscalls ---------------------------------------------------------- */
/* Settings before OSDSYS picks a region (fast boot): English, OSD version 2, US Eastern time;
 * ConfigParam2 says MM/DD/YYYY, 12-hour clock, version 2, English. OSDSYS overwrites both. */
static u32 osd_config = 1u << 4 | 2u << 13 | 1u << 16 | ((u32)-300 & 0x7FF) << 21;
static u8 osd_config2[128] = { 0, 1 << 6 | 1 << 5, 2, 1 };

static s32 sys_SetOsdConfigParam(u32 *p) { if (p) osd_config = *p; return 0; }
static s32 sys_GetOsdConfigParam(u32 *p) { if (p) *p = osd_config; return 0; }
/* ConfigParam2 is a 128-byte area; an access running past its end is cut short there. */
static u32 osd_config2_span(int size, int offset)
{
	if (size <= 0 || offset < 0 || offset >= (int)sizeof(osd_config2))
		return 0;
	if (offset + size > (int)sizeof(osd_config2))
		size = sizeof(osd_config2) - offset;
	return (u32)size;
}
static s32 sys_SetOsdConfigParam2(u8 *p, int size, int offset)
{
	u32 n = osd_config2_span(size, offset);
	if (p && n)
		kmemcpy(osd_config2 + offset, p, n);
	return 0;
}
static s32 sys_GetOsdConfigParam2(u8 *p, int size, int offset)
{
	u32 n = osd_config2_span(size, offset);
	if (p && n)
		kmemcpy(p, osd_config2 + offset, n);
	return 0;
}

static s32 sys_FlushCache(int mode)
{
	if (mode == 0)
		flush_dcache();
	else if (mode == 2)
		flush_icache();
	else if (mode == 1) {
		flush_dcache();
	}
	return 0;
}

static s32 sys_GetMemorySize(void) { return 0x02000000; }
static s32 sys_MachineType(void) { return 0; }
/* Kernel patches (the alarm patch libraries install) address the original
 * kernel's tables by index: 0x00-0xFF are syscalls, 0x120-0x12F the
 * kernel-level INTC handler slots ("0x12C: INTC 12, TIM3"). Anything else
 * points at the original kernel's internals, which this one doesn't have. */
static s32 sys_SetSyscall(int n, void *f)
{
	static int logged;
	if (logged < 24) {
		logged++;
		kprintf("# kernel: SetSyscall(%x, %x)\n", n, (u32)f);
	}
	if (n >= 0 && n < 0x100) {
		/* the alarm slots must never be left empty (see exception_c) */
		if (!f && n >= 0xFC)
			f = n < 0xFE ? (void *)sys_SetAlarm : (void *)sys_ReleaseAlarm;
		sys_set(n, f);
	}
	else if (n >= 0x120 && n < 0x130)
		intc_set_khandler(n - 0x120, f), kprintf("# kernel patch: INTC %d handler %x\n", n - 0x120, (u32)f);
	else
		kprintf("# SetSyscall(%x) ignored\n", n);
	return 0;
}
static s32 sys_Copy(void *d, const void *s, int n)
{
	static int logged;
	if (logged < 24) {
		logged++;
		kprintf("# kernel: kernel copy %x <- %x, %d bytes\n", (u32)d, (u32)s, n);
	}
	/* never let a copy wipe this kernel's own syscall table */
	if ((u32)d < (u32)syscall_table + sizeof(syscall_table) && (u32)d + n > (u32)syscall_table)
		kprintf("# kernel: that copy overlaps the syscall table\n");
	kmemcpy(d, s, n);
	return 0;
}
static s32 sys_GetEntryAddress(int n)
{
	if (n >= 0x120 && n < 0x130)
		return (s32)intc_get_khandler(n - 0x120);
	return syscall_table[n & 0xFF];
}
static s32 sys_KSeg0(int mode) { (void)mode; return 0; }
static s32 sys_EnableCache(int c) { (void)c; return 0; }
static s32 sys_DisableCache(int c) { (void)c; return 0; }
static s32 sys_print(const char *fmt, u32 a1, u32 a2, u32 a3)
{
	if (fmt)
		kprintf(fmt, a1, a2, a3);
	return 0;
}
static s32 sys_Deci2Call(void) { return -1; }
static s32 sys_PSMode(void) { return 0; }
static s32 sys_SetMemoryMode(void) { return 0; }
static s32 sys_GetMemoryMode(void) { return 0; }

static s32 sys_GetCop0(int reg)
{
	u32 v = 0;
	switch (reg & 31) {
#define C0(n) case n: __asm__ volatile("mfc0 %0, $" #n : "=r"(v)); break;
	C0(0) C0(1) C0(2) C0(3) C0(4) C0(5) C0(6) C0(8) C0(9) C0(10) C0(11) C0(12)
	C0(13) C0(14) C0(15) C0(16) C0(23) C0(24) C0(25) C0(30)
#undef C0
	}
	return v;
}

static s32 sys_CpuConfig(int c) { (void)c; return 0; }

static s32 sys_PutTLBEntry(u32 mask, u32 hi, u32 lo0, u32 lo1)
{
	u32 idx;
	__asm__ volatile(
		"mtc0 %1, $5\n mtc0 %2, $10\n mtc0 %3, $2\n mtc0 %4, $3\n sync.p\n"
		"tlbwr\n sync.p\n tlbp\n sync.p\n mfc0 %0, $0\n"
		: "=r"(idx) : "r"(mask), "r"(hi), "r"(lo0), "r"(lo1));
	return idx;
}

void set_tlb_entry(u32 i, u32 mask, u32 hi, u32 lo0, u32 lo1);
static s32 sys_SetTLBEntry(u32 i, u32 mask, u32 hi, u32 lo0, u32 lo1)
{
	set_tlb_entry(i, mask, hi, lo0, lo1);
	return i;
}

static s32 sys_GetTLBEntry(u32 i, u32 *mask, u32 *hi, u32 *lo0, u32 *lo1)
{
	u32 m, h, l0, l1;
	__asm__ volatile(
		"mtc0 %4, $0\n sync.p\n tlbr\n sync.p\n"
		"mfc0 %0, $5\n mfc0 %1, $10\n mfc0 %2, $2\n mfc0 %3, $3\n"
		: "=r"(m), "=r"(h), "=r"(l0), "=r"(l1) : "r"(i));
	if (mask) *mask = m;
	if (hi) *hi = h;
	if (lo0) *lo0 = l0;
	if (lo1) *lo1 = l1;
	return i;
}

static s32 sys_ProbeTLBEntry(u32 hi, u32 *mask, u32 *lo0, u32 *lo1)
{
	s32 idx;
	__asm__ volatile("mtc0 %1, $10\n sync.p\n tlbp\n sync.p\n mfc0 %0, $0\n" : "=r"(idx) : "r"(hi));
	if (idx < 0)
		return -1;
	return sys_GetTLBEntry(idx, mask, 0, lo0, lo1);
}

static s32 sys_InitTLB(void) { init_tlb(); return 0; }

/* the thread/sema/etc. implementations live in their own files */
#define EXT(n) extern s32 n()
EXT(sys_CreateThread); EXT(sys_DeleteThread); EXT(sys_StartThread); EXT(sys_ExitThread);
EXT(sys_ExitDeleteThread); EXT(sys_TerminateThread); EXT(sys_DisableDispatchThread);
EXT(sys_EnableDispatchThread); EXT(sys_ChangeThreadPriority); EXT(sys_RotateThreadReadyQueue);
EXT(sys_ReleaseWaitThread); EXT(sys_GetThreadId); EXT(sys_ReferThreadStatus); EXT(sys_SleepThread);
EXT(sys_WakeupThread); EXT(sys_CancelWakeupThread); EXT(sys_SuspendThread); EXT(sys_ResumeThread);
EXT(sys_SetupThread); EXT(sys_SetupHeap); EXT(sys_EndOfHeap); EXT(sys_CreateSema);
EXT(sys_DeleteSema); EXT(sys_SignalSema); EXT(sys_WaitSema); EXT(sys_PollSema);
EXT(sys_ReferSemaStatus);
EXT(sys_AddIntcHandler); EXT(sys_RemoveIntcHandler); EXT(sys_AddDmacHandler);
EXT(sys_RemoveDmacHandler); EXT(sys_EnableIntc); EXT(sys_DisableIntc); EXT(sys_EnableDmac);
EXT(sys_DisableDmac); EXT(sys_SetAlarm); EXT(sys_ReleaseAlarm); EXT(sys_EnableIntcHandler);
EXT(sys_DisableIntcHandler); EXT(sys_EnableDmacHandler); EXT(sys_DisableDmacHandler);
EXT(sys_SetVSyncFlag); EXT(sys_GsGetIMR); EXT(sys_GsPutIMR); EXT(sys_SetGsCrt);
EXT(sys_GetGsHParam); EXT(sys_GetGsVParam); EXT(sys_SetGsHParam); EXT(sys_SetGsVParam);
EXT(sys_GetGsDxDyOffset);
EXT(sys_SifDmaStat); EXT(sys_SifSetDma); EXT(sys_SifSetDChain); EXT(sys_SifSetReg);
EXT(sys_SifGetReg); EXT(sys_SifStopDma);
EXT(sys_ResetEE); EXT(sys_Exit); EXT(sys_LoadExecPS2); EXT(sys_ExecPS2); EXT(sys_ExecOSD);
EXT(sys_SetVTLBRefillHandler); EXT(sys_SetVCommonHandler); EXT(sys_SetVInterruptHandler);
EXT(sys_Interrupt2Iop); EXT(sys_AddSbusIntcHandler); EXT(sys_RemoveSbusIntcHandler);
EXT(sys_SetCPUTimerHandler); EXT(sys_SetCPUTimer); EXT(sys_SetPgifHandler);

void syscalls_init(void)
{
	int i;
	for (i = 0; i < 256; i++)
		syscall_table[i] = (u32)sys_unhandled;

	sys_set(0x01, sys_ResetEE);
	sys_set(0x02, sys_SetGsCrt);
	sys_set(0x04, sys_Exit);
	sys_set(0x06, sys_LoadExecPS2);
	sys_set(0x07, sys_ExecPS2);
	sys_set(0x0A, sys_AddSbusIntcHandler);
	sys_set(0x0B, sys_RemoveSbusIntcHandler);
	sys_set(0x0C, sys_Interrupt2Iop);
	sys_set(0x0D, sys_SetVTLBRefillHandler);
	sys_set(0x0E, sys_SetVCommonHandler);
	sys_set(0x0F, sys_SetVInterruptHandler);
	sys_set(0x10, sys_AddIntcHandler);
	sys_set(0x11, sys_RemoveIntcHandler);
	sys_set(0x12, sys_AddDmacHandler);
	sys_set(0x13, sys_RemoveDmacHandler);
	sys_set(0x14, sys_EnableIntc);
	sys_set(0x15, sys_DisableIntc);
	sys_set(0x16, sys_EnableDmac);
	sys_set(0x17, sys_DisableDmac);
	sys_set(0x18, sys_SetAlarm);
	sys_set(0x19, sys_ReleaseAlarm);
	sys_set(0x1A, sys_EnableIntc);
	sys_set(0x1B, sys_DisableIntc);
	sys_set(0x1C, sys_EnableDmac);
	sys_set(0x1D, sys_DisableDmac);
	sys_set(0x1E, sys_SetAlarm);
	sys_set(0x1F, sys_ReleaseAlarm);
	sys_set(0x20, sys_CreateThread);
	sys_set(0x21, sys_DeleteThread);
	sys_set(0x22, sys_StartThread);
	sys_set(0x23, sys_ExitThread);
	sys_set(0x24, sys_ExitDeleteThread);
	sys_set(0x25, sys_TerminateThread);
	sys_set(0x26, sys_TerminateThread);
	sys_set(0x27, sys_DisableDispatchThread);
	sys_set(0x28, sys_EnableDispatchThread);
	sys_set(0x29, sys_ChangeThreadPriority);
	sys_set(0x2A, sys_ChangeThreadPriority);
	sys_set(0x2B, sys_RotateThreadReadyQueue);
	sys_set(0x2C, sys_RotateThreadReadyQueue);
	sys_set(0x2D, sys_ReleaseWaitThread);
	sys_set(0x2E, sys_ReleaseWaitThread);
	sys_set(0x2F, sys_GetThreadId);
	sys_set(0x30, sys_ReferThreadStatus);
	sys_set(0x31, sys_ReferThreadStatus);
	sys_set(0x32, sys_SleepThread);
	sys_set(0x33, sys_WakeupThread);
	sys_set(0x34, sys_WakeupThread);
	sys_set(0x35, sys_CancelWakeupThread);
	sys_set(0x36, sys_CancelWakeupThread);
	sys_set(0x37, sys_SuspendThread);
	sys_set(0x38, sys_SuspendThread);
	sys_set(0x39, sys_ResumeThread);
	sys_set(0x3A, sys_ResumeThread);
	sys_set(0x3C, sys_SetupThread);
	sys_set(0x3D, sys_SetupHeap);
	sys_set(0x3E, sys_EndOfHeap);
	sys_set(0x40, sys_CreateSema);
	sys_set(0x41, sys_DeleteSema);
	sys_set(0x42, sys_SignalSema);
	sys_set(0x43, sys_SignalSema);
	sys_set(0x44, sys_WaitSema);
	sys_set(0x45, sys_PollSema);
	sys_set(0x46, sys_PollSema);
	sys_set(0x47, sys_ReferSemaStatus);
	sys_set(0x48, sys_ReferSemaStatus);
	sys_set(0x49, sys_DeleteSema);
	sys_set(0x4A, sys_SetOsdConfigParam);
	sys_set(0x4B, sys_GetOsdConfigParam);
	sys_set(0x4C, sys_GetGsHParam);
	sys_set(0x4D, sys_GetGsVParam);
	sys_set(0x4E, sys_SetGsHParam);
	sys_set(0x4F, sys_SetGsVParam);
	sys_set(0x55, sys_PutTLBEntry);
	sys_set(0x56, sys_SetTLBEntry);
	sys_set(0x57, sys_GetTLBEntry);
	sys_set(0x58, sys_ProbeTLBEntry);
	sys_set(0x5A, sys_Copy);
	sys_set(0x5B, sys_GetEntryAddress);
	sys_set(0x5C, sys_EnableIntcHandler);
	sys_set(0x5D, sys_DisableIntcHandler);
	sys_set(0x5E, sys_EnableDmacHandler);
	sys_set(0x5F, sys_DisableDmacHandler);
	sys_set(0x60, sys_KSeg0);
	sys_set(0x61, sys_EnableCache);
	sys_set(0x62, sys_DisableCache);
	sys_set(0x63, sys_GetCop0);
	sys_set(0x64, sys_FlushCache);
	sys_set(0x66, sys_CpuConfig);
	sys_set(0x67, sys_GetCop0);
	sys_set(0x68, sys_FlushCache);
	sys_set(0x6A, sys_CpuConfig);
	sys_set(0x6B, sys_SifStopDma);
	sys_set(0x6C, sys_SetCPUTimerHandler);
	sys_set(0x6D, sys_SetCPUTimer);
	sys_set(0x6E, sys_SetOsdConfigParam2);
	sys_set(0x6F, sys_GetOsdConfigParam2);
	sys_set(0x70, sys_GsGetIMR);
	sys_set(0x71, sys_GsPutIMR);
	sys_set(0x72, sys_SetPgifHandler);
	sys_set(0x73, sys_SetVSyncFlag);
	sys_set(0x74, sys_SetSyscall);
	sys_set(0x75, sys_print);
	sys_set(0x76, sys_SifDmaStat);
	sys_set(0x77, sys_SifSetDma);
	sys_set(0x78, sys_SifSetDChain);
	sys_set(0x79, sys_SifSetReg);
	sys_set(0x7A, sys_SifGetReg);
	sys_set(0x7B, sys_ExecOSD);
	sys_set(0x7C, sys_Deci2Call);
	sys_set(0x7D, sys_PSMode);
	sys_set(0x7E, sys_MachineType);
	sys_set(0x7F, sys_GetMemorySize);
	sys_set(0x80, sys_GetGsDxDyOffset);
	sys_set(0x82, sys_InitTLB);
	sys_set(0x85, sys_SetMemoryMode);
	sys_set(0x86, sys_GetMemoryMode);
	/* where the alarm patch puts its SetAlarm/ReleaseAlarm: work even
	 * when a program skips the patch */
	sys_set(0xFC, sys_SetAlarm);
	sys_set(0xFD, sys_SetAlarm);
	sys_set(0xFE, sys_ReleaseAlarm);
	sys_set(0xFF, sys_ReleaseAlarm);
}
