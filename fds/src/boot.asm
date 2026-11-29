; Orion FDS BIOS - reset, Orion boot screen, boot loader
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - LGPL-3.0 (see LICENSE)
;
; Power-on: initialise the hardware, play the Orion boot screen (constellation
; drawn star by star with chimes, then the ORION wordmark on a swell-and-hit),
; wait for a disk, load the boot files and jump to the game's reset vector.
; Soft reset of a running game jumps straight back to the game.

; boot-only zero page (games load their own zero page afterwards)
B_FRAME   EQU $10     ; 16-bit frame counter
B_FADE    EQU $12     ; 0 (black) .. 4 (full)
B_RV      EQU $13     ; index into GfxReveal
B_OUTRO   EQU $14     ; 0 = not started, else frames since the outro began
B_MSG     EQU $15     ; message drawn in row 26: 0 none, 1 insert disk, 2 error
B_AEVT    EQU $16     ; 16-bit pointer to the next audio event
B_T0      EQU $18
B_T1      EQU $19
B_T2      EQU $1A
B_ERR     EQU $1B
B_WANTMSG EQU $1C

A_VOL     EQU $0400   ; 5 channels each: P1, P2, TRI, NOISE, FDS
A_DVOL    EQU $0405
A_PLO     EQU $040A
A_PHI     EQU $040F
A_DPER    EQU $0414
A_DUTY    EQU $0419
A_TRIG    EQU $041E   ; bit per channel: rewrite the high period register (restart)
PAL_SHADOW EQU $0420  ; 32 bytes
OAM_SHADOW EQU $0200

FRAME_LINES   EQU 124
FRAME_HIT     EQU 195
FRAME_URL     EQU 217
FRAME_READY   EQU 330
RESET_FLAG    EQU $0102
RESET_TYPE    EQU $0103
DISK_RESET_VEC EQU $DFFC

RESET:
    SEI
    CLD
    LDX #$FF
    TXS
    LDA #0
    STA PPUCTRL
    STA PPUMASK
    STA $4010           ; no DMC IRQ
    LDA #$C0
    STA $4017           ; APU frame counter: 5-step, no IRQ
    LDA #0
    STA MASTERIO        ; reset the disk and sound circuits
    LDA #$83
    STA MASTERIO        ; enable disk + sound registers
    LDA #$2E
    STA ZP_FDSCTRL
    STA FDSCTRL
    LDA #$FF
    STA ZP_EXTCONN
    STA EXTCONNWR
    LDA #0
    STA IRQCTRL

    ; soft reset of a game that already booted?
    LDA RESET_FLAG
    CMP #$35
    BNE @coldBoot
    LDA RESET_TYPE
    CMP #$53
    BEQ @softReset
    CMP #$AC
    BNE @coldBoot
@softReset:
    LDA #$53
    STA RESET_TYPE
    JSR InitPpuState
    JMP (DISK_RESET_VEC)

@coldBoot:
    JSR InitPpuState
    CLI
    JMP OrionBoot


; PPU warm-up and the documented zero-page mirrors / vector controls
InitPpuState:
    LDX #2
-   LDA PPUSTATUS
    BPL -
    DEX
    BNE -
    LDA #$C0
    STA NMI_ACTION
    LDA #$80
    STA IRQ_ACTION
    LDA #0
    STA ZP_PPUSCROLL1
    STA ZP_PPUSCROLL2
    STA ZP_JOYPAD1
    LDA #$06
    STA ZP_PPUMASK
    STA PPUMASK
    LDA #$10
    STA ZP_PPUCTRL
    STA PPUCTRL
    LDA #$7D            ; VRAM write buffer at $0302-$037F, empty
    STA $0300
    LDA #0
    STA $0301
    LDA #$80
    STA $0302
    RTS

; ---------------------------------------------------------------------------
OrionBoot:
    JSR SetupScreen
    JSR AudioInit
    LDA #0
    STA B_FRAME
    STA B_FRAME+1
    STA B_FADE
    STA B_RV
    STA B_OUTRO
    STA B_MSG
    STA B_WANTMSG

