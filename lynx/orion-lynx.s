; Orion Atari Lynx boot ROM - 512 bytes ($FE00-$FFFF)
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - MIT License
;
; Shows the Orion stars appearing one by one with rising chimes, then ORION
; with a hit, then does what the original boot ROM does: clears RAM, selects
; cartridge block 0, decrypts the first loader frame (RSA, public exponent 3)
; to $0200 and jumps there. The decryption follows the published algorithm
; (Wookie, AtariAge "Lynx encryption" thread / Handy's lynxdec.cpp).
; Entry points kept where games and emulators expect them:
;   $FE00 select cartridge block A

.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $FE00 $200
.ENDME
.ROMBANKSIZE $200
.ROMBANKS 1
.EMPTYFILL $00
.BANK 0 SLOT 0

; ---- hardware
.DEFINE RCART0   $FCB2
.DEFINE TIM0BKUP $FD00
.DEFINE TIM0CTLA $FD01
.DEFINE TIM2BKUP $FD08
.DEFINE TIM2CTLA $FD09
.DEFINE TIM2CNT  $FD0A
.DEFINE AUD0VOL  $FD20
.DEFINE AUD0FB   $FD21
.DEFINE AUD0SHFT $FD23
.DEFINE AUD0BKUP $FD24
.DEFINE AUD0CTL  $FD25
.DEFINE MSTEREO  $FD50
.DEFINE SYSCTL1  $FD87
.DEFINE IODIR    $FD8A
.DEFINE IODAT    $FD8B
.DEFINE DISPCTL  $FD92
.DEFINE PBKUP    $FD93
.DEFINE DISPADRL $FD94
.DEFINE DISPADRH $FD95
.DEFINE GREEN0   $FDA0
.DEFINE BLUERED0 $FDB0
.DEFINE SCREEN   $C000

; ---- zero page (decryption uses $10-$D7)
.DEFINE OUT    $05      ; load address, as the original ROM leaves it
.DEFINE P      $07      ; work pointer
.DEFINE NPTR   $09      ; multiplier pointer for Mult
.DEFINE TB     $0B
.DEFINE BITS   $0C
.DEFINE ACC    $0D
.DEFINE CNT    $0E
.DEFINE COL    $0F
.DEFINE LL     $10      ; 51-byte numbers, most significant byte first
.DEFINE BB     $48
.DEFINE TT     $80
.DEFINE UU     $C8      ; 51 bytes
.DEFINE VOL    $B8
.DEFINE PX     $B9
.DEFINE K      $BA
.DEFINE D      $BB
.DEFINE COLR   $BC
.DEFINE W      $BD
.DEFINE SRC    $BE      ; 2 bytes
.DEFINE NB     $C0
.DEFINE NR     $C1
.DEFINE COLB   $C2
.DEFINE Q      $C4      ; 2 bytes

; ============================================================ $FE00
.ORGA $FE00
.SECTION "select" FORCE
SelectBlock:                ; shift block number A into the cartridge address register
    ldx #8
-   asl a                   ; next bit, most significant first
    tay
    lda #$06
    rol a
    asl a                   ; $18 | bit << 1 (bit 1 = cartridge address data)
    sta IODAT
    lda #$03                ; strobe high: clocks the bit in, resets the counter
    sta SYSCTL1
    dea                     ; strobe low: the counter runs
    sta SYSCTL1
    tya
    dex
    bne -
    rts
.ENDS





; ============================================================ boot screen
.SECTION "screen" FREE
Reset:                      ; (the CPU comes out of reset with IRQs off and decimal mode off)
    ldx #$FF
    txs
    stx SRC+1               ; the images are in page $FF
    ldx #RegsEnd - Regs - 2 ; Mikey set-up: video timers, display, palette, sound
-   ldy Regs.w,x
    lda Regs.w+1,x
    sta $FD00,y
    dex
    dex
    bpl -
    jsr ClearRam            ; frame buffer (and the rest of RAM)
    ldx #0                  ; the stars, one by one, each with a chime
@star:
    stx K
    lda StarLo.w,x
    sta P
    lda StarHi.w,x
    sta P+1
    lda #<Plus
    sta SRC
    ldy #1
    lda #3
    jsr Blit
    ldx K
    ldy StarTone.w,x
    lda #12
    jsr Chime
    ldx K
    inx
    cpx #7
    bne @star
    lda #<$D69A           ; ORION
    sta P
    lda #>$D69A
    sta P+1
    ldy #4
    lda #5
    jsr Blit
    ldy #250                ; the hit: a low note
    lda #30
    jsr Chime
    stz AUD0VOL
    ; falls into LoadLoader

LoadLoader:                 ; clear RAM $0000-$FBFF, select block 0, run the loader
    jsr ClearRam
    ldx #0
-   stz $00,x
    inx
    bne -
    lda #>$0200
    sta OUT+1
    txa
    jsr SelectBlock


DecryptFrame:               ; decrypt one frame from the cartridge to (OUT), run it
    lda RCART0              ; 256 - number of 51-byte blocks
    sta CNT
@block:
    ldx #50                 ; read the block, reversed
-   lda RCART0
    sta BB,x
    dex
    bpl -
    lda #BB                 ; LL = BB * BB
    sta NPTR
    jsr Mult
    ldx #50                 ; TT = LL
-   lda LL,x
    sta TT,x
    dex
    bpl -
    lda #TT                 ; LL = BB * TT = BB^3
    sta NPTR
    jsr Mult
    ldx #50                 ; output: running sum of LL[50..1]
-   lda ACC
    clc
    adc LL,x
    sta ACC
    sta (OUT)
    inc OUT
    bne +
    inc OUT+1
+   dex
    bne -
    inc CNT
    bne @block
.IFDEF HALT_TEST            ; test builds stop here so RAM can be compared
-   bra -
.ELSE
    jmp $0200
.ENDIF

; LL = BB * (NPTR) mod Modulus, most significant bit first
Mult:
    ldx #50
-   stz LL,x
    dex
    bpl -
    ldy #0                  ; (NPTR+1 is 0: zero page was cleared)
@byte:
    lda (NPTR),y
    sec                     ; marker bit: the byte is done when it shifts out
    rol a
    sta TB
@bit:
    php                     ; C = this bit of the multiplier
    clc                     ; LL *= 2
    ldx #50
-   rol LL,x
    dex
    bpl -
    plp
    bcc @noAdd
    clc                     ; LL += BB
    ldx #50
-   lda LL,x
    adc BB,x
    sta LL,x
    dex
    bpl -
    jsr Reduce
    bcc @next
@noAdd:
    jsr Reduce
@next:
    asl TB
    bne @bit
    iny
    cpy #51
    bne @byte
    rts

Reduce:                     ; if LL >= Modulus: LL -= Modulus, C=1; else C=0
    sec
    ldx #50
-   lda LL,x
    sbc Modulus.w,x
    sta UU,x
    dex
    bpl -
    bcc +
    ldx #50
-   lda UU,x
    sta LL,x
    dex
    bpl -
+   rts

ClearRam:                   ; $0200-$FBFF
    lda #$02
    sta P+1
    stz P
    ldy #0
    ldx #$FA
    tya
-   sta (P),y
    iny
    bne -
    inc P+1
    dex
    bne -
    rts

Modulus:
.DB $35,$B5,$A3,$94,$28,$06,$D8,$A2,$26,$95,$D7,$71,$B2,$3C,$FD,$56
.DB $1C,$4A,$19,$B6,$A3,$B0,$26,$00,$36,$5A,$30,$6E,$3C,$4D,$63,$38
.DB $1B,$D4,$1C,$13,$64,$89,$36,$4C,$F2,$BA,$2A,$58,$F4,$FE,$E1,$FD
.DB $AC,$7E,$79

; 1-bit image at (SRC), Y bytes wide, A rows, drawn at P; each bit = 2x2 pixels
Blit:
    sty NB
    sta NR
@row:
    ldy #0
    ldx NB
@byte:
    lda (SRC)
    inc SRC
    sec                     ; marker bit: the byte is done when it shifts out
    rol a
    sta TB
-   bcc +
    lda #$22
    sta (P),y
    phy
    tya
    adc #79                 ; (C is set) the scan line below
    tay
    lda #$22
    sta (P),y
    ply
+   iny
    asl TB
    bne -
    dex
    bne @byte
    lda P                   ; two scan lines down
    adc #159                ; (C is set: the marker bit just shifted out)
    sta P
    bcc +
    inc P+1
+   dec NR
    bne @row
    rts

Chime:                      ; note Y at full volume, fading out over A frames (A < 31)
    sty AUD0BKUP
    tay
    lda #$7F
@frame:
    sta AUD0VOL
-   ldx TIM2CNT             ; the line counter reaches 0 once per frame
    bne -
-   ldx TIM2CNT
    beq -
    sbc #4
    dey
    bne @frame
    rts

Regs: ; Mikey register, value
.DB $00,$9E, $01,$18, $08,$68, $09,$1F       ; timers 0 and 2: 160x102 at 60 Hz
.DB $95,$C0, $92,$0D                         ; frame buffer at $C000, colour display on
.DB $8A,$1A, $8B,$1A                         ; cartridge address data line out
.DB $21,$01, $23,$01, $25,$1A                ; sound channel 0: square wave
.DB $A2,$0C, $B2,$9F                         ; colour 2: warm white
RegsEnd:
StarLo: .DB $DE,$90,$70,$00,$24,$D7,$8A
StarHi: .DB $C3,$C4,$D0,$D1,$CA,$C9,$C9
StarTone: .DB 212, 168, 141, 105, 94, 83, 70
Rti:
    rti
; the images must stay in page $FF (SRC+1 is set to $FF)
Plus: .DB $40, $E0, $40
WordBits: ; O R I O N: 4 columns per letter, 2 apart (30 columns)
.DB $63,$8E,$18,$90
.DB $92,$44,$24,$D0
.DB $93,$84,$24,$B0
.DB $92,$84,$24,$90
.DB $62,$4E,$18,$90
.ENDS



.ORGA $FFFA
.SECTION "vectors" FORCE
.DW Rti, Reset, Rti
.ENDS
