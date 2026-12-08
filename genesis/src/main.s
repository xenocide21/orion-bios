| Orion-CD-Bios: main CPU (Mega Drive 68000) part of the Sega CD boot ROM.
|
| The boot ROM is mapped at $000000-$01FFFF of the main CPU when the console
| starts from the CD unit. This file holds the vector table, the header, the
| main-side system call table at $000280, the boot animation, and the code
| that loads the sub CPU program into PRG-RAM and hands over to the disc.
|
| Clean-room: written from public hardware documentation only (HARDWARE.md).
| No code or data from any Sega ROM. MIT licence (LICENSE).

	.include "hw.inc"
	.include "gen/assets.inc"

	.ifndef TMSS
	.equ TMSS, 0
	.endif

| ---------------------------------------------------------------- RAM (boot use)
	.equ VAR,        0xFFF000      | boot-time variables (free again once the disc runs)
	.equ frame,      VAR+0x00      | word
	.equ vflag,      VAR+0x02      | byte
	.equ msg_on,     VAR+0x03      | byte
	.equ outro,      VAR+0x04      | word, 0 = not started
	.equ snd_ptr,    VAR+0x08      | long
	.equ rev_ptr,    VAR+0x0C      | long
	.equ snd_seq,    VAR+0x10      | byte
	.equ lv_bg,      VAR+0x12      | words: group levels 0..16
	.equ lv_orion,   VAR+0x14
	.equ lv_url,     VAR+0x16
	.equ lv_star,    VAR+0x18
	.equ lv_flash,   VAR+0x1A
	.equ lv_outro,   VAR+0x1C
	.equ last_vol,   VAR+0x1E      | word
	.equ cram_sh,    VAR+0x40      | 64 words
	.equ spr_sh,     VAR+0xC0      | 8 sprites x 8 bytes

| main-side system area (used by disc software, see ENTRY_POINTS.md)
	.equ PAL_CACHE,  0xFFFB80
	.equ VDP_CACHE,  0xFFFDB4      | 24 bytes, one per VDP register
	.equ COMFLG_M,   0xFFFDDE
	.equ COMFLG_S,   0xFFFDDF
	.equ COMCMD_C,   0xFFFDE0
	.equ COMSTAT_C,  0xFFFDF0
	.equ JOY1_HOLD,  0xFFFE20
	.equ JOY1_HIT,   0xFFFE21
	.equ JOY2_HOLD,  0xFFFE22
	.equ JOY2_HIT,   0xFFFE23
	.equ VB_FLAGS,   0xFFFE26
	.equ VB_COUNT,   0xFFFE27
	.equ VB_FAST,    0xFFFE28
	.equ GFX_FLAGS,  0xFFFE29
	.equ PLANE_W,    0xFFFE2E    | bytes per plane row, used by LOAD_MAP
	.equ RANDOM,     0xFFFE2A

	.equ SLOT_RESET, SYS_VECTORS+0x00
	.equ SLOT_L6,    SYS_VECTORS+0x06
	.equ SLOT_L4,    SYS_VECTORS+0x0C
	.equ SLOT_L2,    SYS_VECTORS+0x12
	.equ SLOT_TRAP0, SYS_VECTORS+0x18
	.equ SLOT_CHK,   SYS_VECTORS+0x78
	.equ SLOT_ERR,   SYS_VECTORS+0x7E
	.equ SLOT_DIV0,  SYS_VECTORS+0x84
	.equ SLOT_TRAPV, SYS_VECTORS+0x8A
	.equ SLOT_LINEA, SYS_VECTORS+0x90
	.equ SLOT_LINEF, SYS_VECTORS+0x96
	.equ SLOT_PRIV,  SYS_VECTORS+0x9C
	.equ SLOT_TRACE, SYS_VECTORS+0xA2
	.equ SLOT_VUSER, SYS_VECTORS+0xA8
	.equ SLOT_BRAMCART, SYS_VECTORS+0xAE  | main CPU backup RAM cartridge calls (megadev BRAM_CART)
	.equ NUM_SLOTS,  30

	.equ OUTRO_AT,   330           | earliest frame for the fade-out (5.5 s)
	.equ NODISC_AT,  480           | "INSERT A GAME DISC" after 8 s

	.macro VRAM_W addr
	move.l  #(0x40000000 + (((\addr) & 0x3FFF) << 16) + ((\addr) >> 14)), VDP_CTRL
	.endm

	.section .text
	.global _vectors
| ================================================================ vectors $000
_vectors:
	.long   STACK_TOP, _start
	.long   SLOT_ERR, SLOT_ERR, SLOT_ERR          | bus error, address error, illegal
	.long   SLOT_DIV0, SLOT_CHK, SLOT_TRAPV, SLOT_PRIV, SLOT_TRACE
	.long   SLOT_LINEA, SLOT_LINEF
	.rept 12
	.long   int_rte                               | reserved
	.endr
	.long   int_rte                               | spurious
	.long   int_rte, SLOT_L2, int_rte, SLOT_L4, int_rte, SLOT_L6, int_rte
	.long   SLOT_TRAP0+0x00, SLOT_TRAP0+0x06, SLOT_TRAP0+0x0C, SLOT_TRAP0+0x12
	.long   SLOT_TRAP0+0x18, SLOT_TRAP0+0x1E, SLOT_TRAP0+0x24, SLOT_TRAP0+0x2A
	.long   SLOT_TRAP0+0x30, SLOT_TRAP0+0x36, SLOT_TRAP0+0x3C, SLOT_TRAP0+0x42
	.long   SLOT_TRAP0+0x48, SLOT_TRAP0+0x4E, SLOT_TRAP0+0x54, SLOT_TRAP0+0x5A
	.rept 16
	.long   int_rte
	.endr

| ================================================================ header $100
	.org 0x100
	.if TMSS
	.ascii  "SEGA ORION CD   "        | TMSS consoles look for "SEGA" here (owner decision, see README)
	.else
	.ascii  "ORION CD BOOT   "
	.endif
	.ascii  "(C)ORION 2026.DE"
	.ascii  "ORION-CD-BIOS                                   "
	.ascii  "ORION-CD-BIOS                                   "
	.ascii  "BR 00000000-00"           | "BR" = boot ROM image
	.word   0
	.ascii  "J               "
	.long   0x000000, 0x01FFFF, 0xFF0000, 0xFFFFFF
	.ascii  "            "
	.ascii  "            "
	.ascii  "                                        "
	.ascii  "JUE             "