@frame:
    JSR VblankFrame
    JSR UpdateLogic
    JSR AudioFrame
    INC B_FRAME
    BNE +
    INC B_FRAME+1
+
    ; disk inserted ($4032 bit 0 = 0) and the show is done -> outro
    LDA B_OUTRO
    BNE @inOutro
    LDA B_FRAME+1       ; 16-bit: frame >= FRAME_READY ?
    CMP #>FRAME_READY
    BCC @frame
    BNE @late
    LDA B_FRAME
    CMP #<FRAME_READY
    BCC @frame
@late:
    LDA DRIVESTATUS
    LSR A
    BCS @noDisk
    LDA #1
    STA B_OUTRO
    LDA #0
    STA B_WANTMSG
    JMP @frame
@noDisk:
    LDA #1
    STA B_WANTMSG       ; "INSERT DISK"
    JMP @frame
@inOutro:
    INC B_OUTRO
    LDA B_OUTRO
    CMP #26
    BCC @frame
    ; fall into the loader

BootLoad:
    JSR AudioSilence
    LDA #0
    STA PPUMASK
    STA ZP_PPUMASK
    LDA #$10            ; NMI off, +1 increment (required by the disk routines)
    STA ZP_PPUCTRL
    STA PPUCTRL
    SEI
    JSR LoadFiles
    DW BootDiskId
    DW BootFileList
    BNE BootError
    LDA #$35
    STA RESET_FLAG
    LDA #$AC
    STA RESET_TYPE
    JMP (DISK_RESET_VEC)

BootDiskId:
    DB $FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF,$FF
BootFileList:
    DB $FF

; Show "DISK ERROR nn" (or "INSERT DISK"), wait for the disk to be swapped, retry.
BootError:
    STA B_ERR
    LDX #$FF
    TXS
    JSR SetupScreen     ; files may have overwritten the font / screen
    LDA #4
    STA B_FADE
    LDA #250            ; show the logo fully, no animation
    STA B_FRAME
    LDA #0
    STA B_FRAME+1
    STA B_OUTRO
    LDA #$FF
    STA B_RV            ; draw every line tile now
    JSR DrawAllLines
    LDA #2
    STA B_WANTMSG
    LDA B_ERR
    CMP #ERR_NO_DISK
    BEQ @waitInsert
@waitEject:
    JSR ErrorFrame
    LDA DRIVESTATUS
    LSR A
    BCC @waitEject
@waitInsert:
    LDA #1
    STA B_WANTMSG
    JSR ErrorFrame
    LDA DRIVESTATUS
    LSR A
    BCS @waitInsert
    LDX #60             ; let the disk settle
-   TXA
    PHA
    JSR ErrorFrame
    PLA
    TAX
    DEX
    BNE -
    JMP BootLoad

ErrorFrame:
    JSR VblankFrame
    JSR UpdateLogic
    INC B_FRAME
    BNE +
    INC B_FRAME+1
+   RTS

; ---------------------------------------------------------------------------
; screen setup (rendering off)

SetupScreen:
    LDA #0
    STA PPUMASK
    LDA #$10
    STA PPUCTRL
    ; font: 41 1bpp tiles -> $0000, both planes
    LDA PPUSTATUS
    LDA #$00
    STA PPUADDR
    STA PPUADDR
    LDA #<FontData
    STA B_T0
    LDA #>FontData
    STA B_T1
    LDX #41
@font:
    LDY #0
-   LDA (B_T0),Y
    STA PPUDATA
    INY
    CPY #8
    BNE -
    LDY #0
-   LDA (B_T0),Y
    STA PPUDATA
    INY
    CPY #8
    BNE -
    CLC
    LDA B_T0
    ADC #8
    STA B_T0
    BCC +
    INC B_T1
+   DEX
    BNE @font
    ; logo tiles -> tile $40 ($0400)
    LDA #$04
    STA PPUADDR
    LDA #$00
    STA PPUADDR
    LDA #<GfxTiles
    STA B_T0
    LDA #>GfxTiles
    STA B_T1
    LDX #GFX_TILE_COUNT
