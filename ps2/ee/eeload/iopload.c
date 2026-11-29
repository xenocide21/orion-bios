/* Orion PS2 BIOS - EELOAD: loading a program through the IOP.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Uses the IOP's LOADFILE service (SIF RPC) through ps2sdk's EE client:
 * the IOP reads the ELF from its device (cdrom0:, host:, mc0:, ...) and
 * DMAs the segments straight into EE memory. */
#include <kernel.h>
#include <sifrpc.h>
#include <loadfile.h>
#include <sifdma.h>

int printf(const char *fmt, ...);

static void wait_iop_ready(void)
{
	/* SyncEE on the IOP sets SMFLG.BOOTEND once all boot modules run */
	while (!(sceSifGetReg(SIF_REG_SMFLAG) & SIF_STAT_BOOTEND))
		;
}

static void wait_frames(int n)
{
	volatile unsigned long long *csr = (volatile unsigned long long *)0xB2001000;
	while (n--) {
		*csr = 8;
		while (!(*csr & 8))
			;
	}
}

int iop_load_elf(const char *path, unsigned int *entry)
{
	t_ExecData ed;
	int r, tries;
	wait_iop_ready();
	sceSifInitRpc(0);
	SifLoadFileInit();
	/* Right after power-on the drive may still be spinning up and working
	 * out what kind of disc it holds; give it a few seconds. */
	for (tries = 0;; tries++) {
		r = SifLoadElf(path, &ed);
		if (r >= 0 || tries >= 8 || path[0] != 'c')
			break;
		printf("# EELOAD: disc not ready, retrying\n");
		wait_frames(30);
	}
	SifLoadFileExit();
	sceSifExitRpc();
	if (r < 0) {
		printf("# EELOAD: LOADFILE error %d\n", r);
		return -1;
	}
	*entry = (unsigned int)ed.epc;
	return 0;
}
