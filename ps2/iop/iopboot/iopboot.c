/* Orion PS2 BIOS - IOPBOOT: starts the IOP's module system.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 * The IRX loading code is adapted from ps2sdk's UDNL (iop/system/udnl),
 * Copyright (c) ps2dev, Academic Free License 2.0.
 *
 * Called with the RAM size, the boot mode and, for an update reboot (mode
 * 2, "rom0:UDNL <image>" from the EE), its command line; MODLOAD runs that
 * command once the modules are up.
 *
 * Reads IOPBTCONF from the ROM: one module name per line, SYSMEM and
 * LOADCORE first, "@hex" sets the load address of SYSMEM. IOPBOOT loads
 * SYSMEM and LOADCORE itself, then hands LOADCORE the list of the rest,
 * which it loads and starts in order (the same hand-over as the original:
 * LOADCORE's entry gets a ResetData block). */
typedef unsigned int u32;
typedef unsigned short u16;
typedef unsigned char u8;
typedef short s16;

#define ROM 0xBFC00000u
#define MAX_MODULES 64

typedef struct { char name[10]; u16 ext; u32 size; } romdir_t;

static int name_eq(const char *rom, const char *s, int n)
{
	int i;
	for (i = 0; i < 10; i++) {
		char c = i < n ? s[i] : 0;
		if (rom[i] != c)
			return 0;
		if (!c)
			return 1;
	}
	return n == 10;
}

static const void *rom_find(const char *name, int n, u32 *size)
{
	const romdir_t *d = 0;
	u32 off = 0, i;
	for (i = 0; i < 0x40000; i += 16) {
		d = (const romdir_t *)(ROM + i);
		if (name_eq(d->name, "RESET", 5) && ((d->size + 15) & ~15u) == i)
			break;
	}
	if (i >= 0x40000)
		return 0;
	for (; d->name[0]; d++) {
		if (name_eq(d->name, name, n)) {
			if (size)
				*size = d->size;
			return (const void *)(ROM + off);
		}
		off += (d->size + 15) & ~15u;
	}
	return 0;
}

static void kputs(const char *s)
{
	/* IOP debug output through the SIO-less path emulators show:
	 * nothing portable exists before STDIO, so this is a no-op hook. */
	(void)s;
}

/* ---- IRX loading (from UDNL) ----------------------------------------------- */
typedef struct {
	u8 ident[16];
	u16 type, machine;
	u32 version, entry, phoff, shoff, flags;
	u16 ehsize, phentsize, phnum, shentsize, shnum, shstrndx;
} elf_hdr_t;
typedef struct { u32 type, offset, vaddr, paddr, filesz, memsz, flags, align; } elf_phdr_t;
typedef struct { u32 name, type, flags, addr, offset, size, link, info, addralign, entsize; } elf_shdr_t;
typedef struct { u32 offset, info; } elf_rel_t;
typedef struct {
	u32 module_info, entry, gp_value, text_size, data_size, bss_size;
	u16 version;
	char name[1];
} iopmod_t;
typedef struct { const char *name; u16 version; } iopmod_id_t;

typedef struct {
	void *entry, *gp, *text_start;
	u32 text_size, data_size, bss_size, memsize;
	iopmod_id_t *mod_id;
} modinfo_t;

typedef struct modhdr {               /* the 0x30 bytes before a module's text */
	struct modhdr *next;
	const char *name;
	u16 version, newflags, id, flags;
	void *entry, *gp, *text_start;
	u32 text_size, data_size, bss_size, unused1, unused2;
} modhdr_t;

static int irx_info(const void *module, modinfo_t *mi)
{
	const elf_hdr_t *h = module;
	const elf_phdr_t *ph = (const elf_phdr_t *)((const u8 *)module + h->phoff);
	const iopmod_t *im;
	if (h->ident[0] != 0x7F || h->machine != 8 || h->phnum != 2 || ph[0].type != 0x70000080 ||
	    h->type != 0xFF80)
		return -1;
	im = (const iopmod_t *)((const u8 *)module + ph[0].offset);
	mi->entry = (void *)im->entry;
	mi->gp = (void *)im->gp_value;
	mi->text_size = im->text_size;
	mi->data_size = im->data_size;
	mi->bss_size = im->bss_size;
	mi->memsize = ph[1].memsz;
	mi->mod_id = (iopmod_id_t *)im->module_info;
	return 0;
}

