| Generated from src/brm.c by gen_brm.sh. Do not edit; edit brm.c and regenerate.
#NO_APP
	.file	"brm.c"
	.text
	.align	2
	.type	rd, @function
rd:
	moveq #0,%d0
	move.w 6(%sp),%d0
	add.l %d0,%d0
	and.l #16382,%d0
	add.l #16646145,%d0
	move.l %d0,%a0
	move.b (%a0),%d0
	rts
	.size	rd, .-rd
	.align	2
	.type	wr, @function
wr:
	moveq #0,%d0
	move.w 6(%sp),%d0
	add.l %d0,%d0
	and.l #16382,%d0
	add.l #16646145,%d0
	move.l %d0,%a0
	move.b 11(%sp),(%a0)
	rts
	.size	wr, .-wr
	.align	2
	.type	mcpy, @function
mcpy:
	move.l 4(%sp),%a0
	move.l 8(%sp),%a1
	moveq #0,%d1
	move.w 14(%sp),%d1
	moveq #0,%d0
.L4:
	cmp.l %d0,%d1
	jne .L5
	rts
.L5:
	move.b (%a1,%d0.l),(%a0,%d0.l)
	addq.l #1,%d0
	jra .L4
	.size	mcpy, .-mcpy
	.align	2
	.type	rs_decode, @function
rs_decode:
	movem.l #15904,-(%sp)
	move.l 28(%sp),%a1
	move.l 32(%sp),%a2
	moveq #0,%d3
	clr.b %d2
	clr.b %d1
.L10:
	move.b (%a2,%d3.l),%d4
	move.b %d1,%d6
	eor.b %d4,%d1
	tst.b %d4
	jeq .L7
	moveq #0,%d0
	move.b %d4,%d0
	clr.w %d5
	move.b 1(%a1,%d0.l),%d5
	moveq #6,%d0
	sub.w %d3,%d0
	add.w %d5,%d0
	clr.w %d5
	move.b (%a1),%d5
.L8:
	cmp.w %d5,%d0
	jcc .L9
	addq.w #1,%d0
	and.l #65535,%d0
	lea (%a1,%d0.l),%a0
	move.b 257(%a0),%d0
	eor.b %d0,%d2
.L7:
	addq.l #1,%d3
	moveq #8,%d0
	cmp.l %d3,%d0
	jne .L10
	cmp.b %d4,%d6
	jeq .L14
	clr.w %d3
	move.b (%a1),%d3
	moveq #0,%d0
	move.b %d1,%d0
	clr.w %d4
	move.b 1(%a1,%d0.l),%d4
	move.w %d3,%d0
	sub.w %d4,%d0
	and.l #255,%d2
	move.b 1(%a1,%d2.l),%d2
	and.w #255,%d2
	add.w %d2,%d0
.L12:
	cmp.w %d3,%d0
	jcc .L13
	cmp.w #7,%d0
	jhi .L15
	and.l #65535,%d0
	move.w #7,%a0
	sub.l %d0,%a0
	eor.b %d1,(%a2,%a0.l)
	moveq #2,%d0
.L6:
	movem.l (%sp)+,#1148
	rts
.L9:
	sub.w %d5,%d0
	jra .L8
.L13:
	sub.w %d3,%d0
	jra .L12
.L14:
	clr.b %d0
	jra .L6
.L15:
	moveq #4,%d0
	jra .L6
	.size	rs_decode, .-rs_decode
	.align	2
	.type	crc32b, @function
crc32b:
	move.l %a2,-(%sp)
	move.l %d2,-(%sp)
	move.l 12(%sp),%a0
	sub.l %a1,%a1
	clr.w %d0
	lea crc_tab,%a2
.L21:
	move.w %d0,%d1
	lsr.w #8,%d1
	move.b (%a0,%a1.l),%d2
	eor.b %d2,%d1
	and.l #255,%d1
	add.l %d1,%d1
	lsl.w #8,%d0
	move.w (%a2,%d1.l),%d1
	eor.w %d1,%d0
	addq.l #1,%a1
	moveq #32,%d1
	cmp.l %a1,%d1
	jne .L21
	move.l (%sp)+,%d2
	move.l (%sp)+,%a2
	rts
	.size	crc32b, .-crc32b
	.align	2
	.type	il_rs6, @function
il_rs6:
	move.l %a2,-(%sp)
	move.l %d2,-(%sp)
	move.l 12(%sp),%d1
	move.l 16(%sp),%a1
	move.l 20(%sp),%a0
	lea (%a0,%d1.l),%a2
	moveq #0,%d2
.L24:
	move.b (%a1,%d2.l),%d0
	add.b %d0,%d0
	add.b %d0,%d0
	move.b %d0,(%a2)
	addq.l #1,%d2
	lea (9,%a2),%a2
	moveq #5,%d0
	cmp.l %d2,%d0
	jne .L24
	lea last_data_byte,%a2
	moveq #0,%d2
	move.b (%a2,%d1.l),%d2
	move.b 5(%a1),%d0
	add.b %d0,%d0
	add.b %d0,%d0
	move.b %d0,(%a0,%d2.l)
	move.b 6(%a1),%d0
	add.b %d0,%d0
	add.b %d0,%d0
	move.b %d0,48(%a0,%d1.l)
	move.b 7(%a1),%d0
	add.b %d0,%d0
	add.b %d0,%d0
	move.b %d0,56(%a0,%d1.l)
	move.l (%sp)+,%d2
	move.l (%sp)+,%a2
	rts
	.size	il_rs6, .-il_rs6
	.align	2
	.type	dil_rs6, @function
