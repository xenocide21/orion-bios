/* Orion PS2 BIOS - EE kernel: interrupt handlers, alarms, vsync flag.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * INTC and DMAC handlers are kept in per-cause chains. A handler is called as
 * handler(cause, arg) with its own $gp; a negative return value stops the
 * chain. Alarms run on timer 3, counting horizontal blanks. */
#include "kernel.h"

typedef struct handler {
	int used;
	int cause;
	void *func;
	void *arg;
	void *gp;
	int enabled;
	struct handler *next;
} handler_t;

static handler_t intc_handlers[MAX_HANDLERS];
static handler_t dmac_handlers[MAX_HANDLERS];
static handler_t *intc_chain[16];
static handler_t *dmac_chain[16];

typedef struct {
	int used;
	u16 target;
	u16 time;
	void *func;
	void *arg;
	void *gp;
} alarm_t;
static alarm_t alarms[MAX_ALARMS];

static u32 *vsync_flag;
static u64 *vsync_csr;
static void *cpu_timer_handler;
static void *sbus_handlers[32];
static void *sbus_gp[32];

static handler_t *handler_add(handler_t *pool, handler_t **chain, int cause, void *func, int next, void *arg)
{
	int i;
	handler_t *h = 0;
	if (cause < 0 || cause > 15)
		return 0;
	for (i = 1; i < MAX_HANDLERS; i++)
		if (!pool[i].used) {
			h = &pool[i];
			break;
		}
	if (!h)
		return 0;
	h->used = 1;
	h->cause = cause;
	h->func = func;
	h->arg = arg;
	h->gp = current ? (void *)REG32(cur_ctx, R_GP) : 0;
	h->enabled = 1;
	h->next = 0;
	if (next == 0 || !chain[cause]) {             /* at the head */
		h->next = chain[cause];
		chain[cause] = h;
	} else if (next < 0) {                        /* at the end */
		handler_t *t = chain[cause];
		while (t->next)
			t = t->next;
		t->next = h;
	} else {                                      /* before handler `next` */
		handler_t **pp = &chain[cause];
		while (*pp && *pp != &pool[next & (MAX_HANDLERS - 1)])
			pp = &(*pp)->next;
		h->next = *pp;
		*pp = h;
	}
	return h;
}

static int handler_remove(handler_t *pool, handler_t **chain, int cause, int id)
{
	handler_t *h, **pp;
	if (id <= 0 || id >= MAX_HANDLERS || cause < 0 || cause > 15)
		return -1;
	h = &pool[id];
	if (!h->used)
		return -1;
	for (pp = &chain[cause]; *pp; pp = &(*pp)->next)
		if (*pp == h) {
			*pp = h->next;
			break;
		}
	h->used = 0;
	/* The original returns how many handlers that cause still has, and
	 * libraries disable the interrupt only when it reaches 0. */
	{
		int n = 0;
		for (h = chain[cause]; h; h = h->next)
			n++;
		return n;
	}
}

/* Log handler changes, but only the first few per interrupt: some games
 * add and remove a handler every frame, and a line per frame would slow
 * them down. */
static u8 hlog_count[2][16];
static int hlog(int dmac, int cause)
{
	u8 *c = &hlog_count[dmac][cause & 15];
	if (*c > 12)
		return 0;
	if (++*c > 12) {
		kprintf("# kernel: %s %d handlers change often; not logging them further\n", dmac ? "DMAC" : "INTC", cause);
		return 0;
	}
	return 1;
}

/* The caller's $gp is in its saved context; interrupt handlers use it. */
s32 sys_AddIntcHandler(int cause, void *func, int next, void *arg)
{
	handler_t *h = handler_add(intc_handlers, intc_chain, cause, func, next, arg);
	if (!h || hlog(0, cause))
		kprintf("# kernel: INTC %d handler %x%s\n", cause, (u32)func, h ? "" : " (no room)");
	return h ? h - intc_handlers : -1;
}