@tile:
    LDY #0
    LDA (B_T0),Y        ; kind: 0 lo, 1 hi, 2 both, 3 2bpp
    STA B_T2
    INC B_T0
    BNE +
    INC B_T1
+   CMP #3
    BEQ @twoBpp
    CMP #1
    BEQ @hiOnly
    JSR Put8            ; plane 0
    LDA B_T2
    BEQ @zero8
    JSR Put8            ; kind 2: plane 1 = plane 0
    JMP @next8
@hiOnly:
    JSR Zero8
    JSR Put8
    JMP @next8
@zero8:
    JSR Zero8
@next8:
    LDA #8
    BNE @adv
@twoBpp:
    LDY #0
-   LDA (B_T0),Y
    STA PPUDATA
    INY
    CPY #16
    BNE -
    LDA #16
@adv:
    CLC
    ADC B_T0
    STA B_T0
    BCC +
    INC B_T1
+   DEX
    BNE @tile
    ; sprite tiles -> $1000
    LDA #$10
    STA PPUADDR
    LDA #$00
    STA PPUADDR
    LDX #0
-   LDA GfxSprBig,X
    STA PPUDATA
    INX
    CPX #32             ; GfxSprBig + GfxSprSmall are consecutive
    BNE -
    ; nametable 0: clear to the font's blank tile, attributes 0
    LDA #$20
    STA PPUADDR
    LDA #$00
    STA PPUADDR
    LDA #$24
    LDX #0
    LDY #4
-   STA PPUDATA
    DEX
    BNE -
    DEY
    BNE -               ; 1024 bytes ($2000-$23FF)
    LDA #$23
    STA PPUADDR
    LDA #$C0
    STA PPUADDR
    LDA #0
    LDX #64
-   STA PPUDATA
    DEX
    BNE -
    ; static runs: wordmark, URL, dust, attributes
    LDA #<GfxRuns
    STA B_T0
    LDA #>GfxRuns
    STA B_T1
@run:
    LDY #0
    LDA (B_T0),Y
    BEQ @runsDone
    STA PPUADDR
    INY
    LDA (B_T0),Y
    STA PPUADDR
    INY
    LDA (B_T0),Y
    TAX
-   INY
    LDA (B_T0),Y
    STA PPUDATA
    DEX
    BNE -
    INY
    TYA
    CLC
    ADC B_T0
    STA B_T0
    BCC @run
    INC B_T1
    JMP @run
@runsDone:
    ; hide all sprites
    LDA #$F0
    LDX #0
-   STA OAM_SHADOW,X
    INX
    BNE -
    LDA #0
    STA PPUADDR
    STA PPUADDR
    LDA #%00001000      ; sprites from $1000, BG from $0000, +1
    STA ZP_PPUCTRL
    LDA #%00011110
    STA ZP_PPUMASK
    RTS

Put8:
    LDY #0
-   LDA (B_T0),Y
    STA PPUDATA
    INY
    CPY #8
    BNE -
    RTS
Zero8:
    LDA #0
    LDY #8
-   STA PPUDATA
    DEY
    BNE -
    RTS

; error screen: every constellation line at once (rendering off)
DrawAllLines:
    LDY #0
-   LDA GfxReveal,Y
    CMP #$FF
    BEQ +
    LDA PPUSTATUS
    LDA GfxReveal+1,Y
    STA PPUADDR
    LDA GfxReveal+2,Y
    STA PPUADDR
    LDA GfxReveal+3,Y
    STA PPUDATA
    INY
    INY
    INY
    INY
    BNE -
+   LDA #0
    STA PPUADDR
    STA PPUADDR
    RTS

; ---------------------------------------------------------------------------
; one frame: wait for vblank, then OAM, palette, line tiles, message, scroll

VblankFrame:
    JSR VINTWait
    LDA #0
    STA OAMADDR
    LDA #>OAM_SHADOW
    STA OAMDMA
    LDA PPUSTATUS
    LDA #$3F
    STA PPUADDR
    LDA #$00
    STA PPUADDR
    LDX #0