| ================================================================ $200
	.org 0x200
	.ascii  "Orion-CD-Bios, an open source Mega CD boot ROM. MIT licence. "
	.ascii  "orion.frjoga.com"
	.even

| ================================================================ system call table $280
| Fixed-position entry points that disc software can call (see ENTRY_POINTS.md).
| Each entry is a 4-byte bra.w.
	.org 0x280
jt_base:
	bra.w   bios_entry          | 280
	bra.w   bios_entry          | 284 reset
	bra.w   stub_rts            | 288 init (undocumented)
	bra.w   stub_rts            | 28C init sp (undocumented)
	bra.w   bios_vblank         | 290
	bra.w   bios_set_hblank     | 294
	bra.w   bios_read_joypad    | 298
	bra.w   bios_detect_pad     | 29C
	bra.w   bios_clear_vram     | 2A0
	bra.w   bios_clear_tables   | 2A4
	bra.w   bios_clear_vsram    | 2A8
	bra.w   bios_default_vdp    | 2AC
	bra.w   bios_load_vdp_regs  | 2B0
	bra.w   bios_vdp_fill       | 2B4
	bra.w   bios_vdp_fill_clear | 2B8
	bra.w   bios_vdp_fill_clear | 2BC dma fill clear (done without DMA)
	bra.w   bios_vdp_fill       | 2C0 dma fill (done without DMA)
	bra.w   bios_load_map       | 2C4 load map
	bra.w   bios_load_map_tmpl  | 2C8 load map template
	bra.w   bios_plane_fill     | 2CC plane fill
	bra.w   bios_dma_xfer       | 2D0 dma xfer
	bra.w   bios_dma_xfer_wram  | 2D4 dma xfer word ram
	bra.w   bios_disp_on        | 2D8
	bra.w   bios_disp_off       | 2DC
	bra.w   bios_load_pal       | 2E0 load pal
	bra.w   bios_load_pal_upd   | 2E4 load pal update
	bra.w   bios_copy_pal       | 2E8
	bra.w   bios_gfx_decomp     | 2EC gfx decomp (Nemesis -> VDP)
	bra.w   bios_gfx_decomp_ram | 2F0 gfx decomp ram (Nemesis -> RAM)
	bra.w   stub_rts            | 2F4 process entities
	bra.w   bios_clear_ram      | 2F8
	bra.w   stub_rts            | 2FC
	bra.w   stub_rts            | 300 disp sprobj
	bra.w   bios_vblank_wait    | 304
	bra.w   bios_vblank_wait3   | 308
	bra.w   stub_rts            | 30C copy sprlist
	bra.w   stub_rts            | 310
	bra.w   bios_set_hblank     | 314 set hblank (work ram)
	bra.w   bios_hblank_off     | 318
	bra.w   stub_rts            | 31C print
	bra.w   stub_rts            | 320 load 1bpp tiles
	bra.w   stub_rts            | 324 load font
	bra.w   stub_rts            | 328 load font defaults
	bra.w   stub_rts            | 32C input repeat delay
	bra.w   bios_map_decomp     | 330 map decomp (Enigma)
	bra.w   stub_rts            | 334 load stamp map
	bra.w   bios_prng_mod       | 338
	bra.w   bios_prng           | 33C
	bra.w   bios_clear_comm     | 340
	bra.w   bios_comm_sync      | 344
	bra.w   stub_rts            | 348
	bra.w   stub_rts            | 34C
	bra.w   bios_set_comcmd01   | 350
	bra.w   bios_set_comcmd45   | 354
	bra.w   bios_set_comcmd67   | 358
	bra.w   bios_set_comcmd23   | 35C
	bra.w   bios_ifl2           | 360
	bra.w   stub_rts            | 364 logo: none in a clean-room ROM, returns at once
	bra.w   bios_set_vblank     | 368
	bra.w   stub_rts            | 36C load map horiz
	bra.w   stub_rts            | 370
	bra.w   stub_rts            | 374 dma copy
	bra.w   stub_rts            | 378
	bra.w   bios_bcd_byte       | 37C
	bra.w   bios_bcd            | 380
	bra.w   bios_disp_off       | 384 blank display
	bra.w   stub_rts            | 388 pal fadeout
	bra.w   stub_rts            | 38C pal fadein
	bra.w   stub_rts            | 390 set fadein pal
	bra.w   stub_rts            | 394 dma queue
	bra.w   stub_rts            | 398
	bra.w   stub_rts            | 39C add time values
	bra.w   stub_rts            | 3A0
jt_end:

| ================================================================ boot
	.global _start
_start:
	move.w  #0x2700, sr
	lea     STACK_TOP, sp
	.if TMSS
	move.b  IO_VERSION, d0
	andi.b  #0x0F, d0
	beq   1f
	move.l  #0x53454741, TMSS_REG  | the word "SEGA", required by TMSS consoles
1:
	.endif
	move.w  #0x0100, Z80_BUSREQ     | Z80 off the bus and held in reset
	move.w  #0x0000, Z80_RESET
	lea     PSG, a0                 | silence the PSG
	move.b  #0x9F, (a0)
	move.b  #0xBF, (a0)
	move.b  #0xDF, (a0)
	move.b  #0xFF, (a0)

	lea     0xFF0000, a0            | clear work RAM
	moveq   #0, d0
	move.w  #0x3FFF, d1
1:	move.l  d0, (a0)+
	dbra    d1, 1b

	bsr     init_slots
	bsr     vdp_init
	bsr     sub_load
	bsr     anim_init

	move.l  #boot_vint, SLOT_L6+2
	move.w  #0x8174, VDP_CTRL      | display on, VINT on, mode 5
	move.w  #0x2500, sr

main_loop:
	tst.b   vflag
	beq   main_loop
	clr.b   vflag
	bsr     upload_frame
	addq.w  #1, frame
	bsr     do_reveals
	bsr     do_sound
	bsr     boot_logic
	bsr     calc_levels
	bsr     calc_palette
	bsr     calc_sprites
	bra   main_loop

