/* Orion PS2 BIOS - EE kernel: SIF (EE <-> IOP) DMA and registers.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * EE -> IOP transfers go out on DMA channel 6 (SIF1) in source-chain mode.
 * Each transfer is a CNT tag carrying one qword, the IOP's own tag
 * {IOP address | flags, word count} that the IOP's DMA channel 10 reads
 * ahead of the data, then a REF tag for the data itself. The last is REFE
 * and its IOP tag has bit 31 set, which ends the IOP side too.
 *
 * While channel 6 is still sending the previous chain, SifSetDma waits for
 * it instead of failing: the libraries games link do not retry a 0 (see
 * sys_SifSetDma). The head of each transfer is copied at call time. */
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

/* The first SIF_COPY_QW quadwords of each transfer are copied into the tag
 * buffer when SifSetDma is called; only the rest is read from the caller's
 * memory by the DMA. Programs rely on this: they send a command block and
 * reuse or clear its buffer as soon as the call returns (Guitar Hero III's
 * stream library resets its command list, so the IOP got an empty one and
 * never started the music). 7 quadwords is what the original kernel copies. */
#define SIF_COPY_QW 7
#define SIF_QW_PER_XFER (1 + 1 + SIF_COPY_QW + 1)   /* CNT, IOP tag, copy, REF */

/* Transfers are queued: while channel 6 is still sending, a new chain is
 * built in the next slot and started from the channel 6 completion
 * interrupt (sif1_kick). The original kernel queues too; the libraries
 * games link do not retry a 0 (sceSifCallRpc just gives up and a caller
 * waiting for its reply hangs: Guitar Hero III), and waiting here instead
 * eats the caller's frame time (Guitar Hero's intro movie decoder runs on a
 * per-frame budget and hung once the waits pushed it past the end of a
 * frame). Only a full queue waits. */
#define SIF_SLOTS 8
typedef struct {
	u64 tags[MAX_SIF_TAGS * SIF_QW_PER_XFER * 2] __attribute__((aligned(64)));
	u32 id, chcr;
} sif_chain_t;

static sif_chain_t sif_chains[SIF_SLOTS] __attribute__((aligned(64)));
static int sif_head, sif_count, sif_running;
static u32 sif_next_id;
static u32 sif_sysreg[4];                /* SIF_SYSREG_* (software registers) */

#define D6_CIS_MASK (1u << 22)

static int sif1_busy(void)
{
	return (HW32(D6_CHCR) & 0x100) != 0;
}

/* Retire the chain that finished and start the next queued one. Called
 * from the channel 6 interrupt and from every SIF call (interrupts are off
 * in the kernel). */
void sif1_kick(void)
{
	sif_chain_t *c;
	if (sif1_busy())
		return;
	if (sif_running) {
		sif_running = 0;
		sif_head = (sif_head + 1) % SIF_SLOTS;
		sif_count--;
	}
	if (!sif_count)
		return;
	c = &sif_chains[sif_head];
	if (!(HW32(D_STAT) & D6_CIS_MASK))   /* completion interrupt: mask bits toggle */
		HW32(D_STAT) = D6_CIS_MASK;
	HW32(D6_QWC) = 0;
	HW32(D6_TADR) = (u32)c->tags & 0x1FFFFFFF;
	sif_running = 1;
	HW32(D6_CHCR) = c->chcr;
}

s32 sys_SifSetDma(sif_dma_t *t, s32 count)
{
	sif_chain_t *c;
	volatile u64 *p;
	u32 chcr = 0x105;                    /* from memory, chain, start */
	int i;

	if (count <= 0 || count > MAX_SIF_TAGS)
		return 0;
	sif1_kick();
	if (sif_count == SIF_SLOTS) {        /* queue full: wait for a slot */
		u32 spin = 0;
		while (sif_count == SIF_SLOTS && ++spin < 0x4000000)
			sif1_kick();
		if (sif_count == SIF_SLOTS)
			return 0;
	}
	c = &sif_chains[(sif_head + sif_count) % SIF_SLOTS];
	p = (volatile u64 *)((u32)c->tags | 0xA0000000);

	for (i = 0; i < count; i++) {
		int last = i == count - 1;
		int spr = (t[i].attr & SIF_DMA_SPR) != 0;
		u64 irq = (t[i].attr & SIF_DMA_INT_O) ? (1ull << 31) : 0;
		u32 qwc = ((u32)t[i].size + 15) >> 4;
		u32 src = t[i].src & 0x1FFFFFFF;
		u32 copy = (spr || qwc < SIF_COPY_QW) ? (spr ? 0 : qwc) : SIF_COPY_QW;
		u32 rest = qwc - copy;
		u32 iop, k;
		if (spr)
			src = (t[i].src & 0x3FF0) | 0x80000000;
		iop = (t[i].dest & 0xFFFFFF) | (last ? 0x80000000 : 0) |
		      ((t[i].attr & SIF_DMA_INT_I) ? 0x40000000 : 0);
		/* CNT (END when nothing follows): the IOP's tag {address | flags,
		 * words}, then the copied head of the data */
		p[0] = (u64)(1 + copy) | ((u64)(rest ? 1 : (last ? 7 : 1)) << 28) | (rest ? 0 : irq);
		p[1] = 0;
		p[2] = (u64)iop | ((u64)(qwc * 4) << 32);
		p[3] = 0;
		for (k = 0; k < copy * 2; k++)
			p[4 + k] = ((const u64 *)(src | 0x80000000))[k];
		p += 4 + copy * 2;
		/* REF (REFE on the last): the rest, straight from the caller */
		if (rest) {
			p[0] = (u64)rest | ((u64)(last ? 0 : 3) << 28) | irq |
			       ((u64)(src + copy * 16) << 32);
			p[1] = 0;
			p += 2;
		}
		if (irq)
			chcr |= 0x80;                /* TIE */
	}
	__asm__ volatile("sync.l");

	sif_next_id = ((sif_next_id + 1) & 0xFFFF) | 1;
	c->id = sif_next_id;
	c->chcr = chcr;
	sif_count++;
	sif1_kick();
	return (s32)c->id;
}

/* >0 queued, 0 running, <0 finished */
s32 sys_SifDmaStat(u32 id)
{
	int i;
	sif1_kick();
	for (i = 0; i < sif_count; i++) {
		sif_chain_t *c = &sif_chains[(sif_head + i) % SIF_SLOTS];
		if (c->id == id)
			return (i == 0 && sif_running) ? 0 : 1;
	}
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
	sif_head = sif_count = sif_running = 0;  /* drop the queue too */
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
	sif_head = sif_count = sif_running = 0;
	HW32(D6_CHCR) = 0;
	HW32(D5_CHCR) = 0;
	HW32(D_STAT) = (1 << 5) | (1 << 6);  /* clear SIF0/SIF1 completion */
	sys_SifSetDChain();
	HW32(SB_MSFLG) = 0x10000;            /* SIF_STAT_SIFINIT */
}
