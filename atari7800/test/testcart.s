; Atari 7800 test cartridge: turns the background green once started.
.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $8000 $8000
.ENDME
.ROMBANKSIZE $8000
.ROMBANKS 1
.EMPTYFILL $FF
.BANK 0 SLOT 0
.ORG 0
.SECTION "code" FREE
Reset:
    SEI
    CLD
    LDX #$FF
    TXS
    LDA #$60            ; DMA off while setting up
    STA $3C
    LDA #$C8            ; green background
    STA $20
-   BIT $28             ; wait for vblank
    BPL -
    LDA #>Dll
    STA $2C
    LDA #<Dll
    STA $30
    LDA #$40            ; DMA on: an empty display list shows the background
    STA $3C
    LDA #$AA            ; marker in RAM
    STA $2200
-   JMP -
Nmi:
Irq:
    RTI
Empty:
.DB 0,0
Dll:
.REPT 16
.DB $0F, >Empty, <Empty
.ENDR
.ENDS
.ORGA $FFF8
.SECTION "sig" FORCE
.DB $FF, $F7            ; (signature-check region byte / ROM start $F0... not checked by Orion BIOS)
.DW Nmi, Reset, Irq
.ENDS