| ---------------------------------------------------------------- interrupts
boot_vint:
	st      vflag
	bset    #0, GA_MAIN             | IFL2: level 2 interrupt on the sub CPU
	rte

int_rte:
	rte

| default handler for disc software until it installs its own VINT
default_vint:
	bset    #0, GA_MAIN
	addq.b  #1, VB_COUNT
	clr.b   VB_FLAGS
	rte

| slot stubs: push the slot number (0-28, see SLOT_* offsets / 6), then halt
exc_stubs:
	.irp n, 0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29
	move.w  #\n, -(sp)
	bra.w   exc_dump
	.endr

| crash dump at $FFFFFFC0: "ORXC", slot.w, then the 26 bytes above it on the stack
| (the exception frame: for bus/address errors 14 bytes, otherwise SR.w + PC.l)
exc_dump:
	move.w  #0x2700, sr
	move.l  a0, -(sp)
	lea     0xFFFFFFC0, a0
	move.l  #0x4F525843, (a0)+          | "ORXC"
	move.w  4(sp), (a0)+                | slot
	move.l  6(sp), (a0)+
	move.l  10(sp), (a0)+
	move.l  14(sp), (a0)+
	move.l  18(sp), (a0)+
	move.l  22(sp), (a0)+
	move.l  26(sp), (a0)+
	move.w  30(sp), (a0)+
	movea.l (sp)+, a0
exc_halt:
	move.w  #0x2700, sr
	move.l  #0xC0000000, VDP_CTRL   | dark red backdrop
	move.w  #0x0004, VDP_DATA
1:	bra   1b

| fill the jump slots at $FFFD00 with jmp abs.l to default handlers
init_slots:
	lea     SYS_VECTORS, a0
	moveq   #NUM_SLOTS-1, d0
	lea     exc_stubs, a1               | each slot gets its own stub, so a crash
1:	move.w  #0x4EF9, (a0)+              | dump shows which slot was taken
	move.l  a1, (a0)+
	addq.l  #8, a1
	dbra    d0, 1b
	move.l  #_start, SLOT_RESET+2
	move.l  #default_vint, SLOT_L6+2
	move.l  #int_rte, SLOT_L4+2
	move.l  #int_rte, SLOT_L2+2
	move.l  #stub_rts, SLOT_VUSER+2
	move.l  #bramcart_none, SLOT_BRAMCART+2
	lea     SLOT_TRAP0+2, a0
	moveq   #15, d0
1:	move.l  #int_rte, (a0)
	addq.l  #6, a0
	dbra    d0, 1b
	move.l  #int_rte, SLOT_TRACE+2
	move.w  #(SLOT_L4 & 0xFFFF), GA_M_HINT
	rts

| ---------------------------------------------------------------- VDP
vdp_regs_boot:
	.word   0x8004, 0x8134, 0x8230, 0x8328, 0x8407, 0x855C, 0x8600, 0x8700
	.word   0x8800, 0x8900, 0x8AFF, 0x8B00, 0x8C81, 0x8D2F, 0x8E00, 0x8F02
	.word   0x9001, 0x9100, 0x9200, 0

vdp_init:
	move.w  VDP_CTRL, d0            | clear any pending control word
	lea     vdp_regs_boot, a1
	bsr     bios_load_vdp_regs
vdp_clear_all:
	VRAM_W  0
	moveq   #0, d0
	move.w  #0x3FFF, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	move.l  #0xC0000000, VDP_CTRL  | CRAM
	moveq   #31, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	move.l  #0x40000010, VDP_CTRL  | VSRAM
	moveq   #19, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	rts

| d0.w = VRAM address -> VDP write command
vram_write_d0:
	move.l  d1, -(sp)
	moveq   #0, d1
	move.w  d0, d1
	andi.w  #0x3FFF, d0
	swap    d0
	clr.w   d0
	ori.l   #0x40000000, d0
	rol.w   #2, d1
	andi.w  #3, d1
	or.w    d1, d0
	move.l  d0, VDP_CTRL
	move.l  (sp)+, d1
	rts

| ---------------------------------------------------------------- sub CPU start
| Hold the sub CPU in reset with its bus requested, copy the sub program into
| PRG-RAM bank 0 and the boot sounds into bank 2, give Word RAM to the sub CPU
| (DMNA) and release it. The sub CPU starts from its vectors at PRG-RAM $0000.
sub_load:
	move.b  #0x02, GA_M_RESET       | SRES=0 (reset), SBRQ=1
1:	btst    #1, GA_M_RESET
	beq   1b
	move.b  #0x00, GA_M_WP
	move.b  #0x00, GA_M_MEMMODE     | bank 0
	lea     sub_blob, a0
	lea     PRGRAM_WIN, a1
	move.l  #sub_blob_end, d0
	sub.l   a0, d0
	lsr.l   #2, d0
	subq.l  #1, d0
1:	move.l  (a0)+, (a1)+
	subq.l  #1, d0
	bpl   1b
	move.b  #0x80, GA_M_MEMMODE     | bank 2 = PRG-RAM $40000
	lea     pcm_blob, a0
	lea     PRGRAM_WIN, a1
	move.w  #(0x10000/4)-1, d0
1:	move.l  (a0)+, (a1)+
	dbra    d0, 1b
	move.b  #0x00, GA_M_MEMMODE
	bsr     bios_clear_comm
	move.b  #0x02, GA_M_MEMMODE     | DMNA: Word RAM (2M) to the sub CPU
	move.b  #0x01, GA_M_RESET       | SRES=1, SBRQ=0: sub CPU runs
	rts

| ---------------------------------------------------------------- animation
anim_init:
	VRAM_W  0                       | tiles from VRAM $0000
	lea     tiles_bin, a0
	move.w  #(NUM_TILES*8)-1, d0
1:	move.l  (a0)+, VDP_DATA
	dbra    d0, 1b
	lea     nt_runs, a0
	bsr     write_runs
	move.l  #sound_tab, snd_ptr
	move.l  #reveal_tab, rev_ptr
	move.w  #16, lv_outro
	move.w  #0xFFFF, last_vol
	bsr     calc_levels
	bsr     calc_palette
	bra     calc_sprites

