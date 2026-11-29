; Orion FDS BIOS - disk access routines
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com
;
; This program is free software: you can redistribute it and/or modify it under
; the terms of the GNU Lesser General Public License version 3 as published by
; the Free Software Foundation (see LICENSE).
;
; Clean-room implementation written from public documentation only (NESdev
; wiki "FDS BIOS" / "FDS disk format" / "Family Computer Disk System" and
; Brad Taylor's "FDS technical reference"), following FreeDiskSysROM's rule:
; no disassembly of the original BIOS was consulted.
;
; Zero page used by disk routines ($00-$0F are documented as clobbered):
;   $00/$01 Disk ID pointer (destination buffer for GetDiskInfo)
;   $02/$03 file list pointer / file header pointer
;   $04     stack pointer to restore on error
;   $05     write position / GetDiskInfo running total (lo)
;   $06     file count (GetNumFiles), files to skip (SkipFiles)
;   $07     boot read file code from the disk info block
;   $08     file type (0 = CPU, else PPU) of the current file / source type
;   $09     file ID, then FileMatchTest result (0 = load, $FF = skip)
;   $0A/$0B file address / source pointer
;   $0C/$0D bytes left in the current file
;   $0E     number of files matched (returned in Y by LoadFiles)
;   $0F     scratch

DSK_SP      EQU $04
DSK_POS     EQU $05
DSK_COUNT   EQU $06
DSK_BOOT    EQU $07
DSK_TYPE    EQU $08
DSK_MATCH   EQU $09
DSK_PTR     EQU $0A
DSK_SIZE    EQU $0C
DSK_LOADED  EQU $0E
DSK_TMP     EQU $0F

; $4025 control values, mirroring bit (bit 3) is preserved by SetCtrl
CTRL_STOP     EQU $26   ; motor stopped, transfer reset, read mode
CTRL_SCAN     EQU $25   ; motor on, scanning, read mode, no transfer
CTRL_READ_GO  EQU $65   ; + bit 6: wait for block start mark, then transfer
CTRL_WRITE    EQU $21   ; write mode, bit 6 clear: writes a stream of zeros (gap)
CTRL_WRITE_GO EQU $61   ; write mode, bit 6 set: write data from $4024
CTRL_IRQ      EQU $80
CTRL_CRC      EQU $10

ERR_NO_DISK    EQU $01
ERR_BATTERY    EQU $02
ERR_PROTECTED  EQU $03
ERR_SIGNATURE  EQU $21
ERR_CRC        EQU $27
ERR_EOH_READ   EQU $28
ERR_EOH_WRITE  EQU $29
ERR_DISK_FULL  EQU $30
ERR_COUNT      EQU $31

; ---------------------------------------------------------------------------
; Public entry points (fixed addresses). Each jumps to its implementation.

API_ENTRYPOINT $e1f8
LoadFiles:
    JMP LoadFilesImpl

API_ENTRYPOINT $e237
AppendFile:
    LDA #$FF            ; append = write after the last file
API_ENTRYPOINT $e239
WriteFile:
    JMP WriteFileImpl

API_ENTRYPOINT $e2b7
CheckFileCount:
    LDX #0
    BEQ +               ; always taken
API_ENTRYPOINT $e2bb
AdjustFileCount:
    LDX #1
+   JMP FileCountImpl

API_ENTRYPOINT $e301
SetFileCount1:
    CLC
    ADC #1
    NOP
API_ENTRYPOINT $e305
SetFileCount:
    LDX #2
    JMP FileCountImpl

API_ENTRYPOINT $e32a
GetDiskInfo:
    JMP GetDiskInfoImpl

API_ENTRYPOINT $e3da
AddYtoPtr0A:
    TYA
    CLC
    ADC DSK_PTR
    STA DSK_PTR
    BCC +
    INC DSK_PTR+1
+   RTS

API_ENTRYPOINT $e3e7
GetHardCodedPointers:
    CLC
    BCC GetHardCodedPointersImpl
API_ENTRYPOINT $e3ea
GetHardCodedPointersWriteProtected:
    SEC
GetHardCodedPointersImpl:
    ; Fetch the two inline pointers that follow the JSR into the routine
    ; that called us; store them at $00-$03 and skip them on return.
    PHP
    LDA #4
    JSR FetchInlineDeep
    PLP
    BCC @ok
    LDA DRIVESTATUS
    AND #%00000100
    BEQ @ok
    PLA                 ; write-protected: return straight to the API's caller
    PLA
    LDA #ERR_PROTECTED
@ok:
    RTS

API_ENTRYPOINT $e445
CheckDiskHeader:
    JMP CheckDiskHeaderImpl

API_ENTRYPOINT $e484
GetNumFiles:
    JMP GetNumFilesImpl

API_ENTRYPOINT $e492
SetNumFiles:
    JMP SetNumFilesImpl

API_ENTRYPOINT $e4a0
FileMatchTest:
    JMP FileMatchTestImpl

API_ENTRYPOINT $e4da
SkipFiles:
    JMP SkipFilesImpl

API_ENTRYPOINT $e4f9
LoadData:
    JMP LoadDataImpl

API_ENTRYPOINT $e506
ReadData:
    JMP ReadDataImpl

API_ENTRYPOINT $e5b5
SaveData:
    JMP SaveDataImpl

API_ENTRYPOINT $e64d
WaitForDriveReady:
    JMP WaitForDriveReadyImpl

API_ENTRYPOINT $e685
StopMotor:
    LDA #CTRL_STOP
    JMP SetCtrl

API_ENTRYPOINT $e68f
CheckBlockType:
    JMP CheckBlockTypeImpl

API_ENTRYPOINT $e6b0
WriteBlockType:
    JMP WriteBlockTypeImpl

API_ENTRYPOINT $e6e3
StartXfer:
    JMP StartXferImpl

API_ENTRYPOINT $e706
EndOfBlockRead:
    JMP EndOfBlockReadImpl

API_ENTRYPOINT $e729
EndOfBlkWrite:
    JMP EndOfBlkWriteImpl

API_ENTRYPOINT $e778
XferDone:
    LDA #CTRL_STOP
    JMP SetCtrl

API_ENTRYPOINT $e794
Xfer1stByte:
    JSR Xfer1stSetup    ; IRQ action = byte transfer, $4025 IRQ on (keeps A)
API_ENTRYPOINT $e7a3
XferByte:
    ; A = byte to write (write mode). Returns A = byte read (read mode).
    ; The disk transfer IRQ handler stores A to $4024, discards its own
    ; interrupt frame and returns to our caller with the byte from $4031.
    CLI
-   JMP -
