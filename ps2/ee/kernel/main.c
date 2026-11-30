/* Orion PS2 BIOS - EE kernel: start-up, console, ROM access, helpers.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * The reset code copies this image to 0x80000000 and jumps to _start at
 * 0x80001000. The kernel sets up the CPU, the TLB, the syscall table, the
 * interrupt controller and the link to the IOP, then runs EELOAD, which in
 * turn runs OSDSYS (the Orion boot screen) or the game. */
#include <stdarg.h>
#include "kernel.h"

extern u32 _bss_start[], _bss_end[];
void kernel_main(void);

/* ---- entry -------------------------------------------------------------- */
__asm__(
	".section .start, \"ax\"\n"
	".set push\n.set noreorder\n"
	".globl _start\n"
	"_start:\n"
	"  li    $t0, 0x30000000\n"        /* CU0 | CU1, kernel mode, BEV off, IE off */
	"  mtc0  $t0, $12\n"
	"  sync.p\n"
	"  ctc1  $zero, $31\n"
	"  lui   $sp, %hi(kstack_top)\n"
	"  addiu $sp, $sp, %lo(kstack_top)\n"
	"  lui   $gp, %hi(_gp)\n"
	"  j     kernel_main\n"
	"  addiu $gp, $gp, %lo(_gp)\n"
	".set pop\n"
	".text\n");

/* ---- console (EE SIO; emulators show it in their log) -------------------- */
void kputs(const char *s)
{
	while (*s) {
		if (*s == '\n')
			*(volatile u8 *)(0xA0000000 | SIO_TXFIFO) = '\r';
		*(volatile u8 *)(0xA0000000 | SIO_TXFIFO) = (u8)*s++;
	}
}

static char *fmt_num(char *p, u32 v, int base, int width, char pad)
{
	char tmp[12];
	int n = 0;
	do {
		int d = v % base;
		tmp[n++] = (char)(d < 10 ? '0' + d : 'a' + d - 10);
		v /= base;
	} while (v && n < 11);
	while (n < width--)
		*p++ = pad;
	while (n)
		*p++ = tmp[--n];
	return p;
}

static void kvsprintf(char *out, int max, const char *fmt, va_list ap)
{
	char *p = out, *end = out + max - 12;
	while (*fmt && p < end) {
		char c = *fmt++;
		int width = 0;
		char pad = ' ';
		if (c != '%') {
			*p++ = c;
			continue;
		}
		if (*fmt == '0') {
			pad = '0';
			fmt++;
		}
		while (*fmt >= '0' && *fmt <= '9')
			width = width * 10 + (*fmt++ - '0');
		while (*fmt == 'l')
			fmt++;
		c = *fmt++;
		switch (c) {
		case 'd': {
			int v = va_arg(ap, int);
			if (v < 0) {
				*p++ = '-';
				v = -v;
			}
			p = fmt_num(p, (u32)v, 10, width, pad);
			break;
		}
		case 'u': p = fmt_num(p, va_arg(ap, u32), 10, width, pad); break;
		case 'x': case 'X': case 'p': p = fmt_num(p, va_arg(ap, u32), 16, width, pad); break;
		case 'c': *p++ = (char)va_arg(ap, int); break;
		case 's': {
			const char *s = va_arg(ap, const char *);
			if (!s)
				s = "(null)";
			while (*s && p < end)
				*p++ = *s++;
			break;
		}
		default: *p++ = c; break;
		}
	}
	*p = 0;
}

void kprintf(const char *fmt, ...)
{
	char buf[256];
	va_list ap;
	va_start(ap, fmt);
	kvsprintf(buf, sizeof(buf), fmt, ap);
	va_end(ap);
	kputs(buf);
}

void kpanic(const char *msg)
{
	kprintf("# Orion kernel panic: %s\n", msg);
	for (;;)
		;
}

/* ---- small libc --------------------------------------------------------- */
void *kmemcpy(void *d, const void *s, u32 n)
{
	u8 *dp = d;
	const u8 *sp = s;
	while (n--)
		*dp++ = *sp++;
	return d;
}

void *kmemset(void *d, int c, u32 n)
{
	u8 *dp = d;
	while (n--)
		*dp++ = (u8)c;
	return d;
}