| a0 -> runs: addr, count, words..., 0
write_runs:
1:	move.w  (a0)+, d0
	beq   3f
	bsr     vram_write_d0
	move.w  (a0)+, d2
	subq.w  #1, d2
2:	move.w  (a0)+, VDP_DATA
	dbra    d2, 2b
	bra   1b
3:	rts

| a0 -> runs: same layout, but write zeros (hide)
clear_runs:
1:	move.w  (a0)+, d0
	beq   3f
	bsr     vram_write_d0
	move.w  (a0)+, d2
	subq.w  #1, d2
2:	move.w  #0, VDP_DATA
	addq.l  #2, a0
	dbra    d2, 2b
	bra   1b
3:	rts

upload_frame:
	move.l  #0xC0000000, VDP_CTRL
	lea     cram_sh, a0
	moveq   #31, d0
1:	move.l  (a0)+, VDP_DATA
	dbra    d0, 1b
	VRAM_W  0xB800
	lea     spr_sh, a0
	moveq   #13, d0
1:	move.l  (a0)+, VDP_DATA
	dbra    d0, 1b
	rts

do_reveals:
	movea.l rev_ptr, a0
	move.w  frame, d1
1:	cmp.w   (a0), d1
	bne   2f
	move.w  2(a0), d0
	bsr     vram_write_d0
	move.w  4(a0), VDP_DATA
	addq.l  #6, a0
	bra   1b
2:	move.l  a0, rev_ptr
	rts

| sound events -> sub CPU mailbox (cmd5 pan/env, cmd6 FD, cmd7 seq/op)
do_sound:
	movea.l snd_ptr, a0
	move.w  frame, d1
1:	cmp.w   (a0), d1
	bne   2f
	move.w  2(a0), d0               | op
	move.w  4(a0), GA_M_CMD+12      | FD
	move.b  7(a0), GA_M_CMD+10      | pan
	move.b  9(a0), GA_M_CMD+11      | env
	bsr     send_op
	lea     10(a0), a0
	bra   1b
2:	move.l  a0, snd_ptr
	rts

| d0.b = op; bumps the sequence number so the sub CPU sees a new command
send_op:
	addq.b  #1, snd_seq
	move.b  snd_seq, GA_M_CMD+14
	move.b  d0, GA_M_CMD+15
	rts

| ---------------------------------------------------------------- boot logic
boot_logic:
	move.w  GA_M_STAT, d0
	tst.w   outro
	bne   5f
	cmpi.w  #ST_READY, d0
	bne   2f
	tst.b   msg_on                  | disc arrived: hide the message
	beq   1f
	lea     msg_runs, a0
	bsr     clear_runs
	clr.b   msg_on
1:	cmpi.w  #OUTRO_AT, frame
	blo   9f
	move.w  #1, outro               | start the fade-out
	bra   9f
2:	btst    #7, d0                  | error states have bit 7 set
	beq   9f
	cmpi.w  #NODISC_AT, frame
	blo   9f
	tst.b   msg_on
	bne   9f
	lea     msg_runs, a0
	bsr     write_runs
	st      msg_on
	bra   9f
5:	addq.w  #1, outro
	move.w  lv_outro, d0
	cmp.w   last_vol, d0
	beq   6f
	move.w  d0, last_vol
	move.b  d0, GA_M_CMD+11
	moveq   #OP_VOLUME, d0
	bsr     send_op
6:	cmpi.w  #40, outro
	blo   9f
	bra     handoff
9:	rts

calc_levels:
	move.w  frame, d0
	move.w  d0, d1                  | background: 0 -> 16 over 32 frames
	lsr.w   #1, d1
	cmpi.w  #16, d1
	bls   1f
	moveq   #16, d1
1:	move.w  d1, lv_bg
	move.w  #16, lv_star
	moveq   #0, d1                  | ORION: on from the hit
	cmpi.w  #HIT_FRAME, d0
	blo   1f
	moveq   #16, d1
1:	move.w  d1, lv_orion
	moveq   #0, d1                  | URL: fades in 30 frames after the hit
	move.w  d0, d2
	subi.w  #HIT_FRAME+30, d2
	bmi   1f
	lsr.w   #1, d2
	move.w  d2, d1
	cmpi.w  #16, d1
	bls   1f
	moveq   #16, d1
1:	move.w  d1, lv_url
	moveq   #0, d1                  | white flash on the hit, 16 frames
	move.w  d0, d2
	subi.w  #HIT_FRAME, d2
	bmi   1f
	cmpi.w  #16, d2
	bhs   1f
	moveq   #16, d1
	sub.w   d2, d1
1:	move.w  d1, lv_flash
	moveq   #16, d1                 | outro: 16 -> 0 over 32 frames
	move.w  outro, d2
	beq   1f
	lsr.w   #1, d2
	sub.w   d2, d1
	bpl   1f
	moveq   #0, d1
1:	move.w  d1, lv_outro
	rts

| cram_sh = base_pal faded per group, then flashed
calc_palette:
	lea     base_pal, a0
	lea     cram_sh, a1
	lea     lv_bg, a2               | lv_bg, lv_orion, lv_url, lv_star in order
	lea     fade_tab, a3
	lea     flash_tab, a4
	move.w  lv_flash, d6
	lsl.w   #3, d6                  | flash row offset
	moveq   #3, d7
1:	move.w  (a2)+, d5
	mulu.w  lv_outro, d5
	lsr.w   #4, d5
	lsl.w   #3, d5                  | fade row offset
	moveq   #15, d4
2:	move.w  (a0)+, d0
	moveq   #0, d3                  | result
	moveq   #2, d2                  | three channels: R (bit 1), G (bit 5), B (bit 9)
	moveq   #1, d1                  | shift
3:	move.w  d0, d2
	lsr.w   d1, d2
	andi.w  #7, d2
	add.w   d5, d2
	move.b  (a3,d2.w), d2
	ext.w   d2
	add.w   d6, d2
	move.b  (a4,d2.w), d2
	andi.w  #7, d2
	lsl.w   d1, d2
	or.w    d2, d3
	addq.w  #4, d1
	cmpi.w  #13, d1
	blo   3b
	move.w  d3, (a1)+
	dbra    d4, 2b
	dbra    d7, 1b
	tst.b   msg_on                  | pulse the message colour (palette 0, colour 8)
	beq   9f
	move.w  frame, d0
	andi.w  #63, d0
	cmpi.w  #32, d0
	blo   4f
	eori.w  #63, d0