dil_rs6:
	move.l %a2,-(%sp)
	move.l %d2,-(%sp)
	move.l 12(%sp),%d0
	move.l 16(%sp),%a1
	move.l 20(%sp),%a0
	lea (%a1,%d0.l),%a2
	moveq #0,%d1
.L27:
	move.b (%a2),%d2
	lsr.b #2,%d2
	move.b %d2,(%a0,%d1.l)
	addq.l #1,%d1
	lea (9,%a2),%a2
	moveq #5,%d2
	cmp.l %d1,%d2
	jne .L27
	lea last_data_byte,%a2
	moveq #0,%d1
	move.b (%a2,%d0.l),%d1
	move.b (%a1,%d1.l),%d1
	lsr.b #2,%d1
	move.b %d1,5(%a0)
	move.b 48(%a1,%d0.l),%d1
	lsr.b #2,%d1
	move.b %d1,6(%a0)
	move.b 56(%a1,%d0.l),%d0
	lsr.b #2,%d0
	move.b %d0,7(%a0)
	move.l (%sp)+,%d2
	move.l (%sp)+,%a2
	rts
	.size	dil_rs6, .-dil_rs6
	.align	2
	.type	il_rs8, @function
il_rs8:
	move.l %d3,-(%sp)
	move.l %d2,-(%sp)
	moveq #0,%d0
.L31:
	move.l 16(%sp),%a0
	move.b (%a0,%d0.l),%d1
	move.l 20(%sp),%a0
	add.l 12(%sp),%a0
	sub.l %a1,%a1
.L30:
	move.b (%a0),%d2
	add.b %d2,%d2
	move.b %d1,%d3
	lsr.b #7,%d3
	or.b %d3,%d2
	move.b %d2,(%a0)
	add.b %d1,%d1
	addq.l #1,%a1
	addq.l #8,%a0
	moveq #8,%d2
	cmp.l %a1,%d2
	jne .L30
	addq.l #1,%d0
	cmp.l %d0,%d2
	jne .L31
	move.l (%sp)+,%d2
	move.l (%sp)+,%d3
	rts
	.size	il_rs8, .-il_rs8
	.align	2
	.type	dil_rs8, @function
dil_rs8:
	movem.l #12320,-(%sp)
	move.l 24(%sp),%a2
	move.l 20(%sp),%a1
	add.l 16(%sp),%a1
	sub.l %a0,%a0
.L36:
	move.b (%a1),%d1
	moveq #0,%d0
.L35:
	move.b (%a2,%d0.l),%d2
	add.b %d2,%d2
	move.b %d1,%d3
	lsr.b #7,%d3
	or.b %d3,%d2
	move.b %d2,(%a2,%d0.l)
	add.b %d1,%d1
	addq.l #1,%d0
	moveq #8,%d2
	cmp.l %d0,%d2
	jne .L35
	addq.l #1,%a0
	addq.l #8,%a1
	cmp.l %a0,%d2
	jne .L36
	movem.l (%sp)+,#1036
	rts
	.size	dil_rs8, .-dil_rs8
	.align	2
	.type	read_repeat, @function
read_repeat:
	subq.l #8,%sp
	movem.l #14368,-(%sp)
	moveq #0,%d4
	move.w 30(%sp),%d4
	moveq #0,%d3
	lea rd,%a2
.L40:
	move.l %d4,-(%sp)
	jsr (%a2)
	move.b %d0,%d2
	move.l %d4,%a0
	pea 1(%a0)
	jsr (%a2)
	lsl.w #8,%d2
	and.w #255,%d0
	or.w %d0,%d2
	move.w %d2,24(%sp,%d3.l)
	addq.l #2,%d4
	addq.l #2,%d3
	addq.l #8,%sp
	moveq #8,%d0
	cmp.l %d3,%d0
	jne .L40
	move.w 16(%sp),%a0
	move.w 18(%sp),%d0
	cmp.w %a0,%d0
	seq %d1
	ext.w %d1
	ext.l %d1
	neg.l %d1
	move.w 20(%sp),%d2
	cmp.w %a0,%d2
	jne .L43
	addq.l #1,%d1
.L43:
	move.w 22(%sp),%a1
	move.w %a1,%d3
	cmp.w %a0,%d3
	jne .L44
	subq.l #2,%d1
	jeq .L46
.L44:
	cmp.w %a0,%d0
	jeq .L46
	cmp.w %a0,%d2
	jeq .L46
	move.w %a1,%d1
	cmp.w %a0,%d1
	jne .L47
.L46:
	move.w %a0,%d0
.L39:
	movem.l (%sp)+,#1052
	addq.l #8,%sp
	rts
.L47:
	cmp.w %d2,%d0
	jeq .L39
	cmp.w %a1,%d0
	jeq .L39
	moveq #-1,%d0
	jra .L39
	.size	read_repeat, .-read_repeat
	.align	2
	.type	write_repeat, @function
