/* Orion PS2 BIOS - test module carried in a synthetic IOPRP image. */
#include <irx.h>
#include <loadcore.h>
#include <stdio.h>
IRX_ID("OrionTest", 1, 1);
int _start(int argc, char *argv[])
{
	(void)argc;
	(void)argv;
	printf("ORTEST: loaded from the IOPRP image\n");
	return MODULE_NO_RESIDENT_END;
}