4:	lsr.w   #2, d0                  | 0..7
	addq.w  #1, d0
	mulu.w  lv_outro, d0
	lsr.w   #4, d0
	cmpi.w  #7, d0
	bls   5f
	moveq   #7, d0
5:	move.w  d0, d1
	lsl.w   #4, d1
	or.w    d0, d1
	lsl.w   #4, d1
	or.w    d0, d1                  | grey 0BGR with B=G=R=d0 (nibbles)
	add.w   d1, d1                  | channel values sit at bits 1,5,9
	move.w  d1, cram_sh+16
9:	rts

| sprite shadow: seven stars, linked in order
calc_sprites:
	lea     star_tab, a0
	lea     spr_sh, a1
	move.w  frame, d7
	moveq   #0, d6                  | star index
1:	move.w  6(a0), d0               | appear frame
	cmp.w   d0, d7
	bhs   2f
	move.w  #0, (a1)                | not yet: park above the screen
	move.b  #0, 2(a1)
	bra   6f
2:	move.w  d7, d1
	sub.w   d0, d1                  | age
	moveq   #0, d2                  | colour set: 0 normal, 1 flash, 2 twinkle
	cmpi.w  #8, d1
	bhs   3f
	moveq   #1, d2
	bra   4f
3:	cmpi.w  #24, d1
	blo   4f
	move.w  d6, d3
	mulu.w  #37, d3
	add.w   d7, d3
	andi.w  #127, d3
	cmpi.w  #5, d3
	bhs   4f
	moveq   #2, d2
4:	mulu.w  #5, d2
	addi.w  #STAR_TILE, d2
	tst.w   4(a0)
	bne   5f
	addq.w  #4, d2                  | small star tile
	move.b  #0x00, 2(a1)            | 8x8
	bra   7f
5:	move.b  #0x05, 2(a1)            | 16x16
7:	ori.w   #0x6000, d2             | palette 3
	move.w  2(a0), (a1)             | y
	move.w  d2, 4(a1)
6:	move.w  (a0), 6(a1)             | x
	move.w  d6, d0
	addq.w  #1, d0
	cmpi.w  #7, d0
	blo   8f
	moveq   #0, d0                  | last sprite ends the list
8:	move.b  d0, 3(a1)
	lea     8(a0), a0
	lea     8(a1), a1
	addq.w  #1, d6
	cmpi.w  #7, d6
	blo     1b
	rts

| ---------------------------------------------------------------- hand over to the disc
| Word RAM holds disc bytes $0000-$FFFF (32 sectors). The initial program (IP)
| runs from $FF0000 and starts with disc byte $200.
handoff:
	move.w  #0x2700, sr
	moveq   #OP_STOP, d0
	bsr     send_op
	move.w  #0x8134, VDP_CTRL      | display off
	bsr     vdp_clear_all
	bsr     bios_default_vdp
1:	btst    #0, GA_M_MEMMODE        | RET: Word RAM belongs to the main CPU
	beq   1b
	lea     WORDRAM_MAIN+0x200, a0
	lea     0xFF0000, a1
	move.w  #(0x8000/4)-1, d0
1:	move.l  (a0)+, (a1)+
	dbra    d0, 1b
	move.l  WORDRAM_MAIN+0x30, d0   | IP offset: if it is not the usual $800,
	cmpi.l  #0x800, d0              | copy the IP from there to $FF0600
	bls   3f                      | $800 or lower: the IP already follows $200 in place
	move.l  WORDRAM_MAIN+0x34, d1
	cmpi.l  #0x7A00, d1
	bls   1f
	move.l  #0x7A00, d1
1:	move.l  d0, d2
	add.l   d1, d2
	cmpi.l  #0x10000, d2
	bhi   3f
	lea     WORDRAM_MAIN, a0
	adda.l  d0, a0
	lea     0xFF0600, a1
	subq.l  #1, d1
	bmi   3f
2:	move.b  (a0)+, (a1)+
	subq.l  #1, d1
	bpl   2b
3:	bsr     init_slots
	clr.b   GA_M_FLAGMAIN
	lea     GA_M_CMD, a0
	moveq   #7, d0
1:	clr.w   (a0)+
	dbra    d0, 1b
	move.w  #CMD_GO, GA_M_CMD       | sub CPU: stop the boot sounds, start the SP
1:	cmpi.w  #ST_ACK, GA_M_STAT
	bne   1b
	clr.w   GA_M_CMD
1:	tst.w   GA_M_STAT
	bne   1b
	lea     VAR, a0                 | boot variables are no longer needed
	moveq   #0, d0
	move.w  #(0x200/4)-1, d1
1:	move.l  d0, (a0)+
	dbra    d1, 1b
	bsr     z80_idle                | leave the Z80 running an idle loop, bus released
	lea     STACK_TOP, sp
	move.w  #0x2000, sr             | hand over with interrupts on: retail IPs never unmask them
	jmp     0xFF0000

| Retail discs request the Z80 bus and wait for the grant; a Z80 held in
| reset never grants it. Load "di / jr $" at Z80 address 0, release the reset,
| then release the bus.
z80_idle:
	move.w  #0x0100, Z80_BUSREQ
	move.w  #0x0000, Z80_RESET
	move.b  #0xF3, 0xA00000         | di
	move.b  #0x18, 0xA00001         | jr $
	move.b  #0xFE, 0xA00002
	move.w  #0x0100, Z80_RESET
	move.w  #0x0000, Z80_BUSREQ
	rts

| $FFFDAE: backup RAM cartridge calls. Orion has no cartridge support yet, so
| every call reports "no RAM present": carry set, d0 = 0, d1 = 0 (BRMINIT status
| 0). Games then use the internal backup RAM through the sub CPU.
bramcart_none:
	moveq   #0, d0
	moveq   #0, d1
	ori.b   #0x01, ccr
	rts

| ================================================================ system calls
stub_rts:
	rts

bios_entry:
	bra     _start