s32 sys_RemoveIntcHandler(int cause, int id)
{
	s32 r = handler_remove(intc_handlers, intc_chain, cause, id);
	if (r < 0)
		kprintf("# kernel: INTC %d handler %d removed (not found)\n", cause, id);
	else if (hlog(0, cause))
		kprintf("# kernel: INTC %d handler %d removed, %d left\n", cause, id, r);
	return r;
}

s32 sys_AddDmacHandler(int ch, void *func, int next, void *arg)
{
	handler_t *h = handler_add(dmac_handlers, dmac_chain, ch, func, next, arg);
	if (!h || hlog(1, ch))
		kprintf("# kernel: DMAC %d handler %x%s\n", ch, (u32)func, h ? "" : " (no room)");
	return h ? h - dmac_handlers : -1;
}

s32 sys_RemoveDmacHandler(int ch, int id)
{
	s32 r = handler_remove(dmac_handlers, dmac_chain, ch, id);
	if (r < 0)
		kprintf("# kernel: DMAC %d handler %d removed (not found)\n", ch, id);
	else if (hlog(1, ch))
		kprintf("# kernel: DMAC %d handler %d removed, %d left\n", ch, id, r);
	return r;
}

static s32 set_handler_enabled(handler_t *pool, int id, int en)
{
	if (id <= 0 || id >= MAX_HANDLERS || !pool[id].used)
		return -1;
	pool[id].enabled = en;
	return 0;
}

s32 sys_EnableIntcHandler(int cause, int id) { (void)cause; return set_handler_enabled(intc_handlers, id, 1); }
s32 sys_DisableIntcHandler(int cause, int id) { (void)cause; return set_handler_enabled(intc_handlers, id, 0); }
s32 sys_EnableDmacHandler(int ch, int id) { (void)ch; return set_handler_enabled(dmac_handlers, id, 1); }
s32 sys_DisableDmacHandler(int ch, int id) { (void)ch; return set_handler_enabled(dmac_handlers, id, 0); }

/* INTC_MASK bits toggle when written with 1; D_STAT mask bits too. */
s32 sys_EnableIntc(int cause)
{
	u32 bit = 1u << cause;
	if (HW32(INTC_MASK) & bit)
		return 0;
	HW32(INTC_MASK) = bit;
	return 1;
}

s32 sys_DisableIntc(int cause)
{
	u32 bit = 1u << cause;
	if (!(HW32(INTC_MASK) & bit))
		return 0;
	HW32(INTC_MASK) = bit;
	return 1;
}

s32 sys_EnableDmac(int ch)
{
	u32 bit = 1u << (16 + ch);
	if (HW32(D_STAT) & bit)
		return 0;
	HW32(D_STAT) = bit;
	return 1;
}

s32 sys_DisableDmac(int ch)
{
	u32 bit = 1u << (16 + ch);
	if (!(HW32(D_STAT) & bit))
		return 0;
	HW32(D_STAT) = bit;
	return 1;
}

/* ---- alarms (timer 3, horizontal blanks) --------------------------------- */
static void alarm_program(void)
{
	u16 now = (u16)HW32(T_COUNT(3));
	u16 best = 0xFFFF;
	int i, any = 0;
	for (i = 0; i < MAX_ALARMS; i++)
		if (alarms[i].used) {
			u16 d = (u16)(alarms[i].target - now);
			if (!any || d < best)
				best = d;
			any = 1;
		}
	if (any)
		HW32(T_COMP(3)) = (u16)(now + (best ? best : 1));
}

s32 sys_SetAlarm(u16 time, void *func, void *arg)
{
	int i;
	for (i = 0; i < MAX_ALARMS; i++)
		if (!alarms[i].used) {
			alarms[i].used = 1;
			alarms[i].time = time;
			alarms[i].target = (u16)((u16)HW32(T_COUNT(3)) + time);
			alarms[i].func = func;
			alarms[i].arg = arg;
			alarms[i].gp = (void *)REG32(cur_ctx, R_GP);
			alarm_program();
			sys_EnableIntc(INTC_TIM3);
			return i;
		}
	return -1;
}

