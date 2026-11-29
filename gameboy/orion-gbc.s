; Orion Game Boy Color boot ROM - 2304 bytes ($0000-$00FF, $0200-$08FF)
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
;
; The Orion constellation fades in star by star with rising chimes, the
; lines draw themselves, a swell builds, and ORION lands with a flash and
; a hit, followed by orion.frjoga.com. The screen then fades to white and
; the cartridge starts. Screen data comes from gen_gbc.py (gbc_data.inc).
;
; Hands over like the original CGB boot ROM in CGB mode:
;   A=$11 F=$80 B=$00 C=$00 D=$FF E=$56 H=$00 L=$0D SP=$FFFE PC=$0100
;   LCD on (LCDC=$91), VRAM and OAM cleared, all palettes white,
;   sound on, boot ROM unmapped by the write to $FF50 at $00FE.
; For a DMG cartridge (header $0143 bit 7 clear) KEY0 is set to DMG
; compatibility mode and greyscale palettes are loaded, as on hardware.
; The cartridge logo is not checked.

.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $0000 $900
.ENDME
.ROMBANKSIZE $900
.ROMBANKS 1
.EMPTYFILL $00
.BANK 0 SLOT 0

.INCLUDE "gbc_data.inc"

; ---- RAM
.ENUM $C000
Frame       db
RevPtr      dw
AudPtr      dw
Seed        db
MixL        db
TmpR        db
TmpG        db
TmpLo       db
TmpHi       db
Levels      dsb 13
PalBuf      dsb 80
PalData     dsb 120
.ENDE

; $0100-$01FF is the cartridge header, which the boot ROM never covers.
.ORGA $0100
.SECTION "cartwindow" FORCE
.DSB 256 $00
.ENDS

.ORGA $0000
.SECTION "reset" FORCE
    ld sp, $FFFE
    jp Main
.ENDS

; Hand-off: must end exactly at $00FD so the next instruction is at $00FE.
.ORGA $00ED
.SECTION "handoff" FORCE
Handoff:
    ld sp, $FFFE
    ld bc, $1180            ; A=$11 F=$80
    push bc
    pop af
    ld bc, $0000
    ld de, $FF56
    ld hl, $000D
    ldh ($50), a            ; $00FE: unmap the boot ROM, continue at $0100
.ENDS

.SECTION "main" FREE
Main:
    ; LCD is off at power-on. Clear VRAM bank 1 (attributes) and bank 0.
    ld a, 1
    ldh ($4F), a
    call ClearVram
    xor a
    ldh ($4F), a
    call ClearVram
    ld hl, $FE00            ; clear OAM
    ld b, 160
    call ClearB
    ld hl, Levels           ; all palettes start black
    ld b, 13
    call ClearB

    ; ---- sound: on, both sides, 50% duty on the square channels, wave RAM
    ld a, $80
    ldh ($26), a
    ldh ($11), a
    ldh ($16), a
    ld a, $77
    ldh ($24), a
    ld a, $FF
    ldh ($25), a
    ld hl, WaveData
    ld c, $30
-   ld a, (hl+)
    ldh (c), a
    inc c
    bit 6, c
    jr z, -

    ; ---- tiles -> $8010
    ld de, TileGroups
    ld hl, $8010
@group:
    ld a, (de)
    inc de
    or a
    jr z, @tilesDone
    ld b, a                 ; tile count
    ld a, (de)
    inc de
    ld c, a                 ; mode
@tile:
    push bc
    ld a, (de)              ; row mask: empty rows are skipped (VRAM is clear)
    inc de
    ld b, a
@row:
    sla b
    jr c, @data
    inc hl
    inc hl
    jr @next
@data:
    ld a, c
    or a
    jr nz, @one
    ld a, (de)              ; 2bpp row
    inc de
    ld (hl+), a
    ld a, (de)
    inc de
    ld (hl+), a
    jr @next
@one:                       ; 1bpp row in colour c
    ld a, (de)
    inc de
    bit 0, c
    jr nz, +
    xor a
+   ld (hl+), a
    dec de
    ld a, (de)
    inc de
    bit 1, c
    jr nz, +
    xor a
+   ld (hl+), a
@next:
    ld a, l
    and $0F
    jr nz, @row
    pop bc
    dec b
    jr nz, @tile
    jr @group
