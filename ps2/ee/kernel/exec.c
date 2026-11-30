/* Orion PS2 BIOS - EE kernel: loading and starting programs.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Every program start goes through EELOAD, like the original: the kernel
 * copies EELOAD from ROM to 0x82000 and runs it as the main thread with
 * the path to load as argv[1] ("EELOAD <path> <args...>"). At power-on it
 * gets no arguments and loads its built-in default, "rom0:OSDSYS".
 * Emulators rely on this: PCSX2 watches for EELOAD's main() to start a
 * disc straight away ("fast boot"). */
#include "kernel.h"

#define EELOAD_ADDR 0x00082000

void sys_SifSetDChain(void);

typedef struct {
	u8 ident[16];
	u16 type, machine;
	u32 version, entry, phoff, shoff, flags;
	u16 ehsize, phentsize, phnum, shentsize, shnum, shstrndx;
} elf_hdr_t;

typedef struct {
	u32 type, offset, vaddr, paddr, filesz, memsz, flags, align;
} elf_phdr_t;

/* Argument copies made before anything is torn down (the caller's strings
 * may live in memory the next program overwrites). */
#define XARGS_MAX 16
static char xarg_buf[512];
static char *xarg_v[XARGS_MAX];

static int copy_args(const char *first, int argc, char **argv)
{
	int i, n = 0, c = 0;
	if (first) {
		u32 len = kstrlen(first) + 1;
		kmemcpy(xarg_buf, first, len);
		xarg_v[c++] = xarg_buf;
		n = (int)len;
	}
	for (i = 0; i < argc && c < XARGS_MAX && argv; i++) {
		u32 len = kstrlen(argv[i]) + 1;
		if (n + len > sizeof(xarg_buf))
			break;
		kmemcpy(xarg_buf + n, argv[i], len);
		xarg_v[c++] = xarg_buf + n;
		n += (int)len;
	}
	return c;
}

int exec_load_elf(const void *image, u32 size, u32 *entry, u32 *gp)
{
	const elf_hdr_t *h = image;
	int i;
	if (size < sizeof(*h) || h->ident[0] != 0x7F || h->ident[1] != 'E' ||
	    h->ident[2] != 'L' || h->ident[3] != 'F')
		return -1;
	for (i = 0; i < h->phnum; i++) {
		const elf_phdr_t *p = (const elf_phdr_t *)((const u8 *)image + h->phoff + i * h->phentsize);
		if (p->type != 1 || !p->memsz)
			continue;
		kmemcpy((void *)p->vaddr, (const u8 *)image + p->offset, p->filesz);
		if (p->memsz > p->filesz)
			kmemset((u8 *)p->vaddr + p->filesz, 0, p->memsz - p->filesz);
	}
	*entry = h->entry;
	if (gp)
		*gp = 0;
	flush_dcache();
	flush_icache();
	return 0;
}

/* Tear down the current program and run 'entry' as the new main thread.
 * Called from kernel_main (no thread yet) or from inside a syscall; either
 * way it leaves through resume_ctx and never returns. */
static void __attribute__((noreturn)) start_main(u32 entry, u32 gp, int argc, char **argv)
{
	threads_reset_all();
	intr_init();
	thread_create_main((void *)entry, (void *)gp, argc, argv);
	kdepth = 0;
	resume_ctx(schedule());
}

void kernel_start_eeload(int argc, char **argv)
{
	u32 size, entry;
	const void *img = rom_find("EELOAD", &size);
	if (!img)
		kpanic("EELOAD missing from ROM");
	if (argc > 0)
		argc = copy_args(0, argc, argv);
	if (exec_load_elf(img, size, &entry, 0) < 0)
		kpanic("EELOAD is not an ELF");
	if (entry != EELOAD_ADDR)
		kprintf("# EELOAD entry %x (expected %x)\n", entry, EELOAD_ADDR);
	start_main(entry, 0, argc, argc ? xarg_v : 0);
}

void kernel_exec(const char *path, int argc, char **argv)
{
	/* argv[0] = "EELOAD", argv[1] = path, then the caller's arguments;
	 * built on the kernel stack, then copied by kernel_start_eeload. */
	char *v[XARGS_MAX];
	int i, n = 0;
	v[n++] = "EELOAD";
	v[n++] = (char *)path;
	for (i = 0; i < argc && argv && n < XARGS_MAX; i++)
		v[n++] = argv[i];
	kernel_start_eeload(n, v);
}

/* ---- syscalls --------------------------------------------------------------- */
s32 sys_LoadExecPS2(const char *path, int argc, char **argv)
{
	/* Some discs pass a bare "\\FILE.ELF;1" with no device; the original
	 * loader takes that as the disc. */
	static char full[128];
	int i, dev = 0;
	for (i = 0; path && path[i]; i++)
		if (path[i] == ':')
			dev = 1;
	if (path && !dev && i < (int)sizeof(full) - 8) {
		kmemcpy(full, "cdrom0:", 7);
		kmemcpy(full + 7, path, i + 1);
		path = full;
	}
	kprintf("# kernel: LoadExecPS2(%s)\n", path ? path : "?");
	kernel_exec(path, argc, argv);
}

s32 sys_ExecPS2(void *entry, void *gp, int argc, char **argv)
{
	argc = copy_args(0, argc, argv);
	kprintf("# kernel: ExecPS2 entry %x, %d args%s%s\n", (u32)entry, argc, argc ? ", " : "", argc ? xarg_v[0] : "");
	start_main((u32)entry, (u32)gp, argc, xarg_v);
}

s32 sys_ExecOSD(int argc, char **argv)
{
	kprintf("# kernel: ExecOSD\n");
	kernel_exec("rom0:OSDSYS", argc, argv);
}

s32 sys_Exit(int status)
{
	kprintf("# kernel: Exit(%d)\n", status);
	(void)status;
	kernel_exec("rom0:OSDSYS", 0, 0);
}

/* ResetEE(mask): bit 0 DMAC, 1 VU0, 2 VU1, 3 IPU, 4 GIF */
s32 sys_ResetEE(u32 mask)
{
	if (mask & 1) {
		static const u32 chans[] = { 0x10008000, 0x10009000, 0x1000A000, 0x1000B000,
		                             0x1000B400, 0x1000C000, 0x1000C400, 0x1000C800,
		                             0x1000D000, 0x1000D400 };
		int i;
		for (i = 0; i < 10; i++) {
			HW32(chans[i]) = 0;           /* CHCR */
			HW32(chans[i] + 0x10) = 0;    /* MADR */
			HW32(chans[i] + 0x20) = 0;    /* QWC */
			HW32(chans[i] + 0x30) = 0;    /* TADR */
		}
		HW32(D_STAT) = HW32(D_STAT) & 0x0000FFFF;
		HW32(D_PCR) = 0;
		HW32(D_SQWC) = 0;
		HW32(D_RBSR) = 0;
		HW32(D_RBOR) = 0;
		HW32(D_CTRL) = 1;
		sys_SifSetDChain();
	}
	if (mask & 2)
		HW32(VIF0_STAT + 0x10) = 1;          /* VIF0_FBRST reset */
	if (mask & 4)
		HW32(VIF1_STAT + 0x10) = 1;
	if (mask & 8)
		HW32(0x10002010) = 0x40000000;       /* IPU_CTRL reset */
	if (mask & 16)
		HW32(GIF_CTRL) = 1;
	return 0;
}
