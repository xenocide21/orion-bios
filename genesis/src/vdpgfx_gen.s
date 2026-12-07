| Generated from src/vdpgfx.c by gen_brm.sh. Do not edit; edit vdpgfx.c and regenerate.
#NO_APP
	.file	"vdpgfx.c"
	.text
	.align	2
	.globl	nem_decode
	.type	nem_decode, @function
nem_decode:
	lea (-512,%sp),%sp
	movem.l #16186,-(%sp)
	move.l 556(%sp),%a3
	move.l 560(%sp),%a1
	move.w (%a3),%d3
	move.l %d3,%d2
	lsl.l #3,%d2
	and.l #262136,%d2
	lea (40,%sp),%a0
	lea (552,%sp),%a6
	move.l %a0,%a2
.L2:
	clr.w (%a0)+
	cmp.l %a0,%a6
	jne .L2
	lea (3,%a3),%a0
	move.b 2(%a3),%d0
	clr.b %d4
	move.w #1,%a6
.L3:
	cmp.b #-1,%d0
	jne .L9
	sub.l %a2,%a2
	moveq #0,%d5
	sub.l %a3,%a3
	moveq #0,%d1
	moveq #0,%d7
.L10:
	tst.l %d2
	jne .L22
.L14:
	asr.l #3,%d5
	sub.l %d5,%a0
	move.l %a0,%d0
	movem.l (%sp)+,#23804
	lea (512,%sp),%sp
	rts
.L9:
	move.b %d0,%d7
	and.b #15,%d7
	move.b (%a0),%d1
	tst.b %d0
	jge .L4
	addq.l #1,%a0
.L5:
	move.b %d1,%d0
	move.b %d7,%d4
	jra .L3
.L4:
	move.b %d7,%d6
	subq.b #1,%d6
	cmp.b #7,%d6
	jls .L6
.L7:
	move.b 1(%a0),%d1
	move.b %d4,%d7
	addq.l #2,%a0
	jra .L5
.L6:
	moveq #0,%d6
	move.b %d7,%d6
	move.w #8,%a3
	sub.l %d6,%a3
	and.l #255,%d1
	move.l %a3,%d5
	lsl.l %d5,%d1
	move.l %a6,%d6
	lsl.l %d5,%d6
	lsr.b #4,%d0
	addq.b #1,%d0
	and.w #255,%d0
	lsl.w #4,%d0
	lsl.w #8,%d7
	clr.w %d5
	move.b %d4,%d5
	or.w %d5,%d7
	or.w %d7,%d0
	cmp.l #255,%d1
	jgt .L7
	move.l %d1,%a4
	lea -1(%a4,%d6.l),%a3
.L8:
	move.l %d1,%d6
	add.l %d1,%d6
	move.w %d0,(%a2,%d6.l)
	cmp.l %d1,%a3
	jeq .L7
	addq.l #1,%d1
	cmp.l #256,%d1
	jne .L8
	jra .L7
.L11:
	moveq #0,%d0
	move.b (%a0)+,%d0
	moveq #24,%d4
	sub.l %d5,%d4
	lsl.l %d4,%d0
	or.l %d0,%d7
	addq.l #8,%d5
.L22:
	moveq #24,%d0
	cmp.l %d5,%d0
	jge .L11
	move.l %d7,%d0
	clr.w %d0
	swap %d0
	lsr.w #8,%d0
	moveq #3,%d4
	not.b %d4
	and.l %d0,%d4
	cmp.l #252,%d4
	jne .L12
	move.l %d7,%d6
	clr.w %d6
	swap %d6
	lsr.w #3,%d6
	move.b %d6,%d4
	lsr.b #4,%d4
	and.b #7,%d4
	addq.b #1,%d4
	and.b #15,%d6
	moveq #13,%d0
.L13:
	and.l #255,%d0
	lsl.l %d0,%d7
	sub.l %d0,%d5
	and.l #255,%d6
.L15:
	subq.b #1,%d4
	cmp.b #-1,%d4
	jeq .L10
	lsl.l #4,%d1
	or.l %d6,%d1
	addq.l #1,%a2
	moveq #8,%d0
	cmp.l %a2,%d0
	jne .L15
	tst.w %d3
	jge .L17
	move.l %a3,%d0
	eor.l %d0,%d1
	move.l %d1,%a3
.L17:
	cmp.w #0,%a1
	jeq .L18
	move.l %d1,(%a1)+
.L19:
	subq.l #1,%d2
	jeq .L14
	sub.l %a2,%a2
	moveq #0,%d1
	jra .L15
.L12:
	add.l %d0,%d0
	lea (552,%sp),%a4
	add.l %d0,%a4
	move.w -512(%a4),%d0
	jeq .L14
	move.b %d0,%d6
	and.b #15,%d6
	move.w %d0,%d4
	lsr.w #4,%d4
	and.b #15,%d4
	lsr.w #8,%d0
	jra .L13
.L18:
	move.l %d1,12582912
	jra .L19
	.size	nem_decode, .-nem_decode
	.align	2
	.globl	map_write
	.type	map_write, @function
map_write:
	movem.l #16184,-(%sp)
	move.l 40(%sp),%a3
	move.l 48(%sp),%d2
	move.l 52(%sp),%d0
	move.l 60(%sp),%a2
	move.w 46(%sp),%d5
	move.w 58(%sp),%d7
	move.l 64(%sp),%a0
	move.b 16(%a0),%d1
	and.b #3,%d1
	move.l #8388608,%d4
	cmp.b #1,%d1
	jeq .L31
	move.l #16777216,%d4
	cmp.b #3,%d1
	jeq .L31
	moveq #64,%d4
	swap %d4
.L31:
	and.l #65535,%d2
	move.l %d0,%a0
	sub.l %a1,%a1
	and.l #65535,%d5
	move.w %d7,%d3
	and.w #-256,%d3
.L36:
	move.l %a3,12582916
	moveq #0,%d6
.L35:
	cmp.w #0,%a2
	jne .L32
	move.l %d0,%a4
	move.w (%a4)+,%d1
	move.l %a4,%d0
.L42:
	move.w %d1,12582912
.L33:
	addq.l #1,%d6
	cmp.l %d6,%d5
	jge .L35
	add.l %d4,%a3
	addq.l #1,%a1
	cmp.l %a1,%d2
	jge .L36
	movem.l (%sp)+,#7420
	rts
.L32:
	moveq #1,%d1
	cmp.l %a2,%d1
	jne .L34
	clr.w %d1
	move.b (%a0)+,%d1
	or.w %d3,%d1
	jra .L42
.L34:
	move.w %d7,12582912
	jra .L33
	.size	map_write, .-map_write
	.align	2
	.globl	vdp_xfer
	.type	vdp_xfer, @function
vdp_xfer:
	move.l 8(%sp),%a0
	move.w 14(%sp),%d0
	move.l 4(%sp),12582916
.L44:
	dbra %d0,.L45
	rts
.L45:
	move.w (%a0)+,%d1
	move.w %d1,12582912
	jra .L44
	.size	vdp_xfer, .-vdp_xfer
	.section	.note.GNU-stack,"",@progbits
