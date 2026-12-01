/* Orion PS2 BIOS - EE kernel: threads and semaphores.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Priority scheduler like the original: 128 priority levels (0 highest),
 * no time slicing; a thread runs until it blocks, yields or a higher priority
 * thread becomes ready. The running thread stays at the head of its level's
 * ready queue. Thread 0 is the idle thread, which isn't in any queue. */
#include "kernel.h"

/* IM7 (the COP0 timer) only once a program asks for the CPU timer: PCSX2
 * raises it whenever IM7 is set, even with interrupts disabled. */
u32 cpu_timer_im;
tcb_t threads[MAX_THREADS] __attribute__((aligned(16)));
static sema_t semas[MAX_SEMAS];
static int sema_free[MAX_SEMAS];          /* free semaphore ids (a stack) */
static int sema_nfree = -1;               /* -1: not built yet */
static tcb_t *readyq[NUM_PRIO];          /* head of each priority's queue */
tcb_t *current;
int need_resched;
int dispatch_disabled;

/* Exec arguments for the main thread (SetupThread copies them to the program) */
#define ARGS_MAX 16
static int exec_argc;
static char exec_argbuf[256];
static char *exec_argv[ARGS_MAX];

#define TH_SELF 0
/* The EE kernel reports every error as -1 (unlike the IOP's codes). */
#define ERR_ILLEGAL_THID -1
#define ERR_UNKNOWN_THID -1
#define ERR_NOT_DORMANT -1
#define ERR_DORMANT -1
#define ERR_NOT_WAIT -1
#define ERR_SEMA_ZERO -1
#define ERR_UNKNOWN_SEMID -1

static int tid(tcb_t *t) { return t - threads; }

void ready_insert(tcb_t *t)
{
	tcb_t **q = &readyq[t->prio];
	t->next = 0;
	if (!*q) {
		t->prev = t;           /* head->prev = tail */
		*q = t;
	} else {
		tcb_t *tail = (*q)->prev;
		tail->next = t;
		t->prev = tail;
		(*q)->prev = t;
	}
	if (current && t->prio < current->prio)
		need_resched = 1;
}

void ready_remove(tcb_t *t)
{
	tcb_t **q = &readyq[t->prio];
	if (!*q)
		return;
	if (*q == t) {
		*q = t->next;
		if (*q)
			(*q)->prev = t->prev;
	} else {
		t->prev->next = t->next;
		if (t->next)
			t->next->prev = t->prev;
		else
			(*q)->prev = t->prev;
	}
	t->next = t->prev = 0;
	need_resched = 1;
}

static u32 idle_stack[256] __attribute__((aligned(16)));

static void idle_loop(void)
{
	for (;;)
		__asm__ volatile("nop");
}

static void thread_exit_stub(void)
{
	__asm__ volatile("li $3, 0x23\n syscall\n nop");     /* ExitThread */
}

static void ctx_init(tcb_t *t, void *entry, void *sp, u32 a0, u32 a1)
{
	kmemset(&t->ctx, 0, sizeof(t->ctx));
	t->ctx.epc = (u32)entry;
	REG32(&t->ctx, R_SP) = (u32)sp;
	REG32(&t->ctx, R_GP) = (u32)t->gp;
	REG32(&t->ctx, R_RA) = (u32)thread_exit_stub;
	REG32(&t->ctx, R_A0) = a0;
	REG32(&t->ctx, R_A1) = a1;
	t->ctx.status = 0x70030C01 | cpu_timer_im;   /* CU0-2, EDI, EIE, IM2/3, IE; kernel mode */
}

ctx_t *schedule(void)
{
	int p;
	tcb_t *t = &threads[0];
	need_resched = 0;
	if (dispatch_disabled && current && current->status == THS_RUN)
		t = current;
	else
		for (p = 0; p < NUM_PRIO; p++)
			if (readyq[p]) {
				t = readyq[p];
				break;
			}
	if (current && current != t && current->status == THS_RUN)
		current->status = THS_READY;
	if (t != current)
		t->susp_shown = 0;
	current = t;
	if (t != &threads[0])
		t->status = THS_RUN;
	cur_ctx = &t->ctx;
	return &t->ctx;
}

