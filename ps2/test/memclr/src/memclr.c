/* Orion PS2 BIOS - test module: clears every free byte of IOP memory and
 * exits, the way some games clean the IOP before loading their drivers.
 * Anything the BIOS keeps in memory it has not allocated gets wiped. */
#include "irx_imports.h"

IRX_ID("OrionMemClear", 1, 1);

int _start(int argc, char *argv[])
{
	void *blk[64];
	int n = 0, total = 0, i;
	(void)argc;
	(void)argv;
	while (n < 64) {
		int sz = QueryMaxFreeMemSize() & ~0xFF;
		if (sz < 0x100)
			break;
		blk[n] = AllocSysMemory(ALLOC_FIRST, sz, NULL);
		if (!blk[n])
			break;
		memset(blk[n], 0, sz);
		total += sz;
		n++;
	}
	for (i = 0; i < n; i++)
		FreeSysMemory(blk[i]);
	printf("MEMCLR: cleared %d bytes in %d blocks\n", total, n);
	/* and the other common way: walk the block list and clear every block
	 * marked free (the size has its top bit set) */
	{
		unsigned int a, sz, cleared = 0;
		for (a = (unsigned int)QueryBlockTopAddress(0); a != 0xFFFFFFFF;
		     a = (unsigned int)QueryBlockTopAddress((void *)((a & 0x7FFFFFFF) + (sz & 0x7FFFFFFF)))) {
			sz = QueryBlockSize((void *)(a & 0x7FFFFFFF));
			if ((int)sz < 0) {
				memset((void *)(a & 0x7FFFFFFF), 0, sz & 0x7FFFFFFF);
				cleared += sz & 0x7FFFFFFF;
			}
			if (!(sz & 0x7FFFFFFF))
				break;
		}
		printf("MEMCLR: block walk cleared %u bytes\n", cleared);
	}
	return MODULE_NO_RESIDENT_END;
}