static void irx_load(const void *module, modinfo_t *mi)
{
	const elf_hdr_t *h = module;
	const elf_phdr_t *ph = (const elf_phdr_t *)((const u8 *)module + h->phoff);
	const elf_shdr_t *sh = (const elf_shdr_t *)((const u8 *)module + h->shoff);
	u8 *base = mi->text_start;
	u32 i, s;
	const u32 *src = (const u32 *)((const u8 *)module + ph[1].offset);
	u32 *dst = (u32 *)base;
	modhdr_t *mh = (modhdr_t *)(base - 0x30);

	mi->gp = base + (u32)mi->gp;
	mi->entry = base + (u32)mi->entry;
	if ((u32)mi->mod_id != 0xFFFFFFFF)
		mi->mod_id = (iopmod_id_t *)(base + (u32)mi->mod_id);

	for (i = 0; i < ph[1].filesz / 4; i++)
		dst[i] = src[i];
	for (; i < ph[1].memsz / 4; i++)
		dst[i] = 0;

	for (s = 1; s < h->shnum; s++) {
		const elf_rel_t *r;
		u32 n;
		if (sh[s].type != 9)                                  /* SHT_REL */
			continue;
		r = (const elf_rel_t *)((const u8 *)module + sh[s].offset);
		n = sh[s].size / sh[s].entsize;
		for (i = 0; i < n; i++, r++) {
			u32 *p = (u32 *)(base + r->offset), t;
			switch (r->info & 0xFF) {
			case 1:                                           /* R_MIPS_16 */
				*p = (*p & 0xFFFF0000) | (((u32)base + *(s16 *)p) & 0xFFFF);
				break;
			case 2:                                           /* R_MIPS_32 */
				*p += (u32)base;
				break;
			case 4:                                           /* R_MIPS_26 */
				*p = ((((u32)base + (((*p & 0x03FFFFFF) << 2) | ((u32)p & 0xF0000000))) << 4) >> 6) |
				     (*p & 0xFC000000);
				break;
			case 5: {                                         /* R_MIPS_HI16 + LO16 */
				u32 *lo = (u32 *)(base + r[1].offset);
				t = ((*p & 0xFFFF) << 16) + (u32)(int)*(s16 *)lo + (u32)base;
				*p = (*p & 0xFFFF0000) | ((((t >> 15) + 1) >> 1) & 0xFFFF);
				*lo = (*lo & 0xFFFF0000) | (t & 0xFFFF);
				r++, i++;
				break;
			}
			default:
				break;
			}
		}
	}

	mh->next = 0;
	mh->name = (u32)mi->mod_id != 0xFFFFFFFF ? mi->mod_id->name : 0;
	mh->version = (u32)mi->mod_id != 0xFFFFFFFF ? mi->mod_id->version : 0;
	mh->newflags = 0;
	mh->id = 0;
	mh->entry = mi->entry;
	mh->gp = mi->gp;
	mh->text_start = mi->text_start;
	mh->text_size = mi->text_size;
	mh->data_size = mi->data_size;
	mh->bss_size = mi->bss_size;
}

/* ---- boot ---------------------------------------------------------------------- */
typedef struct {
	u32 MemSize, BootMode;
	const char *command;
	void *StartAddress;
	void *IOPRPBuffer;
	u32 IOPRPBufferSize, NumModules;
	const void **ModData;
} reset_data_t;

static reset_data_t rd;
static const void *mods[MAX_MODULES + 1];

static void __attribute__((noreturn)) fail(void)
{
	for (;;)
		*(volatile u8 *)0x80000000 = 2;
}

static u32 parse_hex(const char **pp, const char *end)
{
	u32 v = 0;
	const char *p = *pp;
	for (; p < end; p++) {
		char c = *p;
		if (c >= '0' && c <= '9') v = v * 16 + c - '0';
		else if (c >= 'a' && c <= 'f') v = v * 16 + c - 'a' + 10;
		else if (c >= 'A' && c <= 'F') v = v * 16 + c - 'A' + 10;
		else break;
	}
	*pp = p;
	return v;
}

static int updater_skip(const char *l, int len)
{
	static const char *const skip[] = { "SIFMAN", "SIFCMD", "SIFINIT", "REBOOT", "LOADFILE",
	                                    "CDVDFSV", "FILEIO", "SECRMAN", "EESYNC", 0 };
	int i, j;
	for (i = 0; skip[i]; i++) {
		for (j = 0; j < len && skip[i][j] && skip[i][j] == l[j]; j++)
			;
		if (j == len && !skip[i][j])
			return 1;
	}
	return 0;
}

void __attribute__((noreturn)) iopboot_main(u32 mem_mb, u32 boot_mode, const char *command)
{
	u32 size, start = 0x800;
	const char *conf = rom_find("IOPBTCONF", 9, &size), *p, *end;
	modinfo_t m0, m1;
	u32 free_start;
	int n = 0;

	if (!conf)
		fail();
	for (p = conf, end = conf + size; p < end;) {
		const char *l = p;
		int len;
		while (p < end && *p >= 0x20)
			p++;
		len = (int)(p - l);
		while (p < end && *p < 0x20)
			p++;
		if (!len || l[0] == '#')
			continue;
		if (l[0] == '@') {
			l++;
			start = parse_hex(&l, l + len - 1);
			continue;
		}
		/* An update reboot ("rom0:UDNL <image>") only has to read the
		 * image and reboot again with it, so leave out everything that
		 * talks to the EE: a game that restarts its CD library straight
		 * after asking for the reboot would otherwise be answered by this
		 * short-lived IOP (its CD driver re-initialised in the middle of
		 * UDNL's read, or its reply lost in the second reboot). The EE
		 * keeps retrying until the final IOP is up, as with the original. */
		if (boot_mode == 2 && updater_skip(l, len))
			continue;
		if (n < MAX_MODULES) {
			const void *m = rom_find(l, len > 10 ? 10 : len, 0);
			if (!m)
				fail();
			mods[n++] = m;
		}
	}
	mods[n] = 0;
	if (n < 2)
		fail();

	rd.MemSize = mem_mb ? mem_mb : 2;
	rd.BootMode = boot_mode;
	rd.command = boot_mode == 2 ? command : 0;
	rd.IOPRPBuffer = 0;
	rd.IOPRPBufferSize = 0;
	rd.NumModules = n;
	rd.ModData = mods;

	/* SYSMEM, then LOADCORE right after the memory SYSMEM keeps */
	if (irx_info(mods[0], &m0) < 0)
		fail();
	m0.text_start = (void *)(start + 0x30);
	irx_load(mods[0], &m0);
	free_start = ((u32 (*)(u32))m0.entry)(rd.MemSize << 20);

	if (irx_info(mods[1], &m1) < 0)
		fail();
	m1.text_start = (void *)(free_start + 0x30);
	irx_load(mods[1], &m1);

	rd.StartAddress = m0.text_start;
	kputs("IOPBOOT: starting LOADCORE\n");
	((void (*)(reset_data_t *))m1.entry)(&rd);
	fail();
}