int kstrcmp(const char *a, const char *b)
{
	while (*a && *a == *b)
		a++, b++;
	return (u8)*a - (u8)*b;
}

int kstrncmp(const char *a, const char *b, u32 n)
{
	while (n && *a && *a == *b)
		a++, b++, n--;
	return n ? (u8)*a - (u8)*b : 0;
}

u32 kstrlen(const char *s)
{
	u32 n = 0;
	while (s[n])
		n++;
	return n;
}

char *kstrcpy(char *d, const char *s)
{
	char *r = d;
	while ((*d++ = *s++))
		;
	return r;
}

/* ---- ROM file system (ROMDIR) ------------------------------------------ */
typedef struct {
	char name[10];
	u16 extinfo_size;
	u32 size;
} romdir_t;

const void *rom_find(const char *name, u32 *size)
{
	const u8 *rom = (const u8 *)0xBFC00000;
	const romdir_t *rd = 0;
	u32 off, i;
	for (off = 0; off < 0x10000; off += 16)
		if (!kstrncmp((const char *)rom + off, "RESET", 10)) {
			rd = (const romdir_t *)(rom + off);
			break;
		}
	if (!rd)
		return 0;
	for (i = 0, off = 0; rd[i].name[0]; i++) {
		if (!kstrncmp(rd[i].name, name, 10)) {
			if (size)
				*size = rd[i].size;
			return rom + off;
		}
		off += (rd[i].size + 15) & ~15;
	}
	return 0;
}

/* ---- caches -------------------------------------------------------------- */
void flush_dcache(void)
{
	u32 i;
	for (i = 0; i < 64; i++) {           /* 8 KB, 64-byte lines, 2 ways */
		__asm__ volatile("sync.l\n cache 0x14, 0(%0)\n sync.l\n cache 0x14, 1(%0)\n sync.l" ::"r"(0x80000000 | (i << 6)));
	}
}

void flush_icache(void)
{
	u32 i;
	for (i = 0; i < 128; i++) {          /* 16 KB, 64-byte lines, 2 ways */
		__asm__ volatile("sync.p\n cache 0x07, 0(%0)\n sync.p\n cache 0x07, 1(%0)\n sync.p" ::"r"(0x80000000 | (i << 6)));
	}
}

/* COP0 Config as the original kernel leaves it for programs: kseg0
 * cacheable (K0 = 3), branch prediction (BPE), non-blocking loads (NBE),
 * data and instruction caches (DCE, ICE) and dual issue (DIE). The reset
 * value (0x440) has all of these off: the EE then runs at a fraction of
 * its speed (PCSX2 counts half speed without DIE), and games with
 * per-frame time budgets overrun them (Guitar Hero's intro movie decoder
 * hung waiting for a timer deadline it could no longer reach). The caches
 * are written back and invalidated first so turning them on is safe. */
#define CONFIG_PROGRAM 0x00073443u
void cpu_config_init(void)
{
	flush_dcache();
	flush_icache();
	__asm__ volatile("mtc0 %0, $16\n sync.p" ::"r"(CONFIG_PROGRAM));
}

/* ---- TLB: the standard layout games and homebrew expect ----------------
 * (as listed in ps2sdk's InitTLB, ee/kernel/src/tlbfunc.c, AFL 2.0) */
