/* Orion PS2 BIOS - EE kernel internals.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License */
#ifndef ORION_KERNEL_H
#define ORION_KERNEL_H

/* ---- saved CPU context (one per thread, plus nested frames) ----------
 * Offsets are shared with entry.S. GPRs are 128 bits wide on the R5900. */
#define CTX_GPR     0x000           /* 32 x 16 bytes */
#define CTX_HI      0x200
#define CTX_LO      0x208
#define CTX_HI1     0x210
#define CTX_LO1     0x218
#define CTX_SA      0x220
#define CTX_EPC     0x224
#define CTX_FCR31   0x228
#define CTX_STATUS  0x22C           /* Status to return with (set by the kernel) */
#define CTX_FPR     0x230           /* 32 x 4 bytes */
#define CTX_SIZE    0x2B0

#ifndef __ASSEMBLER__

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long long u64;
typedef signed char s8;
typedef short s16;
typedef int s32;
typedef long long s64;
typedef unsigned int u128 __attribute__((mode(TI)));

typedef struct ctx {
	u128 gpr[32];
	u64 hi, lo, hi1, lo1;
	u32 sa, epc, fcr31, status;
	u32 fpr[32];
} ctx_t;

_Static_assert(sizeof(ctx_t) == CTX_SIZE, "ctx layout");

/* register numbers */
enum { R_ZERO, R_AT, R_V0, R_V1, R_A0, R_A1, R_A2, R_A3, R_T0, R_T1, R_T2, R_T3,
       R_T4, R_T5, R_T6, R_T7, R_S0, R_S1, R_S2, R_S3, R_S4, R_S5, R_S6, R_S7,
       R_T8, R_T9, R_K0, R_K1, R_GP, R_SP, R_FP, R_RA };

#define REG32(c, r) (*(u32 *)&(c)->gpr[r])
#define ARG(c, n) REG32(c, R_A0 + (n))       /* a0..a3 */
#define ARGT(c, n) REG32(c, R_T0 + (n))      /* t0..t3: 5th.. arguments */
#define SETRET(c, v) ((c)->gpr[R_V0] = (u128)(s64)(s32)(v))

/* ---- hardware -------------------------------------------------------- */
#define HW32(a) (*(volatile u32 *)(0xA0000000 | (a)))
#define HW64(a) (*(volatile u64 *)(0xA0000000 | (a)))
#define T_COUNT(n)  (0x10000000 + (n) * 0x800)
#define T_MODE(n)   (0x10000010 + (n) * 0x800)
#define T_COMP(n)   (0x10000020 + (n) * 0x800)
#define T_HOLD(n)   (0x10000030 + (n) * 0x800)
#define INTC_STAT   0x1000F000
#define INTC_MASK   0x1000F010
#define D_CTRL      0x1000E000
#define D_STAT      0x1000E010
#define D_PCR       0x1000E020
#define D_SQWC      0x1000E030
#define D_RBSR      0x1000E040
#define D_RBOR      0x1000E050
#define D_ENABLER   0x1000F520
#define D_ENABLEW   0x1000F590
#define GIF_CTRL    0x10003000
#define VIF0_STAT   0x10003800
#define VIF1_STAT   0x10003C00
#define SIO_TXFIFO  0x1000F180
#define SB_MSCOM    0x1000F200     /* EE -> IOP command */
#define SB_SMCOM    0x1000F210     /* IOP -> EE command */
#define SB_MSFLG    0x1000F220
#define SB_SMFLG    0x1000F230
#define SB_CTRL     0x1000F240
#define SB_STAT     0x1000F260     /* used as F260 in BIOS */
#define GS_PMODE    0x12000000
#define GS_SMODE1   0x12000010
#define GS_SMODE2   0x12000020
#define GS_SRFSH    0x12000030
#define GS_SYNCH1   0x12000040
#define GS_SYNCH2   0x12000050
#define GS_SYNCV    0x12000060
#define GS_DISPFB1  0x12000070
#define GS_DISPLAY1 0x12000080
#define GS_DISPFB2  0x12000090
#define GS_DISPLAY2 0x120000A0
#define GS_BGCOLOR  0x120000E0
#define GS_CSR      0x12001000
#define GS_IMR      0x12001010