s32 sys_ReleaseAlarm(int id)
{
	if (id < 0 || id >= MAX_ALARMS || !alarms[id].used)
		return -1;
	alarms[id].used = 0;
	alarm_program();
	return 0;
}

static void alarm_check(void)
{
	u16 now = (u16)HW32(T_COUNT(3));
	int i;
	for (i = 0; i < MAX_ALARMS; i++) {
		alarm_t *a = &alarms[i];
		if (a->used && (s16)(u16)(now - a->target) >= 0) {
			a->used = 0;
			call_gp = a->gp;
			call_handler(a->func, i, a->time, (u32)a->arg);
		}
	}
	alarm_program();
}

/* ---- vsync flag, SBUS, CPU timer ------------------------------------------ */
s32 sys_SetVSyncFlag(u32 *flag, u64 *csr)
{
	vsync_flag = flag;
	vsync_csr = csr;
	/* the flag is written from the vblank-start interrupt; make sure it
	 * comes, as the original kernel watches vblank itself */
	if ((flag || csr) && !(HW32(INTC_MASK) & (1u << INTC_VBON)))
		HW32(INTC_MASK) = 1u << INTC_VBON;
	return 0;
}

s32 sys_AddSbusIntcHandler(int cause, void *func)
{
	if (cause < 0 || cause > 31)
		return -1;
	sbus_handlers[cause] = func;
	sbus_gp[cause] = (void *)REG32(cur_ctx, R_GP);
	return cause;
}

s32 sys_RemoveSbusIntcHandler(int cause)
{
	if (cause < 0 || cause > 31)
		return -1;
	sbus_handlers[cause] = 0;
	return cause;
}

s32 sys_Interrupt2Iop(int cause)
{
	if (cause < 0 || cause > 31)
		return -1;
	HW32(SB_MSFLG) = 1u << cause;
	HW32(SB_CTRL) = HW32(SB_CTRL) | 0x100;          /* interrupt the IOP */
	return cause;
}

extern u32 cpu_timer_im;
s32 sys_SetCPUTimerHandler(void *func)
{
	int i;
	cpu_timer_handler = func;
	cpu_timer_im = func ? 0x8000 : 0;
	for (i = 0; i < MAX_THREADS; i++)
		threads[i].ctx.status = (threads[i].ctx.status & ~0x8000u) | cpu_timer_im;
	return 0;
}
s32 sys_SetCPUTimer(u32 compare)
{
	__asm__ volatile("mtc0 %0, $11\n sync.p" ::"r"(compare));
	return 0;
}
s32 sys_SetPgifHandler(void *f) { (void)f; return 0; }
s32 sys_SetVTLBRefillHandler(int cause, void *f) { (void)cause; (void)f; return 0; }
s32 sys_SetVCommonHandler(int cause, void *f) { (void)cause; (void)f; return 0; }
s32 sys_SetVInterruptHandler(int cause, void *f) { (void)cause; (void)f; return 0; }

/* ---- dispatch -------------------------------------------------------------- */
static void run_chain(handler_t *h, int cause)
{
	for (; h; h = h->next) {
		if (!h->enabled)
			continue;
		call_gp = h->gp;
		if (call_handler(h->func, cause, (u32)h->arg, 0) < 0)
			break;
	}
}

/* kernel-level INTC handlers installed by kernel patches (SetSyscall
 * 0x120+n): they replace this kernel's dispatch for that INTC. They end
 * with "ei", so interrupts are masked again after each. */
static void *intc_khandler[16];
void intc_set_khandler(int i, void *f)
{
	u32 bit = 1u << (i & 15);
	intc_khandler[i & 15] = f;
	/* the original kernel keeps these INTCs unmasked (writing a 1 toggles) */
	if (f && !(HW32(INTC_MASK) & bit))
		HW32(INTC_MASK) = bit;
}
void *intc_get_khandler(int i) { return intc_khandler[i & 15]; }

