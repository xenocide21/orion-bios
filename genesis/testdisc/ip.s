| Orion-CD-Bios test disc: initial program (IP), main CPU side.
| Disc byte $200 is loaded to $FF0000 and run from there. No security code:
| this disc is for testing a clean-room BIOS. Calls some main-side BIOS entry
| points, then waits for the SP's verdict and shows it:
|   green = every test passed, red = a test failed or timed out.
| Results for the test harness are left at $FF8000 ("ORTS" + words, see run_tests.py).
| MIT licence.

	.include "hw.inc"
	.equ    RES,        0xFF8000
	.equ    VCOUNT,     0xFFF800
	.equ    VDP_CACHE,  0xFFFDB4
	.equ    RANDOM,     0xFFFE2A

	.section .text
ip_start:
	bra.w   ip_main
	.ascii  "ORION-TESTDISC IP"
	.even

ip_main:
	move.w  #0x2700, sr
	lea     0xFFFD00, sp
	move.l  #ip_vint, 0xFFFD08      | _MLEVEL6 jump target
	clr.l   VCOUNT
	moveq   #0, d7                  | main-side checks passed
	jsr     0x000002AC              | load default VDP registers
	cmpi.b  #0x24, VDP_CACHE+1
	bne     1f
	bset    #0, d7
1:	jsr     0x000002A0              | clear VRAM
	move.l  #0xC0000000, VDP_CTRL
	move.w  #0x0E00, VDP_DATA       | blue backdrop while waiting
	jsr     0x000002D8              | display on
	cmpi.b  #0x64, VDP_CACHE+1
	bne     1f
	bset    #1, d7
1:	move.w  RANDOM, d6
	jsr     0x0000033C              | PRNG
	cmp.w   RANDOM, d6
	beq     1f
	bset    #2, d7
1:	move.w  #1234, d0
	jsr     0x00000380              | to BCD
	cmpi.w  #0x1234, d0
	bne     1f
	bset    #3, d7
1:	moveq   #42, d0
	jsr     0x0000037C              | to BCD (byte)
	cmpi.b  #0x42, d0
	bne     1f
	bset    #4, d7
1:	move.w  #0x2000, sr
wait:
	move.w  GA_M_STAT, d0
	cmpi.w  #0x4F4B, d0             | "OK"
	beq     done
	cmpi.w  #0x4E47, d0             | "NG"
	beq     done
	cmpi.l  #1800, VCOUNT           | 30 s
	blo     wait
done:
	lea     RES, a0
	move.l  #0x4F525453, (a0)+      | "ORTS"
	move.w  d7, (a0)+               | main-side checks
	lea     GA_M_STAT, a1
	moveq   #4, d1
1:	move.w  (a1)+, (a0)+            | sub status words 0-4
	dbra    d1, 1b
	move.l  VCOUNT, (a0)+
	move.w  #0x000E, d1             | red
	cmpi.w  #0x4F4B, GA_M_STAT
	bne     2f
	cmpi.w  #0x1F, d7
	bne     2f
	move.w  #0x00E0, d1             | green
2:	move.l  #0xC0000000, VDP_CTRL
	move.w  d1, VDP_DATA
	move.l  #0x4F4B4159, RES+0x20   | "OKAY": results written
3:	bra     3b

ip_vint:
	bset    #0, GA_MAIN             | IFL2 -> sub CPU INT2
	addq.l  #1, VCOUNT
	rte
