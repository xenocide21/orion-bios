/* Orion PS2 BIOS - EELOAD: loads a program and starts it.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 *   EELOAD                  (power-on) loads the default, rom0:OSDSYS
 *   EELOAD <path> [args]    loads <path> and passes it [args]
 *
 * rom0: files are read straight from the BIOS ROM. Other devices
 * (cdrom0:, host:, mc0:) are read through the IOP. */
typedef unsigned int u32;
typedef unsigned short u16;
typedef unsigned char u8;

/* The default target. PCSX2's fast boot finds this string (8-byte aligned)
 * and writes the disc's boot path over it, so it gets room to grow. */
static char default_path[256] __attribute__((aligned(16))) = "rom0:OSDSYS";

static inline int syscall2(int n, u32 a0, u32 a1)
{
	register u32 v1 __asm__("$3") = n, ra0 __asm__("$4") = a0, ra1 __asm__("$5") = a1;
	register int v0 __asm__("$2");
	__asm__ volatile("syscall\n\tnop" : "=r"(v0) : "r"(v1), "r"(ra0), "r"(ra1) : "memory");
	return v0;
}
static inline int syscall4(int n, u32 a0, u32 a1, u32 a2, u32 a3)
{
	register u32 v1 __asm__("$3") = n, r0 __asm__("$4") = a0, r1 __asm__("$5") = a1,
	                r2 __asm__("$6") = a2, r3 __asm__("$7") = a3;
	register int v0 __asm__("$2");
	__asm__ volatile("syscall\n\tnop" : "=r"(v0) : "r"(v1), "r"(r0), "r"(r1), "r"(r2), "r"(r3) : "memory");
	return v0;
}
#define ExecPS2(e, g, c, v) syscall4(7, (u32)(e), (u32)(g), (u32)(c), (u32)(v))
#define FlushCache(m) syscall2(100, (m), 0)
#define Exit(s) syscall2(4, (s), 0)

static void puts_sio(const char *s)
{
	while (*s) {
		if (*s == '\n')
			*(volatile u8 *)0xB000F180 = '\r';
		*(volatile u8 *)0xB000F180 = (u8)*s++;
	}
}

static int strneq(const char *a, const char *b, int n)
{
	while (n--) {
		if (*a != *b)
			return 0;
		if (!*a)
			return 1;
		a++, b++;
	}
	return 1;
}

typedef struct { char name[10]; u16 ext; u32 size; } romdir_t;

static const void *rom_find(const char *name, u32 *size)
{
	const romdir_t *d;
	u32 off = 0, i;
	for (i = 0; i < 0x40000; i += 16) {
		d = (const romdir_t *)(0xBFC00000 + i);
		if (strneq(d->name, "RESET", 10) && ((d->size + 15) & ~15u) == i)
			break;
	}
	if (i >= 0x40000)
		return 0;
	for (; d->name[0]; d++) {
		if (strneq(d->name, name, 10)) {
			*size = d->size;
			return (const void *)(0xBFC00000 + off);
		}
		off += (d->size + 15) & ~15u;
	}
	return 0;
}

typedef struct {
	u8 ident[16];
	u16 type, machine;
	u32 version, entry, phoff, shoff, flags;
	u16 ehsize, phentsize, phnum, shentsize, shnum, shstrndx;
} elf_hdr_t;
typedef struct { u32 type, offset, vaddr, paddr, filesz, memsz, flags, align; } elf_phdr_t;

static int load_elf_image(const u8 *img, u32 *entry)
{
	const elf_hdr_t *h = (const elf_hdr_t *)img;
	int i;
	if (img[0] != 0x7F || img[1] != 'E' || img[2] != 'L' || img[3] != 'F')
		return -1;
	for (i = 0; i < h->phnum; i++) {
		const elf_phdr_t *p = (const elf_phdr_t *)(img + h->phoff + i * h->phentsize);
		u8 *d = (u8 *)p->vaddr;
		const u8 *s = img + p->offset;
		u32 n;
		if (p->type != 1)
			continue;
		for (n = 0; n < p->filesz; n++)
			d[n] = s[n];
		for (; n < p->memsz; n++)
			d[n] = 0;
	}
	*entry = h->entry;
	FlushCache(0);
	FlushCache(2);
	return 0;
}

int iop_load_elf(const char *path, u32 *entry);   /* iopload.c */

int main(int argc, char **argv)
{
	const char *path = argc >= 2 ? argv[1] : default_path;
	u32 entry = 0;
	int r = -1;

	puts_sio("# EELOAD: ");
	puts_sio(path);
	puts_sio("\n");

	if (strneq(path, "rom0:", 5)) {
		u32 size;
		const u8 *img = rom_find(path + 5, &size);
		if (img)
			r = load_elf_image(img, &entry);
	} else {
		r = iop_load_elf(path, &entry);
	}
	if (r < 0) {
		/* fall back to the boot screen. Only default_path may spell out
		 * the full "rom0:" + "OSDSYS" path: PCSX2 looks for that string. */
		static char *osd[1];
		const u8 *img;
		u32 size;
		puts_sio("# EELOAD: cannot load it\n");
		img = rom_find("OSDSYS", &size);
		if (img && !(strneq(path, "rom0:", 5) && strneq(path + 5, "OSDSYS", 7)) &&
		    load_elf_image(img, &entry) == 0) {
			osd[0] = "OSDSYS";
			ExecPS2(entry, 0, 1, osd);
		}
		for (;;)
			;
	}
	/* the program gets argv[0] = its own path, then the extra arguments */
	ExecPS2(entry, 0, argc >= 2 ? argc - 1 : 1, argc >= 2 ? argv + 1 : (char **)&path);
	return 0;
}
