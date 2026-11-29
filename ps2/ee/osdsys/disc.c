/* Orion PS2 BIOS - OSDSYS: finding and starting a PS2 disc.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Reads cdrom0:\SYSTEM.CNF through the IOP (FILEIO over SIF RPC) and takes
 * the program from its BOOT2 line. */
#include <kernel.h>
#include <sifrpc.h>
#include <sifdma.h>
#include <fileio.h>
#include <loadfile.h>

int printf(const char *fmt, ...);

static int rpc_up;

static void rpc_init(void)
{
	if (rpc_up)
		return;
	while (!(sceSifGetReg(SIF_REG_SMFLAG) & SIF_STAT_BOOTEND))
		;
	sceSifInitRpc(0);
	rpc_up = 1;
}

/* Starts the boot sound on the IOP: returns once it is playing. */
void sound_start(void)
{
	rpc_init();
	SifLoadFileInit();
	if (SifLoadModule("rom0:LIBSD", 0, 0) >= 0)
		SifLoadModule("rom0:ORIONSND", 0, 0);
	SifLoadFileExit();
}

/* Returns 1 and the boot path for a PS2 disc, 0 when there is none (yet),
 * -1 for a disc this BIOS can't start (a PlayStation 1 disc). */
int disc_find_boot(char *path, int size)
{
	static char cnf[2048];
	int fd, n, i;
	rpc_init();
	fd = fioOpen("cdrom0:\\SYSTEM.CNF;1", O_RDONLY);
	if (fd < 0)
		return 0;
	n = fioRead(fd, cnf, sizeof(cnf) - 1);
	fioClose(fd);
	if (n <= 0)
		return 0;
	cnf[n] = 0;
	for (i = 0; i < n; i++) {
		const char *p = &cnf[i];
		int k = 0;
		if (i && cnf[i - 1] != '\n' && cnf[i - 1] != '\r')
			continue;
		if (p[0] != 'B' || p[1] != 'O' || p[2] != 'O' || p[3] != 'T')
			continue;
		if (p[4] != '2')
			return -1;                  /* BOOT = cdrom:... : a PS1 disc */
		p += 5;
		while (*p == ' ' || *p == '\t' || *p == '=')
			p++;
		while (*p && *p != '\r' && *p != '\n' && k < size - 1)
			path[k++] = *p++;
		while (k && (path[k - 1] == ' ' || path[k - 1] == '\t'))
			k--;
		path[k] = 0;
		return k ? 1 : 0;
	}
	return 0;
}
