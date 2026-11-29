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

int main(int argc, char **argv)
{
	volatile u64x *q = (volatile u64x *)((unsigned int)pkt | 0x20000000);
	int i, n = 0;
	printf("# TESTDISC: running, argc %d\n", argc);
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

	/* What games do: reboot the IOP into their own module image */
	while (!SifIopReset("rom0:UDNL cdrom0:\\IOPRP.IMG;1", 0))
		;
	while (!SifIopSync())
		;
	printf("# TESTDISC: IOPRP reboot done\n");
	sceSifInitRpc(0);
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
