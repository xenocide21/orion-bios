; Orion FDS BIOS - disk access implementations (placed in free ROM space)
; Copyright (c) 2026 Frank Gallucci / orion.frjoga.com - LGPL-3.0 (see LICENSE)
; Clean-room implementation; see disk.asm for sources and zero-page usage.

; ---------------------------------------------------------------------------
; helpers

; Write A to $4025, keeping the current mirroring bit (bit 3). No temporaries.
SetCtrl:
    EOR ZP_FDSCTRL
    AND #%11110111
    EOR ZP_FDSCTRL
    STA ZP_FDSCTRL
    STA FDSCTRL
    RTS

; Raise a disk error: A = error code. Restores the stack saved in DSK_SP,
; stops the drive and returns to whoever called the routine that saved it.
DiskError:
    LDX DSK_SP
    TXS
    PHA
    LDA #CTRL_STOP
    JSR SetCtrl
    PLA
    RTS

; Fetch A bytes of inline pointers that follow the JSR into the routine that
; called FetchInline; copy them to $00.. and fix that routine's return address.
; Stack on entry: [our return][API caller return]
FetchInline:
    STA DSK_TMP
    TSX
    LDA $0103,X
    STA DSK_PTR
    LDA $0104,X
    STA DSK_PTR+1
    LDY #0
-   INY
    LDA (DSK_PTR),Y
    DEY
    STA $0000,Y
    INY
    CPY DSK_TMP
    BNE -
    CLC
    LDA $0103,X
    ADC DSK_TMP
    STA $0103,X
    BCC +
    INC $0104,X
+   RTS

; Same, one level deeper (used by GetHardCodedPointers, which pushed P).
; Stack on entry: [our return][P][GHCP return][API caller return]
FetchInlineDeep:
    STA DSK_TMP
    TSX
    LDA $0106,X
    STA DSK_PTR
    LDA $0107,X
    STA DSK_PTR+1
    LDY #0
-   INY
    LDA (DSK_PTR),Y
    DEY
    STA $0000,Y
    INY
    CPY DSK_TMP
    BNE -
    CLC
    LDA $0106,X
    ADC DSK_TMP
    STA $0106,X
    BCC +
    INC $0107,X
+   RTS

Xfer1stSetup:
    PHA
    LDA #%01000000
    STA IRQ_ACTION
    LDA ZP_FDSCTRL
    ORA #CTRL_IRQ
    STA ZP_FDSCTRL
    STA FDSCTRL
    PLA
    RTS

; Y x ~1 ms, twice (for the long drive delays)
DelayLong:
    TYA
    PHA
    JSR Delayms
    PLA
    TAY
    JMP Delayms

; Return with flags reflecting A (callers test BNE after the API call).
; Entered with A = result.
ReturnA:
    PHA
    LDY DSK_LOADED
    PLA
    RTS

DiskSignature:
    DB "*NINTENDO-HVC*"
; error code for a Disk ID mismatch at each of the 10 ID bytes
DiskIdErrors:
    DB $04,$05,$05,$05,$05,$06,$07,$08,$09,$10

; ---------------------------------------------------------------------------
; drive control

WaitForDriveReadyImpl:
    LDA DRIVESTATUS
    LSR A
    BCS @noDisk
    LDA #CTRL_STOP
    JSR SetCtrl
    LDY #255
    JSR DelayLong       ; ~0.5 s with the motor stopped
    LDA #CTRL_SCAN
    JSR SetCtrl
    LDY #150
    JSR Delayms         ; let the motor spin up
    LDA ZP_EXTCONN      ; battery check needs $4026 bit 7 high
    ORA #$80
    STA ZP_EXTCONN
    STA EXTCONNWR
    LDA EXTCONNRD
    BMI +
    LDA #ERR_BATTERY
    JMP DiskError
+   LDA #CTRL_STOP      ; recycle and rescan from the start of the disk
    JSR SetCtrl
    LDA #CTRL_SCAN
    JSR SetCtrl
@wait:
    LDA DRIVESTATUS
    LSR A
    BCS @noDisk
    LSR A
    BCS @wait           ; bit 1 set = not ready yet
    RTS
@noDisk:
    LDA #ERR_NO_DISK
    JMP DiskError

