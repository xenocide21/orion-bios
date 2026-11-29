; Orion Atari 7800 BIOS (4 KB, $F000-$FFFF)
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
;
; Plays the Orion boot screen (constellation star by star with chimes, lines,
; then the ORION wordmark on a swell-and-hit) and starts the cartridge.
; Written from scratch from public 7800 hardware documentation. It does not
; perform the original BIOS's cartridge signature check: every cart starts.

.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $F000 $1000
.ENDME
.ROMBANKSIZE $1000
.ROMBANKS 1
.EMPTYFILL $FF
.BANK 0 SLOT 0
.ORG $0000

; ---------------------------------------------------------------- hardware
.DEFINE INPTCTRL $01
.DEFINE AUDC0 $15
.DEFINE AUDC1 $16
.DEFINE AUDF0 $17
.DEFINE AUDF1 $18
.DEFINE AUDV0 $19
.DEFINE AUDV1 $1A
.DEFINE BACKGRND $20
.DEFINE MSTAT $28
.DEFINE DPPH $2C
.DEFINE DPPL $30
.DEFINE CHARBASE $34
.DEFINE OFFSET $38
.DEFINE CTRL $3C
.DEFINE CTRL_DMA_ON $40     ; DMA on, 160A/B, black border, transparency on
.DEFINE CTRL_DMA_OFF $60

.DEFINE DL_A $1800          ; display lists, 24 zones x 40 bytes, two sets
.DEFINE DL_B $1C00
.DEFINE ZONE_BYTES 40
.DEFINE HANDOFF $2300       ; RAM copy of the cartridge hand-off routine

.DEFINE FRAME_HIT 195
.DEFINE FRAME_URL 217
.DEFINE FRAME_READY 330
.DEFINE OUTRO_LEN 24

.ENUM $40
frame      dw     ; frame counter
fhalf      db     ; frame / 2, saturating at 255
cur        db     ; display list set being shown: 0 = A, 1 = B
outro      db     ; 0, or frames since the fade-out started
fade       db     ; 0 .. 4
objptr     dw
dlptr      dw
zone       db
tmp        db
tmp2       db
lum        db
step       db
aevt       dw
avol       dsb 2  ; channel volume 0..120
advol      dsb 2  ; signed delta per frame
pal        dsb 25 ; shadow: BACKGRND, then P0C1..P7C3 in register order
.ENDE

; ---------------------------------------------------------------- data
.INCLUDE "gfx.inc"
.INCLUDE "audio.inc"

.SECTION "tables" FREE
; MARIA register for each palette shadow entry (BACKGRND, P0C1-3 ... P7C3)
PalRegs:
.DB $20, $21,$22,$23, $25,$26,$27, $29,$2A,$2B, $2D,$2E,$2F
.DB $31,$32,$33, $35,$36,$37, $39,$3A,$3B, $3D,$3E,$3F
BasePal:  ; NTSC hue<<4 | luminance
.DB $00                   ; background
.DB $23,$1A,$0F           ; 0 stars: orange, gold, white
.DB $13,$05,$09           ; 1 lines (dim gold), dust
.DB $13,$17,$1C           ; 2 ORION wordmark
.DB $84,$87,$8B           ; 3 orion.frjoga.com
.DB $0F,$0F,$0F           ; 4 star flash
.DB $1C,$0F,$0F           ; 5 star twinkle
.DB $00,$00,$00
.DB $00,$00,$00
DustCycle:
.DB $04,$06,$08,$06,$04,$02,$00,$02
FlashBg:
.DB $0F,$0E,$0C,$0A,$08,$06,$04,$02,$01,$00
EmptyDL:
.DB 0,0
; zone base addresses (lo/hi) for each set
ZoneLoA:
.REPT 24 INDEX I
.DB <(DL_A + I*ZONE_BYTES)
.ENDR
ZoneHiA:
.REPT 24 INDEX I
.DB >(DL_A + I*ZONE_BYTES)
.ENDR
ZoneLoB:
.REPT 24 INDEX I
.DB <(DL_B + I*ZONE_BYTES)
.ENDR
ZoneHiB:
.REPT 24 INDEX I
.DB >(DL_B + I*ZONE_BYTES)
.ENDR
; display list lists: 25 blank lines, 24 zones of 8, 26 blank lines (NTSC)
DllA:
.DB $0F, >EmptyDL, <EmptyDL
.DB $08, >EmptyDL, <EmptyDL
.REPT 24 INDEX I
.DB $07, >(DL_A + I*ZONE_BYTES), <(DL_A + I*ZONE_BYTES)
.ENDR
.DB $0F, >EmptyDL, <EmptyDL
.DB $09, >EmptyDL, <EmptyDL
DllB:
.DB $0F, >EmptyDL, <EmptyDL
.DB $08, >EmptyDL, <EmptyDL
.REPT 24 INDEX I
.DB $07, >(DL_B + I*ZONE_BYTES), <(DL_B + I*ZONE_BYTES)
.ENDR
.DB $0F, >EmptyDL, <EmptyDL
.DB $09, >EmptyDL, <EmptyDL
HandoffCode:            ; copied to RAM: map the cartridge in and start it
    LDA #$16
    STA INPTCTRL
    JMP ($FFFC)
