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

/* Starts sound_start in a thread of its own, so the boot screen runs even
 * while the IOP is still busy (or never answers). The sound thread gets the
 * higher priority: it sleeps on the SIF RPC replies, and the screen loop,
 * which polls the GS without sleeping, runs whenever it is waiting. */
extern void *_gp;
static u8 snd_stack[0x4000] __attribute__((aligned(16)));

static void sound_thread(void *arg)
{
	(void)arg;
	sound_start();
	ExitDeleteThread();
}

void sound_start_async(void)
{
	ee_thread_t t;
	int id;
	ChangeThreadPriority(GetThreadId(), 2);
	t.func = (void *)sound_thread;
	t.stack = snd_stack;
	t.stack_size = sizeof(snd_stack);
	t.gp_reg = &_gp;
	t.initial_priority = 1;
	t.attr = 0;
	t.option = 0;
	id = CreateThread(&t);
	if (id < 0 || StartThread(id, 0) < 0)
		sound_start();               /* no thread: do it here */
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
