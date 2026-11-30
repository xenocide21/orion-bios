/* Orion PS2 BIOS - synthetic test disc program.
 * Proves the BIOS booted a disc: prints its arguments on the EE serial
 * port, talks to the IOP over SIF RPC, then paints the screen green. */
#include <kernel.h>
#include <sifrpc.h>
#include <iopcontrol.h>
#include <loadfile.h>
#include <fileio.h>

int printf(const char *fmt, ...);
typedef unsigned long long u64x;
static u64x pkt[32] __attribute__((aligned(64)));

/* 512 KB of known data in the second program segment: checks that the
 * loader copied it from the right place in the file. */
extern const unsigned int pattern[], pattern_end[];
__asm__(".section .rodata\n.balign 16\n.globl pattern\npattern:\n.incbin \"pattern.bin\"\n.globl pattern_end\npattern_end:\n.previous\n");

/* The kernel patch protocol, as program libraries apply it at start-up
 * (here with ps2sdk's alarm patch, AFL 2.0, built from its source): the
 * patch code goes to 0x80076000 and a user-mode dispatcher to 0x82000, then
 * SetSyscall installs its SetAlarm (0xFC...) and its TIM3 handler (0x12C). */
__asm__(".section .rodata\n.balign 16\n.globl srcfile\nsrcfile:\n.incbin \"srcfile.bin\"\n.globl srcfile_end\nsrcfile_end:\n"
        ".balign 16\n.globl eenull\neenull:\n.incbin \"eenull.bin\"\n.globl eenull_end\neenull_end:\n.previous\n");
extern const unsigned char srcfile[], srcfile_end[], eenull[], eenull_end[];
static int raw_sc(int n, unsigned int a0, unsigned int a1, unsigned int a2)
{
	register int v1 __asm__("$3") = n;
	register unsigned int r4 __asm__("$4") = a0, r5 __asm__("$5") = a1, r6 __asm__("$6") = a2;
	register int v0 __asm__("$2");
	__asm__ volatile("syscall\n nop" : "=r"(v0) : "r"(v1), "r"(r4), "r"(r5), "r"(r6) : "memory");
	return v0;
}
static void kcopy(void *d, const void *s, int n)
{
	unsigned char *dd = d;
	const unsigned char *ss = s;
	while (n--)
		*dd++ = *ss++;
}
static volatile int alarm_hits;
static void alarm_cb(int id, unsigned short time, void *arg)
{
	(void)id; (void)time; (void)arg;
	alarm_hits++;
}
static void test_alarm_patch(void)
{
	static const int sc[] = {0xFC, 0xFD, 0xFE, 0xFF, 0x12C, 0x08};
	int i, t;
	raw_sc(0x74, 0x5A, (unsigned int)kcopy, 0);
	raw_sc(0x5A, 0x80076000, (unsigned int)srcfile, srcfile_end - srcfile);
	raw_sc(0x5A, 0x00082000, (unsigned int)eenull, eenull_end - eenull);
	raw_sc(0x64, 0, 0, 0);
	raw_sc(0x64, 2, 0, 0);
	raw_sc(0x74, 0x5B, 0x80076000, 0);
	for (i = 0; i < 6; i++)
		raw_sc(0x74, sc[i], raw_sc(0x5B, sc[i], 0, 0), 0);
	for (i = 0; i < 3; i++) {
		int id = raw_sc(0xFC, 1000 * (i + 1), (unsigned int)alarm_cb, 0);   /* HSYNC ticks */
		if (id < 0)
			printf("# TESTDISC: SetAlarm failed %d\n", id);
	}
	for (t = 0; t < 50000000 && alarm_hits < 3; t++)
		;
	printf("# TESTDISC: patched alarms fired %d of 3\n", alarm_hits);
}