void threads_init(void)
{
	tcb_t *idle = &threads[0];
	kmemset(threads, 0, sizeof(threads));
	kmemset(semas, 0, sizeof(semas));
	kmemset(readyq, 0, sizeof(readyq));
	idle->used = 1;
	idle->status = THS_RUN;
	idle->prio = idle->init_prio = NUM_PRIO - 1;
	ctx_init(idle, idle_loop, idle_stack + 256 - 16, 0, 0);
	current = idle;
	cur_ctx = &idle->ctx;
}

/* Remove every thread and semaphore (ExecPS2 / LoadExecPS2) */
void threads_reset_all(void)
{
	int i;
	for (i = 1; i < MAX_THREADS; i++)
		threads[i].used = 0;
	for (i = 0; i < MAX_SEMAS; i++)
		semas[i].used = 0;
	sema_nfree = -1;
	kmemset(readyq, 0, sizeof(readyq));
	current = &threads[0];
	threads[0].status = THS_RUN;
	cur_ctx = &threads[0].ctx;
	dispatch_disabled = 0;
}

static tcb_t *get_thread(int id)
{
	if (id == TH_SELF)
		return current;
	if (id <= 0 || id >= MAX_THREADS || !threads[id].used)
		return 0;
	return &threads[id];
}

static void set_args(int argc, char **argv)
{
	int i, n = 0;
	exec_argc = argc > ARGS_MAX ? ARGS_MAX : argc;
	for (i = 0; i < exec_argc; i++) {
		u32 len = kstrlen(argv[i]) + 1;
		if (n + len > sizeof(exec_argbuf))
			len = sizeof(exec_argbuf) - n;
		kmemcpy(exec_argbuf + n, argv[i], len);
		exec_argbuf[n + len - 1] = 0;
		exec_argv[i] = exec_argbuf + n;
		n += len;
	}
}

/* Main thread for a program just loaded (priority 0, id 1) */
int thread_create_main(void *entry, void *gp, int argc, char **argv)
{
	tcb_t *t = &threads[1];
	set_args(argc, argv);
	kmemset(t, 0, sizeof(*t));
	t->used = 1;
	t->gp = gp;
	t->prio = t->init_prio = 0;
	t->func = entry;
	t->stack = (void *)(0x02000000 - 0x10000);
	t->stack_size = 0x10000;
	ctx_init(t, entry, (u8 *)t->stack + t->stack_size - 0x40, exec_argc, (u32)exec_argv);
	t->status = THS_READY;
	ready_insert(t);
	return 1;
}

/* ---- syscalls ------------------------------------------------------------ */
typedef struct {
	int status;
	void *func;
	void *stack;
	int stack_size;
	void *gp_reg;
	int initial_priority;
	int current_priority;
	u32 attr;
	u32 option;
	int wait_type;                       /* ReferThreadStatus fills these three too */
	int wait_id;
	int wakeup_count;
} ee_thread_t;

typedef struct {
	int count;
	int max_count;
	int init_count;
	int wait_threads;
	u32 attr;
	u32 option;
} ee_sema_t;

s32 sys_CreateThread(ee_thread_t *p)
{
	int i;
	if (!p || p->initial_priority < 0 || p->initial_priority >= NUM_PRIO)
		return -1;
	for (i = 1; i < MAX_THREADS; i++) {
		if (!threads[i].used) {
			tcb_t *t = &threads[i];
			kmemset(t, 0, sizeof(*t));
			t->used = 1;
			t->status = THS_DORMANT;
			t->func = p->func;
			t->stack = p->stack;
			t->stack_size = p->stack_size;
			t->gp = p->gp_reg;
			t->init_prio = t->prio = p->initial_priority;
			t->attr = p->attr;
			t->option = p->option;
			return i;
		}
	}
	return -1;
}

s32 sys_StartThread(int id, u32 arg)
{
	tcb_t *t = get_thread(id);
	if (!t || t == &threads[0])
		return ERR_UNKNOWN_THID;
	if (t->status != THS_DORMANT)
		return ERR_NOT_DORMANT;
	t->prio = t->init_prio;
	ctx_init(t, t->func, (u8 *)t->stack + t->stack_size - 0x40, arg, 0);
	t->wakeup_count = 0;
	t->status = THS_READY;
	ready_insert(t);
	return id;
}