write_repeat:
	movem.l #15392,-(%sp)
	moveq #0,%d5
	move.b 30(%sp),%d5
	moveq #0,%d2
	move.w 26(%sp),%d2
	moveq #0,%d3
	lea wr,%a2
	moveq #0,%d4
	move.b 31(%sp),%d4
.L53:
	move.l %d5,-(%sp)
	move.l %d2,-(%sp)
	jsr (%a2)
	move.l %d4,-(%sp)
	move.l %d2,%a0
	pea 1(%a0)
	jsr (%a2)
	addq.l #1,%d3
	addq.l #2,%d2
	lea (16,%sp),%sp
	moveq #4,%d0
	cmp.l %d3,%d0
	jne .L53
	movem.l (%sp)+,#1084
	rts
	.size	write_repeat, .-write_repeat
	.align	2
	.type	decode_at, @function
decode_at:
	lea (-72,%sp),%sp
	movem.l #15422,-(%sp)
	move.l 112(%sp),%d2
	move.w %d2,%d5
	and.w #-64,%d5
	moveq #0,%d4
	move.w %d5,%d4
	cmp.l blk_addr.l,%d4
	jeq .L56
	moveq #0,%d3
	lea rd,%a3
	lea (44,%sp),%a2
.L57:
	move.w %d5,%d0
	add.w %d3,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr (%a3)
	move.b %d0,(%a2,%d3.l)
	addq.l #1,%d3
	addq.l #4,%sp
	moveq #64,%d0
	cmp.l %d3,%d0
	jne .L57
	clr.b %d3
	moveq #0,%d5
	lea (36,%sp),%a3
	lea dil_rs8,%a6
	lea rs_decode,%a4
	lea il_rs8,%a5
.L58:
	move.l %a3,-(%sp)
	move.l %a2,-(%sp)
	move.l %d5,-(%sp)
	jsr (%a6)
	move.l %a3,-(%sp)
	pea rs8
	jsr (%a4)
	or.b %d0,%d3
	move.l %a2,-(%sp)
	move.l %a3,-(%sp)
	move.l %d5,-(%sp)
	jsr (%a5)
	addq.l #1,%d5
	lea (32,%sp),%sp
	moveq #8,%d0
	cmp.l %d5,%d0
	jne .L58
	moveq #0,%d5
	lea dil_rs6,%a6
	lea il_rs6,%a5
.L59:
	move.l %a3,-(%sp)
	move.l %a2,-(%sp)
	move.l %d5,-(%sp)
	jsr (%a6)
	move.l %a3,-(%sp)
	pea rs6
	jsr (%a4)
	or.b %d0,%d3
	move.l %a2,-(%sp)
	move.l %a3,-(%sp)
	move.l %d5,-(%sp)
	jsr (%a5)
	addq.l #1,%d5
	lea (32,%sp),%sp
	moveq #8,%d0
	cmp.l %d5,%d0
	jne .L59
	lea blk,%a1
	move.l %a2,%a0
	lea (92,%sp),%a2
.L60:
	clr.w %d0
	move.b (%a0),%d0
	lsl.w #6,%d0
	and.w #-256,%d0
	clr.w %d1
	move.b 1(%a0),%d1
	or.w %d1,%d0
	move.w %d0,%d1
	lsr.w #6,%d1
	move.b %d1,(%a1)
	lsl.w #6,%d0
	and.w #-256,%d0
	clr.w %d1
	move.b 2(%a0),%d1
	or.w %d1,%d0
	move.w %d0,%d1
	lsr.w #4,%d1
	move.b %d1,1(%a1)
	addq.l #4,%a0
	addq.l #3,%a1
	lsl.w #6,%d0
	and.w #-256,%d0
	clr.w %d1
	move.b -1(%a0),%d1
	or.w %d1,%d0
	lsr.w #2,%d0
	move.b %d0,-1(%a1)
	cmp.l %a0,%a2
	jne .L60
	pea blk+2
	jsr crc32b
	addq.l #4,%sp
	cmp.w blk.l,%d0
	jeq .L61
	move.w blk+34,%d1
	not.w %d1
	cmp.w %d0,%d1
	jeq .L61
	or.b #8,%d3
.L61:
	move.b %d3,blk_status
	move.l %d4,blk_addr
.L56:
	lsr.w #1,%d2
	moveq #31,%d0
	and.l %d0,%d2
	move.l %d2,%a0
	add.l #blk+2,%a0
	move.l %a0,%d0
	movem.l (%sp)+,#31804
	lea (72,%sp),%sp
	rts
	.size	decode_at, .-decode_at
	.align	2
	.type	rs_encode, @function
rs_encode:
	movem.l #12320,-(%sp)
	move.l 16(%sp),%a1
	move.l 20(%sp),%a2
	clr.w 6(%a2)
	moveq #0,%d1
.L72:
	move.b (%a2,%d1.l),%d0
	jeq .L67
	and.l #255,%d0
	move.b 1(%a1,%d0.l),%d2
	subq.b #1,%d2
	and.w #255,%d2
	move.l 514(%a1),%a0
	clr.w %d0
	move.b (%a0,%d1.l),%d0
	add.w %d2,%d0
	clr.w %d3
	move.b (%a1),%d3