void interrupt_dispatch(void)
{
	u32 cause;
	__asm__ volatile("mfc0 %0, $13" : "=r"(cause));

	if (cause & 0x400) {                                 /* INTC */
		u32 stat = HW32(INTC_STAT) & HW32(INTC_MASK);
		int i;
		for (i = 0; i < INTC_NUM; i++) {
			if (!(stat & (1u << i)))
				continue;
			HW32(INTC_STAT) = 1u << i;
			/* SetVSyncFlag is one-shot: written at the next vblank start,
			 * then forgotten. Writing every frame would keep scribbling on
			 * memory (often a stack variable) the program has moved on from. */
			if (i == INTC_VBON && (vsync_flag || vsync_csr)) {
				if (vsync_flag)
					*vsync_flag = 1;
				if (vsync_csr)
					*vsync_csr = HW64(GS_CSR);
				vsync_flag = 0;
				vsync_csr = 0;
			}
			if (i == INTC_SBUS) {
				u32 f = HW32(SB_SMFLG);
				int b;
				for (b = 0; b < 32; b++)
					if ((f & (1u << b)) && sbus_handlers[b]) {
						call_gp = sbus_gp[b];
						call_handler(sbus_handlers[b], b, 0, 0);
					}
			}
			if (i < 16 && intc_khandler[i]) {
				((void (*)(void))intc_khandler[i])();
				__asm__ volatile("di\n sync.p");
				continue;
			}
			run_chain(intc_chain[i], i);
			if (i == INTC_TIM3) {
				HW32(T_MODE(3)) = HW32(T_MODE(3)) | 0xC00;   /* clear EQUF/OVFF */
				alarm_check();
			}
		}
	}
	if (cause & 0x800) {                                 /* DMAC */
		u32 st = HW32(D_STAT);
		u32 pend = st & (st >> 16) & 0x63FF;
		int ch;
		for (ch = 15; ch >= 0; ch--) {
			if (!(pend & (1u << ch)))
				continue;
			HW32(D_STAT) = 1u << ch;
			if (ch == 6)
				sif1_kick();             /* start the next queued SIF1 chain */
			run_chain(dmac_chain[ch], ch);
		}
	}
	if (cause & 0x8000) {                                /* COP0 timer */
		u32 cmp;
		__asm__ volatile("mfc0 %0, $11" : "=r"(cmp));
		__asm__ volatile("mtc0 %0, $11\n sync.p" ::"r"(cmp));
		if (cpu_timer_handler) {
			call_gp = 0;
			call_handler(cpu_timer_handler, 0, 0, 0);
		}
	}
}

void intr_reset(void)
{
	kmemset(intc_handlers, 0, sizeof(intc_handlers));
	kmemset(dmac_handlers, 0, sizeof(dmac_handlers));
	kmemset(intc_chain, 0, sizeof(intc_chain));
	kmemset(dmac_chain, 0, sizeof(dmac_chain));
	kmemset(alarms, 0, sizeof(alarms));
	kmemset(intc_khandler, 0, sizeof(intc_khandler));
	kmemset(hlog_count, 0, sizeof(hlog_count));
	sys_SetCPUTimerHandler(0);
	vsync_flag = 0;
	vsync_csr = 0;
	/* mask everything, clear pending */
	HW32(INTC_MASK) = HW32(INTC_MASK);
	HW32(INTC_STAT) = HW32(INTC_STAT);
	HW32(D_STAT) = HW32(D_STAT) & 0xFFFF0000;
	HW32(D_STAT) = HW32(D_STAT) & 0x0000FFFF;
}

void intr_init(void)
{
	intr_reset();
	/* timer 3 counts horizontal blanks for alarms; compare interrupt on */
	HW32(T_MODE(3)) = 0x03 | 0x80 | 0x100 | 0xC00;
	HW32(T_COUNT(3)) = 0;
	HW32(T_COMP(3)) = 0xFFFF;
	/* the SBUS interrupt (IOP -> EE) is always on */
	sys_EnableIntc(INTC_SBUS);
	HW32(D_CTRL) = 1;                                   /* DMAC enable */
}
