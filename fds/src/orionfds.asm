; Orion FDS BIOS - based on FreeDiskSysROM
; Copyright (c) 2018 James Athey
;
; This program is free software: you can redistribute it and/or modify it under
; the terms of the GNU Lesser General Public License version 3 as published by
; the Free Software Foundation.
;
; This program is distributed in the hope that it will be useful, but WITHOUT
; ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS
; FOR A PARTICULAR PURPOSE. See the GNU Lesser General Public License for more
; details.
;
; You should have received a copy of the GNU Lesser General Public License
; along with this program. If not, see <https://www.gnu.org/licenses/>.

; zero-page registers
ZP_PPUCTRL		EQU $FF; value last written to $2000   $80 on reset.
ZP_PPUMASK		EQU $FE; value last written to $2001   $06 on reset
ZP_PPUSCROLL1	EQU $FD; value last written to $2005/1 $00 on reset.
ZP_PPUSCROLL2	EQU $FC; value last written to $2005/2 $00 on reset.
ZP_JOYPAD1		EQU $FB; value last written to $4016   $00 on reset.
ZP_FDSCTRL		EQU $FA; value last written to $4025 $2E on reset.
ZP_EXTCONN		EQU $F9; value last written to $4026 $FF on reset.

; [$0102]/[$0103]: PC action on reset

; PPU registers
PPUCTRL		EQU $2000
PPUMASK		EQU $2001
PPUSTATUS	EQU $2002
OAMADDR		EQU $2003
OAMDATA		EQU $2004
PPUSCROLL	EQU $2005
PPUADDR		EQU $2006
PPUDATA		EQU $2007
OAMDMA		EQU $4014

; undocumented instructions not explicitly supported by asm6f
; TOP (abs)
MACRO TOP address
	DB $0C
	DW #address
ENDM

; Input registers
JOYPAD1 EQU $4016
JOYPAD2 EQU $4017

; FDS registers
IRQLOW		EQU $4020
IRQHIGH		EQU $4021
IRQCTRL		EQU $4022
MASTERIO	EQU $4023
WRITEDATA	EQU $4024
FDSCTRL		EQU $4025
EXTCONNWR	EQU $4026
DISKSTATUS	EQU $4030
READDATA	EQU $4031
DRIVESTATUS	EQU $4032
EXTCONNRD	EQU $4033

; Error codes:
OK EQU $00 ; no error
DISK_NOT_SET EQU $01 ; disk set, ($4032.0) disk not set
POWER_SUPPLY_FAILURE EQU $02 ; battery, ($4033.7) power supply failure
WRITE_PROTECTED EQU $03 ; ($4032.2) disk is write protected
WRONG_MAKER_ID EQU $04 ; Wrong maker ID
WRONG_GAME EQU $05 ; Wrong game
WRONG_GAME_VER EQU $06 ; Wrong game version
WRONG_SIDE_NUM EQU $07 ; a,b side, wrong side number
WRONG_DISK_NUM EQU $08 ; disk no., wrong disk number
WRONG_ADDL_DISK_ID1 EQU $09 ; wrong additional disk ID 1
WRONG_ADDL_DISK_ID2 EQU $0a ; wrong additional disk ID 2
APPROVAL_CHECK_FAILED EQU $20 ; disk trouble, approval check failed
WRONG_SIGNATURE EQU $21 ; disk trouble, '*NINTENDO-HVC*' string in block 1 doesn't match
BLOCK_TYPE_1_EXPECTED EQU $22 ; disk trouble, block type 1 expected
BLOCK_TYPE_2_EXPECTED EQU $23 ; disk trouble, block type 2 expected
BLOCK_TYPE_3_EXPECTED EQU $24 ; disk trouble, block type 3 expected
BLOCK_TYPE_4_EXPECTED EQU $25 ; disk trouble, block type 4 expected
BLOCK_FAILED_CRC EQU $27 ;	disk trouble, ($4030.4) block failed CRC
EOF_READ EQU $28 ; disk trouble, ($4030.6) file ends prematurely during read
EOF_WRITE EQU $29 ; disk trouble, ($4030.6) file ends prematurely during write
DISK_FULL EQU $30 ; disk trouble, ($4032.1) disk is full

MACRO API_ENTRYPOINT address
	IF $ > #address
		ERROR "Previous function overflowed into following public API"
	ELSE
		PAD #address
	ENDIF
ENDM

; Fill with a KIL opcode, so we die immediately if we jump into crazytown
FILLVALUE $72

; Start assembling at the beginning of the FDS ROM area
ORG $E000
DB $00