bios_vblank:
	movem.l d0-d7/a0-a6, -(sp)
	bset    #0, GA_MAIN
	bsr     bios_comm_sync_noint
	tst.b   VB_FAST
	bne   1f
	bsr     bios_copy_pal           | copies only if the update flag is set
	btst    #1, VB_FLAGS
	beq   3f
	jsr     SLOT_VUSER
3:	addq.b  #1, VB_COUNT
1:	bsr     bios_read_joypad
	clr.b   VB_FLAGS
	movem.l (sp)+, d0-d7/a0-a6
	rte

| 350/354/358/35C: d0.w and d1.w -> one pair of command word caches.
| Orion's reading of how a retail disc uses them (Final Fight CD): its sub program
| takes raw CD BIOS codes from words 0-1 (sent with $350), game commands from
| words 2-3 (sent with $35C) and sound commands from words 6-7 (sent with $358).
| $354 -> words 4-5 is inferred by elimination and unverified.
bios_set_comcmd01:
	move.w  d0, COMCMD_C
	move.w  d1, COMCMD_C+2
	rts
bios_set_comcmd45:
	move.w  d0, COMCMD_C+8
	move.w  d1, COMCMD_C+10
	rts
bios_set_comcmd67:
	move.w  d0, COMCMD_C+12
	move.w  d1, COMCMD_C+14
	rts
bios_set_comcmd23:
	move.w  d0, COMCMD_C+4
	move.w  d1, COMCMD_C+6
	rts

bios_set_vblank:
	move.l  a1, SLOT_L6+2
	rts

bios_set_hblank:
	move.l  a1, SLOT_L4+2
	move.w  #(SLOT_L4 & 0xFFFF), GA_M_HINT
	rts

bios_hblank_off:
	andi.b  #0xEF, VDP_CACHE+0
	move.w  #0x8000, d0
	move.b  VDP_CACHE+0, d0
	move.w  d0, VDP_CTRL
	rts

bios_ifl2:
	bset    #0, GA_MAIN
	rts

| d0.b = flags to set; waits until the VINT handler clears them
bios_vblank_wait3:
	moveq   #3, d0
bios_vblank_wait:
	move.b  d0, VB_FLAGS
	move.w  #0x2000, sr
1:	bsr     bios_prng
	tst.b   VB_FLAGS
	bne   1b
	rts

bios_prng:
	move.w  RANDOM, d0
	bne   1f
	move.w  #0x2A6D, d0
1:	lsr.w   #1, d0                  | 16-bit Galois LFSR (taps $B400)
	bcc   2f
	eori.w  #0xB400, d0
2:	move.w  d0, RANDOM
	rts

| d0.w = modulus -> d0.w = random in 0..modulus-1
bios_prng_mod:
	move.l  d1, -(sp)
	move.w  d0, d1
	bsr     bios_prng
	tst.w   d1
	beq   1f
	andi.l  #0xFFFF, d0
	divu.w  d1, d0
	swap    d0
1:	move.l  (sp)+, d1
	rts

| 3-button pads: hold in $FFFE20/$FFFE22, newly pressed in $FFFE21/$FFFE23
| bits: 7 Start, 6 A, 5 C, 4 B, 3 Right, 2 Left, 1 Down, 0 Up (1 = pressed)
bios_read_joypad:
	movem.l d0-d1/a0-a1, -(sp)
	move.b  #0x40, IO_CTRL1
	move.b  #0x40, IO_CTRL2
	lea     IO_DATA1, a0
	lea     JOY1_HOLD, a1
	bsr   1f
	lea     IO_DATA2, a0
	lea     JOY2_HOLD, a1
	bsr   1f
	movem.l (sp)+, d0-d1/a0-a1
	rts
1:	move.b  #0x40, (a0)
	nop
	nop
	move.b  (a0), d0                | 1 C B R L D U
	andi.b  #0x3F, d0
	move.b  #0x00, (a0)
	nop
	nop
	move.b  (a0), d1                | 0 S A 0 0 D U
	andi.b  #0x30, d1
	lsl.b   #2, d1
	or.b    d1, d0
	not.b   d0
	move.b  (a1), d1
	not.b   d1
	and.b   d0, d1
	move.b  d0, (a1)+
	move.b  d1, (a1)
	move.b  #0x40, (a0)
	rts

bios_detect_pad:
	moveq   #0x0D, d7
	rts

bios_clear_vram:
	movem.l d0-d1, -(sp)
	VRAM_W  0
	moveq   #0, d0
	move.w  #0x3FFF, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	movem.l (sp)+, d0-d1
bios_clear_vsram:
	movem.l d0-d1, -(sp)
	move.l  #0x40000010, VDP_CTRL
	moveq   #0, d0
	moveq   #19, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	movem.l (sp)+, d0-d1
	rts

| clear plane A ($C000), plane B ($E000), window ($A000) and the first sprite
bios_clear_tables:
	movem.l d0-d1, -(sp)
	moveq   #0, d0
	VRAM_W  0xC000
	move.w  #0x7FF, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	VRAM_W  0xA000
	move.w  #0x1FF, d1
1:	move.l  d0, VDP_DATA
	dbra    d1, 1b
	VRAM_W  0xB800
	move.l  d0, VDP_DATA
	move.l  d0, VDP_DATA
	movem.l (sp)+, d0-d1
	rts

vdp_default_list:
	.word   0x8004, 0x8124, 0x9011, 0x8B00, 0x8C81, 0x8328, 0x8230, 0x8407
	.word   0x855C, 0x8D2F, 0x8700, 0x8A00, 0x8F02, 0x9100, 0x9200, 0

| ---------------------------------------------------------------- graphics calls (C code in vdpgfx.c)
| All registers are preserved. C arguments are pushed right to left as longs.
| d0.l VDP command, d1.w width-1, d2.w height-1, a1 -> map words; rows are
| PLANE_W ($FFFE2E) bytes apart
bios_load_map:
	movem.l d0-d3/a0-a1, -(sp)
	move.w  PLANE_W, -(sp)          | as a long: low word ...
	clr.w   -(sp)                   | ... then high word
	clr.l   -(sp)                   | mode 0: words
	clr.l   -(sp)
	bra.s   1f
