| Orion-CD-Bios: sub CPU (Sega CD 68000) program.
|
| The main CPU copies this program into PRG-RAM at $000000 and releases the
| sub CPU, which starts from the vectors below. It drives the CD drive (CDD)
| and the CD-ROM decoder (CDC), plays the boot sounds on the PCM chip, loads
| the disc's boot sectors, hands Word RAM to the main CPU, then runs the disc's
| system program (SP) through the documented entry points at $5F00-$5FFF.
|
| Clean-room: written from public hardware documentation only (HARDWARE.md).
| No code or data from any Sega ROM. MIT licence (LICENSE).

	.include "hw.inc"
	.include "gen/assets.inc"

| system area slots (jmp abs.l, 6 bytes each)
	.equ SLOT_ERR,    0x5F40
	.equ SLOT_ILL,    0x5F46
	.equ SLOT_DIV0,   0x5F4C
	.equ SLOT_CHK,    0x5F52
	.equ SLOT_TRAPV,  0x5F58
	.equ SLOT_PRIV,   0x5F5E
	.equ SLOT_TRACE,  0x5F64
	.equ SLOT_LINEA,  0x5F6A
	.equ SLOT_LINEF,  0x5F70
	.equ SLOT_L1,     0x5F76
	.equ SLOT_L2,     0x5F7C
	.equ SLOT_L3,     0x5F82
	.equ SLOT_L4,     0x5F88
	.equ SLOT_L5,     0x5F8E
	.equ SLOT_L6,     0x5F94
	.equ SLOT_L7,     0x5F9A
	.equ SLOT_TRAP0,  0x5FA0

| CDD drive status codes (RS0)
	.equ CDD_STOP,  0x0
	.equ CDD_PLAY,  0x1
	.equ CDD_SEEK,  0x2
	.equ CDD_SCAN,  0x3
	.equ CDD_PAUSE, 0x4
	.equ CDD_OPEN,  0x5
	.equ CDD_TOC,   0x9
	.equ CDD_NODISC, 0xB
	.equ CDD_END,   0xC

| CDC (LC8951) registers
	.equ CDC_IFCTRL, 0x01
	.equ CDC_DBCL,   0x02
	.equ CDC_DTACK,  0x07
	.equ CDC_WAL,    0x08
	.equ CDC_CTRL0,  0x0A
	.equ CDC_CTRL1,  0x0B
	.equ CDC_PTL,    0x0C
	.equ CDC_HEAD0,  0x04
	.equ CDC_RESET,  0x0F
	.equ CDC_STAT3,  0x0F
	.equ CTRL0_OFF,   0x00
	.equ CTRL0_DEC,   0x80     | DECEN: decode, do not store
	.equ CTRL0_READ,  0x87     | DECEN | WRRQ | QRQ | PRQ: decode and store in the buffer
	.equ RQ_MAX,      4        | sectors held in the CDC buffer at once (it holds 6)

	.section .text
| ================================================================ vectors
	.global _sub_vectors
_sub_vectors:
	.long   SUB_STACK, sub_start
	.long   SLOT_ERR, SLOT_ERR, SLOT_ILL, SLOT_DIV0, SLOT_CHK, SLOT_TRAPV
	.long   SLOT_PRIV, SLOT_TRACE, SLOT_LINEA, SLOT_LINEF
	.rept 12
	.long   sub_rte
	.endr
	.long   sub_rte
	.long   SLOT_L1, SLOT_L2, SLOT_L3, SLOT_L4, SLOT_L5, SLOT_L6, SLOT_L7
	.long   SLOT_TRAP0+0x00, SLOT_TRAP0+0x06, SLOT_TRAP0+0x0C, SLOT_TRAP0+0x12
	.long   SLOT_TRAP0+0x18, SLOT_TRAP0+0x1E, SLOT_TRAP0+0x24, SLOT_TRAP0+0x2A
	.long   SLOT_TRAP0+0x30, SLOT_TRAP0+0x36, SLOT_TRAP0+0x3C, SLOT_TRAP0+0x42
	.long   SLOT_TRAP0+0x48, SLOT_TRAP0+0x4E, SLOT_TRAP0+0x54, SLOT_TRAP0+0x5A
	.rept 16
	.long   sub_rte
	.endr
	.ascii  "ORION-CD-BIOS SUB"
	.even

| ================================================================ start
sub_start:
	move.w  #0x2700, sr
	lea     SUB_STACK, sp
	lea     _bss_start, a0          | clear variables
	move.l  #_bss_end, d0
	sub.l   a0, d0
	lsr.l   #1, d0
	subq.l  #1, d0
	bmi   2f
1:	clr.w   (a0)+
	subq.l  #1, d0
	bpl   1b
2:	lea     CDSTAT, a0              | clear the system area $5E80-$5EFF
	moveq   #31, d0
1:	clr.l   (a0)+
	dbra    d0, 1b
	bsr     install_slots
	clr.w   GA_STAT
	clr.b   GA_FLAGSUB
	move.b  #0x00, GA_MEMMODE       | 2M Word RAM mode (Word RAM is ours: DMNA)
	move.b  #0x00, GA_TIMER
	move.b  #0x00, GA_IMASK
	move.w  #0x4000, GA_FADER       | CD audio fader: full volume ($400 << 4)
	bsr     pcm_init
	bsr     cdc_init
	bsr     brm_boot                | format a blank internal backup RAM
	move.b  #0x04, GA_CDDCTRL       | HOCK: start talking to the drive (INT4 every 1/75 s)
	move.b  #0x34, GA_IMASK         | INT2 (main CPU), INT4 (CDD), INT5 (CDC)
	st      boot_audio
	moveq   #16, d0
	move.b  d0, master_lvl
	move.w  #0x2000, sr
	moveq   #1, d1
	bsr     led_set

| ---------------------------------------------------------------- disc detection and boot load
boot_detect:
	move.w  #ST_DETECT, GA_STAT
	moveq   #4, d0
	bsr     wait_ticks
	bsr     read_toc
	tst.w   d0
	beq   1f
	move.w  d0, GA_STAT             | no disc / not a data disc: try again in a second
	moveq   #0, d1
	bsr     led_set
	moveq   #75, d0
	bsr     wait_ticks
	bra   boot_detect
1:	move.w  #ST_READING, GA_STAT
	moveq   #2, d1
	bsr     led_set
	moveq   #0, d0                  | sectors 0-31 -> Word RAM $080000
	moveq   #BOOT_SECTORS, d1
	lea     WORDRAM_SUB, a0
	bsr     boot_read
	bcs     boot_fail_read
	lea     WORDRAM_SUB, a5
	lea     id_system(pc), a1
	bsr     cmp16
	beq   2f
	lea     id_boot(pc), a1
	bsr     cmp16
	bne     boot_fail_hdr
2:	move.l  0x40(a5), d2            | SP offset
	move.l  0x44(a5), d3            | SP size
	beq     boot_fail_hdr
	cmpi.l  #0x7A000, d3            | must fit PRG-RAM $6000-$7FFFF
	bhi     boot_fail_hdr
	move.l  d2, d4
	add.l   d3, d4                  | end offset
	cmpi.l  #0x40000, d4            | must fit Word RAM
	bhi     boot_fail_hdr
	addi.l  #0x7FF, d4
	moveq   #11, d0
	lsr.l   d0, d4                  | sectors needed
	cmpi.l  #BOOT_SECTORS, d4
	bls   3f
	moveq   #BOOT_SECTORS, d0       | read the rest of the SP
	move.l  d4, d1
	subi.l  #BOOT_SECTORS, d1
	lea     WORDRAM_SUB+BOOT_SECTORS*2048, a0
	bsr     boot_read
	bcs     boot_fail_read
3:	lea     (a5,d2.l), a0           | copy the SP to $6000
	lea     SP_LOAD, a1
	move.l  d3, d0
	subq.l  #1, d0
4:	move.b  (a0)+, (a1)+
	subq.l  #1, d0
	bpl   4b
	bsr     sp_check
	bne     boot_fail_hdr
	moveq   #CDC_CTRL0, d0          | stop the decoder, pause the drive
	moveq   #CTRL0_OFF, d1
	bsr     cdc_wreg
	clr.b   rd_active
	lea     cmd_pause(pc), a0
	bsr     cdd_queue
	moveq   #1, d1
	bsr     led_set
	move.b  #0x01, GA_MEMMODE       | RET: Word RAM (2M) back to the main CPU
	move.w  #ST_READY, GA_STAT

