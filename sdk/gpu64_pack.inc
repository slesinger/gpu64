;
;      gpu64 -- gpuLoadPack, the program's data file into REU space.
;
;      Included once, wherever the program has room for ~0.8 KB of code and
;      data (it is not part of gpu64_rt.inc, so a program whose main block
;      is full can put it somewhere banked). Needs gpu64.inc and the
;      zero-page pointer SRC from it.
;
;      Copyright (c) 2026 Honza Slesinger
;
;      This program is free software: you can redistribute it and/or modify
;      it under the terms of the GNU General Public License as published by
;      the Free Software Foundation, either version 3 of the License, or
;      (at your option) any later version.
;

; ----------------------------------------------------------------------
; Loading the program's data file.
; ----------------------------------------------------------------------

; The data file sits next to the program, under the same name:
;   original C64 + RAD: SD:RAD_PRG/.../halflife.prg + halflife.reu, on the
;     RAD's SD card. gpu64 reads it straight off the card (LOAD_PACK).
;   C64 Ultimate: <SD or USB>/.../halflife.d64 + halflife.reu, on the C64U.
;     gpu64 cannot reach the C64U's storage. So, the first time, the player
;     loads halflife.reu into the C64U's REU (its file browser), then
;     starts the game; the game finds the file there by its stamp
;     (tools/pack_levels.py writes it), and copies it through C64 RAM onto
;     gpu64's own SD card (PACK_CACHE), which keeps it as SD:CACHE/<name>.
;     Later launches load that copy, whatever the REU holds, until the
;     player loads a new version of the file into the REU. The C64U needs
;     its REU on, as large as the file (16 MB covers everything).
;
;	jsr gpuLoadPack
;	.text "MYGAME.REU"
;	.byte 0
;	bcs failed		; A = why, see below
;
; Carry clear and A = 0 once the file is in. It calls through gpuPackHook
; with A = percent (0-99) and X = what it is doing: GPU_PACK_LOADING
; (gpu64 reading the file), GPU_PACK_COPYING (C64U, first launch: the file
; coming over) or GPU_PACK_SAVING (gpu64 writing its copy to its card).
; Point gpuPackHook+1/+2 at your own display, or leave it alone. The hook
; runs with $01 and the I flag as they were at the JSR.
;
; On failure A is an ERRCODE from LOAD_PACK (original C64: the file is not
; next to the program), or, on a C64U:
;   GPU_PACK_NOT_IN_REU  gpu64 has no copy, and the C64U's REU does not
;                        hold this file (or it held it, but the copy kept
;                        failing): load MYGAME.REU into the REU and restart
;   GPU_PACK_NO_REU      gpu64 has no copy, and the C64U's REU is off
;
; While copying on a C64U it runs with interrupts off and $01 = $35, and
; uses GPU_PACK_STAGE: 4 KB of RAM, by default under the KERNAL at $e000.
; Define GPU_PACK_STAGE before the include to move it; it must not hold
; anything the program still needs. RAM $fffa/$fffb (NMI) is set to an
; RTI. Retries what the bus can lose (two reads that agree, a DONE
; believed only when the next call answers DONE too, a refused command
; sent again); a BUSY means a scene loop is still running from an earlier
; program, so it is stopped (LOOP_STOP) and the call retried.
; Uses SRC only before the first hook call, so a hook may use it (dmText
; does); leaves CLASS = 1, ID_LO = ID_HI = 0.

GPU_PACK_STAGE	:?= $e000
GPU_PACK_LOADING = 0
GPU_PACK_COPYING = 1
GPU_PACK_SAVING	= 2
GPU_PACK_NOT_IN_REU = $f2
GPU_PACK_NO_REU	= $f3

gpcPiece	= GPU_PACK_STAGE		; $1000: one piece of the file
C64U_REU	= $df00		; the C64U's own REU (1764 registers)
GPC_STAMP	= $0f00		; where a data file keeps its stamp

gpuLoadPack
	pla
	sta SRC
	pla
	sta SRC+1
	inc SRC
	bne +
	inc SRC+1
+	ldy #0
-	lda (SRC),y
	beq +
	iny
	bne -
+	sty gplSkip
	lda SRC
	sta gplRA
	lda SRC+1
	sta gplRA+1
	cpy #13
	bcc +
	ldy #0				; over 12: send an empty name, which is refused