HandoffEnd:
.ENDS

; ---------------------------------------------------------------- reset
.SECTION "main" FREE
Reset:
    SEI
    CLD
    LDA #$02            ; MARIA on, BIOS mapped
    STA INPTCTRL
    LDX #$FF
    TXS
    LDA #CTRL_DMA_OFF
    STA CTRL
    LDA #0
    STA OFFSET
    STA AUDV0
    STA AUDV1
    LDX #$40            ; clear zero page $40-$FF
-   STA $00,X
    INX
    BNE -
    LDA #<AudioEvents
    STA aevt
    LDA #>AudioEvents
    STA aevt+1
    JSR BuildLists      ; both sets start valid
    LDA #1
    STA cur
    JSR BuildLists
    LDA #0
    STA cur
    JSR WaitVblank
    LDA #>DllA
    STA DPPH
    LDA #<DllA
    STA DPPL
    JSR MakePalette
    JSR WritePalette
    LDA #CTRL_DMA_ON
    STA CTRL

MainLoop:
    ; build the set that is not being shown, for the next frame
    LDA cur
    EOR #1
    STA cur
    JSR BuildLists
    LDA cur
    EOR #1
    STA cur
    JSR MakePalette
    JSR WaitVblank
    ; show the new set
    LDA cur
    EOR #1
    STA cur
    BNE +
    LDA #>DllA
    STA DPPH
    LDA #<DllA
    STA DPPL
    JMP ++
+   LDA #>DllB
    STA DPPH
    LDA #<DllB
    STA DPPL
++  JSR WritePalette
    JSR AudioFrame
    ; frame counters
    INC frame
    BNE +
    INC frame+1
+   LDA frame+1         ; fhalf = min(255, frame / 2)
    CMP #2
    BCS +
    LSR A
    LDA frame
    ROR A
    JMP ++
+   LDA #$FF
++  STA fhalf
    ; outro after FRAME_READY
    LDA outro
    BNE @inOutro
    LDA frame+1
    CMP #>FRAME_READY
    BCC MainLoop
    BNE @start
    LDA frame
    CMP #<FRAME_READY
    BCC MainLoop
@start:
    LDA #1
    STA outro
    JMP MainLoop
@inOutro:
    INC outro
    LDA outro
    CMP #OUTRO_LEN+2
    BCS StartCart
    JMP MainLoop

StartCart:
    JSR WaitVblank
    LDA #CTRL_DMA_OFF
    STA CTRL
    LDA #0
    STA AUDV0
    STA AUDV1
    STA BACKGRND
    LDX #HandoffEnd-HandoffCode-1
