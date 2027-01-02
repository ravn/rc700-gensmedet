; SELECT.COM - RC700 RC791 Line Selector utility
; Version unknown, ca. 1982-83, A/S Regnecentralen
;
; Syntaks: SELECT port function
;   port     = T (terminal) eller P (printer)
;   function = A (linje A), B (linje B), R (release)
;
; Svar: LINE READY / LINE BUSY OR DEVICE OFFLINE / LINE RELEASED / PARAMETER ERROR
;
; Reference: CPM_FOR_RC702_USERS_GUIDE.pdf sec.4.3.10 s. 46
; Assembler: sjasmplus v1.24.1  USE_LUA=0
;
; BIOS-adresser er hardkodet til 56K CP/M-konfiguration (CPMB=DA00H):
;   BIOS_CONOUT  = DA0CH  (standard BIOS CONOUT, offset 0CH fra CPMB)
;   BIOS_WBOOT   = DA03H  (standard BIOS WBOOT,  offset 03H fra CPMB)
;   BIOS_LINSEL  = DA50H  (RC700 BIOS-udvidelse: RC791 line selector,
;                          WBOTE+4DH = WBOTE+BIOS_OFS_WFITR+9 = DA03+4D=DA50H)

	DEVICE NOSLOT64K
	ORG	0100H

; ===== CP/M system =====
CPMB		EQU	0DA00H		; CP/M base (56K konfiguration)
BIOS_WBOOT	EQU	CPMB+003H	; warm boot entry
BIOS_CONOUT	EQU	CPMB+00CH	; console output (C=tegn)
BIOS_LINSEL	EQU	CPMB+050H	; RC791 line selector (A=port, B=funktion)
				; implementeret i rcbios-in-c/bios.c:bios_linsel_body()

; ===== CP/M memory layout =====
CPM_ARG		EQU	0081H		; kommandolinje-argumenter (efter laengdebyte)
STACK_TOP	EQU	0261H		; initial stakpeger (over programdata)

; ===== RC791 port-koder (sendes i A til BIOS_LINSEL) =====
PORT_TERMINAL	EQU	000H		; T = terminal-port
PORT_PRINTER	EQU	001H		; P = printer-port

; ===== RC791 funktionskoder (sendes i B til BIOS_LINSEL) =====
FN_RELEASE	EQU	000H		; R = release linje
FN_LINE_A	EQU	001H		; A = vaelg linje A
FN_LINE_B	EQU	002H		; B = vaelg linje B

; ===== ASCII kontroltegn =====
LF		EQU	00AH		; line feed
CR		EQU	00DH		; carriage return

; ===== BIOS_LINSEL returvaerdi =====
LINSEL_READY	EQU	0FFH		; linje klar

; ===== Entry point =====
MAIN:
	LD	SP,STACK_TOP		; 0100  saet stak
	LD	HL,CPM_ARG		; 0103  HL -> kommandolinje-argumenter
	LD	A,' '			; 0106  A = mellemrum (delimiter for SKIP_SPACES)
	LD	B,080H			; 0108  B = max antal tegn at skippe
	CALL	SKIP_SPACES		; 010A  spring over indledende blanks

; ----- laes port-argument (T eller P) -----
	LD	A,(HL)			; 010D  laes port-tegn
	INC	HL			; 010E  advance
	OR	020H			; 010F  normaliser til lowercase
	CP	't'			; 0111  terminal?
	JP	NZ,.check_printer	; 0113
	LD	D,PORT_TERMINAL		; 0116  D = 0 (terminal)
	JP	GET_FUNCTION		; 0118

.check_printer:
	CP	'p'			; 011B  printer?
	JP	NZ,PARAM_ERROR		; 011D  hverken T/t eller P/p
	LD	D,PORT_PRINTER		; 0120  D = 1 (printer)