.L68:
	cmp.w %d0,%d3
	jls .L69
	addq.w #1,%d0
	and.l #65535,%d0
	lea (%a1,%d0.l),%a0
	move.b 257(%a0),%d0
	eor.b %d0,6(%a2)
	move.l 514(%a1),%a0
	clr.w %d0
	move.b 6(%a0,%d1.l),%d0
	add.w %d2,%d0
	clr.w %d2
	move.b (%a1),%d2
.L70:
	cmp.w %d0,%d2
	jls .L71
	addq.w #1,%d0
	and.l #65535,%d0
	lea (%a1,%d0.l),%a0
	move.b 257(%a0),%d0
	eor.b %d0,7(%a2)
.L67:
	addq.l #1,%d1
	moveq #6,%d0
	cmp.l %d1,%d0
	jne .L72
	movem.l (%sp)+,#1036
	rts
.L69:
	sub.w %d3,%d0
	jra .L68
.L71:
	sub.w %d2,%d0
	jra .L70
	.size	rs_encode, .-rs_encode
	.align	2
	.type	encode_at, @function
encode_at:
	lea (-72,%sp),%sp
	movem.l #15422,-(%sp)
	move.l 112(%sp),%d3
	move.l 120(%sp),%d5
	move.w %d3,%d2
	and.w #-64,%d2
	moveq #0,%d4
	move.w %d2,%d4
	cmp.w #32,%d5
	jeq .L78
	cmp.l blk_addr.l,%d4
	jeq .L78
	move.l %d4,-(%sp)
	jsr decode_at
	addq.l #4,%sp
.L78:
	move.l %d4,blk_addr
	move.w %d5,-(%sp)
	clr.w -(%sp)
	move.l 120(%sp),-(%sp)
	lsr.w #1,%d3
	moveq #31,%d0
	and.l %d0,%d3
	add.l #blk+2,%d3
	move.l %d3,-(%sp)
	jsr mcpy
	pea blk+2
	jsr crc32b
	lea blk,%a0
	move.w %d0,(%a0)
	not.w %d0
	move.w %d0,blk+34
	lea (16,%sp),%sp
	lea (44,%sp),%a1
	move.l %a1,%a3
.L79:
	move.b (%a0),%d1
	move.b %d1,(%a1)
	lsl.w #8,%d1
	clr.w %d0
	move.b 1(%a0),%d0
	or.w %d1,%d0
	move.w %d0,%d1
	lsr.w #2,%d1
	move.b %d1,1(%a1)
	move.w %d0,%d1
	lsl.w #8,%d1
	addq.l #3,%a0
	clr.w %d0
	move.b -1(%a0),%d0
	or.w %d1,%d0
	move.w %d0,%d1
	lsr.w #4,%d1
	move.b %d1,2(%a1)
	addq.l #4,%a1
	add.b %d0,%d0
	add.b %d0,%d0
	move.b %d0,-1(%a1)
	cmp.l #blk+36,%a0
	jne .L79
	moveq #0,%d3
	lea (36,%sp),%a2
	move.l #dil_rs6,%d4
	lea rs_encode,%a4
	lea il_rs6,%a6
	move.l %a4,%a5
.L80:
	move.l %a2,-(%sp)
	move.l %a3,-(%sp)
	move.l %d3,-(%sp)
	move.l %d4,%a0
	jsr (%a0)
	move.l %a2,-(%sp)
	pea rs6
	jsr (%a4)
	move.l %a3,-(%sp)
	move.l %a2,-(%sp)
	move.l %d3,-(%sp)
	jsr (%a6)
	addq.l #1,%d3
	lea (32,%sp),%sp
	moveq #8,%d0
	cmp.l %d3,%d0
	jne .L80
	moveq #0,%d3
	lea dil_rs8,%a6
	lea il_rs8,%a4
.L81:
	move.l %a2,-(%sp)
	move.l %a3,-(%sp)
	move.l %d3,-(%sp)
	jsr (%a6)
	move.l %a2,-(%sp)
	pea rs8
	jsr (%a5)
	move.l %a3,-(%sp)
	move.l %a2,-(%sp)
	move.l %d3,-(%sp)
	jsr (%a4)
	addq.l #1,%d3
	lea (32,%sp),%sp
	moveq #8,%d0
	cmp.l %d3,%d0
	jne .L81
	moveq #0,%d3
	lea wr,%a2
.L82:
	moveq #0,%d0
	move.b (%a3,%d3.l),%d0
	move.l %d0,-(%sp)
	move.w %d2,%d0
	add.w %d3,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr (%a2)
	addq.l #1,%d3
	addq.l #8,%sp
	moveq #64,%d0
	cmp.l %d3,%d0
	jne .L82
	movem.l (%sp)+,#31804
	lea (72,%sp),%sp
	rts
	.size	encode_at, .-encode_at
	.align	2
	.globl	brm_init
	.type	brm_init, @function
brm_init:
	movem.l #14368,-(%sp)
	move.l #polygen_rs8,rs8+514
	move.w #-256,rs8
	clr.b rs8+257
	moveq #1,%d1
	moveq #1,%d0
	lea rs8,%a1
	lea rs8+257,%a0