-   LDA HandoffCode.w,X
    STA HANDOFF.w,X
    DEX
    BPL -
    JMP HANDOFF

WaitVblank:
-   BIT MSTAT           ; wait for the visible part (if we're still in vblank)
    BMI -
-   BIT MSTAT           ; then for the start of vblank
    BPL -
    RTS

; ---------------------------------------------------------------- display lists
; Rebuild every zone of set `cur` from the object table.
BuildLists:
    ; terminate every zone first
    LDX #23
-   LDA cur
    BNE +
    LDA ZoneLoA.w,X
    STA dlptr
    LDA ZoneHiA.w,X
    JMP ++
+   LDA ZoneLoB.w,X
    STA dlptr
    LDA ZoneHiB.w,X
++  STA dlptr+1
    LDY #1
    LDA #0
    STA (dlptr),Y
    DEX
    BPL -
    LDA #<Objects
    STA objptr
    LDA #>Objects
    STA objptr+1
    LDA #$FF
    STA zone
@obj:
    LDY #0
    LDA (objptr),Y      ; zone
    CMP #$FF
    BNE +
    ; terminate the last zone
    LDY #1
    LDA #0
    STA (dlptr),Y
    RTS
+   CMP zone
    BEQ @sameZone
    ; new zone: terminate the previous one, point at the new one
    PHA
    LDA zone
    CMP #$FF
    BEQ +
    LDY #1
    LDA #0
    STA (dlptr),Y
+   PLA
    STA zone
    TAX
    LDA cur
    BNE +
    LDA ZoneLoA.w,X
    STA dlptr
    LDA ZoneHiA.w,X
    JMP ++
+   LDA ZoneLoB.w,X
    STA dlptr
    LDA ZoneHiB.w,X
++  STA dlptr+1
@sameZone:
    ; visible yet? appear/2 <= fhalf
    LDY #4
    LDA (objptr),Y
    CMP fhalf
    BEQ +
    BCS @next
+   ; palette/width byte, with the star flash and twinkle
    LDY #1
    LDA (objptr),Y
    STA tmp             ; atlas column
    INY
    LDA (objptr),Y
    STA tmp2            ; palette | width
    LDY #5
    LDA (objptr),Y      ; star index + 1
    BEQ @emit
    LDY #4
    LDA fhalf
    SEC
    SBC (objptr),Y      ; half-frames since the star appeared
    CMP #4
    BCS @twinkle
    LDA tmp2
    AND #$1F
    ORA #4<<5           ; flash palette
    STA tmp2
    JMP @emit
@twinkle:
    LDY #5
    LDA (objptr),Y
    ASL A
    ASL A
    ASL A
    ASL A
    ADC frame
    AND #%01110000
    BNE @emit
    LDA tmp2
    AND #$1F
    ORA #5<<5           ; twinkle palette
    STA tmp2
@emit:
    LDY #0
    LDA tmp
    STA (dlptr),Y       ; graphics address low (atlas column)
    INY
    LDA tmp2
    STA (dlptr),Y       ; palette | width
    INY
    LDA #$F0
    STA (dlptr),Y       ; graphics address high (atlas base page)
    INY
    STY tmp
    LDY #3
    LDA (objptr),Y
    LDY tmp
    STA (dlptr),Y       ; horizontal position
    CLC
    LDA dlptr
    ADC #4
    STA dlptr
    BCC @next
    INC dlptr+1
@next:
    CLC
    LDA objptr
    ADC #6
    STA objptr
    BCC +
    INC objptr+1
+   JMP @obj

; ---------------------------------------------------------------- palette
MakePalette:
    LDX #24
-   LDA BasePal.w,X
    STA pal,X
    DEX
    BPL -
    ; dust twinkle (palette 1 colours 2/3)
    LDA frame
    LSR A
    LSR A
    LSR A
    AND #7
    TAX
    LDA DustCycle.w,X
    STA pal+5
    TXA
    EOR #4
    TAX
    LDA DustCycle.w,X
    STA pal+6
    ; wordmark hidden before the hit, URL before FRAME_URL (16-bit frame)
    LDA frame+1
    BNE @afterUrl
    LDA frame
    CMP #FRAME_HIT
    BCS +
    LDA #0
    STA pal+7
    STA pal+8
    STA pal+9
+   LDA frame
    CMP #FRAME_URL
    BCS +
    LDA #0
    STA pal+10
    STA pal+11
    STA pal+12
    JMP @flash
+   SEC                 ; URL fades in over 32 frames
    SBC #FRAME_URL
    LSR A
    LSR A
    LSR A
    CMP #4
    BCS @flash
    STA tmp
    LDX #10
-   LDA pal,X
    LDY tmp
    JSR Darken
    STA pal,X
    INX
    CPX #13
    BNE -
@flash:
    LDA frame
    SEC
    SBC #FRAME_HIT
    CMP #10
    BCS @afterUrl
    TAX
    LDA FlashBg.w,X
    STA pal
@afterUrl:
    ; fade: in over the first 24 frames, out during the outro
    LDA outro
    BEQ @in
    LDA #OUTRO_LEN+4
    SEC
    SBC outro
    LSR A
    LSR A
    LSR A
    JMP @set
@in:
    LDA frame+1
    BNE @full
    LDA frame
    LSR A
    LSR A
    LSR A
    CMP #4
    BCC @set
@full:
    LDA #4
@set:
    CMP #4
    BCS @done
    STA tmp
    LDX #24
-   LDA pal,X
    LDY tmp
    JSR Darken
    STA pal,X
    DEX
    BPL -
@done:
    RTS

; A = colour, Y = level 0..3 -> luminance lowered by (4 - level) * 4
Darken:
    STA tmp2
    AND #$0F
    STA lum
    TYA
    EOR #$03            ; 3 - level
    CLC
    ADC #1              ; 4 - level
    ASL A
    ASL A
    STA step
    LDA lum
    SEC
    SBC step
    BCC @black
    STA lum
    LDA tmp2
    AND #$F0
    ORA lum
    RTS
@black:
    LDA #0
    RTS

WritePalette:
    LDX #24
-   LDY PalRegs.w,X
    LDA pal,X
    STA $00,Y
    DEX
    BPL -
    RTS

; ---------------------------------------------------------------- sound
AudioFrame:
@evt:
    LDY #1
    LDA (aevt),Y
    CMP frame+1
    BNE @noEvt
    DEY
    LDA (aevt),Y
    CMP frame
    BNE @noEvt
    LDY #2
    LDA (aevt),Y
    TAX                 ; channel
    INY
    LDA (aevt),Y
    STA AUDC0,X
    INY
    LDA (aevt),Y
    STA AUDF0,X
    INY
    LDA (aevt),Y
    CMP #$FF
    BEQ +
    STA avol,X
    INY
    LDA (aevt),Y
    STA advol,X
+   CLC
    LDA aevt
    ADC #7
    STA aevt
    BCC @evt
    INC aevt+1
    JMP @evt
@noEvt:
    LDX #1
@env:
    LDA avol,X
    CLC
    ADC advol,X
    LDY advol,X
    BMI @down
    BCS @max
    CMP #121
    BCC @store
@max:
    LDA #120
    BNE @store
@down:
    BCS @store
    LDA #0
@store:
    STA avol,X
    LSR A
    LSR A
    LSR A
    STA AUDV0,X
    DEX
    BPL @env
    ; fade the sound out with the picture
    LDA outro
    BEQ +
    CMP #12
    BCC +
    LSR AUDV0
    LSR AUDV1
+   RTS

Nmi:
Irq:
    RTI
.ENDS

.ORGA $FFFA
.SECTION "vectors" FORCE
.DW Nmi, Reset, Irq
.ENDS