@tilesDone:

    ; ---- map runs (the URL is written when it appears)
    ld de, MapRuns
    call WriteRuns

    ; ---- dust over empty cells of the visible 20x18 area
    ld a, $5A
    ld (Seed), a
    ld c, 30                ; tries
@dust:
    call Rand
    and $1F
    cp 18
    jr nc, @dustNext
    ld l, a                 ; row
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    call Rand
    and $1F
    cp 20
    jr nc, @dustNext
    add a, l
    ld l, a
    ld a, h
    add a, $98
    ld h, a
    ld a, (hl)
    or a
    jr nz, @dustNext
    ld a, (Seed)
    swap a
    and 3
    add a, DUST_TILE
    ld (hl), a
@dustNext:
    dec c
    jr nz, @dust

    ; ---- star sprites
    ld hl, OamData
    ld de, $FE00
    ld b, NUM_SPRITES * 4
-   ld a, (hl+)
    ld (de), a
    inc de
    dec b
    jr nz, -

    ; ---- palette table: 3 background palettes + one star palette per star
    ld hl, BgPalData
    ld de, PalData
    ld b, NUM_BG_PALS * 12
-   ld a, (hl+)
    ld (de), a
    inc de
    dec b
    jr nz, -
    ld c, E_STAR0
@starPal:
    ld hl, StarCols
    ld b, 4
-   ld a, (hl+)
    ld (de), a
    inc de
    ld a, (hl+)
    ld (de), a
    inc de
    ld a, c
    ld (de), a
    inc de
    dec b
    jr nz, -
    inc c
    ld a, c
    cp E_STAR0 + 7
    jr nz, @starPal

    ; ---- state
    xor a
    ld (Frame), a
    ld a, <Reveal
    ld (RevPtr), a
    ld a, >Reveal
    ld (RevPtr + 1), a
    ld a, <AudioWrites
    ld (AudPtr), a
    ld a, >AudioWrites
    ld (AudPtr + 1), a
    call BuildPals
    call WritePals
    ld a, $93               ; LCD on, BG + OBJ, tiles $8000, map $9800
    ldh ($40), a

; ============================================================ frame loop
FrameLoop:
    call ComputeLevels
    call BuildPals
-   ldh a, ($44)            ; wait for vblank
    cp 144
    jr nz, -
    call WritePals
    ld a, (Frame)
    cp URL_AT
    jr nz, +
    ld de, UrlRuns
    call WriteRuns
+   ; line tiles due this frame
    ld hl, RevPtr
    ld a, (hl+)
    ld h, (hl)
    ld l, a
@rev:
    ld a, (Frame)
    cp (hl)
    jr nz, @revDone
    inc hl
    ld e, (hl)
    inc hl
    ld a, (hl+)
    add a, $98
    ld d, a
    ld a, (hl+)
    ld (de), a
    jr @rev
@revDone:
    ld a, l
    ld (RevPtr), a
    ld a, h
    ld (RevPtr + 1), a
    ; sound register writes due this frame
    ld hl, AudPtr
    ld a, (hl+)
    ld h, (hl)
    ld l, a
@aud:
    ld a, (Frame)
    cp (hl)
    jr nz, @audDone
    inc hl
    ld a, (hl+)
    ld c, a
    ld a, (hl+)
    ldh (c), a
    jr @aud
@audDone:
    ld a, l
    ld (AudPtr), a
    ld a, h
    ld (AudPtr + 1), a
-   ldh a, ($44)            ; leave vblank
    cp 144
    jr z, -
    ld hl, Frame
    inc (hl)
    ld a, (hl)
    cp DONE + 18
    jr nz, FrameLoop

; ============================================================ hand over
-   ldh a, ($44)
    cp 144
    jr nz, -
    xor a
    ldh ($40), a            ; LCD off (in vblank)
    ld a, 1
    ldh ($4F), a
    call ClearVram
    xor a
    ldh ($4F), a
    call ClearVram
    ld hl, $FE00
    ld b, 160
    call ClearB
    ld a, $80               ; every palette white
    ldh ($68), a
    ldh ($6A), a
    ld b, 64