| ---------------------------------------------------------------- wait for the main CPU, start the SP
wait_go:
	cmpi.w  #CMD_GO, GA_CMD
	bne   wait_go
	move.w  #0x2700, sr
	clr.b   boot_audio
	bsr     pcm_silence
	move.w  #0x2000, sr
	move.b  #0x05, GA_MEMMODE       | hand over in 1M mode with RET set, as a real BIOS
	move.w  #ST_ACK, GA_STAT        | does (Road Avenger swaps banks and needs it)
1:	tst.w   GA_CMD
	bne   1b
	lea     GA_STAT, a0             | leave clean comm registers for the disc
	moveq   #7, d0
1:	clr.w   (a0)+
	dbra    d0, 1b
	clr.b   GA_FLAGSUB
	bsr     sp_install
	jsr     USERCALL0               | SP init
	move.w  #0x2000, sr
	st      sp_ready                | from now INT2 also calls the SP's interrupt routine
1:	jsr     USERCALL1               | SP main
	bra   1b

boot_fail_read:
	move.w  #ST_READERR, d0
	bra   1f
boot_fail_hdr:
	move.w  #ST_BADHDR, d0
1:	move.w  d0, GA_STAT
	moveq   #CDC_CTRL0, d0
	moveq   #CTRL0_OFF, d1
	bsr     cdc_wreg
	clr.b   rd_active
	moveq   #0, d1
	bsr     led_set
	move.w  #150, d0
	bsr     wait_ticks
	bra     boot_detect

id_system: .ascii "SEGADISCSYSTEM  "
id_boot:   .ascii "SEGABOOTDISC    "
	.even

| a5 vs a1, 16 bytes -> Z set if equal
cmp16:
	movea.l a5, a0
	moveq   #15, d0
1:	cmpm.b  (a0)+, (a1)+
	dbne    d0, 1b
	rts

| SP module header at $6000: name (11), flag, version, type, next, size,
| offset to the entry table (long at +$18). Entries are word offsets from the
| table, 0-terminated. Z set if the header looks usable.
sp_check:
	lea     SP_LOAD, a0
	cmpi.l  #0x4D41494E, (a0)       | "MAIN"
	beq   1f
	lea     8(a0), a1
	cmpi.b  #'S', (a1)
	beq   1f
	cmpi.b  #'D', (a1)
	bne   9f
1:	move.l  0x18(a0), d0
	beq   9f
	cmpi.l  #0x8000, d0
	bhs   9f
	btst    #0, d0
	bne   9f
	move.w  (a0,d0.l), d1           | first entry must exist
	beq   9f
	moveq   #0, d0
	rts
9:	moveq   #1, d0
	rts

sp_install:
	lea     SP_LOAD, a0
	move.l  0x18(a0), d0
	lea     (a0,d0.l), a1           | entry table
	movea.l a1, a4
	lea     USERCALL0+2, a2
	moveq   #3, d2
1:	move.w  (a1)+, d1
	beq   2f
	movea.l a4, a3
	adda.w  d1, a3
	move.l  a3, (a2)
	addq.l  #6, a2
	dbra    d2, 1b
2:	rts

| ---------------------------------------------------------------- system area slots
install_slots:
	lea     JT_BASE, a0             | $5F00-$5F09: plain returns
	moveq   #4, d0
1:	move.w  #0x4E75, (a0)+
	dbra    d0, 1b
	lea     slot_init(pc), a1
1:	move.w  (a1)+, d0               | slot address
	beq   2f
	movea.w d0, a0
	move.w  #0x4EF9, (a0)+
	move.l  (a1)+, (a0)
	bra   1b
2:	lea     SLOT_TRAP0, a0
	moveq   #15, d0
1:	move.w  #0x4EF9, (a0)+
	move.l  #sub_rte, (a0)+
	dbra    d0, 1b
	rts

slot_init:
	.word SETJMPTBL; .long setjmptbl
	.word WAITVSYNC; .long wait_vsync
	.word BURAM;     .long buram
	.word CDBOOT;    .long sub_rts
	.word CDBIOS;    .long cdbios
	.word USERCALL0; .long sub_rts
	.word USERCALL1; .long sub_rts
	.word USERCALL2; .long sub_rts
	.word USERCALL3; .long sub_rts
	.word SLOT_ERR;  .long sub_halt
	.word SLOT_ILL;  .long sub_halt
	.word SLOT_DIV0; .long sub_halt
	.word SLOT_CHK;  .long sub_rte
	.word SLOT_TRAPV; .long sub_rte
	.word SLOT_PRIV; .long sub_halt
	.word SLOT_TRACE; .long sub_rte
	.word SLOT_LINEA; .long sub_halt
	.word SLOT_LINEF; .long sub_halt
	.word SLOT_L1;   .long sub_rte
	.word SLOT_L2;   .long int2
	.word SLOT_L3;   .long sub_rte
	.word SLOT_L4;   .long int4_cdd
	.word SLOT_L5;   .long int5_cdc
	.word SLOT_L6;   .long sub_rte
	.word SLOT_L7;   .long sub_rte
	.word 0

sub_rts:
	rts
sub_rte:
	rte
sub_halt:
	move.w  #0x2700, sr
	move.w  #0xDEAD, GA_STAT+14
1:	bra   1b

| SETJMPTBL: module loading is not implemented in this milestone
setjmptbl:
	jmp     setjmptbl_body          | see setjmptbl_body

buram:
	jmp     brm_entry               | backup RAM calls: see brm_entry and brm.c

| WAITVSYNC: wait for the next level 2 interrupt (main CPU VBLANK)
wait_vsync:
	clr.b   vsync_flag
1:	tst.b   vsync_flag
	beq   1b
	rts

| ---------------------------------------------------------------- reserved
| Sub RAM $0500-$053F holds no code. The Japanese security code at the start of
| retail discs takes the sub bus and writes a word to $0528 (a patch for the stock
| boot ROM); in Orion's ROM that word must land on filler, not on code.
	.org    0x500
reserved_jp:
	.space  0x40

| ---------------------------------------------------------------- interrupts
int2:
	movem.l d0-d7/a0-a6, -(sp)
	st      vsync_flag
	st      INT2FLAG
	tst.b   boot_audio
	beq   1f
	bsr     audio_poll
1:	tst.b   sp_ready
	beq   2f
	jsr     USERCALL2
2:	movem.l (sp)+, d0-d7/a0-a6
	rte

| INT4: the drive has a new status for us and takes the next command
int4_cdd:
	movem.l d0-d2/a0-a1, -(sp)
	lea     GA_CDDSTAT, a0
	lea     cdd_stat, a1
	moveq   #9, d0
1:	move.b  (a0)+, d1
	andi.b  #0x0F, d1
	move.b  d1, (a1)+
	dbra    d0, 1b
	addq.l  #1, cdd_ticks
	bsr     cdd_shadow              | keep track number and play times up to date
	tst.b   cdd_qflag
	bne   4f
	tst.b   rd_reseek               | re-seek once the queue has drained
	beq   2f
	tst.b   rq_count
	bne   2f
	clr.b   rd_reseek
	move.l  rd_next, d0
	bsr     play_cmd_lba
	bra   4f
2:	tst.b   rd_pausereq
	beq   3f
	clr.b   rd_pausereq
	lea     cmd_pause(pc), a0
	bsr     cdd_copy_q
	bra   4f
3:	lea     cmd_status(pc), a0      | nothing queued: ask for the status
	tst.b   toc_busy                | a TOC request needs its report type to stay put
	bne     6f
	lea     rotq, a0                | otherwise rotate reports: abs time, rel time, track
	move.b  #2, (a0)
	move.b  rot_idx, 3(a0)
	addq.b  #1, rot_idx
	cmpi.b  #3, rot_idx
	blo     6f
	clr.b   rot_idx
6:	bsr   cdd_send
	bra   5f
4:	lea     cdd_q, a0
	clr.b   cdd_qflag
	bsr   cdd_send
	move.l  cdd_ticks, cdd_lastcmd
