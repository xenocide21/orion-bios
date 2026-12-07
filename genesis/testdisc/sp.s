| Orion-CD-Bios test disc: system program (SP), sub CPU side, loaded at $6000.
| Calls the sub-side BIOS entry points a game would use and reports the
| results in the sub status words ($FF8020..):
|   stat0 'RN' running, 'OK' all passed, 'NG' something failed
|   stat1 bit mask of passed tests (8 tests, $FF = all), stat2 sectors verified, stat3 INT2 count,
|   stat4 number of the first failed test (0 = none)
| MIT licence.

	.include "hw.inc"
	.equ    CDBSTAT,    0x81
	.equ    CDBTOCREAD, 0x83
	.equ    CDBCHK,     0x80
	.equ    ROMREADN,   0x20
	.equ    CDCSTAT,    0x8A
	.equ    CDCREAD,    0x8B
	.equ    CDCTRN,     0x8C
	.equ    CDCACK,     0x8D
	.equ    CDCSTOP,    0x89
	.equ    BUF,        0x20000     | sector buffer in PRG-RAM

	.macro  BIOS fn
	move.w  #\fn, d0
	jsr     CDBIOS
	.endm

	.section .text
sp_header:
	.ascii  "MAIN-ORTEST"
	.byte   0
	.word   0x0100, 0
	.long   0
	.long   sp_end-sp_header
	.long   sp_jt-sp_header
	.long   0
sp_jt:
	.word   sp_init-sp_jt, sp_main-sp_jt, sp_int2-sp_jt, sp_user-sp_jt, 0

sp_init:
	move.w  #0x524E, GA_STAT        | "RN"
	st      init_done
	rts

sp_int2:
	addq.w  #1, int2_count
	rts

sp_user:
	rts

sp_main:
	moveq   #0, d7                  | passed mask
	clr.w   first_fail
	| 0: init ran first
	tst.b   init_done
	beq     1f
	bset    #0, d7
1:	| 1: WAITVSYNC x3, INT2 routine called
	move.w  int2_count, d6
	jsr     WAITVSYNC
	jsr     WAITVSYNC
	jsr     WAITVSYNC
	move.w  int2_count, d0
	sub.w   d6, d0
	cmpi.w  #2, d0
	blo     1f
	bset    #1, d7
1:	| 2: CDBSTAT returns the status area
	BIOS    CDBSTAT
	cmpa.l  #CDSTAT, a0
	bne     1f
	bset    #2, d7
1:	| 3: track 1 is a data track
	moveq   #1, d1
	BIOS    CDBTOCREAD
	cmpi.b  #0xFF, d1
	bne     1f
	cmpi.b  #0x01, d0
	bne     1f
	cmpi.l  #0x00020001, d0         | 00:02:00, track 01
	bne     1f
	bset    #3, d7
1:	| 4: read 8 sectors from LBA 32
	move.l  #32, d4
	moveq   #8, d5
	bsr     read_check
	bne     1f
	bset    #4, d7
1:	| 5: read 20 sectors from LBA 40 (more than the CDC buffer holds)
	move.l  #40, d4
	moveq   #20, d5
	bsr     read_check
	bne     1f
	bset    #5, d7
1:	| 6: CDBCHK reports idle within 2 s
	move.w  #120, d6
2:	BIOS    CDBCHK
	bcc     3f
	jsr     WAITVSYNC
	dbra    d6, 2b
	bra     1f
3:	bset    #6, d7
1:	| 7: slow reader: 12 sectors from LBA 44, taking one every 3 frames,
	|    so the drive outruns the CDC buffer and the BIOS has to re-seek
	move.w  #3, slow
	move.l  #44, d4
	moveq   #12, d5
	bsr     read_check
	clr.w   slow
	bne     1f
	bset    #7, d7
1:	BIOS    CDCSTOP
	move.w  d7, GA_STAT+2
	move.w  sectors_ok, GA_STAT+4
	move.w  int2_count, GA_STAT+6
	moveq   #0, d0                  | first failed test
	moveq   #7, d1
2:	btst    d0, d7
	beq     3f
	addq.w  #1, d0
	dbra    d1, 2b
	move.w  #0, GA_STAT+8
	move.w  #0x4F4B, GA_STAT        | "OK"
	bra     idle
3:	addq.w  #1, d0
	move.w  d0, GA_STAT+8
	move.w  #0x4E47, GA_STAT        | "NG"
idle:
	jsr     WAITVSYNC
	move.w  int2_count, GA_STAT+6
	bra     idle

| d4 = first LBA, d5 = count -> Z set if every sector arrived in order with the right data
read_check:
	lea     rdpkt, a0
	move.l  d4, (a0)
	move.l  d5, 4(a0)
	BIOS    ROMREADN
	subq.w  #1, d5
1:	move.w  #300, d6                | up to 5 s per sector
2:	BIOS    CDCSTAT
	bcc     3f
	jsr     WAITVSYNC
	dbra    d6, 2b
	bra     9f
3:	move.w  slow, d0                | slow reader: wait before taking the sector
	beq     5f
	subq.w  #1, d0
6:	jsr     WAITVSYNC
	dbra    d0, 6b
5:	move.b  #0x03, GA_CDCMODE       | destination: sub CPU read
	BIOS    CDCREAD
	bcs     2b
	move.l  d0, d3                  | header mm ss ff mode
	lea     BUF, a0
	lea     hdrbuf, a1
	BIOS    CDCTRN
	bcs     9f
	BIOS    CDCACK
	move.l  d4, d0                  | expected header
	bsr     lba_hdr
	cmp.l   d0, d3
	bne     9f
	lea     BUF, a0                 | data: word k = (lba*1024 + k) ^ $A5C3
	move.w  d4, d1
	lsl.w   #8, d1
	lsl.w   #2, d1
	move.w  #1023, d2
4:	move.w  d1, d0
	eori.w  #0xA5C3, d0
	cmp.w   (a0)+, d0
	bne     9f
	addq.w  #1, d1
	dbra    d2, 4b
	addq.w  #1, sectors_ok
	addq.l  #1, d4
	dbra    d5, 1b
	moveq   #0, d0
	rts
9:	moveq   #1, d0
	rts

| d0.l LBA -> d0.l header (BCD mm ss ff, mode 1)
lba_hdr:
	movem.l d1-d3, -(sp)
	addi.l  #150, d0
	divu.w  #75, d0
	move.l  d0, d1
	swap    d1                      | frames
	andi.l  #0xFFFF, d0
	divu.w  #60, d0
	move.l  d0, d2
	swap    d2                      | seconds, d0.w minutes
	moveq   #0, d3
	bsr     bcd
	lsl.l   #8, d3
	move.w  d2, d0
	bsr     bcd
	lsl.l   #8, d3
	move.w  d1, d0
	bsr     bcd
	lsl.l   #8, d3
	move.b  #1, d3
	move.l  d3, d0
	movem.l (sp)+, d1-d3
	rts
bcd:                                    | d0.w 0..99 -> d3.b BCD
	andi.l  #0xFFFF, d0
	divu.w  #10, d0
	move.b  d0, d3
	lsl.b   #4, d3
	swap    d0
	or.b    d0, d3
	rts

	.balign 4
rdpkt:      .long 0, 0
hdrbuf:     .long 0
int2_count: .word 0
sectors_ok: .word 0
first_fail: .word 0
slow:       .word 0
init_done:  .byte 0
	.balign 4
sp_end:
