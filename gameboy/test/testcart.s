; Orion GB boot ROM test cart: records the registers it was handed,
; then blanks the screen to white (DMG) / green (CGB) and sets $C010=$AA.
.MEMORYMAP
DEFAULTSLOT 0
SLOT 0 $0000 $4000
SLOT 1 $4000 $4000
.ENDME
.ROMBANKSIZE $4000
.ROMBANKS 2
.BANK 0 SLOT 0
.ORGA $0100
  nop
  jp $0150
.ORGA $0134
.DB "ORIONTEST"
.ORGA $0143
.IFDEF CGB
.DB $80
.ELSE
.DB $00
.ENDIF
.ORGA $0150
  ld ($C000),sp
  ld ($C002),a
  ld a,b
  ld ($C003),a
  ld a,c
  ld ($C004),a
  ld a,d
  ld ($C005),a
  ld a,e
  ld ($C006),a
  ld a,h
  ld ($C007),a
  ld a,l
  ld ($C008),a
  push af
  pop bc
  ld a,c
  ld ($C009),a
- ldh a,($44)
  cp 144
  jr nz,-
  xor a
  ldh ($40),a
.IFDEF CGB
  ld a,$80
  ldh ($68),a
  ld a,$E0
  ldh ($69),a
  ld a,$03
  ldh ($69),a
.ENDIF
  xor a
  ldh ($47),a
  ld a,$91
  ldh ($40),a
  ld a,$AA
  ld ($C010),a
- halt
  nop
  jr -
