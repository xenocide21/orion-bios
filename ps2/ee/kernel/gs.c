/* Orion PS2 BIOS - EE kernel: GS video mode (SetGsCrt) and IMR.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * SMODE1 values as used by ps2sdk's graph library (ee/graph/src/graph_mode.c,
 * AFL 2.0); the sync timings are the standard NTSC/PAL ones. */
#include "kernel.h"

#define SMODE1(RC, LC, T1248, SLCK, CMOD, EX, PRST, SINT, XPCK, PCK2, SPML, GCONT, PHS, PVS, PEHS, PEVS, \
               CLKSEL, NVCK, SLCK2, VCKSEL, VHP)                                                        \
	((u64)(RC) << 0 | (u64)(LC) << 3 | (u64)(T1248) << 10 | (u64)(SLCK) << 12 | (u64)(CMOD) << 13 |   \
	 (u64)(EX) << 15 | (u64)(PRST) << 16 | (u64)(SINT) << 17 | (u64)(XPCK) << 18 | (u64)(PCK2) << 19 | \
	 (u64)(SPML) << 21 | (u64)(GCONT) << 25 | (u64)(PHS) << 26 | (u64)(PVS) << 27 | (u64)(PEHS) << 28 | \
	 (u64)(PEVS) << 29 | (u64)(CLKSEL) << 30 | (u64)(NVCK) << 32 | (u64)(SLCK2) << 33 |                 \
	 (u64)(VCKSEL) << 34 | (u64)(VHP) << 36)
#define SYNCH1(HFP, HBP, HSEQ, HSVS, HS) \
	((u64)(HFP) | (u64)(HBP) << 11 | (u64)(HSEQ) << 22 | (u64)(HSVS) << 32 | (u64)(HS) << 43)
#define SYNCH2(HF, HB) ((u64)(HF) | (u64)(HB) << 11)
#define SYNCV(VFP, VFPE, VBP, VBPE, VDP, VS) \
	((u64)(VFP) | (u64)(VFPE) << 10 | (u64)(VBP) << 20 | (u64)(VBPE) << 32 | (u64)(VDP) << 42 | (u64)(VS) << 53)

static u64 gs_imr = 0xFF00;
static int crt_interlace, crt_mode = 2, crt_ffmd;

void gs_set_crt(int interlace, int mode, int ffmd)
{
	u64 smode1;
	crt_interlace = interlace & 1;
	crt_mode = mode;
	crt_ffmd = ffmd & 1;
	/* No GS reset here: the original leaves the GS alone, and a reset sets
	 * IMR back to all-masked. Games write IMR directly (Gran Turismo 3
	 * unmasks FINISH that way, then calls SetGsCrt as a race starts and
	 * waits for FINISH interrupts that a reset here had masked again). */
	HW64(GS_PMODE) = 0;
	switch (mode) {
	case 0x03: case 0x01:                       /* PAL */
		smode1 = SMODE1(4, 32, 1, 0, 3, 0, 1, 1, 0, 0, 4, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0);
		HW64(GS_SYNCH1) = SYNCH1(48, 136, 1680, 1, 1100);
		HW64(GS_SYNCH2) = SYNCH2(1240, 1680);
		HW64(GS_SYNCV) = SYNCV(5, 5, 33, 0, 576, 5);
		break;
	case 0x50:                                  /* 480p */
		smode1 = SMODE1(4, 32, 1, 0, 0, 0, 1, 1, 0, 0, 2, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1);
		HW64(GS_SYNCH1) = SYNCH1(32, 120, 1680, 1, 800);
		HW64(GS_SYNCH2) = SYNCH2(1240, 1680);
		HW64(GS_SYNCV) = SYNCV(6, 0, 30, 0, 480, 6);
		break;
	default:                                    /* NTSC */
		smode1 = SMODE1(4, 32, 1, 0, 2, 0, 1, 1, 0, 0, 4, 0, 0, 0, 0, 0, 1, 1, 1, 1, 0);
		HW64(GS_SYNCH1) = SYNCH1(32, 120, 1680, 1, 800);
		HW64(GS_SYNCH2) = SYNCH2(1240, 1680);
		HW64(GS_SYNCV) = SYNCV(1, 0, 26, 0, 480, 6);
		break;
	}
	/* SINT set holds the video clock PLL in reset; the original writes
	 * SMODE1 with it set, then again with it clear. While it stays set
	 * there is no vsync (PCSX2 2.x models this: no CSR VSINT). */
	HW64(GS_SMODE1) = smode1;
	HW64(GS_SMODE1) = smode1 & ~(1ull << 17);
	HW64(GS_SMODE2) = (u64)crt_interlace | (u64)crt_ffmd << 1;
	HW64(GS_SRFSH) = 8;
}

void gs_init(void)
{
	HW64(GS_CSR) = 0x200;
	HW64(GS_IMR) = gs_imr;
	HW64(GS_PMODE) = 0;
}

s32 sys_SetGsCrt(int interlace, int mode, int ffmd)
{
	kprintf("# kernel: SetGsCrt(%d, %x, %d)\n", interlace, mode, ffmd);
	gs_set_crt(interlace, mode, ffmd);
	return 0;
}

s32 sys_GsGetIMR(void) { return (s32)gs_imr; }

s32 sys_GsPutIMR(u32 imr)
{
	gs_imr = imr;
	HW64(GS_IMR) = imr;
	return 0;
}

/* Display offsets: the original keeps tunable horizontal/vertical positions */
static int gs_hparam[4] = {0, 0, 0, 0};
static int gs_vparam[4] = {0, 0, 0, 0};
s32 sys_GetGsHParam(int *a, int *b, int *c, int *d)
{
	if (a) *a = gs_hparam[0];
	if (b) *b = gs_hparam[1];
	if (c) *c = gs_hparam[2];
	if (d) *d = gs_hparam[3];
	return 0;
}
s32 sys_GetGsVParam(int *a, int *b, int *c, int *d)
{
	if (a) *a = gs_vparam[0];
	if (b) *b = gs_vparam[1];
	if (c) *c = gs_vparam[2];
	if (d) *d = gs_vparam[3];
	return 0;
}
s32 sys_SetGsHParam(int a, int b, int c, int d) { gs_hparam[0] = a; gs_hparam[1] = b; gs_hparam[2] = c; gs_hparam[3] = d; return 0; }
s32 sys_SetGsVParam(int a, int b, int c, int d) { gs_vparam[0] = a; gs_vparam[1] = b; gs_vparam[2] = c; gs_vparam[3] = d; return 0; }
s32 sys_GetGsDxDyOffset(int mode, int *dx, int *dy, int *dw, int *dh)
{
	(void)mode;
	if (dx) *dx = 0;
	if (dy) *dy = 0;
	if (dw) *dw = 0;
	if (dh) *dh = 0;
	return 0;
}