.L91:
	moveq #0,%d2
	move.w %d0,%d2
	move.b %d1,1(%a1,%d2.l)
	move.b %d0,(%a0,%d1.l)
	move.w %d0,%d2
	add.w %d0,%d2
	moveq #0,%d0
	move.w %d2,%d0
	asr.l #8,%d0
	neg.w %d0
	and.w #29,%d0
	eor.w %d2,%d0
	and.w #255,%d0
	addq.l #1,%d1
	cmp.l #256,%d1
	jne .L91
	move.l #polygen_rs6,rs6+514
	move.w #16128,rs6
	clr.b rs6+257
	moveq #1,%d1
	moveq #1,%d0
	lea rs6,%a1
	lea rs6+257,%a0
.L92:
	moveq #0,%d2
	move.w %d0,%d2
	move.b %d1,1(%a1,%d2.l)
	move.b %d0,(%a0,%d1.l)
	move.w %d0,%d2
	add.w %d0,%d2
	moveq #0,%d0
	move.w %d2,%d0
	asr.l #6,%d0
	neg.w %d0
	and.w #3,%d0
	eor.w %d2,%d0
	and.w #63,%d0
	addq.l #1,%d1
	moveq #64,%d2
	cmp.l %d1,%d2
	jne .L92
	lea crc_tab,%a2
	sub.l %a0,%a0
	moveq #0,%d1
	move.w #4129,%d2
.L95:
	move.w %a0,%d0
	move.w #8,%a1
.L94:
	move.w %d0,%d3
	add.w %d0,%d3
	moveq #15,%d4
	asr.w %d4,%d0
	and.w %d2,%d0
	eor.w %d3,%d0
	subq.l #1,%a1
	cmp.w #0,%a1
	jne .L94
	move.w %d0,(%a2)+
	addq.l #1,%d1
	lea (256,%a0),%a0
	cmp.l #256,%d1
	jne .L95
	moveq #-1,%d0
	move.l %d0,blk_addr
	movem.l (%sp)+,#1052
	rts
	.size	brm_init, .-brm_init
	.align	2
	.globl	brm_check
	.type	brm_check, @function
brm_check:
	movem.l #8240,-(%sp)
	moveq #-1,%d0
	move.l %d0,blk_addr
	lea fmt_tail,%a2
	move.l #8160,%d2
	lea rd,%a3
.L104:
	move.l %d2,-(%sp)
	jsr (%a3)
	addq.l #4,%sp
	cmp.b (%a2)+,%d0
	jeq .L102
.L105:
	moveq #1,%d0
.L101:
	movem.l (%sp)+,#3076
	rts
.L102:
	addq.l #1,%d2
	cmp.l #8192,%d2
	jne .L104
	pea 8144.w
	lea read_repeat,%a2
	jsr (%a2)
	addq.l #4,%sp
	tst.w %d0
	jlt .L105
	pea 8152.w
	jsr (%a2)
	ext.l %d0
	add.l %d0,%d0
	subx.l %d0,%d0
	neg.l %d0
	addq.l #4,%sp
	jra .L101
	.size	brm_check, .-brm_check
	.align	2
	.globl	brm_format
	.type	brm_format, @function
brm_format:
	movem.l #8240,-(%sp)
	move.l #8128,%d2
	lea wr,%a2
	move.l %a2,%a3
.L108:
	pea 95.w
	move.l %d2,-(%sp)
	jsr (%a2)
	addq.l #1,%d2
	addq.l #8,%sp
	cmp.l #8139,%d2
	jne .L108
	clr.l -(%sp)
	move.l %d2,-(%sp)
	jsr (%a2)
	clr.l -(%sp)
	pea 8140.w
	jsr (%a2)
	clr.l -(%sp)
	pea 8141.w
	jsr (%a2)
	clr.l -(%sp)
	pea 8142.w
	jsr (%a2)
	move.b #64,16662431
	lea (32,%sp),%sp
	pea 125.w
	pea 8144.w
	lea write_repeat,%a2
	jsr (%a2)
	clr.l -(%sp)
	pea 8152.w
	jsr (%a2)
	lea fmt_tail,%a2
	lea (16,%sp),%sp
	move.l #8160,%d2
.L109:
	moveq #0,%d0
	move.b (%a2)+,%d0
	move.l %d0,-(%sp)
	move.l %d2,-(%sp)
	jsr (%a3)
	addq.l #1,%d2
	addq.l #8,%sp
	cmp.l #8192,%d2
	jne .L109
	moveq #-1,%d0
	move.l %d0,blk_addr
	movem.l (%sp)+,#3076
	rts
	.size	brm_format, .-brm_format
	.align	2
	.globl	brm_free
	.type	brm_free, @function
brm_free:
	pea 8144.w
	jsr read_repeat
	addq.l #4,%sp
	ext.l %d0
	rts
	.size	brm_free, .-brm_free
	.align	2
	.globl	brm_files
	.type	brm_files, @function
brm_files:
	pea 8152.w
	jsr read_repeat
	addq.l #4,%sp
	ext.l %d0
	rts
	.size	brm_files, .-brm_files
	.align	2
	.globl	brm_volume
	.type	brm_volume, @function
brm_volume:
	movem.l #56,-(%sp)
	move.l 16(%sp),%a3
	sub.l %a2,%a2
	lea rd,%a4