| as LOAD_MAP with bytes; d3.w template (its high byte goes on every entry)
bios_load_map_tmpl:
	movem.l d0-d3/a0-a1, -(sp)
	move.w  PLANE_W, -(sp)
	clr.w   -(sp)
	pea     1.w                     | mode 1: bytes + template
	move.l  d3, -(sp)
	bra.s   1f
| d0.l VDP command, d1.w width-1, d2.w height-1, d3.w value
bios_plane_fill:
	movem.l d0-d3/a0-a1, -(sp)
	move.w  PLANE_W, -(sp)
	clr.w   -(sp)
	pea     2.w                     | mode 2: fill
	move.l  d3, -(sp)
1:	move.l  a1, -(sp)
	move.l  d2, -(sp)
	move.l  d1, -(sp)
	move.l  d0, -(sp)
	jsr     map_write
	lea     28(sp), sp
	movem.l (sp)+, d0-d3/a0-a1
	rts
| DMA_XFER ($2D0): d0.l VDP address in command layout (the write code is
| added here: Dark Wizard passes $1C000002 for VRAM $9C00), d1.l 68000 source, d2.w length in
| words. A real 68000-to-VDP DMA, so the copy costs what it does on a real
| BIOS (a CPU loop is several times slower in vertical blank and made games
| that stream graphics each frame, such as Dark Wizard, run at half rate).
| DMA_XFER_WORD_RAM ($2D4): the same from Word RAM. The VDP takes Word RAM
| data one word late, so the source is moved one word ahead and the first
| word is written by the CPU afterwards. All registers are preserved.
bios_dma_xfer_wram:
	movem.l d0-d3/a0, -(sp)
	moveq   #2, d3
	bra.s   1f
bios_dma_xfer:
	movem.l d0-d3/a0, -(sp)
	moveq   #0, d3
1:	ori.l   #0x40000000, (sp)       | d0 is a VDP address: add the write code
	tst.w   d2
	beq   9f
	lea     VDP_CTRL, a0
	bset    #4, VDP_CACHE+1         | DMA enable in register 1; left on, and kept
	move.w  #0x8100, d1             | in the cache so later cached writes (display
	move.b  VDP_CACHE+1, d1         | on/off) do not switch it off again
	move.w  d1, (a0)
	move.l  4(sp), d1               | source (saved d1)
	add.l   d3, d1
	lsr.l   #1, d1
	move.w  #0x9300, d0
	move.b  d2, d0
	move.w  d0, (a0)                | length low
	move.w  d2, d0
	lsr.w   #8, d0
	ori.w   #0x9400, d0
	move.w  d0, (a0)                | length high
	move.w  #0x9500, d0
	move.b  d1, d0
	move.w  d0, (a0)                | source bits 1-8
	lsr.l   #8, d1
	move.w  #0x9600, d0
	move.b  d1, d0
	move.w  d0, (a0)                | source bits 9-16
	lsr.l   #8, d1
	andi.w  #0x7F, d1
	ori.w   #0x9700, d1
	move.w  d1, (a0)                | source bits 17-23, 68000 transfer
	move.l  (sp), d0                | command (saved d0) with CD5 set
	ori.b   #0x80, d0
	move.l  d0, -(sp)               | the second word must come from RAM
	move.w  (sp)+, (a0)
	move.w  (sp)+, (a0)             | DMA runs here; the 68000 waits for it
	tst.w   d3
	beq   9f
	move.l  (sp), (a0)              | Word RAM: first word by the CPU
	movea.l 4(sp), a0
	move.w  (a0), VDP_DATA
9:	movem.l (sp)+, d0-d3/a0
	rts
| a1 -> Nemesis data; the VDP address must already be set
bios_gfx_decomp:
	movem.l d0-d1/a0-a1, -(sp)
	clr.l   -(sp)
	move.l  a1, -(sp)
	jsr     nem_decode
	addq.l  #8, sp
	movem.l (sp)+, d0-d1/a0-a1
	rts
| a1 -> Nemesis data, a2 -> output buffer
bios_gfx_decomp_ram:
	movem.l d0-d1/a0-a1, -(sp)
	move.l  a2, -(sp)
	move.l  a1, -(sp)
	jsr     nem_decode
	addq.l  #8, sp
	movem.l (sp)+, d0-d1/a0-a1
	rts

| a1 -> Enigma data, a2 -> output words, d0.w added to every tile word
bios_map_decomp:
	movem.l d0-d1/a0-a1, -(sp)
	move.w  d0, -(sp)               | base as a long (low word, then high word)
	clr.w   -(sp)
	move.l  a2, -(sp)
	move.l  a1, -(sp)
	jsr     enigma_decode
	lea     12(sp), sp
	movem.l (sp)+, d0-d1/a0-a1
	rts
| a1 -> palette: byte CRAM offset, byte colour count - 1, then colour words.
| Copied into the palette cache at $FFFB80. LOAD_PAL_UPDATE also sets the
| palette-update flag so the next COPY_PAL or VBLANK writes CRAM.
bios_load_pal_upd:
	bsr.s   bios_load_pal
	bset    #0, GFX_FLAGS
	rts
bios_load_pal:
	movem.l d0-d1/a0-a1, -(sp)
	moveq   #0, d0
	move.b  (a1)+, d0
	andi.w  #0x7E, d0
	lea     PAL_CACHE, a0
	adda.w  d0, a0
	moveq   #0, d1
	move.b  (a1)+, d1
	lsr.w   #1, d0                  | colours left before the end of the cache
	neg.w   d0
	addi.w  #63, d0
	cmp.w   d0, d1
	bls   1f
	move.w  d0, d1
1:	move.w  (a1)+, (a0)+
	dbra    d1, 1b
	movem.l (sp)+, d0-d1/a0-a1
	rts

bios_default_vdp:
	move.w  #128, PLANE_W           | the default registers set a 64-cell plane
	move.l  a1, -(sp)
	lea     vdp_default_list, a1
	bsr   bios_load_vdp_regs
	movea.l (sp)+, a1
	rts

| a1 -> zero-terminated list of VDP register words ($8rvv); also cached at $FFFDB4
bios_load_vdp_regs:
	movem.l d0-d1/a1-a2, -(sp)
	lea     VDP_CACHE, a2
