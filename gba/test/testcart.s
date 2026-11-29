@ Orion GBA BIOS test cart: records the state the BIOS hands over, sets a
@ marker and fills the screen green (mode 3).
.arm
.global _start
_start:
    b code
    .space 0xC0 - 4          @ header (no logo: the Orion BIOS doesn't check it)
code:
    ldr r12, =0x0203F100
    stmia r12, {r0-r11, sp, lr}
    mrs r0, cpsr
    str r0, [r12, #56]
    mov r0, #0x04000000
    ldr r1, =0x0403
    strh r1, [r0]
    mov r0, #0x06000000
    ldr r1, =0x03E003E0
    mov r2, #(240 * 160)
1:  str r1, [r0], #4
    subs r2, r2, #2
    bne 1b
    ldr r0, =0x0203F000
    mov r1, #0xAA
    str r1, [r0]
2:  b 2b
.pool
