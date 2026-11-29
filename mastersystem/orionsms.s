; Orion Sega Master System BIOS (16 KB, mapped at $0000 at power-on)
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
;
; Plays the Orion boot screen (constellation star by star with chimes, lines,
; then the ORION wordmark on a swell-and-hit), then maps the cartridge in
; (port $3E = $A8, also stored at $C000 like the original BIOS) and jumps to
; $0000. Written from scratch from public SMS hardware documentation. It
; does not check the "TMR SEGA" header: every cartridge starts.

.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $0000 $4000
.ENDME
.ROMBANKSIZE $4000
.ROMBANKS 1
.EMPTYFILL $FF
.BANK 0 SLOT 0
.ORG $0000

.DEFINE VDP_DATA $BE
.DEFINE VDP_CTRL $BF
.DEFINE PSG $7F
.DEFINE MEMCTRL $3E
.DEFINE SLOT_CART $A8       ; cartridge on, BIOS off, RAM and I/O on
.DEFINE FRAME_LINES 124
.DEFINE FRAME_HIT 195
.DEFINE FRAME_URL 217
.DEFINE FRAME_READY 330
.DEFINE OUTRO_LEN 24
.DEFINE HANDOFF $C010

.ENUM $C100
frame     dw
outro     db
fade      db
rv        dw     ; pointer into Reveal ($0000 = done)
aevt      dw
avol      dsb 4
advol     dsb 4
pal       dsb 32 ; CRAM shadow: 16 background + 16 sprite colours
saty      dsb 33
satxn     dsb 64
nspr      db
tmp       db
.ENDE

.SECTION "rst0" FORCE
    di
    im 1
    ld sp, $DFF0
    jp Start
.ENDS
.ORG $0038
.SECTION "irq" FORCE
    ei
    reti
.ENDS
.ORG $0066
.SECTION "nmi" FORCE
    retn                ; pause button
.ENDS

.INCLUDE "data.inc"

.SECTION "main" FREE
VdpRegs:
.DB $06               ; R0: mode 4
.DB $80               ; R1: display off (turned on later)
.DB $FF               ; R2: name table $3800
.DB $FF, $FF          ; R3, R4
.DB $FF               ; R5: sprite table $3F00
.DB $FB               ; R6: sprite tiles from $0000
.DB $00               ; R7: border = sprite colour 0
.DB $00, $00          ; R8, R9: scroll
.DB $FF               ; R10: line interrupts off

BasePal:
.DB $00,$06,$15,$2A,$06,$0B,$1F,$39,$00,$00,$00,$00,$00,$00,$00,$00   ; background
.DB $00,$07,$1B,$3F,$3F,$3F,$3F,$1F,$3F,$3F,$00,$00,$00,$00,$00,$00   ; sprites
DustCycle:
.DB $00,$15,$2A,$15,$00,$10,$00,$10
FlashTbl:
.DB $3F,$3F,$2A,$2A,$15,$15,$00,$00
StarFrames:
.DB 36, 50, 64, 78, 96, 104, 112
HandoffCode:
    ld a, SLOT_CART
    out (MEMCTRL), a
    jp $0000
HandoffEnd:

; set VRAM write address HL
SetVram:
    ld a, l
    out (VDP_CTRL), a
    ld a, h
    or $40
    out (VDP_CTRL), a
    ret

Start:
    in a, (VDP_CTRL)    ; reset the VDP control latch
    ld hl, VdpRegs
    ld b, 11
    ld c, $80
-   ld a, (hl)
    out (VDP_CTRL), a
    ld a, c
    out (VDP_CTRL), a
    inc hl
    inc c
    djnz -
    ; silence the PSG
    ld a, $9F
    out (PSG), a
    ld a, $BF
    out (PSG), a
    ld a, $DF
    out (PSG), a
    ld a, $FF
    out (PSG), a
    ; clear our RAM
    ld hl, $C100
    ld de, $C101
    ld bc, $0400
    ld (hl), 0
    ldir
    ; clear VRAM
    ld hl, $0000
    call SetVram
    ld bc, $4000
