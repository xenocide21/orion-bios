; Master System test cartridge: green screen, marker $AA at $C200, copy of $C000 at $C201.
.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $0000 $8000
.ENDME
.ROMBANKSIZE $8000
.ROMBANKS 1
.EMPTYFILL $FF
.BANK 0 SLOT 0
.ORG $0000
.SECTION "boot" FORCE
    di
    im 1
    ld sp, $DFF0
    jp Main
.ENDS
.ORG $0100
.SECTION "main" FORCE
Main:
    ld a, (Regs)        ; dummy read
    in a, ($BF)
    ld hl, Regs
    ld b, 11
    ld c, $80
-   ld a, (hl)
    out ($BF), a
    ld a, c
    out ($BF), a
    inc hl
    inc c
    djnz -
    xor a               ; CRAM 0 and 16 = green
    out ($BF), a
    ld a, $C0
    out ($BF), a
    ld a, $0C
    out ($BE), a
    ld a, $10
    out ($BF), a
    ld a, $C0
    out ($BF), a
    ld a, $0C
    out ($BE), a
    ld a, ($C000)
    ld ($C201), a
    ld a, $AA
    ld ($C200), a
-   jr -
Regs:
.DB $06, $C0, $FF, $FF, $FF, $FF, $FB, $00, $00, $00, $FF
.ENDS
.ORG $7FF0
.SECTION "header" FORCE
.DB "TMR SEGA", 0, 0, 0, 0, 0, 0, 0, $4C
.ENDS