.L115:
	pea 8128(%a2)
	jsr (%a4)
	move.b %d0,(%a3,%a2.l)
	addq.l #1,%a2
	addq.l #4,%sp
	moveq #11,%d0
	cmp.l %a2,%d0
	jne .L115
	clr.b 11(%a3)
	movem.l (%sp)+,#7168
	rts
	.size	brm_volume, .-brm_volume
	.align	2
	.globl	brm_search
	.type	brm_search, @function
brm_search:
	movem.l #12320,-(%sp)
	jsr brm_files
	move.l %d0,%d2
	move.w #8096,%d3
	lea decode_at,%a2
.L118:
	tst.l %d2
	jgt .L122
	moveq #-1,%d0
	jra .L117
.L122:
	move.w %d3,-(%sp)
	clr.w -(%sp)
	jsr (%a2)
	addq.l #4,%sp
	moveq #0,%d0
.L120:
	move.l 16(%sp),%a1
	move.b (%a1,%d0.l),%d1
	cmp.b (%a0,%d0.l),%d1
	jne .L119
	addq.l #1,%d0
	moveq #11,%d1
	cmp.l %d0,%d1
	jne .L120
	pea 16.w
	move.l %a0,-(%sp)
	move.l 28(%sp),-(%sp)
	jsr mcpy
	lea (12,%sp),%sp
	moveq #0,%d0
.L117:
	movem.l (%sp)+,#1036
	rts
.L119:
	add.w #-32,%d3
	subq.l #1,%d2
	jra .L118
	.size	brm_search, .-brm_search
	.align	2
	.globl	brm_delete
	.type	brm_delete, @function
brm_delete:
	lea (-20,%sp),%sp
	movem.l #16190,-(%sp)
	move.l 68(%sp),%a4
	lea brm_files,%a2
	jsr (%a2)
	move.l %d0,%d2
	move.w #8096,%d3
	lea decode_at,%a3
.L125:
	tst.l %d2
	jgt .L135
	moveq #-1,%d0
	jra .L124
.L135:
	move.w %d3,-(%sp)
	clr.w -(%sp)
	jsr (%a3)
	addq.l #4,%sp
	moveq #0,%d0
.L127:
	move.b (%a4,%d0.l),%d1
	cmp.b (%a0,%d0.l),%d1
	jne .L126
	addq.l #1,%d0
	moveq #11,%d1
	cmp.l %d0,%d1
	jne .L127
	move.w 14(%a0),%d6
	lea (48,%sp),%a4
	lea rd,%a5
	lea wr,%a6
.L128:
	moveq #1,%d1
	cmp.l %d2,%d1
	jne .L131
	jsr (%a2)
	move.l %d0,%d2
	jsr brm_free
	move.w %d2,%d3
	subq.w #1,%d3
	btst #0,%d2
	jne .L133
	addq.w #1,%d0
.L133:
	add.w %d6,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	pea 8144.w
	lea write_repeat,%a2
	jsr (%a2)
	move.w %d3,-(%sp)
	clr.w -(%sp)
	pea 8152.w
	jsr (%a2)
	lea (16,%sp),%sp
	moveq #0,%d0
.L124:
	movem.l (%sp)+,#31996
	lea (20,%sp),%sp
	rts
.L131:
	move.w %d3,%d7
	add.w #-32,%d7
	move.w %d7,-(%sp)
	clr.w -(%sp)
	jsr (%a3)
	pea 16.w
	move.l %a0,-(%sp)
	move.l %a4,-(%sp)
	jsr mcpy
	move.w 76(%sp),%d4
	move.w %d4,%d5
	sub.w %d6,%d5
	move.w 78(%sp),62(%sp)
	move.w %d5,76(%sp)
	pea 16.w
	move.l %a4,-(%sp)
	move.w %d3,-(%sp)
	clr.w -(%sp)
	jsr encode_at
	moveq #0,%d3
	move.w 74(%sp),%d3
	lsl.l #6,%d3
	lsl.w #6,%d4
	move.w %d4,74(%sp)
	lsl.w #6,%d5
	lea (28,%sp),%sp
	clr.w %d4
.L129:
	moveq #0,%d0
	move.w %d4,%d0
	cmp.l %d0,%d3
	jgt .L130
	moveq #-1,%d0
	move.l %d0,blk_addr
	subq.l #1,%d2
	move.w %d7,%d3
	jra .L128
.L130:
	move.w 46(%sp),%d0
	add.w %d4,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr (%a5)
	and.l #255,%d0
	move.l %d0,-(%sp)
	move.w %d5,%d0
	add.w %d4,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr (%a6)
	addq.w #1,%d4
	lea (12,%sp),%sp
	jra .L129
.L126:
	add.w #-32,%d3
	subq.l #1,%d2
	jra .L125
	.size	brm_delete, .-brm_delete
	.align	2
	.globl	brm_read
	.type	brm_read, @function