static const u32 tlb_table[][4] = {
	/* PageMask   EntryHi     EntryLo0    EntryLo1 */
	{0x00000000, 0x70000000, 0x80000007, 0x00000007},   /* scratchpad */
	{0x00006000, 0xFFFF8000, 0x00001E1F, 0x00001F1F},
	{0x00000000, 0x10000000, 0x00400017, 0x00400053},   /* EE registers */
	{0x00000000, 0x10002000, 0x00400097, 0x004000D7},
	{0x00000000, 0x10004000, 0x00400117, 0x00400157},
	{0x00000000, 0x10006000, 0x00400197, 0x004001D7},
	{0x00000000, 0x10008000, 0x00400217, 0x00400257},
	{0x00000000, 0x1000A000, 0x00400297, 0x004002D7},
	{0x00000000, 0x1000C000, 0x00400313, 0x00400357},
	{0x00000000, 0x1000E000, 0x00400397, 0x004003D7},
	{0x0001E000, 0x11000000, 0x00440017, 0x00440415},   /* VU memory */
	{0x0001E000, 0x12000000, 0x00480017, 0x00480415},   /* GS registers */
	{0x01FFE000, 0x1E000000, 0x00780017, 0x007C0017},   /* ROM */
	{0x0007E000, 0x00080000, 0x0000201F, 0x0000301F},   /* RAM, cached */
	{0x0007E000, 0x00100000, 0x0000401F, 0x0000501F},
	{0x0007E000, 0x00180000, 0x0000601F, 0x0000701F},
	{0x001FE000, 0x00200000, 0x0000801F, 0x0000C01F},
	{0x001FE000, 0x00400000, 0x0001001F, 0x0001401F},
	{0x001FE000, 0x00600000, 0x0001801F, 0x0001C01F},
	{0x007FE000, 0x00800000, 0x0002001F, 0x0003001F},
	{0x007FE000, 0x01000000, 0x0004001F, 0x0005001F},
	{0x007FE000, 0x01800000, 0x0006001F, 0x0007001F},
	{0x0007E000, 0x20080000, 0x00002017, 0x00003017},   /* RAM, uncached */
	{0x0007E000, 0x20100000, 0x00004017, 0x00005017},
	{0x0007E000, 0x20180000, 0x00006017, 0x00007017},
	{0x001FE000, 0x20200000, 0x00008017, 0x0000C017},
	{0x001FE000, 0x20400000, 0x00010017, 0x00014017},
	{0x001FE000, 0x20600000, 0x00018017, 0x0001C017},
	{0x007FE000, 0x20800000, 0x00020017, 0x00030017},
	{0x007FE000, 0x21000000, 0x00040017, 0x00050017},
	{0x007FE000, 0x21800000, 0x00060017, 0x00070017},
	{0x0007E000, 0x30100000, 0x0000403F, 0x0000503F},   /* RAM, uncached accelerated */
	{0x0007E000, 0x30180000, 0x0000603F, 0x0000703F},
	{0x001FE000, 0x30200000, 0x0000803F, 0x0000C03F},
	{0x001FE000, 0x30400000, 0x0001003F, 0x0001403F},
	{0x001FE000, 0x30600000, 0x0001803F, 0x0001C03F},
	{0x007FE000, 0x30800000, 0x0002003F, 0x0003003F},
	{0x007FE000, 0x31000000, 0x0004003F, 0x0005003F},
	{0x007FE000, 0x31800000, 0x0006003F, 0x0007003F},
};
#define TLB_ENTRIES (sizeof(tlb_table) / sizeof(tlb_table[0]))

void set_tlb_entry(u32 i, u32 mask, u32 hi, u32 lo0, u32 lo1)
{
	__asm__ volatile(
		"mtc0 %0, $0\n mtc0 %1, $5\n mtc0 %2, $10\n mtc0 %3, $2\n mtc0 %4, $3\n"
		"sync.p\n tlbwi\n sync.p\n" ::"r"(i), "r"(mask), "r"(hi), "r"(lo0), "r"(lo1));
}

void init_tlb(void)
{
	u32 i;
	__asm__ volatile("mtc0 $zero, $6\n sync.p");          /* Wired = 0 */
	for (i = 0; i < 48; i++)                                 /* invalidate all */
		set_tlb_entry(i, 0, 0xE0000000 + (i << 13), 0, 0);
	for (i = 0; i < TLB_ENTRIES; i++)
		set_tlb_entry(i, tlb_table[i][0], tlb_table[i][1], tlb_table[i][2], tlb_table[i][3]);
	__asm__ volatile("mtc0 %0, $6\n sync.p" ::"r"(TLB_ENTRIES));
}

/* ---- start-up ------------------------------------------------------------- */
void kernel_main(void)
{
	u32 *p;
	for (p = _bss_start; p < _bss_end; p++)
		*p = 0;
	kputs("\n# Orion PS2 BIOS - EE kernel\n");
	init_tlb();
	cpu_config_init();
	syscalls_init();
	threads_init();
	intr_init();
	gs_init();
	sif_init();
	kputs("# EE kernel ready\n");
	kernel_start_eeload(0, 0);
}
