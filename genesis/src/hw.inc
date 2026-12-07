| Orion-CD-Bios: hardware addresses and shared constants.
| Written from public hardware documentation (see HARDWARE.md). MIT licence.

| ---------------------------------------------------------------- main CPU side
	.equ VDP_DATA,      0xC00000
	.equ VDP_CTRL,      0xC00004
	.equ PSG,           0xC00011
	.equ IO_VERSION,    0xA10001
	.equ IO_DATA1,      0xA10003
	.equ IO_DATA2,      0xA10005
	.equ IO_CTRL1,      0xA10009
	.equ IO_CTRL2,      0xA1000B
	.equ Z80_BUSREQ,    0xA11100
	.equ Z80_RESET,     0xA11200
	.equ TMSS_REG,      0xA14000

	.equ GA_MAIN,       0xA12000    | IFL2 (bit 0 of byte $A12000)
	.equ GA_M_RESET,    0xA12001    | bit 0 SRES (1 = sub running), bit 1 SBRQ
	.equ GA_M_WP,       0xA12002    | PRG-RAM write protect
	.equ GA_M_MEMMODE,  0xA12003    | BK1/BK0 (7-6), MODE (2), DMNA (1), RET (0)
	.equ GA_M_HINT,     0xA12006
	.equ GA_M_FLAGMAIN, 0xA1200E    | main CPU flag byte (main writes)
	.equ GA_M_FLAGSUB,  0xA1200F    | sub CPU flag byte (read only here)
	.equ GA_M_CMD,      0xA12010    | 8 command words, main -> sub
	.equ GA_M_STAT,     0xA12020    | 8 status words, sub -> main

	.equ PRGRAM_WIN,    0x020000    | 128 KB window into PRG-RAM (bank in BK1/BK0)
	.equ WORDRAM_MAIN,  0x200000    | Word RAM, 2M mode, main side

	.equ SYS_VECTORS,   0xFFFD00    | jump slots: jmp abs.l, 6 bytes each
	.equ STACK_TOP,     0xFFFD00

| ---------------------------------------------------------------- sub CPU side
	.equ PCM_BASE,      0xFF0000
	.equ PCM_ENV,       0xFF0001
	.equ PCM_PAN,       0xFF0003
	.equ PCM_FDL,       0xFF0005
	.equ PCM_FDH,       0xFF0007
	.equ PCM_LSL,       0xFF0009
	.equ PCM_LSH,       0xFF000B
	.equ PCM_ST,        0xFF000D
	.equ PCM_CTRL,      0xFF000F
	.equ PCM_ONOFF,     0xFF0011
	.equ PCM_WAVE,      0xFF2001    | 4 KB bank window, odd bytes

	.equ GA_LED,        0xFF8000
	.equ GA_RESET,      0xFF8001
	.equ GA_MEMMODE,    0xFF8003
	.equ GA_CDCMODE,    0xFF8004    | EDT (7), DSR (6), DD2-0 destination
	.equ GA_CDCRS0,     0xFF8005    | CDC register address
	.equ GA_CDCRS1,     0xFF8007    | CDC register data
	.equ GA_CDCHOST,    0xFF8008
	.equ GA_CDCDMA,     0xFF800A
	.equ GA_FLAGMAIN,   0xFF800E
	.equ GA_FLAGSUB,    0xFF800F
	.equ GA_CMD,        0xFF8010
	.equ GA_STAT,       0xFF8020
	.equ GA_TIMER,      0xFF8031
	.equ GA_IMASK,      0xFF8033
	.equ GA_FADER,      0xFF8034
	.equ GA_CDDCTRL,    0xFF8037    | bit 2 HOCK (host clock on: CDD talks, INT4 runs)
	.equ GA_CDDSTAT,    0xFF8038    | 10 status nibbles, one per byte
	.equ GA_CDDCMD,     0xFF8042    | 10 command nibbles, one per byte

	.equ WORDRAM_SUB,   0x080000    | Word RAM, 2M mode, sub side

	| sub system area (fixed addresses used by disc software)
	.equ CDSTAT,        0x5E80
	.equ BOOTSTAT,      0x5EA0
	.equ INT2FLAG,      0x5EA4
	.equ USERMODE,      0x5EA6
	.equ SUB_STACK,     0x5E80
	.equ JT_BASE,       0x5F00
	.equ SETJMPTBL,     0x5F0A
	.equ WAITVSYNC,     0x5F10
	.equ BURAM,         0x5F16
	.equ CDBOOT,        0x5F1C
	.equ CDBIOS,        0x5F22
	.equ USERCALL0,     0x5F28
	.equ USERCALL1,     0x5F2E
	.equ USERCALL2,     0x5F34
	.equ USERCALL3,     0x5F3A
	.equ SP_LOAD,       0x6000

| ---------------------------------------------------------------- boot handshake
| sub status word 0 ($A12020 / $FF8020)
	.equ ST_INIT,       0x0000
	.equ ST_DETECT,     0x0001
	.equ ST_READING,    0x0002
	.equ ST_READY,      0x0003      | boot sectors are in Word RAM, Word RAM given to main
	.equ ST_ACK,        0x00AA
	.equ ST_NODISC,     0x0081
	.equ ST_NOTDATA,    0x0082
	.equ ST_BADHDR,     0x0083
	.equ ST_READERR,    0x0084
| main command word 0 ($A12010 / $FF8010)
	.equ CMD_GO,        0x0047
| boot audio mailbox: cmd5 = pan<<8|env, cmd6 = FD, cmd7 = seq<<8 | op
	.equ OP_PING,       1
	.equ OP_REVEAL,     2
	.equ OP_VOLUME,     3           | cmd5 low byte = master level 0..16
	.equ OP_STOP,       4

	.equ BOOT_SECTORS,  32          | sectors read into Word RAM at boot (64 KB)
