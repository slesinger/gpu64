; ----------------------------------------------------------------------
; gpu64_port.inc -- the gpu64 register port and the argument-stream order
; check, for the programs in tests/. The testkit includes it; so do the
; standalone bench instruments, which carry their own equates for
; everything else. sdk/gpu64.inc holds the same definitions for programs
; built against the SDK.
;
;      Copyright (c) 2026 Honza Slesinger
;
;      This program is free software: you can redistribute it and/or modify
;      it under the terms of the GNU General Public License as published by
;      the Free Software Foundation, either version 3 of the License, or
;      (at your option) any later version.
;
; ----------------------------------------------------------------------
; The register port: seven registers at $DFD8-$DFDE in IO2, one to write
; and one to read at each address. The REU keeps $DF00-$DF0A.
; ----------------------------------------------------------------------

CLASS    = $dfd8		; W class selector, sticky
STATUS   = $dfd8		; R
DATA     = $dfd9		; W next argument byte: ARG[ptr], then ptr+1
RESULT   = $dfd9		; R
SEQ      = $dfda		; W
SEQACK   = $dfda		; R
FIRE     = $dfdb		; W opcode -- fires the command
ERRCODE  = $dfdb		; R
PTR      = $dfdc		; W stream pointer = n
COUNT    = $dfdc		; R stream pointer
ID_LO    = $dfdd		; RW sticky
ID_HI    = $dfde

;----------------------------------------------------------------------
; Argument staging.
;
; The arguments are a stream. Each write to DATA stores one byte in the
; next ARG slot; FIRE dispatches and puts the stream back at ARG0 with
; every slot cleared. Every opcode reads exactly the byte count its table
; row lists, and FIRE refuses the command with ERR_ARG_COUNT unless all of
; those bytes arrived since the previous FIRE -- so you send every byte
; the opcode reads, every time, ARG0 first. A write the bus drops is then
; caught instead of executing on shifted bytes.
;
; These macros keep the slot number so an argument block still reads top
; to bottom in the reference's order, and they check it: gpuAP is where
; the assembler believes the stream is, and a macro whose slot is not the
; next one stops the build. The check follows the SOURCE, not the run, so:
;
;   #argat n    moves the stream to ARG n at run time (one write to PTR)
;               -- for skipping slots, e.g. straight to a key in ARG15
;   #argsync n  tells the check the stream is at n here, writing nothing
;               -- at a label that is reached with a stream already begun
;
; Every #cmd* macro resets the check to 0, as FIRE resets the stream. A
; bare `sta FIRE` does not -- follow it with #argsync 0.
; ----------------------------------------------------------------------

gpuAP	:= 0

; The assembly-time order check every staging macro makes.
argchk	.macro	off
	.if (\off) != gpuAP
	.error "gpu64: ARG", format("%d", \off), " written out of order -- the stream is at ARG", format("%d", gpuAP), " (use #argat or reorder)"
	.endif
	.endm

argat	.macro	off
	lda #\off
	sta PTR
gpuAP	::= \off
	.endm

argsync	.macro	off
gpuAP	::= \off
	.endm

; Store A, X or Y as ARG n -- for a value computed at run time. The slot
; is checked like every other staging macro; the store goes to DATA.
stad	.macro	off
	#argchk \off
	sta DATA
gpuAP	::= \off + 1
	.endm

stxd	.macro	off
	#argchk \off
	stx DATA
gpuAP	::= \off + 1
	.endm

styd	.macro	off
	#argchk \off
	sty DATA
gpuAP	::= \off + 1
	.endm

; Fire whatever opcode is in A. Same as #cmd, for a computed opcode.
fireop	.macro
	sta FIRE
gpuAP	::= 0
	.endm

; ----------------------------------------------------------------------
; Calling a program's cmd0/cmd1/cmd2 subroutine (A = opcode). It writes
; FIRE, so the stream is back at ARG0 afterwards -- these say so to the
; order check. The testkit's runtime provides all three.
; ----------------------------------------------------------------------
kcmd0	.macro
	jsr cmd0
gpuAP	::= 0
	.endm
kcmd1	.macro
	jsr cmd1
gpuAP	::= 0
	.endm
kcmd2	.macro
	jsr cmd2
gpuAP	::= 0
	.endm