5:	movem.l (sp)+, d0-d2/a0-a1
	rte

| a0 -> 9 command nibbles; adds the checksum and sends all 10 (word writes,
| the write to $FF804B starts the transfer)
cdd_send:
	moveq   #0, d1
	moveq   #8, d0
	movea.l a0, a1
1:	add.b   (a1)+, d1
	dbra    d0, 1b
	not.b   d1
	andi.b  #0x0F, d1
	lea     GA_CDDCMD, a1
	moveq   #3, d0
1:	move.b  (a0)+, d2
	lsl.w   #8, d2
	move.b  (a0)+, d2
	andi.w  #0x0F0F, d2
	move.w  d2, (a1)+
	dbra    d0, 1b
	move.b  (a0)+, d2
	lsl.w   #8, d2
	move.b  d1, d2
	andi.w  #0x0F0F, d2
	move.w  d2, (a1)+
	rts

| copy a0 -> cdd_q and mark it queued (interrupts must be masked or we are in INT4)
cdd_copy_q:
	lea     cdd_q, a1
	moveq   #8, d0
1:	move.b  (a0)+, (a1)+
	dbra    d0, 1b
	st      cdd_qflag
	rts

| queue a command from the main thread (waits for a free slot)
cdd_queue:
	movem.l d0-d1/a0-a1, -(sp)
1:	move.w  sr, d1
	move.w  #0x2700, sr
	tst.b   cdd_qflag
	beq   2f
	move.w  d1, sr
	bra   1b
2:	bsr   cdd_copy_q
	move.w  d1, sr
	movem.l (sp)+, d0-d1/a0-a1
	rts

| queue a command and wait until it has gone out and one status has come back
cdd_command:
	bsr   cdd_queue
1:	tst.b   cdd_qflag
	bne   1b
	move.l  cdd_ticks, d0
	addq.l  #2, d0
1:	cmp.l   cdd_ticks, d0
	bhi   1b
	rts

cmd_status: .byte 0,0,0,0,0,0,0,0,0
cmd_stop:   .byte 1,0,0,0,0,0,0,0,0
cmd_pause:  .byte 6,0,0,0,0,0,0,0,0
cmd_resume: .byte 7,0,0,0,0,0,0,0,0
cmd_ff:     .byte 8,0,0,0,0,0,0,0,0
cmd_rew:    .byte 9,0,0,0,0,0,0,0,0
cmd_close:  .byte 0xC,0,0,0,0,0,0,0,0
cmd_open:   .byte 0xD,0,0,0,0,0,0,0,0
	.even

| d0.w = ticks to wait (interrupts on)
wait_ticks:
	move.l  d1, -(sp)
	move.l  cdd_ticks, d1
	ext.l   d0
	add.l   d0, d1
1:	cmp.l   cdd_ticks, d1
	bhi   1b
	move.l  (sp)+, d1
	rts

| ---------------------------------------------------------------- TOC
| -> d0.w = 0 if a disc with a data track 1 is ready, else a status code
read_toc:
	move.b  cdd_stat, d0
	cmpi.b  #CDD_NODISC, d0
	beq   8f
	cmpi.b  #CDD_OPEN, d0
	beq   8f
	moveq   #4, d1                  | first/last track
	moveq   #0, d2
	bsr     toc_request
	bcs   8f
	lea     cdd_stat, a0
	moveq   #0, d0
	move.b  2(a0), d0
	mulu.w  #10, d0
	add.b   3(a0), d0
	move.b  d0, toc_first
	moveq   #0, d0
	move.b  4(a0), d0
	mulu.w  #10, d0
	add.b   5(a0), d0
	move.b  d0, toc_last
	beq   8f
	moveq   #3, d1                  | lead-out
	moveq   #0, d2
	bsr     toc_request
	bcs   8f
	lea     cdd_stat+2, a0
	bsr     nib_msf_to_lba
	move.l  d0, toc_leadout
	moveq   #1, d3                  | track start times
1:	move.b  d3, d2
	moveq   #5, d1
	bsr     toc_request
	bcs   8f
	lea     cdd_stat+2, a0
	moveq   #0, d4
	btst    #3, 4(a0)               | RS6 bit 3: data track
	beq   2f
	moveq   #-1, d4
	bclr    #3, 4(a0)
2:	bsr     nib_msf_to_lba
	move.w  d3, d1
	lsl.w   #2, d1
	lea     toc_start, a0
	move.l  d0, (a0,d1.w)
	lea     toc_type, a0
	move.b  d4, (a0,d3.w)
	addq.b  #1, d3
	cmp.b   toc_last, d3
	bls   1b
	tst.b   toc_type+1
	beq   7f
	moveq   #0, d0
	rts
7:	move.w  #ST_NOTDATA, d0
	rts
8:	move.w  #ST_NODISC, d0
	rts

| d1 = subcommand, d2 = track (binary) -> CDD status holds the reply; carry set on timeout
toc_request:
	st      toc_busy
	bsr     toc_request_body
	sf      toc_busy
	rts
toc_request_body:
	movem.l d1-d4/a0, -(sp)
	lea     tocq, a0
	move.b  #2, (a0)
	clr.b   1(a0)
	clr.b   2(a0)
	move.b  d1, 3(a0)
	andi.l  #0xFF, d2
	divu.w  #10, d2
	move.b  d2, 4(a0)               | tens
	swap    d2
	move.b  d2, 5(a0)               | units
	clr.b   6(a0)
	clr.b   7(a0)
	clr.b   8(a0)
	moveq   #3, d4                  | tries
1:	lea     tocq, a0
	bsr     cdd_queue
	move.l  cdd_ticks, d3
	addi.l  #12, d3
2:	tst.b   cdd_qflag
	bne   2b
3:	cmp.b   cdd_stat+1, d1
	beq   4f
	cmp.l   cdd_ticks, d3
	bhi   3b
	dbra    d4, 1b
	movem.l (sp)+, d1-d4/a0
	ori.b   #0x01, ccr
	rts
4:	move.l  cdd_ticks, d3           | let one more status arrive (reply complete)
	addq.l  #1, d3
5:	cmp.l   cdd_ticks, d3
	bhi   5b
	cmp.b   cdd_stat+1, d1
	bne   1b
	movem.l (sp)+, d1-d4/a0
	andi.b  #0xFE, ccr
	rts

| a0 -> 6 nibbles mm ss ff (BCD digits) -> d0.l = LBA
nib_msf_to_lba:
	movem.l d1-d2, -(sp)
	moveq   #0, d0
	move.b  (a0), d0
	mulu.w  #10, d0
	add.b   1(a0), d0               | minutes
	mulu.w  #60, d0
	moveq   #0, d1
	move.b  2(a0), d1
	mulu.w  #10, d1
	add.b   3(a0), d1
	add.w   d1, d0                  | seconds
	mulu.w  #75, d0
	moveq   #0, d1
	move.b  4(a0), d1
	mulu.w  #10, d1
	add.b   5(a0), d1
	add.l   d1, d0
	subi.l  #150, d0
	movem.l (sp)+, d1-d2
	rts

| d0.l = header long (BCD mm ss ff mode) -> d0.l = LBA
hdr_to_lba:
	movem.l d1-d3, -(sp)
	move.l  d0, d3
	rol.l   #8, d3                  | mm in low byte
	bsr   bcd_b
	mulu.w  #60, d1
	move.w  d1, d2
	rol.l   #8, d3                  | ss
	bsr   bcd_b
	add.w   d1, d2
	mulu.w  #75, d2
	rol.l   #8, d3                  | ff
	bsr   bcd_b
	add.l   d1, d2
	subi.l  #150, d2
	move.l  d2, d0
	movem.l (sp)+, d1-d3
	rts
bcd_b:                                  | d3.b BCD -> d1.l binary
	moveq   #0, d1
	move.b  d3, d1
	lsr.b   #4, d1
	mulu.w  #10, d1
	move.b  d3, d0
	andi.w  #0x0F, d0
	add.w   d0, d1
	rts

