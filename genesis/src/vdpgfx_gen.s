| Generated from src/vdpgfx.c by gen_brm.sh. Do not edit; edit vdpgfx.c and regenerate.
#NO_APP
	.file	"vdpgfx.c"
	.text
	.align	2
	.type	getbits, @function
getbits:
	movem.l #12320,-(%sp)
	move.l 16(%sp),%a0
	move.l 20(%sp),%d3
.L2:
	move.l 8(%a0),%d2
	move.l 4(%a0),%d1
	cmp.l %d2,%d3
	jgt .L3
	sub.l %d3,%d2
	move.l %d2,8(%a0)
	moveq #1,%d0
	lsl.l %d3,%d0
	subq.w #1,%d0
	lsr.l %d2,%d1
	and.w %d1,%d0
	movem.l (%sp)+,#1036
	rts
.L3:
	move.l (%a0),%a1
	lea (1,%a1),%a2
	move.l %a2,(%a0)
	lsl.l #8,%d1
	or.b (%a1),%d1
	move.l %d1,4(%a0)
	addq.l #8,%d2
	move.l %d2,8(%a0)
	jra .L2
	.size	getbits, .-getbits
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
.L5:
	clr.w (%a0)+
	cmp.l %a0,%a6
	jne .L5
	lea (3,%a3),%a0
	move.b 2(%a3),%d0
	clr.b %d4
	move.w #1,%a6
.L6:
	cmp.b #-1,%d0
	jne .L12
	sub.l %a2,%a2
	moveq #0,%d5
	sub.l %a3,%a3
	moveq #0,%d1
	moveq #0,%d7
.L13:
	tst.l %d2
	jne .L25
.L17:
	asr.l #3,%d5
	sub.l %d5,%a0
	move.l %a0,%d0
	movem.l (%sp)+,#23804
	lea (512,%sp),%sp
	rts
.L12:
	move.b %d0,%d7
	and.b #15,%d7
	move.b (%a0),%d1
	tst.b %d0
	jge .L7
	addq.l #1,%a0
.L8:
	move.b %d1,%d0
	move.b %d7,%d4
	jra .L6
.L7:
	move.b %d7,%d6
	subq.b #1,%d6
	cmp.b #7,%d6
	jls .L9
.L10:
	move.b 1(%a0),%d1
	move.b %d4,%d7
	addq.l #2,%a0
	jra .L8
.L9:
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
	jgt .L10
	move.l %d1,%a4
	lea -1(%a4,%d6.l),%a3
.L11:
	move.l %d1,%d6
	add.l %d1,%d6
	move.w %d0,(%a2,%d6.l)
	cmp.l %d1,%a3
	jeq .L10
	addq.l #1,%d1
	cmp.l #256,%d1
	jne .L11
	jra .L10
.L14:
	moveq #0,%d0
	move.b (%a0)+,%d0
	moveq #24,%d4
	sub.l %d5,%d4
	lsl.l %d4,%d0
	or.l %d0,%d7
	addq.l #8,%d5
.L25:
	moveq #24,%d0
	cmp.l %d5,%d0
	jge .L14
	move.l %d7,%d0
	clr.w %d0
	swap %d0
	lsr.w #8,%d0
	moveq #3,%d4
	not.b %d4
	and.l %d0,%d4
	cmp.l #252,%d4
	jne .L15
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
.L16:
	and.l #255,%d0
	lsl.l %d0,%d7
	sub.l %d0,%d5
	and.l #255,%d6
.L18:
	subq.b #1,%d4
	cmp.b #-1,%d4
	jeq .L13
	lsl.l #4,%d1
	or.l %d6,%d1
	addq.l #1,%a2
	moveq #8,%d0
	cmp.l %a2,%d0
	jne .L18
	tst.w %d3
	jge .L20
	move.l %a3,%d0
	eor.l %d0,%d1
	move.l %d1,%a3
.L20:
	cmp.w #0,%a1
	jeq .L21
	move.l %d1,(%a1)+