-   LDA PAL_SHADOW,X
    STA PPUDATA
    INX
    CPX #32
    BNE -
    ; constellation line tiles due this frame (up to 4)
    LDA B_RV
    CMP #$FF
    BEQ @noLines
    LDA #4
    STA B_T2
@line:
    LDY B_RV
    LDA GfxReveal,Y
    CMP #$FF
    BEQ @linesEnd
    CLC
    ADC #FRAME_LINES
    STA B_T0
    LDA B_FRAME+1
    BNE @due
    LDA B_FRAME
    CMP B_T0
    BCC @noLines
@due:
    LDA GfxReveal+1,Y
    STA PPUADDR
    LDA GfxReveal+2,Y
    STA PPUADDR
    LDA GfxReveal+3,Y
    STA PPUDATA
    INY
    INY
    INY
    INY
    STY B_RV
    DEC B_T2
    BNE @line
    BEQ @noLines
@linesEnd:
    LDA #$FF
    STA B_RV
@noLines:
    ; message row (row 26)
    LDA B_WANTMSG
    CMP B_MSG
    BEQ @msgDone
    STA B_MSG
    TAX
    LDA #$23
    STA PPUADDR
    LDA #$48            ; row 26, column 8
    STA PPUADDR
    LDA MsgOffsets,X
    TAY
    LDX #16
-   LDA MsgText,Y
    STA PPUDATA
    INY
    DEX
    BNE -
    LDA B_MSG
    CMP #2
    BNE @msgDone
    LDA #$23            ; error code digits at column 20
    STA PPUADDR
    LDA #$54
    STA PPUADDR
    LDA B_ERR
    LSR A
    LSR A
    LSR A
    LSR A
    STA PPUDATA
    LDA B_ERR
    AND #$0F
    STA PPUDATA
@msgDone:
    LDA PPUSTATUS
    LDA #0
    STA PPUSCROLL
    STA PPUSCROLL
    LDA ZP_PPUCTRL
    STA PPUCTRL
    LDA ZP_PPUMASK
    STA PPUMASK
    RTS

; 16-character messages in font tile numbers ($24 = blank)
MsgOffsets:
    DB 0, 16, 32
MsgText:
    DB $24,$24,$24,$24,$24,$24,$24,$24,$24,$24,$24,$24,$24,$24,$24,$24
    ;   I   N   S   E   R   T       D   I   S   K
    DB $24,$24,$12,$17,$1C,$0E,$1B,$1D,$24,$0D,$12,$1C,$14,$24,$24,$24
    ;   D   I   S   K       E   R   R   O   R
    DB $24,$0D,$12,$1C,$14,$24,$0E,$1B,$1B,$18,$1B,$24,$24,$24,$24,$24

; ---------------------------------------------------------------------------
; per-frame logic: fade level, sprites, palette shadow

UpdateLogic:
    ; fade in over the first 24 frames, out during the outro
    LDA B_OUTRO
    BEQ @fadeIn
    LDA #28
    SEC
    SBC B_OUTRO
    LSR A
    LSR A
    CMP #5
    BCC @setFade
    LDA #4
    BNE @setFade
@fadeIn:
    LDA B_FRAME+1
    BNE @full
    LDA B_FRAME
    LSR A
    LSR A
    LSR A
    CMP #5
    BCC @setFade
@full:
    LDA #4
@setFade:
    STA B_FADE
    JSR UpdateStars
    JMP BuildPalette

; Stars: hidden before their frame, a small white flash, a big white flash,
; then gold with an occasional twinkle.
UpdateStars:
    LDX #0              ; star index
    LDY #0              ; OAM offset
@star:
    STX B_T2
    LDA StarFrames,X
    STA B_T0
    LDA B_FRAME+1
    BNE @visible
    LDA B_FRAME
    SEC
    SBC B_T0
    BCS @age
    JMP @hidden
@visible:
    LDA #$FF
@age:
    STA B_T1            ; frames since the star appeared (saturating)
    TXA
    ASL A
    ADC B_T2            ; x3
    TAX
    LDA GfxStars+2,X
    BEQ @small
    LDA B_T1
    CMP #3
    BCC @smallFlash
    ; big star: 4 sprites from one mirrored quadrant
    JSR StarAttr
    STA B_T0
    LDA GfxStars+1,X
    SEC
    SBC #9
    STA OAM_SHADOW+0,Y
    STA OAM_SHADOW+4,Y
    CLC
    ADC #8
    STA OAM_SHADOW+8,Y
    STA OAM_SHADOW+12,Y
    LDA #0
    STA OAM_SHADOW+1,Y
    STA OAM_SHADOW+5,Y
    STA OAM_SHADOW+9,Y
    STA OAM_SHADOW+13,Y
    LDA B_T0
    STA OAM_SHADOW+2,Y
    ORA #$40
    STA OAM_SHADOW+6,Y
    EOR #$C0
    STA OAM_SHADOW+10,Y
    ORA #$40
    STA OAM_SHADOW+14,Y
    LDA GfxStars,X
    SEC
    SBC #8
    STA OAM_SHADOW+3,Y
    STA OAM_SHADOW+11,Y
    CLC
    ADC #8
    STA OAM_SHADOW+7,Y
    STA OAM_SHADOW+15,Y
    JMP @next
@smallFlash:
    LDA #1
    BNE @drawSmall
@small:
    JSR StarAttr
@drawSmall:
    STA OAM_SHADOW+2,Y
    LDA GfxStars+1,X
    SEC
    SBC #5
    STA OAM_SHADOW+0,Y
    LDA #1
    STA OAM_SHADOW+1,Y
    LDA GfxStars,X
    SEC
    SBC #4
    STA OAM_SHADOW+3,Y
    LDA #$F0
    STA OAM_SHADOW+4,Y
    STA OAM_SHADOW+8,Y
    STA OAM_SHADOW+12,Y
    JMP @next
@hidden:
    LDA #$F0
    STA OAM_SHADOW+0,Y
    STA OAM_SHADOW+4,Y
    STA OAM_SHADOW+8,Y
    STA OAM_SHADOW+12,Y
@next:
    TYA
    CLC
    ADC #16
    TAY
    LDX B_T2
    INX
    CPX #7
    BEQ +
    JMP @star
+   RTS

; sprite palette for a star: 1 = white flash (first frames), 2 = twinkle, 0 = gold
StarAttr:
    LDA B_T1
    CMP #8
    BCS +
    LDA #1
    RTS
+   LDA B_FRAME
    CLC
    ADC TwinklePhase,X
    AND #%01111000
    BNE +
    LDA #2
    RTS
+   LDA #0
    RTS

StarFrames:
    DB 36, 50, 64, 78, 96, 104, 112
TwinklePhase:   ; indexed by star*3
    DB 0,0,0, 11,0,0, 23,0,0, 37,0,0, 5,0,0, 29,0,0, 47,0,0

; Palette shadow = base palette, faded, with the wordmark/URL/message reveals,
; the white flash on the hit and the dust twinkle.
BuildPalette:
    LDX #0
-   LDA BasePalette,X
    STA PAL_SHADOW,X
    INX
    CPX #32
    BNE -
    ; dust twinkle (palette 0, colours 2 and 3)
    LDA B_FRAME
    LSR A
    LSR A
    LSR A
    AND #7
    TAX
    LDA DustCycle,X
    STA PAL_SHADOW+2
    TXA
    EOR #4
    TAX
    LDA DustCycle,X
    STA PAL_SHADOW+3
    ; wordmark hidden before the hit
    LDA B_FRAME+1
    BNE @afterHit
    LDA B_FRAME
    CMP #FRAME_HIT
    BCS @afterHit
    LDA #$0F
    STA PAL_SHADOW+5
    STA PAL_SHADOW+6
    STA PAL_SHADOW+7
    STA PAL_SHADOW+9
    STA PAL_SHADOW+10
    STA PAL_SHADOW+11
    JMP @msg
@afterHit:
    ; URL fades in from FRAME_URL
    LDA B_FRAME+1
    BNE @msg
    LDA B_FRAME
    SEC
    SBC #FRAME_URL
    BCS +
    LDA #$0F
    STA PAL_SHADOW+9
    STA PAL_SHADOW+10
    STA PAL_SHADOW+11
    JMP @flash
+   LSR A
    LSR A
    LSR A
    CMP #4
    BCS @flash
    STA B_T0            ; 0..3: darken the URL colours
    LDX #9
-   LDA PAL_SHADOW,X
    LDY B_T0
    JSR DarkenBy4MinusY
    STA PAL_SHADOW,X
    INX
    CPX #12
    BNE -
@flash:
    LDA B_FRAME
    SEC
    SBC #FRAME_HIT
    CMP #10
    BCS @msg
    TAX
    LDA FlashBg,X
    STA PAL_SHADOW+0
    STA PAL_SHADOW+16
@msg:
    ; message palette (3): pulse, or hidden
    LDA B_MSG
    BNE +
    LDA #$0F
    STA PAL_SHADOW+13
    STA PAL_SHADOW+14
    STA PAL_SHADOW+15
    JMP @fade
+   LDA B_FRAME
    AND #%00100000
    BEQ @fade
    LDA #$16
    STA PAL_SHADOW+15
@fade:
    ; global fade: B_FADE 0..4
    LDA B_FADE
    CMP #4
    BEQ @done
    STA B_T0
    LDX #0
-   LDA PAL_SHADOW,X
    LDY B_T0
    JSR DarkenBy4MinusY
    STA PAL_SHADOW,X
    INX
    CPX #32
    BNE -
@done:
    ; colours marked hidden ($0F) take the backdrop colour (matters during the flash)
    LDA PAL_SHADOW
    LDX #15
-   LDY PAL_SHADOW,X
    CPY #$0F
    BNE +
    STA PAL_SHADOW,X
+   DEX
    BNE -
    ; mirror the universal background colour
    LDA PAL_SHADOW
    STA PAL_SHADOW+4
    STA PAL_SHADOW+8
    STA PAL_SHADOW+12
    STA PAL_SHADOW+16
    RTS

; A = colour, Y = level 0..3 -> colour darkened by (4 - Y) steps of $10
DarkenBy4MinusY:
    CMP #$0F
    BEQ @black
    STA B_T1
    TYA
    EOR #$FF
    SEC
    ADC #4              ; A = 4 - Y
    ASL A
    ASL A
    ASL A
    ASL A
    STA B_T2
    LDA B_T1
    SEC
    SBC B_T2
    BCC @black
    RTS
@black:
    LDA #$0F
    RTS

BasePalette:
    DB $0F,$18,$00,$10   ; BG 0: lines (dim gold), dust
    DB $0F,$17,$27,$38   ; BG 1: ORION wordmark
    DB $0F,$01,$11,$21   ; BG 2: orion.frjoga.com
    DB $0F,$06,$16,$26   ; BG 3: messages
    DB $0F,$27,$38,$30   ; sprites 0: gold stars
    DB $0F,$30,$30,$30   ; sprites 1: white flash
    DB $0F,$37,$30,$30   ; sprites 2: twinkle
    DB $0F,$17,$27,$38   ; sprites 3: (unused)
DustCycle:
    DB $00,$10,$20,$10,$00,$2D,$0F,$2D
FlashBg:
    DB $30,$30,$20,$20,$10,$10,$00,$00,$2D,$0F

; ---------------------------------------------------------------------------
; sound: FDS wavetable chimes + APU swell/hit, driven by AudioEvents

AudioInit:
    LDA #$0F
    STA $4015
    LDA #$08
    STA $4001
    STA $4005
    LDA #$80
    STA $4089           ; FDS: enable wavetable writes
    LDX #0