| d0.l = LBA -> d0.l = BCD $00mmssff
lba_to_bcd:
	movem.l d1-d2, -(sp)
	addi.l  #150, d0
	divu.w  #4500, d0
	moveq   #0, d1
	move.w  d0, d1                  | minutes
	bsr     to_bcd8
	move.l  d1, d2
	lsl.l   #8, d2
	clr.w   d0
	swap    d0
	divu.w  #75, d0
	moveq   #0, d1
	move.w  d0, d1                  | seconds
	bsr     to_bcd8
	or.b    d1, d2
	lsl.l   #8, d2
	swap    d0
	moveq   #0, d1
	move.w  d0, d1                  | frames
	bsr     to_bcd8
	or.b    d1, d2
	move.l  d2, d0
	movem.l (sp)+, d1-d2
	rts
to_bcd8:                                | d1.w 0..99 -> d1.l BCD byte
	move.l  d0, -(sp)
	andi.l  #0xFFFF, d1
	divu.w  #10, d1
	move.w  d1, d0                  | tens
	lsl.w   #4, d0
	swap    d1                      | units
	or.w    d0, d1
	andi.l  #0xFF, d1
	move.l  (sp)+, d0
	rts

| d0.l = BCD $00mmssff -> 9 command nibbles for cmd d1 (3 play, 4 seek) in cdd_tmp; a0 -> cdd_tmp
msf_cmd:
	move.l  d2, -(sp)
	lea     cdd_tmp, a0
	move.b  d1, (a0)
	clr.b   1(a0)
	moveq   #2, d1
	swap    d0                      | mm
	bsr   1f
	rol.l   #8, d0                  | ss
	bsr   1f
	rol.l   #8, d0                  | ff
	bsr   1f
	clr.b   8(a0)
	lea     cdd_tmp, a0
	move.l  (sp)+, d2
	rts
1:	move.b  d0, d2
	lsr.b   #4, d2
	move.b  d2, (a0,d1.w)
	addq.w  #1, d1
	move.b  d0, d2
	andi.b  #0x0F, d2
	move.b  d2, (a0,d1.w)
	addq.w  #1, d1
	rts

| from INT4: queue play at d0.l (LBA) minus 3 sectors of pre-roll, storing on
play_cmd_lba:
	subq.l  #3, d0
	bpl   1f
	moveq   #0, d0
1:	bsr     lba_to_bcd
	moveq   #3, d1
	bsr   msf_cmd
	bsr     cdd_copy_q
	moveq   #CDC_CTRL0, d0
	moveq   #CTRL0_READ-256, d1
	bra     cdc_wreg

| ---------------------------------------------------------------- CDC
| d0 = register, d1 = value
cdc_wreg:
	move.b  d0, GA_CDCRS0
	move.b  d1, GA_CDCRS1
	rts

cdc_init:
	moveq   #CDC_RESET, d0
	moveq   #0, d1
	bsr   cdc_wreg
	moveq   #CDC_IFCTRL, d0
	moveq   #0x22, d1               | DECIEN | DOUTEN
	bsr   cdc_wreg
	moveq   #CDC_WAL, d0
	moveq   #0, d1
	bsr   cdc_wreg
	move.b  #0, GA_CDCRS1           | WAH
	moveq   #CDC_CTRL0, d0
	moveq   #CTRL0_OFF, d1
	bsr   cdc_wreg
	move.b  #0xE0, GA_CDCRS1        | CTRL1: SYIEN | SYDEN | DSCREN, mode 1
	move.b  #0, GA_CDCRS1           | PTL
	move.b  #0, GA_CDCRS1           | PTH
	move.b  #0x03, GA_CDCMODE       | destination: sub CPU read
	rts

| INT5: a sector has been decoded
int5_cdc:
	movem.l d0-d3/a0-a1, -(sp)
	move.b  #CDC_HEAD0, GA_CDCRS0
	lea     GA_CDCRS1, a0
	move.b  (a0), d0                | HEAD0-3 (mm ss ff mode), then PTL, PTH
	lsl.l   #8, d0
	move.b  (a0), d0
	lsl.l   #8, d0
	move.b  (a0), d0
	lsl.l   #8, d0
	move.b  (a0), d0
	moveq   #0, d2
	move.b  (a0), d2
	move.b  (a0), d1
	lsl.w   #8, d1
	move.b  d2, d1                  | d1.w = block pointer
	move.b  #CDC_STAT3, GA_CDCRS0
	move.b  (a0), d2                | reading STAT3 acknowledges the decoder interrupt
	tst.b   rd_active
	beq     9f
	cmpi.b  #1, d0                  | mode 1 data only
	bne     9f
	move.l  d0, d3                  | header
	move.l  rd_next, d2
	cmpi.l  #-1, d2
	beq   2f                      | CDCSTART: take every sector
	move.l  d3, d0
	bsr     hdr_to_lba
	cmp.l   d2, d0
	blt     9f                      | pre-roll
	bgt   1f                      | missed one: read again from rd_next
	cmpi.b  #RQ_MAX, rq_count
	blo   2f
1:	cmpi.l  #-1, rd_next
	beq   8f
	st      rd_reseek               | buffer full or gap: stop storing, re-seek later
8:	move.b  #CDC_CTRL0, GA_CDCRS0
	move.b  #CTRL0_DEC, GA_CDCRS1
	bra   9f
2:	cmpi.b  #RQ_MAX, rq_count
	bhs   1b
	moveq   #0, d0                  | push (header, pointer)
	move.b  rq_head, d0
	add.b   rq_count, d0
	andi.w  #7, d0
	lea     rq_pt, a1
	add.w   d0, d0
	move.w  d1, (a1,d0.w)
	add.w   d0, d0
	lea     rq_hdr, a1
	move.l  d3, (a1,d0.w)
	addq.b  #1, rq_count
	move.l  rd_next, d2
	cmpi.l  #-1, d2
	beq   9f
	addq.l  #1, d2
	move.l  d2, rd_next
	cmp.l   rd_end, d2
	bne   9f
	clr.b   rd_active               | all requested sectors are in
	st      rd_pausereq
	move.b  #CDC_CTRL0, GA_CDCRS0
	move.b  #CTRL0_OFF, GA_CDCRS1
9:	movem.l (sp)+, d0-d3/a0-a1
	rte

| d0.l = first LBA, d1.l = count (-1 = no end) ; starts a sequential read
rom_read_start:
	movem.l d0-d2/a0-a1, -(sp)
	move.w  sr, d2
	move.w  #0x2700, sr
	clr.b   rd_active
	clr.b   rd_reseek
	clr.b   rd_pausereq
	clr.b   rq_count
	clr.b   rq_head
	move.l  d0, rd_next
	cmpi.l  #-1, d1
	beq   1f
	add.l   d0, d1
1:	move.l  d1, rd_end
	st      rd_active
	move.w  d2, sr
	movem.l (sp)+, d0-d2/a0-a1
	movem.l d0-d2/a0-a1, -(sp)
1:	move.w  sr, d2                  | queue the play command (with storing on)
	move.w  #0x2700, sr
	tst.b   cdd_qflag
	beq   2f
	move.w  d2, sr
	bra   1b
2:	bsr     play_cmd_lba
	move.w  d2, sr
	movem.l (sp)+, d0-d2/a0-a1
	rts

| d0.l LBA, d1.l count, a0 -> destination (sub CPU read). Carry set on timeout.
boot_read:
	movem.l d0-d4/a0-a1, -(sp)
	move.l  d1, d4
	bsr     rom_read_start
	subq.l  #1, d4
1:	move.l  cdd_ticks, d3
	addi.l  #600, d3                | 8 s per sector at most
2:	tst.b   rq_count
	bne   3f
	cmp.l   cdd_ticks, d3
	bhi   2b
	movem.l (sp)+, d0-d4/a0-a1
	ori.b   #0x01, ccr
	rts
3:	move.b  #0x03, GA_CDCMODE
	bsr     cdc_read
	bcs   2b
	lea     hdr_dummy, a1
	bsr     cdc_trn
	bsr     cdc_ack
	subq.l  #1, d4
	bpl   1b
	movem.l (sp)+, d0-d4/a0-a1
	andi.b  #0xFE, ccr
	rts