/* INTC causes */
enum { INTC_GS, INTC_SBUS, INTC_VBON, INTC_VBOF, INTC_VIF0, INTC_VIF1, INTC_VU0,
       INTC_VU1, INTC_IPU, INTC_TIM0, INTC_TIM1, INTC_TIM2, INTC_TIM3, INTC_SFIFO,
       INTC_VU0WD, INTC_NUM };

/* ---- kernel state ---------------------------------------------------- */
#define MAX_THREADS 256
#define MAX_SEMAS 256
#define MAX_HANDLERS 128
#define MAX_ALARMS 64
#define NUM_PRIO 128

enum { THS_RUN = 1, THS_READY = 2, THS_WAIT = 4, THS_SUSPEND = 8, THS_WAITSUSPEND = 12, THS_DORMANT = 16 };
enum { WAIT_NONE = 0, WAIT_SLEEP = 1, WAIT_SEMA = 2 };

typedef struct tcb {
	struct tcb *prev, *next;          /* ready queue / wait list */
	int status;
	void *func;
	void *stack;
	int stack_size;
	void *gp;
	int init_prio, prio;
	u32 attr, option;
	int wait_type, wait_id;
	int wakeup_count;
	int argc;
	char **argv;
	void *root;                       /* return address (ExitThread) */
	void *heap_base;
	int heap_size;
	int used;
	int susp_shown;                   /* SuspendThread on itself: reads as suspended until switched out */
	ctx_t ctx __attribute__((aligned(16)));
} tcb_t;

typedef struct sema {
	int used;
	int count, max_count, init_count;
	u32 attr, option;
	int wait_threads;
	tcb_t *wait_head, *wait_tail;
} sema_t;

/* entry.S */
extern ctx_t *cur_ctx;                 /* where the next top-level exception saves */
extern int kdepth;                     /* exception nesting depth */
extern u32 kstack_top[];
extern void *call_gp;
int call_handler(void *fn, u32 a0, u32 a1, u32 a2);
void resume_ctx(ctx_t *c) __attribute__((noreturn));

/* main.c */
void kputs(const char *s);
void intc_set_khandler(int i, void *f);
void *intc_get_khandler(int i);
void kprintf(const char *fmt, ...);
void kpanic(const char *msg) __attribute__((noreturn));
const void *rom_find(const char *name, u32 *size);
void flush_dcache(void);
void flush_icache(void);
void *kmemcpy(void *d, const void *s, u32 n);
void *kmemset(void *d, int c, u32 n);
int kstrcmp(const char *a, const char *b);
int kstrncmp(const char *a, const char *b, u32 n);
u32 kstrlen(const char *s);
char *kstrcpy(char *d, const char *s);
void init_tlb(void);

/* thread.c */
extern tcb_t threads[MAX_THREADS];
extern tcb_t *current;
extern int need_resched;
extern int dispatch_disabled;
void threads_init(void);
ctx_t *schedule(void);
void ready_insert(tcb_t *t);
void ready_remove(tcb_t *t);
int thread_create_main(void *entry, void *gp, int argc, char **argv);
void threads_reset_all(void);

/* syscall.c */
extern u32 syscall_table[256];
void syscalls_init(void);
void sys_set(int n, void *f);

/* intr.c */
void intr_init(void);
void interrupt_dispatch(void);
void intr_reset(void);

/* gs.c */
void gs_init(void);
void gs_set_crt(int interlace, int mode, int ffmd);

/* sif.c */
void sif_init(void);
void sif1_kick(void);

/* exec.c */
int exec_load_elf(const void *image, u32 size, u32 *entry, u32 *gp);
void kernel_exec(const char *path, int argc, char **argv) __attribute__((noreturn));
void kernel_start_eeload(int argc, char **argv) __attribute__((noreturn));

#endif /* __ASSEMBLER__ */
#endif