FontData:
INCLUDE font.asm
INCLUDE delay.asm
INCLUDE ppumask.asm
INCLUDE nmi.asm
INCLUDE irq.asm
INCLUDE disk.asm

INCLUDE vramstructwrite.asm
INCLUDE fetchdirectptr.asm
INCLUDE vrambuffers.asm
INCLUDE vramstrings.asm
INCLUDE getvrambufferbyte.asm
INCLUDE nametable.asm
INCLUDE random.asm

API_ENTRYPOINT $e9c8
SpriteDMA:
	LDA #0
	STA OAMADDR
	LDA #$02
	STA OAMDMA
	RTS

INCLUDE counterlogic.asm
INCLUDE gamepads.asm
INCLUDE vramfill.asm
API_ENTRYPOINT $ead2
MemFill:
	; Start from the high end and count down
	; The address of the start of the last page is just the Y register in the high byte of the pointer and 0 in the low byte
	STY $01
@outerloop:
	LDY #0
	STY $00
@loop:
	STA ($00),Y
	INY
	BNE @loop
	DEC $01 ; work on the next page down
	CPX $01
	BMI @outerloop ; cover the X < $01 case
	BEQ @outerloop ; cover the X == $01 case
	RTS

; Set scroll registers according to values in $FC, $FD and $FF.
; Should typically be called in VBlank after VRAM updates
; Parameters: $FC, $FD, $FF
; Affects: A
API_ENTRYPOINT $eaea
SetScroll:
	LDA PPUSTATUS ; reset PPU's "w" register to 0
	LDA ZP_PPUSCROLL1
	STA PPUSCROLL
	LDA ZP_PPUSCROLL2
	STA PPUSCROLL
	LDA ZP_PPUCTRL
	STA PPUCTRL
	RTS

; The instruction calling this is supposed to be followed by a jump table
; (16-bit pointers little endian, up to 128 pointers). A is the entry # to jump
; to, return address on stack is used to get jump table entries.
; Parameters: A = Jump table entry
; Affects: A, X, Y, $00, $01
API_ENTRYPOINT $eafd
JumpEngine:
	; the top of the stack is 1 less than the address of the table
	SEC   ; to rotate a 1 into the LSB, set the carry
	ROL A ; Each entry is 2 bytes, so multiply A by two to get the offset
	TAY   ; now A is freed up and Y has the offset, which will be useful later
; get the address of the jump table
	PLA ; low byte of the jump table address
	STA $00
	PLA ; high byte of the jump table address
	STA $01
; post-indexed indirect load of the entry in the jump table
	LDA ($00),Y
	TAX
	INY
	LDA ($00),Y
	STX $00
	STA $01
; (indirect) jump!
	JMP ($00)

; Read Family Basic Keyboard expansion
API_ENTRYPOINT $eb13
ReadKeyboard:
	RTS

INCLUDE loadtileset.asm

; Some kind of logic that some games use. (detail is under analysis)
; Parameters: $00-$01 Pointer to structure... ?
; Affects: A, X, Y, $02, $03, $04, $05, $06, $07, $08, $09
API_ENTRYPOINT $ec22
unk_EC22:
	RTS

API_ENTRYPOINT $ee17
StartMotor:
	LDA #CTRL_SCAN
	JMP SetCtrl

PreventPalettePpuAddr:
	LDA #%00000100 ; increment mode flag bit test
	AND ZP_PPUCTRL
	BEQ @incr1
	LDA $02 ; low address byte
	LDY $03 ; high address byte
	LDX $04 ; offset
	BEQ @check ; if the offset is 0, jump straight to the check
@incr32:
	CLC
	ADC #32 ; for (X = $04; X != 0; X--) $02,$03 += 32;
	BCC @nextiter
	INY
@nextiter:
	DEX
	BNE @incr32
	BEQ @check
@incr1:
	LDA $02  ; low address byte
	LDY $03  ; high address byte
	CLC
	ADC $04  ; add length to low address byte
	BCC @check
	INY ; add C to high address byte
@check:
	TYA
	AND #$3F ; we might be in the mirror $7Fxx range instead of $3Fxx
	CMP #$3F ; now check for exactly $3F
	BNE @done
	LDA #0 ; reset PPUADDR to 0 to get it out of the palette area
	STA PPUADDR
	STA PPUADDR
@done:
	RTS

FREE_START:
INCLUDE disk_impl.asm
INCLUDE gfx.asm
INCLUDE boot.asm
FREE_END:

API_ENTRYPOINT $fffa
	DW NMI
	DW RESET
	DW IRQ