-   xor a
    out (VDP_DATA), a
    dec bc
    ld a, b
    or c
    jr nz, -
    ; tiles
    ld hl, $0000
    call SetVram
    ld hl, Tiles
    ld bc, NUM_TILES*32
-   ld a, (hl)
    out (VDP_DATA), a
    inc hl
    dec bc
    ld a, b
    or c
    jr nz, -
    ; name table runs (wordmark, URL, dust)
    ld ix, Runs
@run:
    ld l, (ix+0)
    ld h, (ix+1)
    ld a, h
    or l
    jr z, @runsDone
    call SetVram
    ld b, (ix+2)
    inc ix
    inc ix
    inc ix
-   ld a, (ix+0)
    out (VDP_DATA), a
    xor a
    nop
    out (VDP_DATA), a
    inc ix
    djnz -
    jr @run
@runsDone:
    ld hl, Reveal
    ld (rv), hl
    ld hl, AudioEvents
    ld (aevt), hl
    call UpdateStars
    call MakePalette
    call WaitVblank
    call WritePalette
    call WriteSat
    ld a, $C0           ; display on
    out (VDP_CTRL), a
    ld a, $81
    out (VDP_CTRL), a

MainLoop:
    call WaitVblank
    call WritePalette
    call WriteSat
    call RevealTiles
    call AudioFrame
    ld hl, (frame)
    inc hl
    ld (frame), hl
    call UpdateStars
    call MakePalette
    ; outro after FRAME_READY
    ld a, (outro)
    or a
    jr nz, @inOutro
    ld hl, (frame)
    ld de, FRAME_READY
    or a
    sbc hl, de
    jr c, MainLoop
    ld a, 1
    ld (outro), a
    jr MainLoop
@inOutro:
    inc a
    ld (outro), a
    cp OUTRO_LEN+2
    jr c, MainLoop

StartCart:
    call WaitVblank
    ld a, $80           ; display off
    out (VDP_CTRL), a
    ld a, $81
    out (VDP_CTRL), a
    ld a, $9F
    out (PSG), a
    ld a, $BF
    out (PSG), a
    ld a, $DF
    out (PSG), a
    ld a, $FF
    out (PSG), a
    ld a, SLOT_CART     ; games read the slot setting from $C000
    ld ($C000), a
    ld hl, HandoffCode
    ld de, HANDOFF
    ld bc, HandoffEnd-HandoffCode
    ldir
    ld hl, $C100        ; leave the RAM we used clean
    ld de, $C101
    ld bc, $0400
    ld (hl), 0
    ldir
    jp HANDOFF

WaitVblank:
    in a, (VDP_CTRL)    ; clear a pending flag
-   in a, (VDP_CTRL)
    and $80
    jr z, -
    ret

WritePalette:
    xor a
    out (VDP_CTRL), a
    ld a, $C0           ; CRAM write from 0
    out (VDP_CTRL), a
    ld hl, pal
    ld b, 32
-   ld a, (hl)
    out (VDP_DATA), a
    inc hl
    djnz -
    ret

WriteSat:
    ld hl, $3F00
    call SetVram
    ld hl, saty
    ld b, 33
-   ld a, (hl)
    out (VDP_DATA), a
    inc hl
    djnz -
    ld hl, $3F80
    call SetVram
    ld hl, satxn
    ld b, 64
-   ld a, (hl)
    out (VDP_DATA), a
    inc hl
    djnz -
    ret

; line tiles due this frame (up to 4)
RevealTiles:
    ld hl, (rv)
    ld a, h
    or l
    ret z
    ld b, 4
@next:
    ld a, (hl)
    cp $FF
    jr z, @end
    add a, FRAME_LINES
    ld e, a
    ld d, 0
    push hl
    ld hl, (frame)
    or a
    sbc hl, de
    pop hl
    jr c, @save         ; not due yet
    inc hl
    ld e, (hl)
    inc hl
    ld d, (hl)
    inc hl
    ex de, hl
    call SetVram
    ex de, hl
    ld a, (hl)
    out (VDP_DATA), a
    xor a
    nop
    out (VDP_DATA), a
    inc hl
    djnz @next