brm_read:
	movem.l #15416,-(%sp)
	move.l 36(%sp),%a2
	move.l 40(%sp),%a3
	move.l %a3,-(%sp)
	move.l 36(%sp),-(%sp)
	jsr brm_search
	move.l %d0,%d2
	addq.l #8,%sp
	jne .L146
	move.w 12(%a3),%d3
	move.w 14(%a3),%d5
	moveq #0,%d1
	move.w %d3,%d1
	moveq #0,%d0
	move.w %d5,%d0
	add.l %d0,%d1
	cmp.l #128,%d1
	jhi .L146
	lsl.w #6,%d3
	tst.b 11(%a3)
	jeq .L139
	clr.w %d4
	lea decode_at,%a3
	lea mcpy,%a4
.L140:
	cmp.w %d4,%d5
	jne .L142
.L143:
	tst.l %d2
	sne %d0
	ext.w %d0
	ext.l %d0
.L137:
	movem.l (%sp)+,#7228
	rts
.L139:
	move.l %d0,%d5
	lsl.l #6,%d5
	moveq #0,%d4
	lea rd,%a3
.L141:
	move.l %d4,%d0
	and.l #65535,%d0
	cmp.l %d0,%d5
	jle .L143
	move.w %d3,%d0
	add.w %d4,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr (%a3)
	move.b %d0,(%a2,%d4.l)
	addq.l #1,%d4
	addq.l #4,%sp
	jra .L141
.L142:
	move.w %d3,-(%sp)
	clr.w -(%sp)
	jsr (%a3)
	move.b blk_status,%d0
	and.b #12,%d0
	or.b %d0,%d2
	pea 32.w
	move.l %a0,-(%sp)
	move.l %a2,-(%sp)
	jsr (%a4)
	lea (32,%a2),%a2
	addq.w #1,%d4
	add.w #64,%d3
	lea (16,%sp),%sp
	jra .L140
.L146:
	moveq #-1,%d0
	jra .L137
	.size	brm_read, .-brm_read
	.align	2
	.globl	brm_write
	.type	brm_write, @function
brm_write:
	link.w %fp,#-32
	movem.l #15420,-(%sp)
	move.l 8(%fp),%a3
	move.l 12(%fp),%a2
	lea brm_free,%a4
	jsr (%a4)
	move.l %d0,%d2
	move.w 12(%a3),%d3
	tst.l %d0
	jge .L148
.L151:
	moveq #-1,%d0
.L147:
	movem.l -64(%fp),#15420
	unlk %fp
	rts
.L148:
	pea -32(%fp)
	move.l %a3,-(%sp)
	jsr brm_search
	moveq #0,%d4
	move.w %d3,%d4
	addq.l #8,%sp
	tst.l %d0
	jne .L150
	moveq #0,%d0
	move.w -18(%fp),%d0
	add.l %d2,%d0
	cmp.l %d0,%d4
	jgt .L151
	move.l %a3,-(%sp)
	jsr brm_delete
	addq.l #4,%sp
.L152:
	lea brm_files,%a5
	jsr (%a5)
	moveq #2,%d5
	not.b %d5
	sub.l %d0,%d5
	lsl.w #5,%d5
	tst.l %d0
	jeq .L162
	move.w %d5,%d0
	add.w #32,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr decode_at
	move.w 12(%a0),%d2
	add.w 14(%a0),%d2
	addq.l #4,%sp
.L153:
	pea 12.w
	move.l %a3,-(%sp)
	pea -16(%fp)
	jsr mcpy
	move.w %d2,-4(%fp)
	move.w %d3,-2(%fp)
	pea 16.w
	pea -16(%fp)
	move.w %d5,-(%sp)
	clr.w -(%sp)
	jsr encode_at
	lea (24,%sp),%sp
	lsl.w #6,%d2
	tst.b 11(%a3)
	jeq .L154
	clr.w %d4
.L155:
	cmp.w %d3,%d4
	jne .L157
.L161:
	moveq #-1,%d0
	move.l %d0,blk_addr
	jsr (%a5)
	move.l %d0,%d2
	jsr (%a4)
	move.l %d0,%d1
	btst #0,%d2
	jne .L158
.L159:
	sub.w %d3,%d1
	move.w %d1,-(%sp)
	clr.w -(%sp)
	pea 8144.w
	lea write_repeat,%a2
	jsr (%a2)
	addq.w #1,%d2
	move.w %d2,-(%sp)
	clr.w -(%sp)
	pea 8152.w
	jsr (%a2)
	lea (16,%sp),%sp
	moveq #0,%d0
	jra .L147
.L150:
	cmp.l %d2,%d4
	jle .L152
	jra .L151
.L162:
	moveq #1,%d2
	jra .L153
.L154:
	lsl.l #6,%d4
	sub.l %a3,%a3
.L156:
	moveq #0,%d0
	move.w %a3,%d0
	cmp.l %d0,%d4
	jle .L161
	move.b (%a2,%d0.l),%d0
	and.l #255,%d0
	move.l %d0,-(%sp)
	move.w %d2,%d0
	add.w %a3,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr wr
	addq.w #1,%a3
	addq.l #8,%sp
	jra .L156
.L157:
	pea 32.w
	move.l %a2,-(%sp)
	move.w %d2,-(%sp)
	clr.w -(%sp)
	jsr encode_at
	addq.w #1,%d4
	add.w #64,%d2
	lea (32,%a2),%a2
	lea (12,%sp),%sp
	jra .L155
.L158:
	subq.w #1,%d1
	jra .L159
	.size	brm_write, .-brm_write
	.align	2
	.globl	brm_verify
	.type	brm_verify, @function
