; Orion Game Boy (DMG) boot ROM - 256 bytes
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
;
; The seven Orion stars appear one by one with rising chimes, then ORION
; lands with a white flash and a hit. Hands over exactly like the original:
; A=$01 F=$B0 BC=$0013 DE=$00D8 HL=$014D SP=$FFFE, LCD on, boot ROM
; unmapped by the write to $FF50 at $00FE. The cartridge logo is not checked.

.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $0000 $100
.ENDME
.ROMBANKSIZE $100
.ROMBANKS 1
.EMPTYFILL $00
.BANK 0 SLOT 0
.ORG 0

.DEFINE FIRST_STAR 16       ; frame of the first star
.DEFINE STAR_GAP 12         ; frames between stars
.DEFINE HIT 112             ; ORION appears
.DEFINE DONE 200            ; hand over to the cartridge

.SECTION "boot" FORCE
Start:
    ld sp, $FFFE
    xor a               ; clear VRAM (the LCD is off at power-on)
    ld hl, $9FFF
-   ld (hl-), a
    bit 7, h
    jr nz, -
    ld a, $80           ; sound on, ch1 + ch4 to both sides, full volume
    ldh ($26), a
    ld a, $77
    ldh ($24), a
    ld a, $99
    ldh ($25), a
    ld de, TileData     ; 5 one-bit tiles -> tiles 1-5, colour 3
    ld hl, $8010
    ld c, 40
-   ld a, (de)
    inc de
    ld (hl+), a
    ld (hl+), a
    dec c
    jr nz, -
    ld a, $1B           ; colour 0 black ... colour 3 white
    ldh ($47), a
    ld a, $91           ; LCD on, background on, tiles at $8000, map at $9800
    ldh ($40), a
    ld de, Stars        ; next star
    ld bc, FIRST_STAR   ; b = frame, c = frame of the next star

Frame:
-   ldh a, ($44)        ; wait for vblank
    cp 144
    jr nz, -
    ; palette: white flash on the hit, otherwise colour 0 black ... colour 3 white
    ld a, b
    sub HIT
    cp 4
    ld a, $00
    jr c, @pal
    ld a, $1B
@pal:
    ldh ($47), a
    ; next star due?
    ld a, b
    cp c
    jr nz, @noStar
    ld a, e
    cp <StarsEnd
    jr z, @noStar
    ld a, (de)          ; map address low
    ld l, a
    inc de
    ld a, (de)          ; map address high
    ld h, a
    inc de
    ld (hl), 1          ; star tile
    ld a, (de)          ; chime: ch1 frequency low byte (high bits = 7)
    inc de
    ldh ($13), a
    xor a
    ldh ($10), a
    ld a, $80
    ldh ($11), a
    ld a, $F3
    ldh ($12), a
    ld a, $87
    ldh ($14), a
    ld a, c
    add a, STAR_GAP
    ld c, a
@noStar:
    ld a, b
    cp HIT
    jr nz, @noHit
    ld hl, $9965        ; ORION, row 11, letters every other column from col 5
    ld de, Word
-   ld a, (de)
    inc de
    ld (hl+), a
    inc hl
    cp 5                ; N is the last letter
    jr nz, -
    ld a, $F4           ; noise burst
    ldh ($21), a
    ld a, $61
    ldh ($22), a
    ld a, $80
    ldh ($23), a
@noHit:
-   ldh a, ($44)        ; leave vblank before the next frame
    cp 144
    jr z, -
    inc b
    ld a, b
    cp DONE
    jr nz, Frame
    ; hand over exactly like the original boot ROM
    ld a, $FC
    ldh ($47), a
    ld hl, $01B0
    push hl
    pop af              ; A=$01 F=$B0, SP back to $FFFE
    ld bc, $0013
    ld de, $00D8
    ld hl, $014D
    jp Handoff

TileData:
.DB $10,$10,$38,$FE,$38,$10,$10,$00     ; 1 star
.DB $7C,$C6,$C6,$C6,$C6,$C6,$7C,$00     ; 2 O
.DB $FC,$C6,$C6,$FC,$D8,$CC,$C6,$00     ; 3 R
.DB $18,$18,$18,$18,$18,$18,$18,$00     ; 4 I
.DB $C6,$E6,$F6,$DE,$CE,$C6,$C6,$00     ; 5 N
Word:
.DB 2, 3, 4, 2, 5
Stars:      ; map address, chime frequency low byte (D5 F#5 A5 D6 | E6 F#6 A6)
.DW $9800 + 1*32 + 6
.DB $21
.DW $9800 + 2*32 + 13
.DB $4F
.DW $9800 + 9*32 + 13
.DB $6B
.DW $9800 + 9*32 + 7
.DB $90
.DW $9800 + 5*32 + 9
.DB $9D
.DW $9800 + 5*32 + 10
.DB $A7
.DW $9800 + 5*32 + 11
.DB $B6
StarsEnd:
.ENDS

.ORG $00FE
.SECTION "handoff" FORCE
Handoff:
    ldh ($50), a        ; unmap the boot ROM; execution continues at $0100
.ENDS
