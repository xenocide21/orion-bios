/* Orion PS2 BIOS - reset: find the next stage in the ROM and start it.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Runs from ROM with no data or bss: only the stack is writable.
 *   EE:  copies KERNEL (a flat image for 0x80000000) and enters it at
 *        0x80001000.
 *   IOP: enters IOPBOOT in place (it copies itself to RAM). */
typedef unsigned int u32;
typedef unsigned short u16;

typedef struct {
	char name[10];
	u16 ext;
	u32 size;
} romdir_t;

#define ROM 0xBFC00000u

static int name_eq(const char *a, const char *b)
{
	int i;
	for (i = 0; i < 10; i++) {
		if (a[i] != b[i])
			return 0;
		if (!a[i])
			return 1;
	}
	return 1;
}

static const void *rom_find(const char *name, u32 *size)
{
	const romdir_t *d = (const romdir_t *)ROM;
	u32 off = 0;
	int i;
	/* the directory is the file after RESET: its first entry is RESET,
	 * whose size is the directory's own offset */
	for (i = 0; i < 0x40000; i += 16) {
		d = (const romdir_t *)(ROM + i);
		if (name_eq(d->name, "RESET") && ((d->size + 15) & ~15u) == (u32)i)
			break;
	}
	for (; d->name[0]; d++) {
		if (name_eq(d->name, name)) {
			*size = d->size;
			return (const void *)(ROM + off);
		}
		off += (d->size + 15) & ~15u;
	}
	return 0;
}

static void copy(volatile u32 *dst, const u32 *src, u32 n)
{
	n = (n + 3) >> 2;
	while (n--)
		*dst++ = *src++;
}

static void __attribute__((noreturn)) halt(void)
{
	for (;;)
		;
}

void __attribute__((noreturn)) ee_reset(void)
{
	u32 size;
	const u32 *k = rom_find("KERNEL", &size);
	if (!k)
		halt();
	copy((volatile u32 *)0xA0000000, k, size);   /* uncached: no cache to flush */
	((void (*)(void))0x80001000)();
	halt();
}

void __attribute__((noreturn)) iop_reset(void)
{
	u32 size;
	const u32 *b = rom_find("IOPBOOT", &size);
	if (!b)
		halt();
	/* IOPBOOT starts executing at its first byte (it copies itself to RAM):
	 * 2 MB of RAM, hard reset, no command line */
	((void (*)(u32, u32, const char *))b)(2, 0, 0);
	halt();
}

/* Fixed tables at ROM offset 0x2000 that IOP reboot code (MODLOAD, UDNL)
 * reads: 0x2008/0x200C point to SSBUS register setups to apply (IOP mode,
 * PS1 mode; lists of {register, value} ending with 0, here empty) and
 * 0x2010/0x2014 hold the cache control value for each mode. */
static const u32 ssbus_none[2] = { 0, 0 };
__attribute__((section(".rom2000"), used)) static const u32 rom_tables[6] = {
	0, 0, (u32)ssbus_none, (u32)ssbus_none, 0x0001E988, 0x0001E988,
};
