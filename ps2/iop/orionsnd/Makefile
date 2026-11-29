# Orion PS2 BIOS - ORIONSND IOP module, built with ps2sdk's IOP rules:
#   make PS2SDKSRC=/path/to/ps2sdk
IOP_BIN = orionsnd.irx
IOP_OBJS = orionsnd.o snd_data.o imports.o
IOP_IMPORT_INCS += sound/libsd system/loadcore system/stdio system/threadman
IOP_SRC_DIR = src/

include $(PS2SDKSRC)/Defs.make
include $(PS2SDKSRC)/iop/Rules.bin.make
include $(PS2SDKSRC)/iop/Rules.make