; ----- laes funktions-argument (A, B eller R) -----
GET_FUNCTION:
	LD	A,' '			; 0122  spring over mellemrum
	CALL	SKIP_SPACES		; 0124  HL -> funktions-tegn
	LD	A,(HL)			; 0127  laes funktions-tegn
	OR	020H			; 0128  normaliser til lowercase
	CP	'a'			; 012A  linje A?
	JP	NZ,.check_b		; 012C
	LD	E,FN_LINE_A		; 012F  E = 1
	JP	DO_SELECT		; 0131

.check_b:
	CP	'b'			; 0134  linje B?
	JP	NZ,.check_r		; 0136
	LD	E,FN_LINE_B		; 0139  E = 2
	JP	DO_SELECT		; 013B

.check_r:
	CP	'r'			; 013E  release?
	JP	NZ,PARAM_ERROR		; 0140  ukendt funktion
	LD	E,FN_RELEASE		; 0143  E = 0

; ----- kald RC791 line selector -----
DO_SELECT:
	LD	A,D			; 0145  A = port (0=T, 1=P)
	LD	B,E			; 0146  B = funktion (0=R, 1=A, 2=B)
	CALL	BIOS_LINSEL		; 0147  kald BIOS RC791-rutine
	DEC	E			; 014A  test om funktion var RELEASE (E=0 -> -1 -> M)
	JP	M,.released		; 014B  ja -> vis LINE RELEASED
	CP	LINSEL_READY		; 014E  returnerede BIOS 0FFH (klar)?
	JP	NZ,.busy		; 0150  nej -> LINE BUSY

	LD	HL,LINE_READY_MSG	; 0153
	CALL	PRINT_STR		; 0156
	JP	BIOS_WBOOT		; 0159

.busy:
	LD	HL,LINE_BUSY_MSG	; 015C
	CALL	PRINT_STR		; 015F
	JP	BIOS_WBOOT		; 0162

.released:
	LD	HL,LINE_RELEASED_MSG	; 0165
	CALL	PRINT_STR		; 0168
	JP	BIOS_WBOOT		; 016B

; ===== SKIP_SPACES =====
; Spring blanke tegn over i kommandolinjen.
; Entry: A = delimiter-tegn (mellemrum), HL -> aktuel position, B = max tegn
; Exit:  HL -> foerste ikke-blank tegn (B = resterende taeller)
; Fejl:  JP til PARAM_ERROR hvis B loeber toer
SKIP_SPACES:
	CP	(HL)			; 016E  er (HL) lig med A (mellemrum)?
	RET	NZ			; 016F  nej -> returner, HL peger paa ikke-blank
	INC	HL			; 0170  spring blank over
	DEC	B			; 0171  tael ned
	JP	Z,PARAM_ERROR		; 0172  for mange blanke
	JP	SKIP_SPACES		; 0175

; ===== PRINT_STR =====
; Udskriv null-termineret streng via BIOS CONOUT.
; Entry: HL -> streng
PRINT_STR:
	LD	A,(HL)			; 0178  naeste tegn
	OR	A			; 0179  null?
	RET	Z			; 017A  ja -> faerdig
	LD	C,A			; 017B  C = tegn til CONOUT
	CALL	BIOS_CONOUT		; 017C
	INC	HL			; 017F
	JP	PRINT_STR		; 0180

; ===== PARAM_ERROR =====
PARAM_ERROR:
	LD	HL,PARAM_ERROR_MSG	; 0183
	CALL	PRINT_STR		; 0186
	JP	BIOS_WBOOT		; 0189

; ===== Beskeder =====
LINE_BUSY_MSG:
	DB	LF, CR,"LINE BUSY OR DEVICE OFFLINE", LF, CR, 0

PARAM_ERROR_MSG:
	DB	LF, CR,"PARAMETER ERROR", LF, CR, 0

LINE_READY_MSG:
	DB	LF, CR,"LINE READY", LF, CR, 0

LINE_RELEASED_MSG:
	DB	LF, CR,"LINE RELEASED", LF, CR, 0

	DS	020H, 0			; padding til 256 bytes

	SAVEBIN	"rcselect.bin", 0100H, 0100H