s32 sys_ExitThread(void)
{
	tcb_t *t = current;
	if (t != &threads[0]) {
		ready_remove(t);
		t->status = THS_DORMANT;
		t->prio = t->init_prio;          /* a dormant thread reads its initial priority */
		t->susp_shown = 0;
	}
	need_resched = 1;
	return 0;
}

s32 sys_DeleteThread(int id)
{
	tcb_t *t = get_thread(id);
	if (!t || t == current || t == &threads[0])
		return ERR_UNKNOWN_THID;
	if (t->status != THS_DORMANT)
		return ERR_NOT_DORMANT;
	t->used = 0;
	return id;
}

s32 sys_ExitDeleteThread(void)
{
	sys_ExitThread();
	if (current != &threads[0])
		current->used = 0;
	return 0;
}

static void unwait(tcb_t *t)
{
	if (t->wait_type == WAIT_SEMA) {
		sema_t *s = &semas[t->wait_id];
		tcb_t **pp = &s->wait_head, *prev = 0;
		while (*pp && *pp != t) {
			prev = *pp;
			pp = &(*pp)->next;
		}
		if (*pp) {
			*pp = t->next;
			if (s->wait_tail == t)
				s->wait_tail = prev;
			s->wait_threads--;
		}
		t->next = 0;
	}
	t->wait_type = WAIT_NONE;
}

s32 sys_TerminateThread(int id)
{
	tcb_t *t = get_thread(id);
	if (!t || t == current || t == &threads[0])
		return ERR_UNKNOWN_THID;
	if (t->status == THS_DORMANT)
		return ERR_DORMANT;
	if (t->status == THS_READY || t->status == THS_RUN)
		ready_remove(t);
	else
		unwait(t);
	t->status = THS_DORMANT;
	t->prio = t->init_prio;
	t->susp_shown = 0;
	return id;
}

s32 sys_DisableDispatchThread(void) { dispatch_disabled = 1; return 0; }
s32 sys_EnableDispatchThread(void) { dispatch_disabled = 0; need_resched = 1; return 0; }

s32 sys_ChangeThreadPriority(int id, int prio)
{
	tcb_t *t = get_thread(id);
	int old;
	if (!t || t == &threads[0])
		return ERR_UNKNOWN_THID;
	if (prio < 0 || prio >= NUM_PRIO)
		return -1;
	old = t->prio;
	if (t->status == THS_READY || t->status == THS_RUN) {
		ready_remove(t);
		t->prio = prio;
		ready_insert(t);
	} else
		t->prio = prio;
	need_resched = 1;
	return old;
}

s32 sys_RotateThreadReadyQueue(int prio)
{
	tcb_t *h;
	if (prio < 0 || prio >= NUM_PRIO)
		return -1;
	h = readyq[prio];
	if (h && h->next) {
		ready_remove(h);
		ready_insert(h);
	}
	need_resched = 1;
	return prio;
}

s32 sys_ReleaseWaitThread(int id)
{
	tcb_t *t = get_thread(id);
	if (!t || t == current)
		return ERR_UNKNOWN_THID;
	if (!(t->status & THS_WAIT))
		return ERR_NOT_WAIT;
	unwait(t);
	SETRET(&t->ctx, -418);                   /* KE_RELEASE_WAIT */
	t->status &= ~THS_WAIT;
	if (!t->status) {
		t->status = THS_READY;
		ready_insert(t);
	}
	return id;
}

s32 sys_GetThreadId(void) { return tid(current); }

s32 sys_ReferThreadStatus(int id, ee_thread_t *p)
{
	tcb_t *t = get_thread(id);
	/* A deleted thread reads as status 0, not an error: the original
	 * kernel just reports the free slot (some games poll for this). */
	if (!t)
		return (id > 0 && id < MAX_THREADS) ? 0 : -1;
	if (p) {
		p->status = t->status;
		p->func = t->func;
		p->stack = t->stack;
		p->stack_size = t->stack_size;
		p->gp_reg = t->gp;
		p->initial_priority = t->init_prio;
		p->current_priority = t->prio;
		p->attr = t->attr;
		p->option = t->option;
		p->wait_type = (t->status & THS_WAIT) ? t->wait_type : 0;
		p->wait_id = (t->status & THS_WAIT) && t->wait_type == WAIT_SEMA ? t->wait_id : 0;
		p->wakeup_count = t->wakeup_count;
		if (t->susp_shown)
			p->status = THS_SUSPEND;
	}
	return t->susp_shown ? THS_SUSPEND : t->status;
}

