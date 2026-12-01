/* Orion PS2 BIOS - ORIONSND: plays the Orion boot sound.
 * Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
 *
 * Uploads the boot sound (SPU2 ADPCM, gen_sound.py) to sound RAM and starts
 * it on two voices of core 1, one per side. Needs LIBSD. The work runs in
 * a thread of its own and _start returns at once, so the EE's module load
 * (and the boot screen waiting on it) never depends on the SPU2. */
#include <irx.h>
#include <loadcore.h>
#include <libsd.h>
#include <thbase.h>
#include <stdio.h>

IRX_ID("OrionSound", 1, 1);

extern const unsigned int snd_pitch, snd_half;
extern const unsigned char snd_data[];

#define SPU_ADDR 0x5010              /* past the areas the SPU2 reserves */
#define SD_CORE_0 0
#define SD_CORE_1 1

static void snd_thread(void *arg)
{
	u32 right = (SPU_ADDR + snd_half + 63) & ~63u;
	int v;
	(void)arg;

	printf("ORIONSND: init\n");
	sceSdInit(0);
	sceSdSetParam(SD_CORE_0 | SD_PARAM_MVOLL, 0);
	sceSdSetParam(SD_CORE_0 | SD_PARAM_MVOLR, 0);
	sceSdSetParam(SD_CORE_1 | SD_PARAM_MVOLL, 0x3fff);
	sceSdSetParam(SD_CORE_1 | SD_PARAM_MVOLR, 0x3fff);
	sceSdSetSwitch(SD_CORE_1 | SD_SWITCH_KOFF, 3);

	sceSdVoiceTrans(0, SD_TRANS_WRITE | SD_TRANS_MODE_DMA, (u8 *)snd_data, (u32 *)SPU_ADDR, snd_half);
	sceSdVoiceTransStatus(0, 1);
	printf("ORIONSND: left channel uploaded\n");
	sceSdVoiceTrans(0, SD_TRANS_WRITE | SD_TRANS_MODE_DMA, (u8 *)snd_data + snd_half, (u32 *)right, snd_half);
	sceSdVoiceTransStatus(0, 1);

	for (v = 0; v < 2; v++) {
		sceSdSetParam(SD_CORE_1 | (v << 1) | SD_VPARAM_VOLL, v ? 0 : 0x3fff);
		sceSdSetParam(SD_CORE_1 | (v << 1) | SD_VPARAM_VOLR, v ? 0x3fff : 0);
		sceSdSetParam(SD_CORE_1 | (v << 1) | SD_VPARAM_PITCH, snd_pitch);
		sceSdSetParam(SD_CORE_1 | (v << 1) | SD_VPARAM_ADSR1, 0x000F);
		sceSdSetParam(SD_CORE_1 | (v << 1) | SD_VPARAM_ADSR2, 0x1FC0);
		sceSdSetAddr(SD_CORE_1 | (v << 1) | SD_VADDR_SSA, v ? right : SPU_ADDR);
	}
	sceSdSetSwitch(SD_CORE_1 | SD_SWITCH_KON, 3);
	printf("ORIONSND: playing\n");
}

int _start(int argc, char *argv[])
{
	iop_thread_t t;
	int id;
	(void)argc;
	(void)argv;
	/* the boot screen is starting: forget the last region choice (the top
	 * four MSFLG bits, see ROMDRV; an IOP write clears the bits it names) */
	*(volatile unsigned int *)0xBD000020 = 0xF0000000u;
	t.attr = TH_C;
	t.option = 0;
	t.thread = snd_thread;
	t.stacksize = 0x800;
	t.priority = 100;                /* below the SIF RPC servers */
	id = CreateThread(&t);
	if (id <= 0 || StartThread(id, 0) < 0)
		return MODULE_NO_RESIDENT_END;
	return MODULE_RESIDENT_END;      /* the thread's code must stay loaded */
}