brm_verify:
	link.w %fp,#-16
	movem.l #15932,-(%sp)
	move.l 12(%fp),%a2
	pea -16(%fp)
	move.l 8(%fp),-(%sp)
	jsr brm_search
	move.l %d0,%d3
	addq.l #8,%sp
	jne .L174
	move.w -2(%fp),%d4
	move.w -4(%fp),%d2
	lsl.w #6,%d2
	tst.b -5(%fp)
	jeq .L165
	sub.l %a3,%a3
	clr.w %d5
	lea decode_at,%a4
.L166:
	cmp.w %d5,%d4
	jeq .L163
	move.w %d2,-(%sp)
	clr.w -(%sp)
	jsr (%a4)
	addq.l #4,%sp
	sub.l %a1,%a1
	lea (%a2,%a3.l),%a5
.L169:
	move.b (%a0,%a1.l),%d0
	cmp.b (%a5,%a1.l),%d0
	jeq .L168
.L171:
	moveq #2,%d3
.L163:
	move.l %d3,%d0
	movem.l -52(%fp),#15484
	unlk %fp
	rts
.L165:
	and.l #65535,%d4
	lsl.l #6,%d4
	clr.w %d5
	lea rd,%a3
.L167:
	moveq #0,%d6
	move.w %d5,%d6
	cmp.l %d6,%d4
	jle .L163
	move.w %d2,%d0
	add.w %d5,%d0
	move.w %d0,-(%sp)
	clr.w -(%sp)
	jsr (%a3)
	addq.l #4,%sp
	cmp.b (%a2,%d6.l),%d0
	jne .L171
	addq.w #1,%d5
	jra .L167
.L168:
	addq.l #1,%a1
	moveq #32,%d0
	cmp.l %a1,%d0
	jne .L169
	addq.w #1,%d5
	lea (32,%a3),%a3
	add.w #64,%d2
	jra .L166
.L174:
	moveq #1,%d3
	jra .L163
	.size	brm_verify, .-brm_verify
	.align	2
	.globl	brm_dir
	.type	brm_dir, @function
brm_dir:
	movem.l #16184,-(%sp)
	move.l 44(%sp),%a3
	move.w 50(%sp),%d6
	move.w 54(%sp),%d7
	jsr brm_files
	move.l %d0,%d2
	moveq #0,%d3
	clr.w %d5
	move.w #8096,%d4
	lea decode_at,%a4
	and.l #65535,%d7
.L177:
	tst.l %d2
	jgt .L181
	move.l %d3,%d0
	neg.l %d0
	movem.l (%sp)+,#7420
	rts
.L181:
	move.w %d4,-(%sp)
	clr.w -(%sp)
	jsr (%a4)
	move.l %a0,%a2
	addq.l #4,%sp
	moveq #0,%d0
.L180:
	move.l 40(%sp),%a0
	move.b (%a0,%d0.l),%d1
	cmp.b #42,%d1
	jeq .L178
	tst.b %d1
	jeq .L178
	cmp.b (%a2,%d0.l),%d1
	jne .L179
	addq.l #1,%d0
	moveq #11,%d1
	cmp.l %d0,%d1
	jne .L180
.L178:
	tst.w %d6
	jne .L182
	moveq #0,%d0
	move.w %d5,%d0
	move.l %d0,%a0
	lea (15,%a0),%a0
	cmp.l %a0,%d7
	jle .L184
	pea 11.w
	move.l %a2,-(%sp)
	move.l %a3,-(%sp)
	jsr mcpy
	clr.b 11(%a3)
	move.b 12(%a2),12(%a3)
	move.b 13(%a2),13(%a3)
	move.b 14(%a2),14(%a3)
	move.b 15(%a2),15(%a3)
	lea (16,%a3),%a3
	add.w #16,%d5
	lea (12,%sp),%sp
	jra .L179
.L182:
	subq.w #1,%d6
.L179:
	add.w #-32,%d4
	subq.l #1,%d2
	jra .L177
.L184:
	moveq #1,%d3
	jra .L179
	.size	brm_dir, .-brm_dir
	.section	.rodata
	.type	fmt_tail, @object
	.size	fmt_tail, 32
fmt_tail:
	.string	"SEGA_CD_ROM"
	.string	"\001"
	.string	""
	.string	""
	.ascii	"RAM_CARTRIDGE___"
	.type	last_data_byte, @object
	.size	last_data_byte, 8
last_data_byte:
	.ascii	"-./\b\021\032#,"
	.type	polygen_rs6, @object
	.size	polygen_rs6, 12
polygen_rs6:
	.ascii	"\024:8\022\032\006;9\023\033\007\001"
	.type	polygen_rs8, @object
	.size	polygen_rs8, 12
polygen_rs8:
	.ascii	"W\246qK\306\031\247rL\307\032\001"
	.local	blk_status
	.comm	blk_status,1,1
	.local	blk_addr
	.comm	blk_addr,4,2
	.local	blk
	.comm	blk,36,1
	.local	crc_tab
	.comm	crc_tab,512,2
	.local	rs6
	.comm	rs6,518,2
	.local	rs8
	.comm	rs8,518,2
	.section	.note.GNU-stack,"",@progbits