+	sty gplLen
	ldx #0				; the name, zero padded, into the record
-	lda #0
	cpx gplLen
	bcs +
	txa
	tay
	lda (SRC),y
+	sta gpcRec,x
	inx
	cpx #12
	bne -
	jsr gpcCache			; C64U: make sure gpu64 has a copy
	bcs gplRet
	lda #0
	sta gplTry
	sta gplDone
gplCall
	lda #1
	sta CLASS
	lda #0
	sta PTR
	tax
-	lda gpcRec,x
	sta DATA
	inx
	cpx #12
	bne -
	lda #15
	sta PTR
	lda #C1_KEY
	sta DATA
	lda #C1_LOAD_PACK
	sta FIRE
	jsr gplErrc
	bne gplErr
	jsr gplRes
	cmp #C1_PACK_DONE
	bne gplPct
	inc gplDone
	lda gplDone
	cmp #2
	bcc gplCall
	lda #0
	clc
	bcc gplRet
gplPct
	ldx #0
	stx gplDone
	stx gplTry
	jsr gpuPackHook			; X = GPU_PACK_LOADING
	jmp gplCall
gplErr
	jsr gplBusy
	ldx #0
	stx gplDone
	inc gplTry
	ldx gplTry
	cpx #4
	bcs +
	jmp gplCall
+	sec
gplRet
	php				; return past the name and its terminator
	pha
	lda gplSkip
	sec
	adc gplRA
	sta gplRA
	bcc +
	inc gplRA+1
+	pla
	plp
	jmp (gplRA)
gpuPackHook
	jmp gplNoHook			; patch gpuPackHook+1/+2 with your own
gplNoHook
	rts

; ERRCODE, believed when two reads agree: the first read after a slice is
; the one the bus misses (C64U bench, 2026-11-28). Z set when it is 0.
gplErrc
	ldx #8
-	lda ERRCODE
	cmp ERRCODE
	beq +
	dex
	bne -
+	cmp #0
	rts
; RESULT, likewise.
gplRes
	ldx #8
-	lda RESULT
	cmp RESULT
	beq +
	dex
	bne -
+	rts
; A = an ERRCODE. A BUSY is a loop left running by the program before (a
; C64U reset does not reach gpu64): stop it. Keeps A.
gplBusy
	cmp #ERR_BUSY
	bne +
	ldx #15
	stx PTR
	ldx #C1_KEY
	stx DATA
	ldx #C1_LOOP_STOP
	stx FIRE
+	rts

; ----------------------------------------------------------------------
; PACK_CACHE: on a C64 Ultimate, make sure gpu64 has a copy of the file.
; Carry clear: LOAD_PACK may go ahead. Carry set: A = why not.
; ----------------------------------------------------------------------
gpcCache
	lda #0
	ldx #9
-	sta gpcArg,x			; QUERY
	dex
	bpl -
	jsr gpcFire
	bcs gpcIsC64			; firmware without PACK_CACHE: a C64's way
	cmp #2
	beq +
gpcIsC64
	clc
	rts
+	php
	pla
	sta gpcP
	sei
	lda $01
	sta gpc01
	lda #$35
	sta $01
	lda #<gpcRti
	sta $fffa
	lda #>gpcRti
	sta $fffb
	lda #2				; a failed copy is started over once
	sta gpcRun
-	jsr gpcUltimate
	bcc gpcOk
	cmp #$f0			; our own verdicts are final
	bcs gpcOk
	dec gpcRun
	bne -
	lda #GPU_PACK_NOT_IN_REU	; the copy kept failing: load it again
	sec
gpcOk	ror gpcCy
	sta gpcE
	lda gpc01
	sta $01
	lda gpcP
	pha
	plp
	lda gpcE
	asl gpcCy
	rts
gpcRti	rti				; NMI while $01 = $35

; The hook, with $01 and I as the program had them. A = %, X = phase.
gpcShow
	pha
	lda gpc01
	sta $01
	lda gpcP
	pha
	plp
	pla
	jsr gpuPackHook
	sei
	lda #$35
	sta $01
	rts

; The C64U's REU: is it on, and does it hold this file (its stamp, with the
; name the program asked for)? Then LOOKUP with the stamp's size and id,
; or with size $FFFFFFFF, "whatever copy gpu64 has".
gpcUltimate
	lda #$ff
	ldx #3