s32 sys_SleepThread(void)
{
	tcb_t *t = current;
	if (t == &threads[0])
		return -1;
	if (t->wakeup_count > 0) {
		t->wakeup_count--;
		return tid(t);
	}
	ready_remove(t);
	t->status = THS_WAIT;
	t->wait_type = WAIT_SLEEP;
	SETRET(&t->ctx, tid(t));
	need_resched = 1;
	return tid(t);
}

s32 sys_WakeupThread(int id)
{
	tcb_t *t = get_thread(id);
	if (!t || t == current)
		return ERR_UNKNOWN_THID;
	if (t->status == THS_DORMANT)
		return ERR_DORMANT;
	if ((t->status & THS_WAIT) && t->wait_type == WAIT_SLEEP) {
		t->wait_type = WAIT_NONE;
		t->status &= ~THS_WAIT;
		if (!t->status) {
			t->status = THS_READY;
			ready_insert(t);
		}
	} else
		t->wakeup_count++;
	return id;
}

s32 sys_CancelWakeupThread(int id)
{
	tcb_t *t = get_thread(id);
	int n;
	if (!t)
		return ERR_UNKNOWN_THID;
	n = t->wakeup_count;
	t->wakeup_count = 0;
	return n;
}

s32 sys_SuspendThread(int id)
{
	tcb_t *t = get_thread(id);
	if (!t || t == &threads[0])
		return ERR_UNKNOWN_THID;
	if (t->status == THS_DORMANT)
		return ERR_DORMANT;
	if ((t->status & THS_SUSPEND) || t->susp_shown)
		return -1;                       /* already suspended */
	if (t == current) {
		/* The original accepts this and reports the thread as suspended, but it keeps
		 * running; it reads as running again once it has been switched out and back. */
		t->susp_shown = 1;
		return id;
	}
	if (t->status == THS_READY || t->status == THS_RUN) {
		ready_remove(t);
		t->status = THS_SUSPEND;
	} else
		t->status |= THS_SUSPEND;
	return id;
}

s32 sys_ResumeThread(int id)
{
	tcb_t *t = get_thread(id);
	if (!t || t == current)
		return ERR_UNKNOWN_THID;
	if (!(t->status & THS_SUSPEND))
		return -1;
	t->status &= ~THS_SUSPEND;
	if (!t->status) {
		t->status = THS_READY;
		ready_insert(t);
	}
	return id;
}

struct sargs {
	int argc;
	char *argv[16];
	char payload[256];
};

/* RFU060: crt0 calls this to place the main thread's stack and get its
 * arguments; returns the stack pointer to use. */
s32 sys_SetupThread(void *gp, void *stack, int stack_size, struct sargs *args, void *root)
{
	tcb_t *t = current;
	u32 top;
	/* "end of memory" leaves the top 4 KB free, as the original kernel
	 * does; some programs size their heap to the byte from this. */
	if (stack == (void *)-1)
		stack = (void *)(0x02000000 - 0x1000 - stack_size);
	t->gp = gp;
	t->stack = stack;
	t->stack_size = stack_size;
	t->root = root;
	if (args) {
		int i, n = 0;
		args->argc = exec_argc;
		for (i = 0; i < exec_argc && i < 16; i++) {
			u32 len = kstrlen(exec_argv[i]) + 1;
			if (n + len > sizeof(args->payload))
				break;
			kmemcpy(args->payload + n, exec_argv[i], len);
			args->argv[i] = args->payload + n;
			n += len;
		}
		args->argc = i;
		if (i < 16)
			args->argv[i] = 0;               /* argv[argc] is NULL */
	}
	top = ((u32)stack + stack_size) & ~15;
	return top - 0x2A0;
}