StartXferImpl:
    LDY #197
    JSR Delayms
    LDY #70
    JSR Delayms         ; into the long first gap
    LDA #1
    ; fall through

; A = expected block type. Waits for the next block start mark and reads the
; block type byte.
CheckBlockTypeImpl:
    PHA
    LDY #5
    JSR Delayms         ; move into the gap
    LDA #CTRL_READ_GO
    JSR SetCtrl
    LDA #%01000000
    STA IRQ_ACTION
    LDA #CTRL_READ_GO | CTRL_IRQ
    JSR SetCtrl
    JSR XferByte
    STA DSK_TMP
    PLA
    CMP DSK_TMP
    BEQ +
    CLC
    ADC #$21            ; $22..$25: block type 1..4 expected
    JMP DiskError
+   RTS

EndOfBlockReadImpl:
    JSR XferByte        ; first CRC byte
    LDA DISKSTATUS
    AND #%01000000
    BEQ +
    LDA #ERR_EOH_READ
    JMP DiskError
+   LDA #CTRL_READ_GO | CTRL_IRQ | CTRL_CRC
    JSR SetCtrl
    JSR XferByte        ; second CRC byte
    LDA DISKSTATUS
    AND #%00010000
    BEQ +
    LDA #ERR_CRC
    JMP DiskError
+   LDA #CTRL_SCAN
    JSR SetCtrl
    LDA DRIVESTATUS
    LSR A
    BCC +
    LDA #ERR_NO_DISK
    JMP DiskError
+   RTS

; A = block type to write. Called right after the previous block was read.
WriteBlockTypeImpl:
    PHA
    LDA #CTRL_WRITE     ; write mode, bit 6 clear: zeros (the gap)
    JSR SetCtrl
    LDY #10
    JSR Delayms
    LDA #0
    STA WRITEDATA
    LDA #CTRL_WRITE_GO
    JSR SetCtrl
    LDA #%01000000
    STA IRQ_ACTION
    LDA #CTRL_WRITE_GO | CTRL_IRQ
    JSR SetCtrl
    LDA #$80            ; block start mark
    JSR XferByte
    PLA
    JMP XferByte        ; block type

EndOfBlkWriteImpl:
    JSR XferByte        ; clock out the last data byte
    LDA DISKSTATUS
    AND #%01000000
    BEQ +
    LDA #ERR_EOH_WRITE
    JMP DiskError
+   LDA #CTRL_WRITE_GO | CTRL_CRC
    JSR SetCtrl         ; the drive writes the CRC
    LDY #180
-   DEY                 ; ~0.5 ms
    BNE -
    LDA DRIVESTATUS
    AND #%00000010
    BEQ +
    LDA #ERR_DISK_FULL
    JMP DiskError
+   LDA #CTRL_SCAN      ; back to read mode before the next block is touched
    JSR SetCtrl
    LDA DRIVESTATUS
    LSR A
    BCC +
    LDA #ERR_NO_DISK
    JMP DiskError
+   RTS

; ---------------------------------------------------------------------------
; blocks

