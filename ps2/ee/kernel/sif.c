/* Orion PS2 BIOS - EE kernel: SIF (EE <-> IOP) DMA and registers.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * EE -> IOP transfers go out on DMA channel 6 (SIF1) in source-chain mode.
 * Each transfer is a CNT tag carrying one qword, the IOP's own tag
 * {IOP address | flags, word count} that the IOP's DMA channel 10 reads
 * ahead of the data, then a REF tag for the data itself. The last is REFE
 * and its IOP tag has bit 31 set, which ends the IOP side too.
 *
 * Transfers are not queued behind a running chain: while channel 6 is
 * busy, SifSetDma returns 0 and the caller retries (ps2sdk does), so the
 * kernel never spins waiting on the IOP. */
#include "kernel.h"

#define D6_CHCR 0x1000C400
#define D6_MADR 0x1000C410
#define D6_QWC  0x1000C420
#define D6_TADR 0x1000C430
#define D5_CHCR 0x1000C000

#define SIF_DMA_INT_I 0x2
#define SIF_DMA_INT_O 0x4
#define SIF_DMA_SPR   0x8

#define MAX_SIF_TAGS 32

typedef struct {
	u32 src, dest;
	s32 size;
	s32 attr;
} sif_dma_t;

static u64 sif_tags[MAX_SIF_TAGS * 6] __attribute__((aligned(64)));
static u32 sif_trid;                     /* id of the chain on channel 6 */
static u32 sif_sysreg[4];                /* SIF_SYSREG_* (software registers) */

static int sif1_busy(void)
{
	return (HW32(D6_CHCR) & 0x100) != 0;
}

s32 sys_SifSetDma(sif_dma_t *t, s32 count)
{
	volatile u64 *tag = (volatile u64 *)((u32)sif_tags | 0xA0000000);
	u32 chcr = 0x105;                    /* from memory, chain, start */
	int i;

	if (count <= 0 || count > MAX_SIF_TAGS || sif1_busy())
		return 0;

	for (i = 0; i < count; i++) {
		int last = i == count - 1;
		u32 qwc = ((u32)t[i].size + 15) >> 4;
		u32 src = t[i].src & 0x1FFFFFFF;
		u32 iop;
		volatile u64 *p = tag + i * 6;
		if (t[i].attr & SIF_DMA_SPR)
			src = (t[i].src & 0x3FF0) | 0x80000000;
		iop = (t[i].dest & 0xFFFFFF) | (last ? 0x80000000 : 0) |
		      ((t[i].attr & SIF_DMA_INT_I) ? 0x40000000 : 0);
		/* CNT, one qword: the IOP's tag {address | flags, words} */
		p[0] = 1 | (1ull << 28);
		p[1] = 0;
		p[2] = (u64)iop | ((u64)(qwc * 4) << 32);
		p[3] = 0;
		/* REF (REFE on the last): the data */
		p[4] = (u64)qwc | ((u64)(last ? 0 : 3) << 28) |
		       ((t[i].attr & SIF_DMA_INT_O) ? (1ull << 31) : 0) | ((u64)src << 32);
		p[5] = 0;
		if (t[i].attr & SIF_DMA_INT_O)
			chcr |= 0x80;                /* TIE */
	}
	__asm__ volatile("sync.l");

	sif_trid = ((sif_trid + 1) & 0xFFFF) | 1;
	HW32(D6_QWC) = 0;
	HW32(D6_TADR) = (u32)sif_tags & 0x1FFFFFFF;
	HW32(D6_CHCR) = chcr;
	return (s32)sif_trid;
}

/* >0 queued, 0 running, <0 finished */
s32 sys_SifDmaStat(u32 id)
{
	if (id == sif_trid && sif1_busy())
		return 0;
	return -1;
}

/* The IOP side calls this to (re)arm reception; on the EE it arms
 * channel 5 (SIF0, IOP -> EE) in destination-chain mode. */
void sys_SifSetDChain(void)
{
	HW32(D5_CHCR) = 0;
	HW32(D5_CHCR + 0x20) = 0;            /* QWC */
	HW32(D5_CHCR) = 0x184;               /* to memory, chain, TIE, start */
}

void sys_SifStopDma(void)
{
	HW32(D6_CHCR) = HW32(D6_CHCR) & ~0x100u;
}

s32 sys_SifSetReg(u32 reg, u32 val)
{
	u32 old;
	switch (reg) {
	case 1: old = HW32(SB_MSCOM); HW32(SB_MSCOM) = val; return (s32)old;
	case 2: old = HW32(SB_SMCOM); HW32(SB_SMCOM) = val; return (s32)old;
	case 3: old = HW32(SB_MSFLG); HW32(SB_MSFLG) = val; return (s32)old;   /* sets bits */
	case 4: old = HW32(SB_SMFLG); HW32(SB_SMFLG) = val; return (s32)old;   /* clears bits */
	case 5: old = HW32(SB_CTRL);  HW32(SB_CTRL) = val;  return (s32)old;
	case 7: old = HW32(SB_STAT);  HW32(SB_STAT) = val;  return (s32)old;
	default:
		if ((reg & 0x80000000) && (reg & 0x7FFFFFFF) < 4) {
			old = sif_sysreg[reg & 3];
			sif_sysreg[reg & 3] = val;
			return (s32)old;
		}
		return 0;
	}
}

s32 sys_SifGetReg(u32 reg)
{
	switch (reg) {
	case 1: return (s32)HW32(SB_MSCOM);
	case 2: return (s32)HW32(SB_SMCOM);
	case 3: return (s32)HW32(SB_MSFLG);
	case 4: return (s32)HW32(SB_SMFLG);
	case 5: return (s32)HW32(SB_CTRL);
	case 7: return (s32)HW32(SB_STAT);
	default:
		if ((reg & 0x80000000) && (reg & 0x7FFFFFFF) < 4)
			return (s32)sif_sysreg[reg & 3];
		return 0;
	}
}

/* Called once at boot and again by ResetEE/ExecPS2: the EE's half of the
 * SIF start-up. The IOP's sifman waits for MSFLG.SIFINIT, then publishes
 * SMFLG.SIFINIT; the EE side (ps2sdk sifcmd) waits for that itself. */
void sif_init(void)
{
	int i;
	for (i = 0; i < 4; i++)
		sif_sysreg[i] = 0;
	HW32(D6_CHCR) = 0;
	HW32(D5_CHCR) = 0;
	HW32(D_STAT) = (1 << 5) | (1 << 6);  /* clear SIF0/SIF1 completion */
	sys_SifSetDChain();
	HW32(SB_MSFLG) = 0x10000;            /* SIF_STAT_SIFINIT */
}