int main(int argc, char **argv)
{
	volatile u64x *q = (volatile u64x *)((unsigned int)pkt | 0x20000000);
	int i, n = 0;
	printf("# TESTDISC: running, argc %d\n", argc);
	{
		const unsigned int *p;
		unsigned int k = 0, bad = 0;
		for (p = pattern; p < pattern_end; p++, k++)
			if (*p != k * 2654435761u)
				bad++;
		printf("# TESTDISC: segment data %s (%u words, %u wrong)\n", bad ? "BAD" : "ok", k, bad);
	}
	test_alarm_patch();
	for (i = 0; i < argc; i++)
		printf("# TESTDISC: argv[%d] = %s\n", i, argv[i]);
	sceSifInitRpc(0);
	printf("# TESTDISC: SIF RPC up\n");

	/* What programs usually do first: reboot the IOP, wait for it, then
	 * load the controller and memory card drivers from the BIOS. */
	while (!SifIopReset("", 0))
		;
	while (!SifIopSync())
		;
	printf("# TESTDISC: IOP reset done\n");
	sceSifInitRpc(0);
	SifLoadFileInit();
	{
		char buf[16] = { 0 };
		int fd = fioOpen("rom0:ROMVER", 1), n;
		n = fd >= 0 ? fioRead(fd, buf, 14) : -1;
		printf("# TESTDISC: rom0:ROMVER fd %d read %d '%s'\n", fd, n, buf);
		if (fd >= 0)
			fioClose(fd);
		fd = fioOpen("rom0:SIO2MAN", 1);
		n = fd >= 0 ? fioLseek(fd, 0, 2) : -1;
		if (fd >= 0) {
			fioLseek(fd, 0, 0);
			fioRead(fd, buf, 8);
			fioClose(fd);
		}
		printf("# TESTDISC: rom0:SIO2MAN fd %d size %d head %02x %02x %02x %02x\n", fd, n,
		       (unsigned char)buf[0], (unsigned char)buf[1], (unsigned char)buf[2], (unsigned char)buf[3]);
	}
	printf("# TESTDISC: SIO2MAN %d\n", SifLoadModule("rom0:SIO2MAN", 0, 0));
	printf("# TESTDISC: PADMAN %d\n", SifLoadModule("rom0:PADMAN", 0, 0));
	printf("# TESTDISC: MCMAN %d\n", SifLoadModule("rom0:MCMAN", 0, 0));
	printf("# TESTDISC: MCSERV %d\n", SifLoadModule("rom0:MCSERV", 0, 0));
	SifLoadFileExit();

	/* Games start the CD library before rebooting: the IOP's CD driver then
	 * runs its exit sequence (it reads sectors 17-64) during the reboot. */
	{
		extern int sceCdInit(int mode);
		extern int sceCdMmode(int media);
		printf("# TESTDISC: sceCdInit %d\n", sceCdInit(0));
		printf("# TESTDISC: sceCdMmode %d\n", sceCdMmode(2));
	}
	/* What games do: reboot the IOP into their own module image */
	while (!SifIopReset("rom0:UDNL cdrom0:\\MODULES\\IOPRP.IMG;1", 0))
		;
	/* Some games start the CD library again straight away, without waiting
	 * for the IOP: that reaches the CD driver while UDNL is still reading
	 * the image (padded to 128 KB, so the read takes a while). */
	{
		extern int sceCdInit(int mode);
		extern int sceCdMmode(int media);
		printf("# TESTDISC: sceCdInit during reboot %d\n", sceCdInit(0));
		printf("# TESTDISC: sceCdMmode %d\n", sceCdMmode(2));     /* DVD, as games do */
	}
	while (!SifIopSync())
		;
	printf("# TESTDISC: IOPRP reboot done\n");
	sceSifInitRpc(0);
	/* Reading a disc file the way the IOP's module loader does (seeks, then
	 * many small reads) must give the same bytes as one big read. */
	{
		static unsigned char a[32768], b[32768];
		int fd = fioOpen("cdrom0:\\MODULES\\CDVDSTM.IRX;1", 1), n, i, bad = -1, small = 0;
		n = fd >= 0 ? fioLseek(fd, 0, 2) : -1;
		if (n > (int)sizeof(a))
			n = sizeof(a);
		if (fd >= 0) {
			fioLseek(fd, 0, 0);
			fioRead(fd, a, n);
			fioLseek(fd, 0, 0);
			for (i = 0; i + 8 <= n; i += 8)
				small += fioRead(fd, b + i, 8);
			/* then seeks around the file, the way section headers and
			 * relocations are read */
			{
				unsigned int r = 12345, off, len, k;
				for (k = 0; k < 200 && bad < 0; k++) {
					r = r * 1103515245u + 12345u;
					off = (r >> 8) % n;
					len = 1 + ((r >> 20) % 3000);
					if (off + len > (unsigned)n)
						len = n - off;
					fioLseek(fd, off, 0);
					if (fioRead(fd, b, len) != (int)len) {
						bad = 100000 + k;
						break;
					}
					for (i = 0; i < (int)len; i++)
						if (b[i] != a[off + i]) {
							bad = 200000 + k;
							printf("# TESTDISC: seek read %u+%u wrong at %d\n", off, len, i);
							break;
						}
				}
				fioLseek(fd, 0, 0);
				for (i = 0; i + 8 <= n; i += 8)
					fioRead(fd, b + i, 8);
			}
			for (i = 0; i + 8 <= n && bad < 0; i++)
				if (a[i] != b[i]) {
					bad = i;
					break;
				}
			fioClose(fd);
		}
		{
			unsigned int sum = 0;
			for (i = 0; i < n; i++)
				sum = sum * 31 + a[i];
			printf("# TESTDISC: disc file %d bytes, sum %08x, 8-byte reads %d, first difference %d\n", n, sum, small, bad);
		}
	}
	/* and what they do next: load modules from the disc, some after
	 * clearing all free IOP memory */
	SifLoadFileInit();
	printf("# TESTDISC: memory clear module %d\n", SifLoadModule("cdrom0:\\MODULES\\MEMCLR.IRX;1", 0, 0));
	printf("# TESTDISC: disc module %d\n", SifLoadModule("cdrom0:\\MODULES\\CDVDSTM.IRX;1", 0, 0));
	SifLoadFileExit();
	SetGsCrt(1, 2, 0);
	*(volatile u64x *)0xB2000000 = 0xFF25;
	*(volatile u64x *)0xB2000070 = 10ull << 9;
	*(volatile u64x *)0xB2000080 = 652ull | (50ull << 12) | (3ull << 23) | (2559ull << 32) | (447ull << 44);
	q[n++] = 7 | (1ull << 15) | (1ull << 60); q[n++] = 0xE;   /* 7 x A+D */
	q[n++] = 10ull << 16; q[n++] = 0x4C;
	q[n++] = (639ull << 16) | (447ull << 48); q[n++] = 0x40;
	q[n++] = 0x30000; q[n++] = 0x47;
	q[n++] = 6; q[n++] = 0x00;
	q[n++] = 0x20 | (0xC0 << 8) | (0x40ull << 16) | (0x80ull << 24); q[n++] = 0x01;
	q[n++] = 0; q[n++] = 0x05;
	q[n++] = (640ull << 4) | ((448ull << 4) << 16); q[n++] = 0x05;
	FlushCache(0);
	*(volatile unsigned int *)0xB000A010 = (unsigned int)pkt & 0x0FFFFFFF;
	*(volatile unsigned int *)0xB000A020 = n / 2;
	*(volatile unsigned int *)0xB000A000 = 0x101;
	while (*(volatile unsigned int *)0xB000A000 & 0x100)
		;
	printf("# TESTDISC: painted\n");
	for (;;)
		;
	return 0;
}
