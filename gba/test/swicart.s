@ Orion GBA BIOS SWI test cart: each test paints a horizontal stripe,
@ green = pass, red = fail. Stripes top to bottom:
@ Div, Sqrt, CpuSet, ArcTan2, LZ77UnCompWram, VBlankIntrWait, RLUnCompWram, BgAffineSet
.arm
.global _start
_start:
    b code
    .space 0xC0 - 4
code:
    mov sp, #0x03000000
    add sp, sp, #0x7E00
    mov r0, #0x04000000
    ldr r1, =0x0403
    strh r1, [r0]
    mov r11, #0                   @ stripe index

    @ 1. Div 100/7 -> r0=14 r1=2 r3=14
    mov r0, #100
    mov r1, #7
    swi 0x060000
    cmp r0, #14
    cmpeq r1, #2
    cmpeq r3, #14
    bl stripe

    @ 2. Sqrt 144 -> 12
    mov r0, #144
    swi 0x080000
    cmp r0, #12
    bl stripe

    @ 3. CpuSet: copy 4 words from ROM to EWRAM
    ldr r0, =src_words
    ldr r1, =0x02030000
    mov r2, #4
    orr r2, r2, #(1 << 26)
    swi 0x0B0000
    ldr r1, =0x02030000
    ldr r0, [r1, #12]
    ldr r2, =0xCAFEF00D
    cmp r0, r2
    bl stripe

    @ 4. ArcTan2(x=0x100, y=0x100) -> 0x2000 (45 degrees), allow +-0x10
    mov r0, #0x100
    mov r1, #0x100
    swi 0x0A0000
    sub r0, r0, #0x2000
    add r0, r0, #0x10
    cmp r0, #0x20
    movls r0, #0
    cmp r0, #0
    bl stripe

    @ 5. LZ77UnCompWram
    ldr r0, =lz_data
    ldr r1, =0x02031000
    swi 0x110000
    ldr r0, =0x02031000
    ldr r1, =lz_plain
    ldr r2, =lz_plain_len
    bl memcmp
    bl stripe

    @ 6. VBlankIntrWait x3 with an IRQ handler
    ldr r0, =0x03007FFC
    ldr r1, =irq_handler
    str r1, [r0]
    mov r0, #0x04000000
    mov r1, #8                    @ DISPSTAT vblank IRQ enable
    strh r1, [r0, #4]
    add r2, r0, #0x200
    mov r1, #1
    strh r1, [r2]                 @ IE = vblank
    str r1, [r2, #8]              @ IME = 1
    ldr r4, =0x02032000
    mov r1, #0
    str r1, [r4]
    swi 0x050000
    swi 0x050000
    swi 0x050000
    ldr r0, [r4]
    cmp r0, #3
    movhs r0, #0
    cmp r0, #0
    bl stripe

    @ 7. RLUnCompWram
    ldr r0, =rl_data
    ldr r1, =0x02033000
    swi 0x140000
    ldr r0, =0x02033000
    ldr r1, =rl_plain
    ldr r2, =rl_plain_len
    bl memcmp
    bl stripe

    @ 8. BgAffineSet, identity at angle 0 -> pa = 0x100, pd = 0x100
    ldr r0, =aff_src
    ldr r1, =0x02034000
    mov r2, #1
    swi 0x0E0000
    ldr r1, =0x02034000
    ldrh r0, [r1]
    ldrh r2, [r1, #6]
    cmp r0, #0x100
    cmpeq r2, #0x100
    bl stripe

    ldr r0, =0x0203F000
    mov r1, #0xAA
    str r1, [r0]
1:  b 1b

@ flags from the last compare: EQ = pass. Paints stripe r11 (20 rows).
stripe:
    ldreq r1, =0x03E003E0
    ldrne r1, =0x001F001F
    mov r2, #(240 * 20 * 2)
    mul r3, r11, r2
    add r0, r3, #0x06000000
1:  str r1, [r0], #4
    subs r2, r2, #4
    bne 1b
    add r11, r11, #1
    bx lr

@ r0, r1, r2 bytes -> EQ if equal
memcmp:
1:  ldrb r3, [r0], #1
    ldrb r12, [r1], #1
    cmp r3, r12
    bxne lr
    subs r2, r2, #1
    bne 1b
    cmp r2, #0
    bx lr

irq_handler:                      @ called by the BIOS with r0 = 0x04000000
    add r1, r0, #0x200
    mov r2, #1
    strh r2, [r1, #2]             @ acknowledge IF
    ldr r2, =0x03007FF8           @ BIOS IntrCheck flags
    ldrh r3, [r2]
    orr r3, r3, #1
    strh r3, [r2]
    ldr r2, =0x02032000
    ldr r3, [r2]
    add r3, r3, #1
    str r3, [r2]
    bx lr

.align 2
src_words: .word 0x11111111, 0x22222222, 0x33333333, 0xCAFEF00D
aff_src: .word 0x8000, 0x8000      @ texture centre (8.8)
         .hword 120, 80              @ screen centre
         .hword 0x100, 0x100         @ scale x, y
         .hword 0, 0                 @ angle, pad
.include "swidata.inc"
.pool