.L22:
	subq.l #1,%d2
	jeq .L17
	sub.l %a2,%a2
	moveq #0,%d1
	jra .L18
.L15:
	add.l %d0,%d0
	lea (552,%sp),%a4
	add.l %d0,%a4
	move.w -512(%a4),%d0
	jeq .L17
	move.b %d0,%d6
	and.b #15,%d6
	move.w %d0,%d4
	lsr.w #4,%d4
	and.b #15,%d4
	lsr.w #8,%d0
	jra .L16
.L21:
	move.l %d1,12582912
	jra .L22
	.size	nem_decode, .-nem_decode
	.align	2
	.globl	map_write
	.type	map_write, @function
map_write:
	movem.l #16184,-(%sp)
	move.l 40(%sp),%a1
	move.l 52(%sp),%d0
	move.l 60(%sp),%a3
	move.w 58(%sp),%d5
	moveq #0,%d2
	move.w 66(%sp),%d2
	swap %d2
	clr.w %d2
	moveq #0,%d7
	move.w 50(%sp),%d7
	move.l %d0,%a0
	moveq #0,%d1
	moveq #0,%d3
	move.w 46(%sp),%d3
	move.l %d3,%a2
	move.w %d5,%d6
	and.w #-256,%d6
.L38:
	move.l %a1,12582916
	moveq #0,%d3
.L37:
	cmp.w #0,%a3
	jne .L34
	move.l %d0,%a4
	move.w (%a4)+,%d4
	move.l %a4,%d0
.L41:
	move.w %d4,12582912
.L35:
	addq.l #1,%d3
	cmp.l %d3,%a2
	jge .L37
	add.l %d2,%a1
	addq.l #1,%d1
	cmp.l %d1,%d7
	jge .L38
	movem.l (%sp)+,#7420
	rts
.L34:
	moveq #1,%d4
	cmp.l %a3,%d4
	jne .L36
	clr.w %d4
	move.b (%a0)+,%d4
	or.w %d6,%d4
	jra .L41
.L36:
	move.w %d5,12582912
	jra .L35
	.size	map_write, .-map_write
	.align	2
	.globl	vdp_xfer
	.type	vdp_xfer, @function
vdp_xfer:
	move.l 8(%sp),%a0
	move.w 14(%sp),%d0
	move.l 4(%sp),12582916
.L43:
	dbra %d0,.L44
	rts
.L44:
	move.w (%a0)+,%d1
	move.w %d1,12582912
	jra .L43
	.size	vdp_xfer, .-vdp_xfer
	.align	2
	.globl	enigma_decode
	.type	enigma_decode, @function
enigma_decode:
	lea (-20,%sp),%sp
	movem.l #16190,-(%sp)
	move.l 68(%sp),%a0
	move.l 72(%sp),%d4
	move.l 76(%sp),%d0
	move.w %d0,%a4
	moveq #0,%d1
	move.b (%a0),%d1
	move.l %d1,%a6
	move.b 1(%a0),%d5
	move.w 2(%a0),%d6
	add.w %d0,%d6
	move.w 4(%a0),%d3
	add.w %d0,%d3
	move.w %d3,48(%sp)
	addq.l #6,%a0
	move.l %a0,52(%sp)
	clr.l 56(%sp)
	clr.l 60(%sp)
	lea (52,%sp),%a2
	move.b %d5,%d1
	and.b #16,%d1
	move.b %d1,45(%sp)
	move.b %d5,%d3
	and.b #8,%d3
	move.b %d3,46(%sp)
	move.b %d5,%d1
	and.b #4,%d1
	move.b %d1,47(%sp)
	move.b %d5,%d3
	and.b #2,%d3
	move.b %d3,50(%sp)
.L46:
	pea 1.w
	move.l %a2,-(%sp)
	lea getbits,%a3
	jsr (%a3)
	addq.l #8,%sp
	tst.w %d0
	jne .L47
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	move.w %d0,%d2
	pea 4.w
	move.l %a2,-(%sp)
	jsr (%a3)
	move.l %d4,%a0
	and.l #65535,%d0
	lea (16,%sp),%sp
	move.l %d0,%d1