@save:
    ld (rv), hl
    ret
@end:
    ld hl, 0
    ld (rv), hl
    ret

; star sprites: hidden, small white flash, big white flash, then gold/twinkle
UpdateStars:
    ld ix, Stars
    ld iy, StarFrames
    ld hl, saty
    ld de, satxn
    ld c, 0             ; star index
@star:
    ; age = frame - appear (saturating at 255)
    push hl
    ld hl, (frame)
    ld a, (iy+0)
    ld b, a
    ld a, l
    sub b
    ld l, a
    ld a, h
    sbc a, 0
    jp c, @hiddenPop
    jr z, +
    ld l, $FF
+   ld a, l
    pop hl
    ld (tmp), a         ; age
    ; colour set: 1 = flash (age < 8), 2 = twinkle, 0 = normal
    cp 8
    ld b, 1
    jr c, @haveSet
    ld a, (frame)
    add a, c
    add a, c
    add a, c
    add a, c
    add a, c
    and $78
    ld b, 2
    jr z, @haveSet
    ld b, 0
@haveSet:
    ; tile base = SPR_FIRST + set * 5
    ld a, b
    add a, a
    add a, a
    add a, b
    add a, SPR_FIRST
    ld b, a
    ld a, (ix+2)        ; big?
    or a
    jr z, @small
    ld a, (tmp)
    cp 3
    jr c, @smallFlash
    ; big: 4 sprites, quadrant tiles base+0..3
    ld a, (ix+1)
    sub 9
    ld (hl), a
    inc hl
    ld (hl), a
    inc hl
    add a, 8
    ld (hl), a
    inc hl
    ld (hl), a
    inc hl
    ld a, (ix+0)
    sub 8
    ld (de), a
    inc de
    ld a, b
    ld (de), a
    inc de
    ld a, (ix+0)
    ld (de), a
    inc de
    ld a, b
    inc a
    ld (de), a
    inc de
    ld a, (ix+0)
    sub 8
    ld (de), a
    inc de
    ld a, b
    add a, 2
    ld (de), a
    inc de
    ld a, (ix+0)
    ld (de), a
    inc de
    ld a, b
    add a, 3
    ld (de), a
    inc de
    jr @next
@smallFlash:
    ld b, SPR_FIRST+5   ; flash set
@small:
    ld a, (ix+1)
    sub 5
    ld (hl), a
    inc hl
    ld a, (ix+0)
    sub 4
    ld (de), a
    inc de
    ld a, b
    add a, 4
    ld (de), a
    inc de
    jr @next
@hiddenPop:
    pop hl
@next:
    inc ix
    inc ix
    inc ix
    inc iy
    inc c
    ld a, c
    cp 7
    jp nz, @star
    ld (hl), $D0        ; end of the sprite list
    ret

; palette shadow: base, dust twinkle, reveals, flash, fade
MakePalette:
    ld hl, BasePal
    ld de, pal
    ld bc, 32
    ldir
    ld a, (frame)
    rrca
    rrca
    rrca
    and 7
    ld e, a
    ld d, 0
    ld hl, DustCycle
    add hl, de
    ld a, (hl)
    ld (pal+2), a
    ld a, e
    xor 4
    ld e, a
    ld hl, DustCycle
    add hl, de
    ld a, (hl)
    ld (pal+3), a
    ld hl, (frame)
    ld a, h
    or a
    jr nz, @shown
    ld a, l
    cp FRAME_HIT
    jr nc, +
    xor a
    ld (pal+4), a
    ld (pal+5), a
    ld (pal+6), a
+   ld a, l
    cp FRAME_URL
    jr nc, +
    xor a
    ld (pal+7), a
    jr @flash
+   sub FRAME_URL       ; URL fades in over 32 frames
    rrca
    rrca
    rrca
    and $1F
    cp 3
    jr nc, @flash
    ld b, a
    ld a, (pal+7)
    call Darken3MinusB
    ld (pal+7), a