-   ld a, $FF
    ldh ($69), a
    ldh ($6B), a
    ld a, $7F
    ldh ($69), a
    ldh ($6B), a
    dec b
    jr nz, -
    ld a, ($0143)
    bit 7, a
    jr nz, @cgbCart
    ld a, $04               ; DMG cartridge: compatibility mode, grey palettes
    ldh ($4C), a
    ld a, $80
    ldh ($68), a
    ld c, $69
    call GreyPal
    ld a, $80
    ldh ($6A), a
    ld c, $6B
    call GreyPal
    call GreyPal
    jr @modeSet
@cgbCart:
    ldh ($4C), a            ; KEY0 = header CGB flag
@modeSet:
    ld a, $91
    ldh ($40), a
    jp Handoff

.ENDS
.SECTION "WriteRuns" FREE
WriteRuns:                  ; de = runs, with palette attributes in VRAM bank 1
    ld a, (de)
    cp $FF
    ret z
    inc de
    ld l, a
    ld a, (de)
    inc de
    ld b, a
    and $0F
    add a, $98
    ld h, a
    ld a, b
    swap a
    and $07
    ld b, a                 ; palette
    ld a, (de)
    inc de
    ld c, a                 ; count
-   ld a, (de)
    inc de
    ld (hl), a
    ld a, 1
    ldh ($4F), a
    ld (hl), b
    xor a
    ldh ($4F), a
    inc hl
    dec c
    jr nz, -
    jr WriteRuns
.ENDS
.SECTION "GreyPal" FREE
GreyPal:                    ; white, light grey, dark grey, black -> ($FF00+c)
    ld hl, Greys
    ld b, 8
-   ld a, (hl+)
    ldh (c), a
    dec b
    jr nz, -
    ret
Greys:
.DW $7FFF, $56B5, $294A, $0000

.ENDS
.SECTION "ClearVram" FREE
; ============================================================ helpers
ClearVram:                  ; $8000-$9FFF of the current bank
    ld hl, $8000
    xor a
-   ld (hl+), a
    ld (hl+), a
    ld (hl+), a
    ld (hl+), a
    bit 5, h                ; stop at $A000
    jr z, -
    ret

.ENDS
.SECTION "ClearB" FREE
ClearB:                     ; b bytes at hl
    xor a
-   ld (hl+), a
    dec b
    jr nz, -
    ret

.ENDS
.SECTION "Rand" FREE
Rand:                       ; Seed = Seed * 5 + 1 ... returned with a few bits mixed
    ld a, (Seed)
    ld b, a
    add a, a
    add a, a
    add a, b
    add a, 59
    ld (Seed), a
    rrca
    rrca
    rrca
    ret

.ENDS
.SECTION "WritePals" FREE
WritePals:                  ; PalBuf -> 3 BG palettes + 7 OBJ palettes
    ld hl, PalBuf
    ld a, $80
    ldh ($68), a
    ld b, 24
-   ld a, (hl+)
    ldh ($69), a
    dec b
    jr nz, -
    ld a, $80
    ldh ($6A), a
    ld b, 56
-   ld a, (hl+)
    ldh ($6B), a
    dec b
    jr nz, -
    ret

.ENDS
.SECTION "ComputeLevels" FREE
; Levels: 0 = black, 8 = the colour, 16 = white.
ComputeLevels:
    ld hl, Levels
    ; sky: flashes white on the hit
    ld a, (Frame)
    sub HIT
    call FadeDown
    ld (hl+), a
    ; lines
    ld a, 8
    ld (hl+), a
    ; dust fades in over the first 16 frames
    ld a, (Frame)
    srl a
    cp 8
    jr c, +
    ld a, 8
+   ld (hl+), a
    ld b, a
    ; brighter dust twinkles at half brightness every other 16 frames
    ld a, (Frame)
    and $10
    ld a, b
    jr z, +
    srl a
+   ld (hl+), a
    ; wordmark: black until the hit, then white fading to gold
    ld a, (Frame)
    sub HIT
    jr c, +
    call FadeDown
    jr ++
+   xor a
++  ld (hl+), a
    ; URL fades in
    ld a, (Frame)
    sub URL_AT
    jr nc, +
    xor a
    jr ++
+   cp 16
    jr c, +
    ld a, 16