-	sta gpcRec+12,x
	dex
	bpl -
	lda #0
	sta gpcHave			; 0 no REU, 1 an REU, 2 holding this file
	lda #$55			; an REU's address registers read back
	sta C64U_REU+4
	lda #$aa
	sta C64U_REU+5
	lda C64U_REU+4
	cmp #$55
	bne gpcLook
	lda C64U_REU+5
	cmp #$aa
	bne gpcLook
	inc gpcHave
	lda #0
	sta gpcPiece
	lda #<gpcPiece			; REU $000f00 -> gpcPiece, 32 bytes
	sta C64U_REU+2
	lda #>gpcPiece
	sta C64U_REU+3
	lda #<GPC_STAMP
	sta C64U_REU+4
	lda #>GPC_STAMP
	sta C64U_REU+5
	lda #0
	sta C64U_REU+6
	sta C64U_REU+8
	sta C64U_REU+10
	lda #32
	sta C64U_REU+7
	lda #$91			; execute now, REU -> C64
	sta C64U_REU+1
	ldx #3
-	lda gpcPiece,x			; "G64N"
	cmp gpcMagic,x
	bne gpcLook
	dex
	bpl -
	ldx #11
-	lda gpcPiece+4,x		; this program's file, not another's
	cmp gpcRec,x
	bne gpcLook
	dex
	bpl -
	lda gpcPiece+19			; 16 MB and up: not a data file
	bne gpcLook
	ldx #7
-	lda gpcPiece+16,x		; size, id
	sta gpcRec+12,x
	dex
	bpl -
	inc gpcHave
gpcLook
	lda #1				; LOOKUP gpcRec
	ldx #<gpcRec
	ldy #20
	jsr gpcBlob
	bcs gpcFail
	cmp #2
	beq gpcCopy
	cmp #1
	beq gpcGood
	lda #GPU_PACK_NO_REU		; NONE
	ldx gpcHave
	beq gpcFail
	lda #GPU_PACK_NOT_IN_REU
gpcFail
	sec
	rts
gpcGood
	clc
	rts

; MISS: the file, from the C64U's REU, piece by piece.
gpcCopy
	lda #0
	ldx #3
-	sta gpcOff,x
	sta gpcAcc,x
	dex
	bpl -
	sta gpcPct
	lda gpcRec+12			; gpcStep = size / 100
	sta gpcStep
	lda gpcRec+13
	sta gpcStep+1
	lda gpcRec+14
	sta gpcStep+2
	lda #0
	ldx #24
-	asl gpcStep
	rol gpcStep+1
	rol gpcStep+2
	rol a
	cmp #100
	bcc +
	sbc #100
	inc gpcStep
+	dex
	bne -
	lda gpcStep
	ora gpcStep+1
	ora gpcStep+2
	bne gpcNext
	inc gpcStep
gpcNext
	sec				; n = min($1000, size - off)
	ldx #0
	ldy #4
-	lda gpcRec+12,x
	sbc gpcOff,x
	sta gpcN,x
	inx
	dey
	bne -
	lda gpcN+3
	ora gpcN+2
	bne +
	lda gpcN+1
	cmp #$10
	bcc ++
+	lda #0
	sta gpcN
	sta gpcN+2
	sta gpcN+3
	lda #$10
	sta gpcN+1
+	lda #<gpcPiece			; C64U REU [off] -> gpcPiece, n bytes
	sta C64U_REU+2
	lda #>gpcPiece
	sta C64U_REU+3
	lda gpcOff
	sta C64U_REU+4
	sta gpcArg+7
	lda gpcOff+1
	sta C64U_REU+5
	sta gpcArg+8
	lda gpcOff+2
	sta C64U_REU+6
	sta gpcArg+9
	lda gpcN
	sta C64U_REU+7
	sta gpcArg+5
	lda gpcN+1
	sta C64U_REU+8
	sta gpcArg+6
	lda #0
	sta C64U_REU+10
	lda #$91			; execute now, REU -> C64
	sta C64U_REU+1
	lda #0
	sta gpcArg+1
	sta gpcArg+4
	lda #<gpcPiece
	sta gpcArg+2
	lda #>gpcPiece
	sta gpcArg+3
	lda #2				; RECEIVE
	sta gpcArg
	jsr gpcFire
	bcc +
	jmp gpcFail