| CDCREAD: start the transfer of the oldest stored sector -> d0 = header
cdc_read:
	movem.l d1-d2/a0, -(sp)
	move.w  sr, d2
	move.w  #0x2700, sr
	tst.b   rq_count
	bne   1f
	move.w  d2, sr
	movem.l (sp)+, d1-d2/a0
	ori.b   #0x01, ccr
	rts
1:	moveq   #0, d0
	move.b  rq_head, d0
	lea     rq_pt, a0
	add.w   d0, d0
	move.w  (a0,d0.w), d1
	add.w   d0, d0
	lea     rq_hdr, a0
	move.l  (a0,d0.w), d0
	move.l  d0, last_hdr
	addq.b  #1, rq_head
	andi.b  #7, rq_head
	subq.b  #1, rq_count
	tst.b   rd_active               | CDCSTART mode: room again, store again
	beq   2f
	cmpi.l  #-1, rd_next
	bne   2f
	move.b  #CDC_CTRL0, GA_CDCRS0
	move.b  #CTRL0_READ, GA_CDCRS1
2:	move.w  d2, sr
	| Host reads (destination 2 or 3, read through the data port by CDCTRN or the
	| game) get the 4 header bytes and then the 2048 data bytes, as on a real
	| BIOS (Dark Wizard reads the header from the port itself). DMA destinations
	| get the 2048 data bytes only (Final Fight's DMA needs that).
	move.b  GA_CDCMODE, d2
	andi.b  #0x07, d2
	subq.b  #2, d2
	cmpi.b  #1, d2
	bls   3f
	addq.w  #4, d1                  | DMA: start after the header
	move.b  #CDC_DBCL, GA_CDCRS0
	lea     GA_CDCRS1, a0
	move.b  #0xFF, (a0)             | DBCL/DBCH: 2048 - 1
	move.b  #0x07, (a0)
	bra.s   4f
3:	move.b  #CDC_DBCL, GA_CDCRS0
	lea     GA_CDCRS1, a0
	move.b  #0x03, (a0)             | DBCL/DBCH: 2052 - 1
	move.b  #0x08, (a0)
4:
	move.b  d1, (a0)                | DACL
	lsr.w   #8, d1
	move.b  d1, (a0)                | DACH
	move.b  #0, (a0)                | DTTRG: start
	movem.l (sp)+, d1-d2/a0
	andi.b  #0xFE, ccr
	rts

| SETJMPTBL: a1 -> module header, a0 -> first jump slot to fill (for example
| USERCALL0 at $5F28, or TRAP0 at $5FA0). Header: name (11 bytes), flag (byte),
| version.w, type.w, link.l (+$10, offset of the next module from this header,
| 0 = none), size.l, start.l (+$18, offset of the entry table or start code).
| The name must begin "MAIN" or carry "SYS", "SUB" or "DAT" at byte 8.
| Flag 0: each word of the entry table (offset from the table, 0 ends it)
| becomes a "jmp" in the next 6-byte slot. Flag set: the start code is called
| first and the table is installed only if it returns carry set.
| Returns carry clear, or carry set if a header is not a module. Uses a2.
setjmptbl_body:
	movem.l d0-d1/a1/a3, -(sp)
1:	cmpi.l  #0x4D41494E, (a1)        | "MAIN"
	beq   3f
	moveq   #0, d0
	move.b  8(a1), d0
	lsl.l   #8, d0
	move.b  9(a1), d0
	lsl.l   #8, d0
	move.b  10(a1), d0              | d0 = bytes 8-10
	cmpi.l  #0x00535953, d0         | "SYS"
	beq   3f
	cmpi.l  #0x00535542, d0         | "SUB"
	beq   3f
	cmpi.l  #0x00444154, d0         | "DAT"
	beq   3f
	movem.l (sp)+, d0-d1/a1/a3
	ori.b   #0x01, ccr
	rts
3:	movea.l a1, a2
	adda.l  0x18(a1), a2            | a2 -> entry table / start code
	tst.b   11(a1)
	beq   4f
	movem.l d0-d1/a0-a2, -(sp)
	jsr     (a2)
	movem.l (sp)+, d0-d1/a0-a2      | (movem keeps the carry from the call)
	bcc   6f
4:	movea.l a2, a3
5:	move.w  (a3)+, d1
	beq   6f
	move.w  #0x4EF9, (a0)+
	lea     (a2,d1.w), a2
	move.l  a2, (a0)+
	suba.w  d1, a2
	bra   5b
6:	move.l  0x10(a1), d0            | linked module
	beq   7f
	adda.l  d0, a1
	bra   1b
7:	movem.l (sp)+, d0-d1/a1/a3
	andi.b  #0xFE, ccr
	rts

| CDCTRN: a0 -> 2048 bytes, a1 -> 4-byte header (sub CPU read mode)
| Gives up quickly when no data comes (a real BIOS does too: Rebel Assault
| flushes the decoder with CDCTRN/CDCACK after CDCSTOP and expects it to return).
cdc_trn:
	movem.l d0-d1, -(sp)
	move.w  #1023, d1
	moveq   #64, d0                 | first word: 64 checks ~450 cycles apart (~2 ms);
1:	btst    #6, GA_CDCMODE          | spaced so emulators do not take it for a poll loop
	bne   3f
	swap    d1
	move.w  #44, d1
4:	dbra    d1, 4b
	swap    d1
	subq.l  #1, d0
	bne   1b
5:	movem.l (sp)+, d0-d1
	ori.b   #0x01, ccr
	rts
3:	move.w  GA_CDCHOST, (a1)+       | header: 2 words to a1
	move.l  #0x800, d0
6:	btst    #6, GA_CDCMODE
	bne   7f
	subq.l  #1, d0
	bne   6b
	bra   5b
7:	move.w  GA_CDCHOST, (a1)+
	move.l  #0x800, d0              | then 1024 data words to a0; they follow
8:	btst    #6, GA_CDCMODE          | within microseconds
	bne   9f
	subq.l  #1, d0
	bne   8b
	bra   5b
9:	move.w  GA_CDCHOST, (a0)+
	move.l  #0x800, d0
	dbra    d1, 8b
	movem.l (sp)+, d0-d1
	andi.b  #0xFE, ccr
	rts

cdc_ack:
	move.b  #CDC_DTACK, GA_CDCRS0
	move.b  #0, GA_CDCRS1
	rts

| ---------------------------------------------------------------- CDBIOS ($5F22), d0.w = function
cdbios:
	cmpi.w  #0x21, d0
	bls   1f
	cmpi.w  #0x80, d0
	blo   9f
	cmpi.w  #0x98, d0
	bhi   9f
	subi.w  #0x80-0x22, d0
1:	add.w   d0, d0
	move.w  cdbios_tab(pc,d0.w), d0
	jmp     cdbios_tab(pc,d0.w)
9:	andi.b  #0xFE, ccr              | unknown function: no-op
	rts

cdbios_tab:
	.word   fn_nop-cdbios_tab      | 00
	.word   fn_nop-cdbios_tab      | 01
	.word   fn_mscstop-cdbios_tab  | 02 MSCSTOP
	.word   fn_pause-cdbios_tab    | 03 MSCPAUSEON
	.word   fn_resume-cdbios_tab   | 04 MSCPAUSEOFF
	.word   fn_ff-cdbios_tab       | 05 MSCSCANFF
	.word   fn_rew-cdbios_tab      | 06 MSCSCANFR
	.word   fn_resume-cdbios_tab   | 07 MSCSCANOFF
	.word   fn_rompause-cdbios_tab | 08 ROMPAUSEON
	.word   fn_romresume-cdbios_tab | 09 ROMPAUSEOFF
	.word   fn_open-cdbios_tab     | 0A DRVOPEN
	.word   fn_nop-cdbios_tab      | 0B
	.word   fn_nop-cdbios_tab      | 0C
	.word   fn_nop-cdbios_tab      | 0D
	.word   fn_nop-cdbios_tab      | 0E
	.word   fn_nop-cdbios_tab      | 0F
	.word   fn_drvinit-cdbios_tab  | 10 DRVINIT
	.word   fn_mscplay-cdbios_tab  | 11 MSCPLAY
	.word   fn_mscplay-cdbios_tab  | 12 MSCPLAY1
	.word   fn_mscplay-cdbios_tab  | 13 MSCPLAYR
	.word   fn_mscplayt-cdbios_tab | 14 MSCPLAYT
	.word   fn_mscseek-cdbios_tab  | 15 MSCSEEK
	.word   fn_mscseekt-cdbios_tab | 16 MSCSEEKT
	.word   fn_romread-cdbios_tab  | 17 ROMREAD
	.word   fn_romseek-cdbios_tab  | 18 ROMSEEK
	.word   fn_mscseek-cdbios_tab  | 19 MSCSEEK1
	.word   fn_nop-cdbios_tab      | 1A
	.word   fn_nop-cdbios_tab      | 1B
	.word   fn_nop-cdbios_tab      | 1C
	.word   fn_nop-cdbios_tab      | 1D
	.word   fn_nop-cdbios_tab      | 1E
	.word   fn_nop-cdbios_tab      | 1F
	.word   fn_romreadn-cdbios_tab | 20 ROMREADN
	.word   fn_romreade-cdbios_tab | 21 ROMREADE
	.word   fn_cdbchk-cdbios_tab   | 80 CDBCHK
	.word   fn_cdbstat-cdbios_tab  | 81 CDBSTAT
	.word   fn_nop-cdbios_tab      | 82 CDBTOCWRITE
	.word   fn_tocread-cdbios_tab  | 83 CDBTOCREAD
	.word   fn_cdbpause-cdbios_tab | 84 CDBPAUSE
	.word   fn_fdrset-cdbios_tab   | 85 FDRSET
	.word   fn_fdrchg-cdbios_tab   | 86 FDRCHG
	.word   fn_cdcstart-cdbios_tab | 87 CDCSTART
	.word   fn_cdcstart-cdbios_tab | 88 CDCSTARTP
	.word   fn_cdcstop-cdbios_tab  | 89 CDCSTOP
	.word   fn_cdcstat-cdbios_tab  | 8A CDCSTAT
	.word   fn_cdcread-cdbios_tab  | 8B CDCREAD
	.word   fn_cdctrn-cdbios_tab   | 8C CDCTRN
	.word   fn_cdcack-cdbios_tab   | 8D CDCACK
	.word   fn_unsup-cdbios_tab    | 8E SCDINIT
	.word   fn_unsup-cdbios_tab    | 8F SCDSTART
	.word   fn_unsup-cdbios_tab    | 90 SCDSTOP
	.word   fn_unsup-cdbios_tab    | 91 SCDSTAT
	.word   fn_unsup-cdbios_tab    | 92 SCDREAD
	.word   fn_unsup-cdbios_tab    | 93 SCDPQ
	.word   fn_unsup-cdbios_tab    | 94 SCDPQL
	.word   fn_ledset-cdbios_tab   | 95 LEDSET
	.word   fn_cdcsetmode-cdbios_tab | 96 CDCSETMODE
	.word   fn_unsup-cdbios_tab    | 97 WONDERREQ
	.word   fn_unsup-cdbios_tab    | 98 WONDERCHK

fn_nop:
	andi.b  #0xFE, ccr
	rts
fn_unsup:
	ori.b   #0x01, ccr
	rts

fn_q:                                   | a0 -> command; queue it, carry clear
	bsr     cdd_queue
	andi.b  #0xFE, ccr
	rts
fn_mscstop:
	bsr     fn_cdcstop
	lea     cmd_stop(pc), a0
	bra   fn_q
fn_pause:
	lea     cmd_pause(pc), a0
	bra   fn_q
fn_resume:
	lea     cmd_resume(pc), a0
	bra   fn_q
fn_ff:
	lea     cmd_ff(pc), a0
	bra   fn_q
fn_rew:
	lea     cmd_rew(pc), a0
	bra   fn_q
fn_open:
	lea     cmd_open(pc), a0
	bra   fn_q
fn_rompause:
	move.b  #CDC_CTRL0, GA_CDCRS0   | stop storing; ROMPAUSEOFF reads on from rd_next
	move.b  #CTRL0_DEC, GA_CDCRS1
	lea     cmd_pause(pc), a0
	bra   fn_q
fn_romresume:
	tst.b   rd_active
	beq   fn_nop
	st      rd_reseek
	bra   fn_nop

| a0 -> track number (word); play from the start of the track
fn_mscplay:
	moveq   #3, d1
	bra   1f
fn_mscseek:
	moveq   #4, d1
1:	move.w  d1, -(sp)
	bsr     fn_cdcstop
	move.w  (a0), d0
	bsr     track_lba
	bcs   8f
	bsr     lba_to_bcd
	move.w  (sp)+, d1
	bsr     msf_cmd
	bra     fn_q
8:	addq.l  #2, sp
	bra     fn_unsup
| a0 -> BCD time mm:ss:ff:00
fn_mscplayt:
	moveq   #3, d1
	bra   1f
fn_mscseekt:
	moveq   #4, d1
1:	move.l  (a0), d0
	lsr.l   #8, d0
	move.w  d1, -(sp)
	bsr     fn_cdcstop
	move.w  (sp)+, d1
	bsr     msf_cmd
	bra   fn_q
| d0.w track -> d0.l LBA, carry set if no such track
track_lba:
	cmp.b   toc_last, d0
	bhi   1f
	tst.b   d0
	beq   1f
	andi.w  #0xFF, d0
	lsl.w   #2, d0
	lea     toc_start, a1
	move.l  (a1,d0.w), d0
	andi.b  #0xFE, ccr
	rts
1:	ori.b   #0x01, ccr
	rts

fn_romread:
	move.l  (a0), d0
	moveq   #-1, d1
	bsr     rom_read_start
	bra     fn_nop
fn_romreadn:
	move.l  (a0), d0
	move.l  4(a0), d1
	bsr     rom_read_start
	bra     fn_nop
fn_romreade:                            | a0 -> first, last sector
	move.l  (a0), d0
	move.l  4(a0), d1
	sub.l   d0, d1
	addq.l  #1, d1
	bsr     rom_read_start
	bra     fn_nop
fn_romseek:
	bsr     fn_cdcstop
	move.l  (a0), d0
	bsr     lba_to_bcd
	moveq   #4, d1
	bsr     msf_cmd
	bra     fn_q

| a0 -> 2 bytes: first track (bit 7: play it), last track
fn_drvinit:
	move.b  (a0), d0
	move.b  d0, -(sp)
	lea     cmd_close(pc), a0
	bsr     cdd_command
	bsr     read_toc
	move.b  (sp)+, d0
	btst    #7, d0
	beq     fn_nop
	andi.w  #0x7F, d0
	bsr     track_lba
	bcs     fn_unsup
	bsr     lba_to_bcd
	moveq   #3, d1
	bsr     msf_cmd
	bra     fn_q

| carry clear when the drive is idle (no command waiting, not seeking)
fn_cdbchk:
	tst.b   cdd_qflag
	bne   1f
	cmpi.b  #CDD_SEEK, cdd_stat
	beq   1f
	move.l  cdd_ticks, d0
	sub.l   cdd_lastcmd, d0
	cmpi.l  #2, d0
	blo   1f
	andi.b  #0xFE, ccr
	rts
1:	ori.b   #0x01, ccr
	rts

| CDSTAT ($5E80), Orion layout (see ENTRY_POINTS.md): status, LED, raw CDD status, TOC summary
fn_cdbstat:
| Layout per the BIOS manual and megadev's struct BiosStatus: bios_status.w,
| led.w, cdd_status[20] (BP0 status, BP1 report, BP2 disk control, BP3 track,
| BP4-7 absolute time BCD, BP8-11 relative time BCD, BP12 first track, BP13 last
| track, BP14 drive version, BP15 flags), volume.l, header.l.
	move.l  a1, -(sp)
	lea     CDSTAT, a0
	moveq   #0, d0
	move.b  cdd_stat, d0
	lea     bstat_map, a1
	move.b  0(a1,d0.w), d0
	cmpi.b  #0x20, d0               | drive idles in its TOC state after a TOC read:
	bne     2f                      | that is "reading TOC" only while Orion reads it,
	tst.b   toc_busy                | otherwise "TOC read, stopped" ($0000)
	bne     2f
	moveq   #0, d0
2:	lsl.w   #8, d0
	tst.b   cdd_qflag
	beq   1f
	ori.w   #0x8000, d0             | command still pending
1:	move.w  d0, (a0)
	move.w  led_mode, 2(a0)
	move.b  cdd_stat, 4(a0)
	move.b  cdd_stat+1, 5(a0)
	clr.b   6(a0)
	move.b  cur_track, 7(a0)
	move.l  abs_time, 8(a0)
	move.l  rel_time, 12(a0)
	move.b  toc_first, 16(a0)
	move.b  toc_last, 17(a0)
	clr.b   18(a0)
	move.b  cur_flags, 19(a0)
	clr.l   20(a0)
	move.l  #0x04000400, 24(a0)     | master volume, volume
	clr.l   28(a0)
	movea.l (sp)+, a1
	andi.b  #0xFE, ccr
	rts

| drive status code -> BIOS status (high byte): stop 00, play 01, seek 08,
| scan 03, pause 05, tray open 40, reading TOC 20, no disc 10
bstat_map:
	.byte 0x00,0x01,0x08,0x03,0x05,0x40,0x00,0x00
	.byte 0x00,0x20,0x00,0x10,0x10,0x00,0x10,0x00
	.even

| INT4: store the reports the drive sends (cdd_stat, 10 nibbles)
cdd_shadow:
	movem.l d0-d1/a0, -(sp)
	lea     cdd_stat, a0
	move.b  1(a0), d0               | report type
	beq     1f
	cmpi.b  #1, d0
	beq     2f
	cmpi.b  #2, d0
	bne     9f
	move.b  2(a0), d0               | track number, BCD tens/units -> binary
	mulu.w  #10, d0
	add.b   3(a0), d0
	move.b  d0, cur_track
	bra     9f
1:	bsr     shadow_time
	move.l  d0, abs_time
	move.b  8(a0), cur_flags
	bra     9f
2:	bsr     shadow_time
	move.l  d0, rel_time
9:	movem.l (sp)+, d0-d1/a0
	rts
| a0 -> cdd_stat; nibbles 2-7 = mm ss ff -> d0.l = $mmssff00 (BCD)
shadow_time:
	moveq   #0, d0
	moveq   #2, d1
1:	lsl.l   #4, d0
	or.b    0(a0,d1.w), d0
	addq.w  #1, d1
	cmpi.w  #8, d1
	blo     1b
	lsl.l   #8, d0
	rts

| d1.w track -> d0.l = BCD mm ss ff tt, d1.b = $FF data / $00 audio (d0 low byte 0 on error)
fn_tocread:
	move.w  d1, -(sp)
	move.w  d1, d0
	bsr     track_lba
	bcs   1f
	bsr     lba_to_bcd
	lsl.l   #8, d0
	move.w  (sp), d1
	bsr     to_bcd8
	move.b  d1, d0
	move.w  (sp)+, d1
	andi.w  #0xFF, d1
	lea     toc_type, a1
	move.b  (a1,d1.w), d1
	andi.b  #0xFE, ccr
	rts
1:	addq.l  #2, sp
	moveq   #0, d0
	moveq   #0, d1
	ori.b   #0x01, ccr
	rts

fn_cdbpause:
	move.w  d1, pause_time
	bra     fn_nop

fn_fdrset:
	move.w  d1, d0
	andi.w  #0x7FFF, d0
	cmpi.w  #0x400, d0
	bls   1f
	move.w  #0x400, d0
1:	lsl.w   #4, d0
	move.w  d0, GA_FADER
	bra     fn_nop
fn_fdrchg:
	swap    d1
	bra   fn_fdrset

fn_cdcstart:
	move.l  #-1, d0
	move.w  sr, d1
	move.w  #0x2700, sr
	clr.b   rq_count
	clr.b   rq_head
	clr.b   rd_reseek
	clr.b   rd_pausereq
	move.l  d0, rd_next
	move.l  d0, rd_end
	st      rd_active
	move.w  d1, sr
	moveq   #CDC_CTRL0, d0
	moveq   #CTRL0_READ-256, d1
	bsr     cdc_wreg
	bra     fn_nop
fn_cdcstop:
	move.w  sr, d1
	move.w  #0x2700, sr
	clr.b   rd_active
	clr.b   rd_reseek
	clr.b   rd_pausereq
	clr.b   rq_count
	clr.b   rq_head
	move.w  d1, sr
	move.l  d0, -(sp)
	moveq   #CDC_CTRL0, d0
	moveq   #CTRL0_OFF, d1
	bsr     cdc_wreg
	move.l  (sp)+, d0
	andi.b  #0xFE, ccr
	rts
fn_cdcstat:
	tst.b   rq_count
	beq     fn_unsup
	bra     fn_nop
fn_cdcread:
	bra     cdc_read
fn_cdctrn:
	bra     cdc_trn
fn_cdcack:
	bsr     cdc_ack
	bra     fn_nop
fn_cdcsetmode:
	move.w  d1, cdc_setmode
	bra     fn_nop
fn_ledset:
	bsr   led_set
	bra     fn_nop

| d1.w = LED mode 0-7 (green/red as documented for LEDSET; blinking shown as on)
led_set:
	move.w  d1, led_mode
	andi.w  #7, d1
	move.b  led_bits(pc,d1.w), GA_LED
	rts
led_bits:   | bit 1 green, bit 0 red
	.byte   3, 2, 3, 2, 3, 3, 1, 1

| ---------------------------------------------------------------- PCM boot sounds
pcm_init:
	move.b  #0xFF, PCM_ONOFF        | all channels off
	moveq   #0, d2                  | bank
	lea     0x40000, a0             | the main CPU left the wave data here
1:	move.b  d2, PCM_CTRL            | select bank (chip off while loading)
	lea     PCM_WAVE, a1
	move.w  #4095, d1
2:	move.b  (a0)+, (a1)
	addq.l  #2, a1
	dbra    d1, 2b
	addq.b  #1, d2
	cmpi.b  #PCM_BANKS, d2
	blo   1b
	move.b  #0xFF, onoff_sh
	move.b  #0xC0, PCM_CTRL         | chip on, channel 0 selected
	rts

pcm_silence:
	move.b  #0xFF, onoff_sh
	move.b  #0xFF, PCM_ONOFF
	move.b  #0x40, PCM_CTRL         | chip off
	rts

| called from INT2 while the boot sounds run: one command per new sequence number
audio_poll:
	move.b  GA_CMD+14, d0
	cmp.b   snd_seen, d0
	beq   9f
	move.b  d0, snd_seen
	move.b  GA_CMD+15, d0
	cmpi.b  #OP_PING, d0
	beq   a_ping
	cmpi.b  #OP_REVEAL, d0
	beq   a_reveal
	cmpi.b  #OP_VOLUME, d0
	beq   a_volume
	cmpi.b  #OP_STOP, d0
	beq     pcm_silence
9:	rts
a_ping:
	moveq   #0, d3                  | bells take channels 0-3 and 5-7 in turn
	move.b  ping_chan, d3           | (4 is the reveal), so the six sparkle
	addq.b  #1, ping_chan           | notes ring out over each other
	cmpi.b  #4, ping_chan
	bne   1f
	addq.b  #1, ping_chan
1:	andi.b  #7, ping_chan
	move.b  #PCM_PING_ST, d4
	move.w  #PCM_PING_END, d5
	bra   voice_start
a_reveal:
	moveq   #4, d3
	move.b  #PCM_REV_ST, d4
	move.w  #PCM_REV_END, d5
	bra   voice_start
a_volume:
	move.b  GA_CMD+11, master_lvl
	moveq   #0, d3                  | re-apply each channel's level
1:	lea     chan_env, a0
	moveq   #0, d0
	move.b  (a0,d3.w), d0
	bsr   scale_env
	move.b  d3, d1
	ori.b   #0xC0, d1
	move.b  d1, PCM_CTRL
	move.b  d0, PCM_ENV
	addq.w  #1, d3
	cmpi.w  #8, d3
	blo   1b
	rts
scale_env:                              | d0.w env * master / 16
	moveq   #0, d1
	move.b  master_lvl, d1
	mulu.w  d1, d0
	lsr.w   #4, d0
	cmpi.w  #255, d0
	bls   1f
	move.w  #255, d0
1:	rts

| d3 = channel, d4 = start page, d5 = end address (loop marker), mailbox has FD/pan/env
voice_start:
	move.b  onoff_sh, d0
	bset    d3, d0                  | channel off while it is set up
	move.b  d0, onoff_sh
	move.b  d0, PCM_ONOFF
	move.b  d3, d0
	ori.b   #0xC0, d0
	move.b  d0, PCM_CTRL
	lea     chan_env, a0
	moveq   #0, d0
	move.b  GA_CMD+11, d0
	move.b  d0, (a0,d3.w)
	bsr   scale_env
	move.b  d0, PCM_ENV
	move.b  GA_CMD+10, PCM_PAN
	move.b  GA_CMD+13, PCM_FDL
	move.b  GA_CMD+12, PCM_FDH
	move.b  d5, PCM_LSL             | loop start = the end marker: silence afterwards
	lsr.w   #8, d5
	move.b  d5, PCM_LSH
	move.b  d4, PCM_ST
	move.b  onoff_sh, d0
	bclr    d3, d0
	move.b  d0, onoff_sh
	move.b  d0, PCM_ONOFF
	rts

| ================================================================ variables

| ================================================================ backup RAM (BURAM, $5F16)
| d0.w = function. The work is done in brm.c (compiled into brm_gen.s, C calling
| convention: arguments on the stack, result in d0, d0-d1/a0-a1 not preserved).
| Register results follow megadev bram.def.h.

| At boot: build the tables and format the internal backup RAM if it holds no
| Sega format. This stands in for the stock control panel's format function.
brm_boot:
	movem.l d0-d1/a0-a1, -(sp)
	jsr     brm_init
	jsr     brm_check
	tst.l   d0
	beq     1f
	jsr     brm_format
1:	movem.l (sp)+, d0-d1/a0-a1
	rts

brm_entry:
	cmpi.w  #8, d0
	bhi     brm_nop
	add.w   d0, d0
	move.w  brm_tab(pc,d0.w), d0
	jmp     brm_tab(pc,d0.w)
brm_tab:
	.word   brm_fn_init-brm_tab, brm_fn_stat-brm_tab, brm_fn_serch-brm_tab
	.word   brm_fn_read-brm_tab, brm_fn_write-brm_tab, brm_fn_del-brm_tab
	.word   brm_fn_format-brm_tab, brm_fn_dir-brm_tab, brm_fn_verify-brm_tab

brm_nop:
	andi.b  #0xFE, ccr
	rts

brm_cs:                                 | carry set (error)
	ori.b   #0x01, ccr
	rts

| BRMINIT: a0 work buffer (unused), a1 display string buffer (12 bytes).
| -> cc formatted / cs not; d0.w size in $1000 blocks (2); d1.w status; a1 strings
brm_fn_init:
	move.l  a1, -(sp)
	jsr     brm_init
	jsr     brm_check
	movea.l (sp), a1
	tst.l   d0
	bne     1f
	move.l  a1, -(sp)
	jsr     brm_volume
	addq.l  #4, sp
	movea.l (sp)+, a1
	moveq   #2, d0
	moveq   #0, d1
	andi.b  #0xFE, ccr
	rts
1:	movea.l (sp)+, a1
	moveq   #2, d0
	moveq   #1, d1                  | unformatted
	ori.b   #0x01, ccr
	rts

| BRMSTAT: a1 display string buffer -> d0.w free blocks, d1.w files (a0/a1 kept)
brm_fn_stat:
	movem.l a0-a1, -(sp)
	move.l  a1, -(sp)
	jsr     brm_volume
	addq.l  #4, sp
	jsr     brm_files
	move.l  d0, -(sp)
	jsr     brm_free
	move.l  (sp)+, d1
	movem.l (sp)+, a0-a1
	andi.b  #0xFE, ccr
	rts

| BRMSERCH: a0 file name -> cc found: d0.w size, d1.b mode, a0 start address
brm_fn_serch:
	pea     brm_desc
	move.l  a0, -(sp)
	jsr     brm_search
	addq.l  #8, sp
	tst.l   d0
	bne     brm_cs
	lea     brm_desc, a1
	moveq   #0, d0
	move.w  14(a1), d0
	moveq   #0, d1
	move.b  11(a1), d1
	moveq   #0, d2
	move.w  12(a1), d2
	lsl.l   #7, d2                  | block * 64 bytes, odd bytes only
	addi.l  #0xFE0001, d2
	movea.l d2, a0
	andi.b  #0xFE, ccr
	rts

| BRMREAD: a0 file name, a1 buffer -> cc ok: d0.w size, d1.b mode
brm_fn_read:
	pea     brm_desc
	move.l  a1, -(sp)
	move.l  a0, -(sp)
	jsr     brm_read
	lea     12(sp), sp
	tst.l   d0
	bne     brm_cs
	lea     brm_desc, a1
	moveq   #0, d0
	move.w  14(a1), d0
	moveq   #0, d1
	move.b  11(a1), d1
	andi.b  #0xFE, ccr
	rts

| BRMWRITE: a0 file info (name[11], mode, size.w), a1 data -> cc ok
brm_fn_write:
	move.l  a1, -(sp)
	move.l  a0, -(sp)
	jsr     brm_write
	addq.l  #8, sp
	tst.l   d0
	bne     brm_cs
	andi.b  #0xFE, ccr
	rts

| BRMDEL: a0 file name -> cc ok
brm_fn_del:
	move.l  a0, -(sp)
	jsr     brm_delete
	addq.l  #4, sp
	tst.l   d0
	bne     brm_cs
	andi.b  #0xFE, ccr
	rts

| BRMFORMAT -> cc
brm_fn_format:
	jsr     brm_format
	andi.b  #0xFE, ccr
	rts

| BRMDIR: a0 pattern, a1 buffer, d1.l = skip << 16 | buffer size -> cs if it does not fit
brm_fn_dir:
	moveq   #0, d0
	move.w  d1, d0
	move.l  d0, -(sp)               | buffer size (bytes; Orion's reading)
	swap    d1
	moveq   #0, d0
	move.w  d1, d0
	move.l  d0, -(sp)               | files to skip
	move.l  a1, -(sp)
	move.l  a0, -(sp)
	jsr     brm_dir
	lea     16(sp), sp
	tst.l   d0
	bne     brm_cs
	andi.b  #0xFE, ccr
	rts

| BRMVERIFY: a0 file info, a1 data -> cc match; cs: d0.w 0 not found, $FF differs
brm_fn_verify:
	move.l  a1, -(sp)
	move.l  a0, -(sp)
	jsr     brm_verify
	addq.l  #8, sp
	tst.l   d0
	beq     brm_nop
	cmpi.l  #1, d0
	bne     1f
	moveq   #0, d0
	bra     brm_cs
1:	move.l  #0xFF, d0
	bra     brm_cs

	.section .bss
	.balign 4
	.global _bss_start, _bss_end
_bss_start:
cdd_ticks:   .space 4
cdd_lastcmd: .space 4
rd_next:     .space 4
rd_end:      .space 4
last_hdr:    .space 4
hdr_dummy:   .space 4
toc_leadout: .space 4
toc_start:   .space 4*100
rq_hdr:      .space 4*8
rq_pt:       .space 2*8
led_mode:    .space 2
pause_time:  .space 2
cdc_setmode: .space 2
cdd_stat:    .space 10
cdd_q:       .space 10
cdd_tmp:     .space 10
tocq:        .space 10
toc_type:    .space 100
toc_first:   .space 1
toc_last:    .space 1
cdd_qflag:   .space 1
	.even
brm_desc:    .space 16
toc_busy:    .space 1
rot_idx:     .space 1
cur_track:   .space 1
cur_flags:   .space 1
	.even
abs_time:    .space 4
rel_time:    .space 4
rotq:        .space 10
rd_active:   .space 1
rd_reseek:   .space 1
rd_pausereq: .space 1
rq_head:     .space 1
rq_count:    .space 1
vsync_flag:  .space 1
sp_ready:    .space 1
boot_audio:  .space 1
snd_seen:    .space 1
ping_chan:   .space 1
master_lvl:  .space 1
onoff_sh:    .space 1
chan_env:    .space 8
	.balign 4
_bss_end:
