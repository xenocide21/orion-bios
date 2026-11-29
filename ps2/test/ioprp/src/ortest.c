/* Orion PS2 BIOS - test module carried in a synthetic IOPRP image.
 * Also exercises TIMRMAN the way game sound drivers do: allocate a 32-bit
 * system-clock timer, set a handler, set it up with prescale 1, start it. */
#include <irx.h>
#include <loadcore.h>
#include <stdio.h>
#include <thbase.h>
#include <timrman.h>
#include <xtimrman.h>
#include <cdvdman.h>
IRX_ID("OrionTest", 1, 1);

static volatile int ticks;
static unsigned int on_tick(void *arg)
{
	(void)arg;
	ticks++;
	return 36864;                    /* again in 1 ms */
}

int _start(int argc, char *argv[])
{
	int id, r1, r2, r3;
	(void)argc;
	(void)argv;
	printf("ORTEST: loaded from the IOPRP image\n");
	sceCdMmode(SCECdMmodeDvd);         /* as a game's first disc call does */
	id = AllocHardTimer(1, 32, 1);
	r1 = SetTimerHandler(id, 36864, on_tick, 0);
	r2 = SetupHardTimer(id, 1, 0, 1);
	r3 = StartHardTimer(id);
	DelayThread(20000);
	StopHardTimer(id);
	FreeHardTimer(id);
	printf("ORTEST: hard timer %x setup %d %d %d, %d ticks in 20 ms\n", id, r1, r2, r3, ticks);
	return MODULE_NO_RESIDENT_END;
}