+
	clc				; off += n, acc += n
	ldx #0
	ldy #4
-	lda gpcOff,x
	adc gpcN,x
	sta gpcOff,x
	inx
	dey
	bne -
	clc
	lda gpcAcc
	adc gpcN
	sta gpcAcc
	lda gpcAcc+1
	adc gpcN+1
	sta gpcAcc+1
	bcc gpcStp
	inc gpcAcc+2
gpcStp	lda gpcAcc			; while acc >= step: acc -= step, % += 1
	cmp gpcStep
	lda gpcAcc+1
	sbc gpcStep+1
	lda gpcAcc+2
	sbc gpcStep+2
	bcc +
	lda gpcAcc
	sbc gpcStep
	sta gpcAcc
	lda gpcAcc+1
	sbc gpcStep+1
	sta gpcAcc+1
	lda gpcAcc+2
	sbc gpcStep+2
	sta gpcAcc+2
	lda gpcPct
	cmp #99
	bcs gpcStp
	inc gpcPct
	bcc gpcStp
+	lda gpcPct
	ldx #GPU_PACK_COPYING
	jsr gpcShow
	ldx #3				; off < size: the next piece
-	lda gpcOff,x
	cmp gpcRec+12,x
	bne +
	dex
	bpl -
+	bcs +
	jmp gpcNext
+	lda #0				; COMMIT until DONE twice running
	sta gpcDone
gpcCommit
	lda #3
	sta gpcArg
	jsr gpcFire
	bcs gpcCx			; (carry set: A = ERRCODE)
	cmp #C1_PACK_DONE
	bne +
	inc gpcDone
	lda gpcDone
	cmp #2
	bcc gpcCommit
	clc
	rts
+	ldx #0
	stx gpcDone
	ldx #GPU_PACK_SAVING
	jsr gpcShow
	jmp gpcCommit
gpcCx	rts

; PACK_CACHE sub-op A on a blob of Y bytes at X (page gpcRec's).
gpcBlob
	sta gpcArg
	stx gpcArg+2
	sty gpcArg+5
	lda #>gpcRec
	sta gpcArg+3
	lda #0
	sta gpcArg+1
	sta gpcArg+4
	sta gpcArg+6
	sta gpcArg+7
	sta gpcArg+8
	sta gpcArg+9
; PACK_CACHE with gpcArg, checked ($D0|10). Carry clear: A = RESULT.
; Carry set: A = ERRCODE after four refusals.
gpcFire
	lda #0
	sta gpcTry
gpcFr	lda #1
	sta CLASS
	lda #0
	sta ID_LO
	sta ID_HI
	sta PTR
	lda #$da ^ 1 ^ C1_PACK_CACHE
	ldx #9
-	eor gpcArg,x
	dex
	bpl -
	pha
	ldx #0
-	lda gpcArg,x
	sta DATA
	inx
	cpx #10
	bne -
	pla
	sta DATA			; the check, then the key
	lda #$da
	sta DATA
	lda #C1_PACK_CACHE
	sta FIRE
	jsr gplErrc
	bne +
	jsr gplRes
	clc
	rts
+	jsr gplBusy
	inc gpcTry
	ldx gpcTry
	cpx #4
	bcc gpcFr
	rts				; (carry set)

gpcMagic	.text "G64N"

gplRA	.word 0				; the JSR's return address
	.cerror <gplRA == $ff, "jmp (gplRA) would cross a page"
gplSkip	.byte 0
gplLen	.byte 0
gplTry	.byte 0
gplDone	.byte 0
gpcRec	.fill 20, 0			; LOOKUP: name, size, id
	.cerror (>gpcRec) != (>(gpcRec + 19)), "gpcRec must not cross a page"
gpcArg	.fill 10, 0
gpcHave	.byte 0
gpcTry	.byte 0
gpcDone	.byte 0
gpcRun	.byte 0
gpcP	.byte 0
gpc01	.byte 0
gpcCy	.byte 0
gpcE	.byte 0
gpcPct	.byte 0
gpcOff	.fill 4, 0
gpcN	.fill 4, 0
gpcAcc	.fill 4, 0
gpcStep	.fill 3, 0