@flash:
    ld a, l
    sub FRAME_HIT
    jr c, @shown
    cp 8
    jr nc, @shown
    ld e, a
    ld d, 0
    ld hl, FlashTbl
    add hl, de
    ld a, (hl)
    ld (pal+0), a
    ld (pal+16), a
@shown:
    ; fade level 0..3
    ld a, (outro)
    or a
    jr z, @in
    ld b, a
    ld a, OUTRO_LEN+2
    sub b
    rrca
    rrca
    rrca
    and $1F
    jr @level
@in:
    ld hl, (frame)
    ld a, h
    or a
    jr nz, @full
    ld a, l
    rrca
    rrca
    rrca
    and $1F
    cp 3
    jr c, @level
@full:
    ld a, 3
@level:
    cp 3
    ret nc
    ld b, a
    ld hl, pal
    ld c, 32
-   ld a, (hl)
    push bc
    call Darken3MinusB
    pop bc
    ld (hl), a
    inc hl
    dec c
    jr nz, -
    ret

; A = colour (--BBGGRR), B = level 0..2 -> each component lowered by 3 - B
Darken3MinusB:
    ld d, a
    ld a, 3
    sub b
    ld e, a             ; amount
    ld a, d             ; red
    and $03
    sub e
    jr nc, +
    xor a
+   ld c, a
    ld a, d             ; green
    rrca
    rrca
    and $03
    sub e
    jr nc, +
    xor a
+   rlca
    rlca
    or c
    ld c, a
    ld a, d             ; blue
    rrca
    rrca
    rrca
    rrca
    and $03
    sub e
    jr nc, +
    xor a
+   rlca
    rlca
    rlca
    rlca
    or c
    ret

; ---------------------------------------------------------------- sound
AudioFrame:
@evt:
    ld hl, (aevt)
    ld a, (hl)
    ld e, a
    inc hl
    ld a, (hl)
    ld d, a
    cp $FF
    jr z, @env
    push hl
    ld hl, (frame)
    or a
    sbc hl, de
    pop hl
    jr nz, @env
    inc hl
    ld c, (hl)          ; channel
    inc hl
    ld e, (hl)          ; N lo / noise control
    inc hl
    ld d, (hl)
    inc hl
    ld a, c
    cp 3
    jr z, @noise
    ; tone: latch low 4 bits, then the upper 6
    rrca
    rrca
    rrca                ; channel << 5
    ld b, a
    ld a, e
    and $0F
    or b
    or $80
    out (PSG), a
    ld a, e
    srl d
    rra
    srl d
    rra
    srl d
    rra
    srl d
    rra
    and $3F
    out (PSG), a
    jr @vol
@noise:
    ld a, e
    and $07
    or $E0
    out (PSG), a
@vol:
    ld a, (hl)
    inc hl
    cp $FF
    jr z, +
    push hl
    ld hl, avol
    ld b, 0
    add hl, bc
    ld (hl), a
    pop hl
    ld a, (hl)
    push hl
    ld hl, advol
    add hl, bc
    ld (hl), a
    pop hl
+   inc hl
    ld (aevt), hl
    jr @evt
@env:
    ld c, 0
@ch:
    ld hl, avol
    ld b, 0
    add hl, bc
    ld a, (hl)
    ld hl, advol
    add hl, bc
    ld b, (hl)
    add a, b
    bit 7, b
    jr nz, @down
    jr c, @max
    cp 121
    jr c, @store
@max:
    ld a, 120
    jr @store
@down:
    jr c, @store        ; adding a negative number: carry = no underflow
    xor a
@store:
    ld hl, avol
    ld b, 0
    add hl, bc
    ld (hl), a
    ; fade the sound with the outro
    ld b, a
    ld a, (outro)
    cp 12
    ld a, b
    jr c, +
    srl a
+   rrca
    rrca
    rrca
    and $0F             ; vol / 8 = 0..15
    xor $0F             ; attenuation
    ld b, a
    ld a, c
    rrca
    rrca
    rrca
    or $90
    or b
    out (PSG), a
    inc c
    ld a, c
    cp 4
    jr nz, @ch
    ret
.ENDS