; Block 1: check "*NINTENDO-HVC*" and the Disk ID at ($00) ($FF = don't care).
CheckDiskHeaderImpl:
    JSR StartXferImpl
    JSR ReadSignature
    LDY #0
-   JSR XferByte
    STA DSK_TMP
    LDA ($00),Y
    CMP #$FF
    BEQ +
    CMP DSK_TMP
    BNE @mismatch
+   INY
    CPY #10
    BNE -
    JSR XferByte        ; $19: boot read file code
    STA DSK_BOOT
    LDX #30             ; $1A-$37
-   JSR XferByte
    DEX
    BNE -
    JMP EndOfBlockReadImpl
@mismatch:
    LDA DiskIdErrors,Y
    JMP DiskError

ReadSignature:
    LDX #0
-   JSR XferByte
    CMP DiskSignature,X
    BNE +
    INX
    CPX #14
    BNE -
    RTS
+   LDA #ERR_SIGNATURE
    JMP DiskError

; Block 2: number of files -> $06
GetNumFilesImpl:
    LDA #2
    JSR CheckBlockTypeImpl
    JSR XferByte
    STA DSK_COUNT
    JMP EndOfBlockReadImpl

; Block 2 written with A files
SetNumFilesImpl:
    PHA
    LDA #2
    JSR WriteBlockTypeImpl
    PLA
    JSR XferByte
    JMP EndOfBlkWriteImpl

; Block 3: file header. Sets $09 = ID, $0A/$0B = address, $0C/$0D = size, $08 = type.
ReadFileHeader:
    LDA #3
    JSR CheckBlockTypeImpl
    JSR XferByte        ; file number
    JSR XferByte
    STA DSK_MATCH       ; file ID
    LDX #8
-   JSR XferByte        ; file name
    DEX
    BNE -
    JSR XferByte
    STA DSK_PTR
    JSR XferByte
    STA DSK_PTR+1
    JSR XferByte
    STA DSK_SIZE
    JSR XferByte
    STA DSK_SIZE+1
    JSR XferByte
    STA DSK_TYPE
    JMP EndOfBlockReadImpl

; Read the next file header and decide whether to load it:
; $09 = 0 (load, and $0E += 1) or $FF (skip), using the ID list at ($02).
FileMatchTestImpl:
    JSR ReadFileHeader
    LDY #0
    LDA ($02),Y
    CMP #$FF
    BNE @list
    LDA DSK_BOOT        ; boot load: IDs <= boot read file code
    CMP DSK_MATCH
    BCS @match
    BCC @skip
@list:
    LDA ($02),Y
    CMP #$FF
    BEQ @skip
    CMP DSK_MATCH
    BEQ @match
    INY
    CPY #20
    BNE @list
@skip:
    LDA #$FF
    STA DSK_MATCH
    RTS
@match:
    LDA #0
    STA DSK_MATCH
    INC DSK_LOADED
    RTS

; Skip $06 files (header + data each).
SkipFilesImpl:
-   LDA DSK_COUNT
    BEQ +
    JSR ReadFileHeader
    LDA #$FF
    STA DSK_MATCH
    JSR LoadDataImpl
    DEC DSK_COUNT
    JMP -
+   RTS

; Block 4: file data. Stored to CPU ($08 = 0) or PPU memory at $0A/$0B when
; $09 = 0; otherwise read and discarded. $0C/$0D bytes.
LoadDataImpl:
    LDA #4
    JSR CheckBlockTypeImpl
ReadDataImpl:
    LDA DSK_MATCH
    BNE @discard
    LDA DSK_TYPE
    BEQ @cpu
    LDA PPUSTATUS
    LDA DSK_PTR+1
    STA PPUADDR
    LDA DSK_PTR
    STA PPUADDR
@ppu:
    LDA DSK_SIZE
    ORA DSK_SIZE+1
    BEQ @done
    JSR XferByte
    STA PPUDATA
    LDA DSK_SIZE
    BNE +
    DEC DSK_SIZE+1
+   DEC DSK_SIZE
    JMP @ppu
@cpu:
    LDY #0
@cpuLoop:
    LDA DSK_SIZE
    ORA DSK_SIZE+1
    BEQ @done
    JSR XferByte
    STA (DSK_PTR),Y
    INC DSK_PTR
    BNE +
    INC DSK_PTR+1
+   LDA DSK_SIZE
    BNE +
    DEC DSK_SIZE+1
+   DEC DSK_SIZE
    JMP @cpuLoop
@discard:
    LDA DSK_SIZE
    ORA DSK_SIZE+1
    BEQ @done
    JSR XferByte
    LDA DSK_SIZE
    BNE +
    DEC DSK_SIZE+1
+   DEC DSK_SIZE
    JMP @discard
@done:
    JMP EndOfBlockReadImpl

; Block 4 written from CPU ($08 = 0) or PPU memory at $0A/$0B, $0C/$0D bytes.
SaveDataImpl:
    LDA #4
    JSR WriteBlockTypeImpl
    LDA DSK_TYPE
    BEQ @cpu
    LDA PPUSTATUS
    LDA DSK_PTR+1
    STA PPUADDR
    LDA DSK_PTR
    STA PPUADDR
    LDA PPUDATA         ; prime the PPU read buffer
@ppu:
    LDA DSK_SIZE
    ORA DSK_SIZE+1
    BEQ @done
    LDA PPUDATA
    JSR XferByte
    LDA DSK_SIZE
    BNE +
    DEC DSK_SIZE+1
+   DEC DSK_SIZE
    JMP @ppu
@cpu:
    LDY #0
@cpuLoop:
    LDA DSK_SIZE
    ORA DSK_SIZE+1
    BEQ @done
    LDA (DSK_PTR),Y
    JSR XferByte
    INC DSK_PTR
    BNE +
    INC DSK_PTR+1
+   LDA DSK_SIZE
    BNE +
    DEC DSK_SIZE+1
+   DEC DSK_SIZE
    JMP @cpuLoop
@done:
    JMP EndOfBlkWriteImpl

; ---------------------------------------------------------------------------
; LoadFiles: JSR LoadFiles / DW DiskID / DW FileList -> A = error, Y = files

LoadFilesImpl:
    LDA #4
    JSR FetchInline
    JSR LoadCore
    BEQ +
    JSR LoadCore        ; second attempt
+   JMP ReturnA

LoadCore:
    TSX
    STX DSK_SP
    LDA #0
    STA DSK_LOADED
    JSR WaitForDriveReadyImpl
    JSR CheckDiskHeader ; through $E445 (emulators hook this address)
    JSR GetNumFilesImpl
-   LDA DSK_COUNT
    BEQ +
    JSR FileMatchTestImpl
    JSR LoadDataImpl
    DEC DSK_COUNT
    JMP -
+   LDA #CTRL_STOP
    JSR SetCtrl
    LDA #0
    RTS

; ---------------------------------------------------------------------------
; WriteFile / AppendFile: JSR / DW DiskID / DW FileHeader, A = file number
; ($FF = append). FileHeader: ID, name[8], address, size, type,
; source address, source type (0 = CPU, else PPU).

WriteFileImpl:
    STA DSK_POS         ; (FetchInline keeps $05)
    LDA #4
    JSR FetchInline
    LDA #0
    STA DSK_LOADED
    JSR WriteCore
    JMP ReturnA

WriteCore:
    TSX
    STX DSK_SP
    JSR CheckWritable
    ; pass 1: find the position and write header + data
    JSR WaitForDriveReadyImpl
    JSR CheckDiskHeader
    JSR GetNumFilesImpl
    LDA DSK_POS
    CMP #$FF
    BNE +
    LDA DSK_COUNT       ; append: after the last file
    STA DSK_POS
+   LDA DSK_POS
    CMP DSK_COUNT
    BCC +
    LDA DSK_COUNT       ; never leave a hole
    STA DSK_POS
+   LDA DSK_POS
    STA DSK_COUNT
    JSR SkipFilesImpl
    LDA #3
    JSR WriteBlockTypeImpl
    LDA DSK_POS
    JSR XferByte        ; file number
    LDY #0
-   LDA ($02),Y         ; ID, name, address, size, type
    JSR XferByte
    INY
    CPY #14
    BNE -
    JSR EndOfBlkWriteImpl
    LDY #11
    LDA ($02),Y
    STA DSK_SIZE
    INY
    LDA ($02),Y
    STA DSK_SIZE+1
    LDY #14
    LDA ($02),Y
    STA DSK_PTR
    INY
    LDA ($02),Y
    STA DSK_PTR+1
    INY
    LDA ($02),Y
    STA DSK_TYPE
    JSR SaveDataImpl
    LDA #CTRL_STOP
    JSR SetCtrl
    ; pass 2: file count = position + 1
    JSR WaitForDriveReadyImpl
    JSR CheckDiskHeader
    LDX DSK_POS
    INX
    TXA
    JSR SetNumFilesImpl
    LDA #CTRL_STOP
    JSR SetCtrl
    ; pass 3: read the new file back (CRC check)
    JSR WaitForDriveReadyImpl
    JSR CheckDiskHeader
    JSR GetNumFilesImpl
    LDA DSK_POS
    STA DSK_COUNT
    JSR SkipFilesImpl
    JSR ReadFileHeader
    LDY #0
    LDA ($02),Y
    CMP DSK_MATCH
    BEQ +
    LDA #$26            ; verify failed
    JMP DiskError
+   LDA #$FF
    STA DSK_MATCH
    JSR LoadDataImpl
    LDA #CTRL_STOP
    JSR SetCtrl
    LDA #0
    RTS

CheckWritable:
    LDA DRIVESTATUS
    LSR A
    BCC +
    LDA #ERR_NO_DISK
    JMP DiskError
+   AND #%00000010      ; (bit 2 after one shift)
    BEQ +
    LDA #ERR_PROTECTED
    JMP DiskError
+   RTS

; ---------------------------------------------------------------------------
; CheckFileCount (X=0) / AdjustFileCount (X=1) / SetFileCount (X=2)
; JSR / DW DiskID, A = value

FileCountImpl:
    STA DSK_POS
    STX DSK_TYPE
    LDA #2
    JSR FetchInline
    LDA #0
    STA DSK_LOADED
    JSR CountCore
    JMP ReturnA

CountCore:
    TSX
    STX DSK_SP
    JSR CheckWritable
    JSR WaitForDriveReadyImpl
    JSR CheckDiskHeader
    JSR GetNumFilesImpl
    LDA #CTRL_STOP
    JSR SetCtrl
    LDX DSK_TYPE
    BEQ @check
    DEX
    BEQ @adjust
    LDA DSK_POS         ; SetFileCount
    JMP @write
@check:
    LDA DSK_COUNT
    CMP DSK_POS
    BCC @tooMany
    LDA DSK_POS
    JMP @write
@adjust:
    LDA DSK_COUNT
    CMP DSK_POS
    BCC @tooMany
    SEC
    SBC DSK_POS
@write:
    STA DSK_POS
    JSR WaitForDriveReadyImpl
    JSR CheckDiskHeader
    LDA DSK_POS
    JSR SetNumFilesImpl
    LDA #CTRL_STOP
    JSR SetCtrl
    LDA #0
    RTS
@tooMany:
    LDA #ERR_COUNT
    JMP DiskError

; ---------------------------------------------------------------------------
; GetDiskInfo: JSR / DW Buffer. Buffer: 10 Disk ID bytes, file count, then
; per file: ID + 8-byte name, then disk size (hi, lo) = sum(sizes) + 261/file.

GetDiskInfoImpl:
    LDA #2
    JSR FetchInline
    LDA #0
    STA DSK_LOADED
    JSR InfoCore
    JMP ReturnA

InfoCore:
    TSX
    STX DSK_SP
    JSR WaitForDriveReadyImpl
    JSR StartXferImpl
    JSR ReadSignature
    LDY #0
-   JSR XferByte
    STA ($00),Y
    INY
    CPY #10
    BNE -
    JSR XferByte
    STA DSK_BOOT
    LDX #30
-   JSR XferByte
    DEX
    BNE -
    JSR EndOfBlockReadImpl
    JSR GetNumFilesImpl
    LDY #10
    LDA DSK_COUNT
    STA ($00),Y
    INY
    STY DSK_TYPE
    LDA #0
    STA DSK_POS         ; running size, lo
    STA DSK_LOADED      ; running size, hi
@file:
    LDA DSK_COUNT
    BEQ @end
    LDA #3
    JSR CheckBlockTypeImpl
    JSR XferByte        ; file number
    LDY DSK_TYPE
    JSR XferByte        ; ID
    STA ($00),Y
    INY
    LDX #8
-   JSR XferByte
    STA ($00),Y
    INY
    DEX
    BNE -
    STY DSK_TYPE
    JSR XferByte        ; address (ignored)
    JSR XferByte
    JSR XferByte
    STA DSK_SIZE
    JSR XferByte
    STA DSK_SIZE+1
    JSR XferByte        ; type
    JSR EndOfBlockReadImpl
    CLC
    LDA DSK_POS
    ADC DSK_SIZE
    STA DSK_POS
    LDA DSK_LOADED
    ADC DSK_SIZE+1
    STA DSK_LOADED
    CLC
    LDA DSK_POS
    ADC #<261
    STA DSK_POS
    LDA DSK_LOADED
    ADC #>261
    STA DSK_LOADED
    LDA #$FF
    STA DSK_MATCH
    JSR LoadDataImpl
    DEC DSK_COUNT
    JMP @file
@end:
    LDY DSK_TYPE
    LDA DSK_LOADED
    STA ($00),Y
    INY
    LDA DSK_POS
    STA ($00),Y
    LDA #CTRL_STOP
    JSR SetCtrl
    LDA #0
    STA DSK_LOADED
    RTS