+   srl a
++  ld (hl+), a
    ; stars
    ld de, StarTimes
    ld c, 0
@star:
    ld a, (de)
    ld b, a
    ld a, (Frame)
    sub b
    jr c, @off
    cp 12
    jr nc, @lit
    push hl                 ; fading in: ramp table
    add a, <StarRamp
    ld l, a
    adc a, >StarRamp
    sub l
    ld h, a
    ld a, (hl)
    pop hl
    jr @set
@lit:
    ld a, c                 ; twinkle: a short brightening every 64 frames
    add a, a
    add a, a
    add a, a
    add a, c
    ld b, a
    ld a, (Frame)
    add a, b
    and 63
    cp 3
    ld a, 8
    jr nc, +
    ld a, 11
+   ld b, a
    ld a, (Frame)           ; and all of them flash on the hit
    sub HIT
    cp 8
    ld a, b
    jr nc, @set
    ld a, (Frame)
    sub HIT
    ld b, a
    ld a, 15
    sub b
    jr @set
@off:
    xor a
@set:
    ld (hl+), a
    inc de
    inc c
    ld a, c
    cp 7
    jr nz, @star
    ; the end: everything fades to white
    ld a, (Frame)
    sub DONE
    ret c
    srl a
    add a, 8
    cp 17
    jr c, +
    ld a, 16
+   ld b, a
    ld hl, Levels
    ld c, 13
-   ld a, (hl)
    cp b
    jr nc, +
    ld (hl), b
+   inc hl
    dec c
    jr nz, -
    ret

FadeDown:                   ; a = frames since an event -> 16 .. 9, then 8
    cp 16
    jr nc, +
    srl a
    cpl
    add a, 17               ; 16 - a/2
    ret
+   ld a, 8
    ret

.ENDS
.SECTION "StarTimes" FREE
StarTimes:
.DB STAR0, STAR1, STAR2, STAR3, STAR4, STAR5, STAR6
StarRamp:
.DB 2, 5, 8, 11, 13, 12, 11, 10, 9, 9, 8, 8

.ENDS
.SECTION "BuildPals" FREE
; PalData (colour, entity) x 40 -> PalBuf, mixed by each entity's level
BuildPals:
    ld hl, PalData
    ld de, PalBuf
    ld b, NUM_PALS * 4
@col:
    push bc
    ld a, (hl+)
    ld c, a                 ; lo
    ld a, (hl+)
    ld b, a                 ; hi
    ld a, (hl+)             ; entity
    push hl
    push de
    add a, <Levels
    ld l, a
    ld h, >Levels
    ld a, (hl)
    ld (MixL), a
    ld a, c                 ; red
    and 31
    call Mix
    ld (TmpR), a
    ld a, c                 ; green = lo >> 5 | (hi & 3) << 3
    swap a
    srl a
    and 7
    ld e, a
    ld a, b
    and 3
    add a, a
    add a, a
    add a, a
    or e
    call Mix
    ld (TmpG), a
    ld a, b                 ; blue
    srl a
    srl a
    and 31
    call Mix
    add a, a                ; hi = blue << 2 | green >> 3
    add a, a
    ld e, a
    ld a, (TmpG)
    ld d, a
    srl a
    srl a
    srl a
    or e
    ld (TmpHi), a
    ld a, d                 ; lo = green << 5 | red
    swap a
    add a, a
    and $E0
    ld e, a
    ld a, (TmpR)
    or e
    pop de
    ld (de), a
    inc de
    ld a, (TmpHi)
    ld (de), a
    inc de
    pop hl
    pop bc
    dec b
    jr nz, @col
    ret

.ENDS
.SECTION "Mix" FREE
Mix:                        ; a = 0..31 mixed toward black/white by (MixL); keeps bc
    ld d, a
    ld a, (MixL)
    cp 9
    jr c, @dark
    sub 8
    ld e, a
    ld a, 31
    sub d
    call MulE
    add a, d
    ret
@dark:
    ld e, a
    ld a, d
MulE:                       ; a * e / 8 (e = 0..8)
    ld h, a
    xor a
    inc e
-   dec e
    jr z, +
    add a, h
    jr -
+   srl a
    srl a
    srl a
    ret
.ENDS
