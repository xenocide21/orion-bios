#!/usr/bin/env python3
"""Print SYSMEM's block list from an IOP RAM dump (test rig --vramdump)."""
import struct, sys
d = open(sys.argv[1], 'rb').read()
w = lambda a: struct.unpack_from('<I', d, a & 0x1FFFFF)[0]
blk = 0x1704            # first block (SYSMEM keeps its table at 0x1700: next-table link, then blocks)
used = free = 0
seen = 0
while blk and seen < 400:
    nxt, info = w(blk), w(blk + 4)
    alloc, addr, size = info & 1, ((info >> 1) & 0x7FFF) << 8, ((info >> 17) & 0x7FFF) << 8
    print('%s %06x-%06x %6d' % ('USED' if alloc else 'free', addr, addr + size, size))
    if alloc: used += size
    else: free += size
    blk, seen = nxt, seen + 1
print('used %d free %d' % (used, free))