-   LDA AudioWave,X
    STA $4040,X
    INX
    CPX #64
    BNE -
    LDA #$00
    STA $4089           ; full master volume, writes off
    LDA #$80
    STA $4087           ; no modulation
    STA $4084
    STA $4080           ; volume 0
    LDA #$FF
    STA $408A
    LDA #0
    STA $4083
    LDX #A_TRIG-A_VOL
-   STA A_VOL,X
    DEX
    BPL -
    LDA #<AudioEvents
    STA B_AEVT
    LDA #>AudioEvents
    STA B_AEVT+1
    RTS

AudioSilence:
    LDA #0
    STA $4015
    LDA #$80
    STA $4080
    STA $4083
    RTS

AudioFrame:
    ; start any events scheduled for this frame
@evt:
    LDY #1
    LDA (B_AEVT),Y
    CMP B_FRAME+1
    BNE @noEvt          ; (the end marker has frame hi $FF)
    DEY
    LDA (B_AEVT),Y
    CMP B_FRAME
    BNE @noEvt
    LDY #2
    LDA (B_AEVT),Y
    TAX                 ; channel
    INY
    LDA (B_AEVT),Y
    STA A_PLO,X
    INY
    LDA (B_AEVT),Y
    STA A_PHI,X
    INY
    LDA (B_AEVT),Y
    STA A_VOL,X
    INY
    LDA (B_AEVT),Y
    STA A_DVOL,X
    INY
    LDA (B_AEVT),Y
    STA A_DPER,X
    INY
    LDA (B_AEVT),Y
    STA A_DUTY,X
    LDA BitFor,X
    ORA A_TRIG
    STA A_TRIG
    CLC
    LDA B_AEVT
    ADC #9
    STA B_AEVT
    BCC @evt
    INC B_AEVT+1
    JMP @evt
@noEvt:
    ; envelopes and glides
    LDX #4
@env:
    LDA A_VOL,X
    CLC
    ADC A_DVOL,X
    LDY A_DVOL,X        ; sign of the delta (carry kept)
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
    STA A_VOL,X
    LDA A_DPER,X        ; 16-bit period += sign-extended delta
    BEQ @noGlide
    CLC
    ADC A_PLO,X
    STA A_PLO,X
    LDA A_DPER,X
    AND #$80
    BEQ +
    LDA #$FF
+   ADC A_PHI,X
    STA A_PHI,X
@noGlide:
    DEX
    BPL @env
    ; pulse 1
    LDA A_VOL+0
    LSR A
    LSR A
    LSR A
    ORA #$30
    ORA A_DUTY+0
    STA $4000
    LDA A_PLO+0
    STA $4002
    LDA A_TRIG
    LSR A
    BCC +
    LDA A_PHI+0
    ORA #$08
    STA $4003
+   ; pulse 2
    LDA A_VOL+1
    LSR A
    LSR A
    LSR A
    ORA #$30
    ORA A_DUTY+1
    STA $4004
    LDA A_PLO+1
    STA $4006
    LDA A_TRIG
    AND #2
    BEQ +
    LDA A_PHI+1
    ORA #$08
    STA $4007
+   ; triangle: on/off gate
    LDA A_VOL+2
    BEQ +
    LDA #$FF
    BNE ++
+   LDA #$80
++  STA $4008
    LDA A_PLO+2
    STA $400A
    LDA A_PHI+2
    AND #7
    STA $400B
    ; noise
    LDA A_VOL+3
    LSR A
    LSR A
    LSR A
    ORA #$30
    STA $400C
    LDA A_PHI+3
    AND #$0F
    ORA A_DUTY+3
    STA $400E
    LDA A_TRIG
    AND #8
    BEQ +
    LDA #$08
    STA $400F
+   ; FDS wave
    LDA A_VOL+4
    LSR A
    LSR A
    ORA #$80
    STA $4080
    LDA A_PLO+4
    STA $4082
    LDA A_PHI+4
    AND #$0F
    STA $4083
    LDA #0
    STA A_TRIG
    RTS

BitFor:
    DB 1, 2, 4, 8, 16

INCLUDE audio_events.asm