/* RFU061 / EndOfHeap */
s32 sys_SetupHeap(void *base, int size)
{
	tcb_t *t = current;
	t->heap_base = base;
	if (size == -1)
		t->heap_size = (u8 *)t->stack - (u8 *)base;
	else
		t->heap_size = size;
	return (u32)base + t->heap_size;
}

s32 sys_EndOfHeap(void) { return (u32)current->heap_base + current->heap_size; }

/* ---- semaphores --------------------------------------------------------- */
/* The most recently deleted id is handed out next, as in the original
 * kernel's free list. Id 0 stays unused: ps2sdk programs treat a semaphore
 * id of 0 as "not created". */

static int sema_alloc(void)
{
	int i;
	if (sema_nfree < 0) {                     /* first use */
		for (i = 0; i < MAX_SEMAS - 1; i++)
			sema_free[i] = MAX_SEMAS - 1 - i;    /* 1 on top */
		sema_nfree = MAX_SEMAS - 1;
	}
	return sema_nfree ? sema_free[--sema_nfree] : -1;
}

static void sema_release(int id)
{
	if (sema_nfree >= 0 && sema_nfree < MAX_SEMAS)
		sema_free[sema_nfree++] = id;
}

static sema_t *get_sema(int id)
{
	if (id < 0 || id >= MAX_SEMAS || !semas[id].used)
		return 0;
	return &semas[id];
}

s32 sys_CreateSema(ee_sema_t *p)
{
	int i;
	sema_t *s;
	if (!p || p->init_count < 0)
		return -1;
	i = sema_alloc();
	if (i < 0)
		return -1;
	s = &semas[i];
	kmemset(s, 0, sizeof(*s));
	s->used = 1;
	s->count = p->init_count;
	s->init_count = p->init_count;
	s->max_count = p->max_count;
	s->attr = p->attr;
	s->option = p->option;
	return i;
}

static void wake_waiter(sema_t *s, int ret)
{
	tcb_t *t = s->wait_head;
	s->wait_head = t->next;
	if (!s->wait_head)
		s->wait_tail = 0;
	s->wait_threads--;
	t->next = 0;
	t->wait_type = WAIT_NONE;
	SETRET(&t->ctx, ret);
	t->status &= ~THS_WAIT;
	if (!t->status) {
		t->status = THS_READY;
		ready_insert(t);
	}
}

s32 sys_DeleteSema(int id)
{
	sema_t *s = get_sema(id);
	if (!s)
		return ERR_UNKNOWN_SEMID;
	while (s->wait_head)
		wake_waiter(s, -425);                /* KE_WAIT_DELETE */
	s->used = 0;
	sema_release(id);
	return id;
}

s32 sys_SignalSema(int id)
{
	sema_t *s = get_sema(id);
	if (!s)
		return ERR_UNKNOWN_SEMID;
	if (s->wait_head)
		wake_waiter(s, id);
	else
		s->count++;
	return id;
}

s32 sys_WaitSema(int id)
{
	sema_t *s = get_sema(id);
	tcb_t *t = current;
	if (!s)
		return ERR_UNKNOWN_SEMID;
	if (s->count > 0) {
		s->count--;
		return id;
	}
	if (t == &threads[0])
		return -1;
	ready_remove(t);
	t->status = THS_WAIT;
	t->wait_type = WAIT_SEMA;
	t->wait_id = id;
	t->next = 0;
	if (s->wait_tail)
		s->wait_tail->next = t;
	else
		s->wait_head = t;
	s->wait_tail = t;
	s->wait_threads++;
	SETRET(&t->ctx, id);
	need_resched = 1;
	return id;
}

s32 sys_PollSema(int id)
{
	sema_t *s = get_sema(id);
	if (!s)
		return ERR_UNKNOWN_SEMID;
	if (s->count > 0) {
		s->count--;
		return id;
	}
	return ERR_SEMA_ZERO;
}

s32 sys_ReferSemaStatus(int id, ee_sema_t *p)
{
	sema_t *s = get_sema(id);
	if (!s)
		return ERR_UNKNOWN_SEMID;
	if (p) {
		p->count = s->count;
		p->max_count = s->max_count;
		p->init_count = s->init_count;
		p->wait_threads = s->wait_threads;
		p->attr = s->attr;
		p->option = s->option;
	}
	return id;
}
