#!/usr/bin/env python3
"""Make Lynx test carts whose first frame is random "ciphertext" (1 and 3 blocks).

Atari's private key isn't needed (or included): the test compares the boot
ROM's decryption with Handy's reference decryptor (lynxdec.cpp) on the same
bytes. Build expect.cpp against Handy's lynx/lynxdec.cpp, run
`./expect test1.lnx > test1.expect`, boot the ROM built with -DHALT_TEST
(it stops instead of jumping to $0200) and compare RAM at $0200.
"""
import random, struct
random.seed(7)
for name, blocks in [('test1', 1), ('test3', 3)]:
    data = bytearray(random.randrange(256) for _ in range(65536))
    data[0] = 256 - blocks
    hdr = (b'LYNX' + struct.pack('<HHH', 256, 0, 1) + b'ORION TEST'.ljust(32, b'\0')
           + b'Orion'.ljust(16, b'\0') + bytes(6))
    open(name + '.lnx', 'wb').write(hdr + data)