.L49:
	tst.w %d2
	jne .L69
	move.w %d6,%a1
	addq.w #1,%d6
.L48:
	move.w %a1,(%a0)+
	dbra %d1,.L49
	clr.w %d1
	subq.l #1,%d1
	jcc .L49
	addq.l #1,%d0
	add.l %d0,%d0
	add.l %d0,%d4
	jra .L46
.L69:
	move.w 48(%sp),%a1
	jra .L48
.L47:
	pea 2.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #0,%d7
	move.w %d0,%d7
	pea 4.w
	move.l %a2,-(%sp)
	jsr (%a3)
	move.w %d0,%d2
	lea (16,%sp),%sp
	moveq #3,%d0
	cmp.l %d7,%d0
	jne .L51
	cmp.w #15,%d2
	jeq .L52
	and.l #65535,%d2
	move.l %d2,%d7
	move.l %d4,%a5
	move.b %d5,%d1
	and.b #1,%d1
	move.b %d1,51(%sp)
.L58:
	tst.b 45(%sp)
	jeq .L70
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	move.w %d0,%d3
	moveq #15,%d1
	lsl.w %d1,%d3
	addq.l #8,%sp
.L53:
	tst.b 46(%sp)
	jeq .L54
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #14,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L54:
	tst.b 47(%sp)
	jeq .L55
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #13,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L55:
	tst.b 50(%sp)
	jeq .L56
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #12,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L56:
	tst.b 51(%sp)
	jeq .L57
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #11,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L57:
	move.l %a6,-(%sp)
	move.l %a2,-(%sp)
	jsr (%a3)
	or.w %d0,%d3
	add.w %a4,%d3
	move.w %d3,(%a5)+
	addq.l #8,%sp
	dbra %d7,.L58
	clr.w %d7
	subq.l #1,%d7
	jcc .L58
.L103:
	addq.l #1,%d2
	add.l %d2,%d2
	add.l %d2,%d4
	jra .L46
.L70:
	clr.w %d3
	jra .L53
.L51:
	tst.b 45(%sp)
	jeq .L71
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	move.w %d0,%d3
	moveq #15,%d1
	lsl.w %d1,%d3
	addq.l #8,%sp
.L60:
	tst.b 46(%sp)
	jeq .L61
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #14,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L61:
	tst.b 47(%sp)
	jeq .L62
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #13,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L62:
	tst.b 50(%sp)
	jeq .L63
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #12,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L63:
	btst #0,%d5
	jeq .L64
	pea 1.w
	move.l %a2,-(%sp)
	jsr (%a3)
	moveq #11,%d1
	lsl.w %d1,%d0
	or.w %d0,%d3
	addq.l #8,%sp
.L64:
	move.l %a6,-(%sp)
	move.l %a2,-(%sp)
	jsr (%a3)
	or.w %d0,%d3
	move.w %d3,%d0
	add.w %a4,%d0
	and.l #65535,%d2
	addq.l #8,%sp
	move.l %d2,%d1
	move.l %d4,%a0
.L67:
	move.w %d0,(%a0)+
	moveq #1,%d3
	cmp.l %d7,%d3
	jne .L65
	addq.w #1,%d0
.L66:
	dbra %d1,.L67
	clr.w %d1
	subq.l #1,%d1
	jcc .L67
	jra .L103
.L71:
	clr.w %d3
	jra .L60
.L65:
	moveq #2,%d3
	cmp.l %d7,%d3
	jne .L66
	subq.w #1,%d0
	jra .L66
.L52:
	move.l 52(%sp),%d0
	btst #0,%d0
	jeq .L45
	addq.l #1,%d0
.L45:
	move.l %d0,%a0
	movem.l (%sp)+,#31996
	lea (20,%sp),%sp
	rts
	.size	enigma_decode, .-enigma_decode
	.section	.note.GNU-stack,"",@progbits