1:	move.w  (a1)+, d0
	beq   2f
	move.w  d0, VDP_CTRL
	move.w  d0, d1
	lsr.w   #8, d1
	andi.w  #0x1F, d1
	cmpi.w  #24, d1
	bhs   1b
	move.b  d0, (a2,d1.w)
	bra   1b
2:	movem.l (sp)+, d0-d1/a1-a2
	rts

| d0.l = VDP write command, d1.w = length in words, d2.w = value
bios_vdp_fill_clear:
	moveq   #0, d2
bios_vdp_fill:
	move.l  d0, VDP_CTRL
	subq.w  #1, d1
	bmi   2f
1:	move.w  d2, VDP_DATA
	dbra    d1, 1b
2:	rts

bios_disp_on:
	bset    #6, VDP_CACHE+1
	bra   1f
bios_disp_off:
	bclr    #6, VDP_CACHE+1
1:	move.l  d0, -(sp)
	move.w  #0x8100, d0
	move.b  VDP_CACHE+1, d0
	ori.b   #0x04, d0               | keep mode 5
	move.w  d0, VDP_CTRL
	move.l  (sp)+, d0
	rts

| palette cache $FFFB80 (64 words) -> CRAM
| COPY_PAL ($2E8): only when the palette-update flag (bit 0 of $FFFE29) is
| set, which LOAD_PAL_UPDATE or the game sets; the flag is cleared after.
bios_copy_pal:
	bclr    #0, GFX_FLAGS
	bne   copy_pal_now
	rts
copy_pal_now:
	movem.l d0/a0, -(sp)
	move.l  #0xC0000000, VDP_CTRL
	lea     PAL_CACHE, a0
	moveq   #31, d0
1:	move.l  (a0)+, VDP_DATA
	dbra    d0, 1b
	movem.l (sp)+, d0/a0
	rts

| a0 -> region, d7.l = size in longs
bios_clear_ram:
	movem.l d7/a0, -(sp)
	subq.l  #1, d7
	bmi   2f
1:	clr.l   (a0)+
	subq.l  #1, d7
	bpl   1b
2:	movem.l (sp)+, d7/a0
	rts

bios_clear_comm:
	move.l  a0, -(sp)
	clr.b   GA_M_FLAGMAIN
	lea     GA_M_CMD, a0
	clr.l   (a0)+
	clr.l   (a0)+
	clr.l   (a0)+
	clr.l   (a0)+
	lea     COMFLG_M, a0
	clr.w   (a0)+
	moveq   #7, d0
1:	clr.l   (a0)+
	dbra    d0, 1b
	movea.l (sp)+, a0
	rts

bios_comm_sync:
	move.b  GA_M_FLAGSUB, -(sp)     | sub flags before this frame's INT2
	bset    #0, GA_MAIN             | IFL2: the sub CPU's INT2 routine runs now
	bsr     comm_sync_body
	addq.l  #2, sp
	rts
bios_comm_sync_noint:                   | caller already raised IFL2
	move.b  GA_M_FLAGSUB, -(sp)
	bsr     comm_sync_body
	addq.l  #2, sp
	rts

| 4(sp).b = sub flags sampled before IFL2.
| Handshake, after megadev main_bios.md (BIOS_COMM_SYNC): when sub bit 0 is set,
| set main bit 0, flip main bit 1, wait until the sub's INT2 routine has run
| (Orion detects that as a change in sub bit 1, so a one-frame slip in the bit
| phase cannot let a command be overwritten before the sub reads it), then
| copy the command cache to the registers and the status registers to the cache.
comm_sync_body:
	movem.l d0-d2/a0-a1, -(sp)
	move.b  4+20(sp), d2            | sampled sub flags
	btst    #0, d2
	beq     3f
	bset    #0, GA_M_FLAGMAIN
	bchg    #1, GA_M_FLAGMAIN
	move.w  #3000, d1               | timeout (Orion's own), well under one frame
1:	move.b  GA_M_FLAGSUB, d0
	eor.b   d2, d0
	btst    #1, d0
	bne     2f
	dbra    d1, 1b
	bra     4f                      | timed out: leave the caches alone this frame
2:	lea     COMCMD_C, a0            | send each command once, then clear its cache
	lea     GA_M_CMD, a1
	moveq   #7, d0
1:	move.w  (a0), (a1)+
	clr.w   (a0)+
	dbra    d0, 1b
	bra     5f
3:	lea     COMCMD_C, a0
	lea     GA_M_CMD, a1
	moveq   #7, d0
1:	move.w  (a0)+, (a1)+
	dbra    d0, 1b
5:	lea     GA_M_STAT, a0
	lea     COMSTAT_C, a1
	moveq   #7, d0
1:	move.w  (a0)+, (a1)+
	dbra    d0, 1b
4:	move.b  GA_M_FLAGSUB, COMFLG_S
	movem.l (sp)+, d0-d2/a0-a1
	rts

| d0.b (0..99) -> d0.b packed BCD
bios_bcd_byte:
	andi.w  #0xFF, d0
	ext.l   d0
	divu.w  #10, d0
	move.l  d1, -(sp)
	move.l  d0, d1
	swap    d1
	lsl.b   #4, d0
	or.b    d1, d0
	move.l  (sp)+, d1
	rts

| d0.w (0..9999) -> d0.w packed BCD
bios_bcd:
	movem.l d1-d3, -(sp)
	andi.l  #0xFFFF, d0
	moveq   #0, d2
	moveq   #3, d3
1:	divu.w  #10, d0
	move.l  d0, d1
	swap    d1
	ror.w   #4, d2
	andi.w  #0x0FFF, d2
	lsl.w   #8, d1
	lsl.w   #4, d1
	or.w    d1, d2
	andi.l  #0xFFFF, d0
	dbra    d3, 1b
	move.w  d2, d0
	movem.l (sp)+, d1-d3
	rts

| ================================================================ data
	.include "gen/assets.s"
	.section .rodata
	.balign 4
tiles_bin:
	.incbin "gen/tiles.bin"
	.balign 4
pcm_blob:
	.incbin "gen/pcm.bin"
	.balign 4
sub_blob:
	.incbin "sub.bin"
	.balign 4
sub_blob_end:
