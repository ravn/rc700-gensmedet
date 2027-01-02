; FORMAT.COM  RC700/RC702 - samlet kildetekst v1.2 og v2.0
; Build: sjasmplus rcformat.asm              -> v1.2 (default)
;        sjasmplus --define=VERSION=20 ...  -> v2.0
; Reverse-engineered from rcbios/sw1711_files/FORMAT.COM
; Assembler: sjasmplus v1.24.1  USE_LUA=0
; Column 40 comment alignment, tab width = 8
;
; ===== Programoversigt =====
;
; Brugerdialog:
;   1. Vis maskine-banner (RC700/RC703/RC855) og versionsnummer.
;   2. Vaelg format-type:  8" SS/SD  |  8" DS/DD  |  5.25" DS/DD mini (auto ved DIP SW1 bit7=1).
;      v2.0 tilfoejer RC703 HD floppy (FORMAT_RC703=20H, 10 sek/spor, 80 cyl), auto-valgt ved MTYPE==3.
;   3. Vaelg drev A eller B.
;   4. Bekraeft "FORMAT DISKETTE IN DRIVE X (Y/N)?".
;   5. Formater, vis sporstaeller (BCD), spoerg om fortsaet (C) eller afslut (T).
;
; Spor-0 specialbehandling (blandet taethed):
;   8"-diske: spor 0 skal vaere IBM 3740-kompatibelt for at ROA375-firmware kan loade CP/M.
;     Side 0 (FMTENT_SSSD):         FM,  26 sek, 128B/sek  - single density
;     Side 1 (FMTENT_DSDD_8IN_T0S1):MFM, 26 sek, 256B/sek  - double density
;   5.25"-diske: tilsvarende krav fra ROA375-firmware.
;     Side 0 (FMTENT_MINI_T0S0):    FM,  16 sek, 128B/sek
;     Side 1 (FMTENT_MINI_T0S1):    MFM, 16 sek, 256B/sek
;   Dataspor (spor 1+): MFM, hhv. 15x512B (8") eller 9x512B (5.25").
;   RC703 HD floppy (v2.0): ingen blandet spor-0, MFM 10x512B direkte fra cylinder 0.
;
; Kommunikation med uPD765 FDC:
;   Statusregister (port 4): polling af RQM (bit7) og DIO (bit6) foer hver byte-overfoersel.
;     RQM=1,DIO=0 (80H): CPU maa skrive til FDC-dataregistret (port 5).
;     RQM=1,DIO=1 (C0H): CPU maa laese fra FDC-dataregistret.
;   FORMAT TRACK-kommando (1 kommando-byte + 5 parametre):
;     Byte 0: 0DH (FM) eller 4DH (MFM) - format-kommando.
;     Byte 1: HD/US = (side<<2)|drev - hvilken side og drev.
;     Byte 2: N - sektor-stoerrelses-kode (0=128B, 1=256B, 2=512B).
;     Byte 3: SC - antal sektorer per spor.
;     Byte 4: GPL - gap 3-laengde.
;     Byte 5: D - fyld-byte (0E5H = CP/M tomt).
;   DMA (Am9517A kanal 1) overfoerer sektortabellen til FDC under FORMAT TRACK:
;     SCx4 bytes: (Cylinder, Head, Record, N) per sektor - definerer sektornumre og raekkefoelge.
;   BIOS WFITR-kald afventer FDC-interrupt efter kommandoen er sendt.
;   Seek/Recalibrate sendes direkte til FDC (SEEK=0FH, RECAL=07H) via FDC_SEEK/FDC_RECAL.

	DEVICE NOSLOT64K

	IFNDEF VERSION
VERSION		EQU	12		; default: v1.2
	ENDIF

; ===== Port equates (from rcbios/src/BIOS.MAC) =====
FDC	EQU	004H			; uPD765 main status register (read-only)
FDD	EQU	005H			; uPD765 data register (read/write)
SW1	EQU	014H			; DIP switch (bit7=1 = mini 5.25" drive present)
DMAMAS	EQU	0FAH			; DMA mask register (Am9517A)
DMAMOD	EQU	0FBH			; DMA mode register (Am9517A)
DMAAD1	EQU	0F2H			; DMA ch1 address lo (Am9517A)
DMAAD1H	EQU	0F3H			; DMA ch1 address hi (Am9517A)
BDOS	EQU	0005H			; BDOS entry point
CTRL_C	EQU	003H			; ^C abort character
LF	EQU	00AH			; line feed
CR	EQU	00DH			; carriage return

; ===== uPD765 main status register bits =====
; Source: rcbios/src/FLOPPY.MAC FLO2/FLO3
FDC_RQM	EQU	080H			; bit 7: Request for Master
FDC_DIO	EQU	040H			; bit 6: Data I/O: 1=FDC->CPU, 0=CPU->FDC
FDC_READY_W	EQU	080H		; RQM=1,DIO=0: CPU may write to FDD
FDC_READY_R	EQU	0C0H		; RQM=1,DIO=1: CPU may read from FDD

; ===== uPD765 command bytes =====
; Bit 6 (MF): 0=FM single density, 1=MFM double density
FDC_MF	EQU	040H			; MFM mode flag
FDC_CMD_RECAL	EQU	007H		; Recalibrate: move head to track 0
FDC_CMD_SEEK	EQU	00FH		; Seek: position head to cylinder N
FDC_CMD_FMT_FM	EQU	00DH		; Format Track FM  (0DH)
FDC_CMD_FMT_MFM	EQU	04DH		; Format Track MFM (0DH|FDC_MF = 4DH)
; FMTENT.CMD + 0DH: 00H+0DH=0DH (FM), 40H+0DH=4DH (MFM)
;
; FORMAT TRACK parameter sequence (5 bytes after command):
;   HD/US=(head<<2)|drive  N=sector_size_code  SC=sectors/track
;   GPL=gap3_length  D=fill_byte(0E5H)
; DMA transfers SC*4 bytes: sector ID table (C,H,R,N per sector)

; ===== BIOS jump table offsets from WBOTE =====
; (BIOS_WBOTE)=(0001H)=WBOTE=CPMB+3. Standard entries 3 bytes each.
; After 17 entries (51B) CPMBOOT.MAC has inline data:
; ADRMOD+WR5A+WR5B+MTYPE(4B)+FD0-FD15(16B)=20B => WFITR at 71=047H
BIOS_WBOTE	EQU	0001H		; address of BIOS warm boot jump table entry (CPMB+3)
BIOS_OFS_HOME	EQU	015H		; XHOME   CPMB+24
BIOS_OFS_SELDSK	EQU	018H		; SELD    CPMB+27
BIOS_OFS_SETTRK	EQU	01BH		; SETT    CPMB+30  (LD B,0 = head 0)
BIOS_OFS_SETDMA	EQU	021H		; SETD    CPMB+36  (DE arg copied to BC)
BIOS_OFS_MTYPE	EQU	033H		; MTYPE   CPMB+54  0=RC700 1=RC850 2=ITT3290 3=RC703
BIOS_OFS_WFITR	EQU	047H		; WFITR   density-switch entry

; ===== BIOS variables and constants =====
; Source: rcbios/src/BIOS.MAC
EXCNT1	EQU	0FFE1H			; floppy motor-off timer (decremented by CTC ISR)
; STACK_TOP beregnes ved programslut: se PROG_END-label ved SAVEBIN
	IF VERSION == 20
MINI_DLY_VAL	EQU	01111H		; 4369: motor-on for RC703 (alle mini-typer)
	ELSE
MINI_DLY_VAL	EQU	00BB8H		; 3000: motor-on for RC700 mini drive
	ENDIF

; ===== Version-afhaengige PAD-bytes (assembler-residual, adskiller v1.2/v2.0) =====
	IF VERSION == 20
BIOS_OFS_RC703_FN EQU	005CH		; ny BIOS-funktion i RC703-BIOS
FORMAT_RC703	EQU	020H		; format-type identifikator for RC703 HD floppy
LASTTRK_HD	EQU	050H		; 80 cylindre (RC703 HD floppy)
PAD_SSSD_1	EQU	00DH
PAD_SSSD_2	EQU	077H
PAD_8IN_1	EQU	0C9H
PAD_8IN_2	EQU	021H
PAD_MINI_1	EQU	03FH
PAD_MINI_2	EQU	00DH
PAD_8INT0_1	EQU	0FFH
PAD_8INT0_2	EQU	0C0H
PAD_5T0S0_1	EQU	002H
PAD_5T0S0_2	EQU	024H
PAD_5T0S1_1	EQU	002H
PAD_5T0S1_2	EQU	050H		; = LASTTRK_HD: LASTTRK for FMTENT_RC703
PAD_RC703_1	EQU	0CDH
PAD_RC703_2	EQU	0BCH
	ELSE
PAD_SSSD_1	EQU	0D6H
PAD_SSSD_2	EQU	001H
PAD_8IN_1	EQU	0F5H
PAD_8IN_2	EQU	07EH
PAD_MINI_1	EQU	0B1H
PAD_MINI_2	EQU	01FH
PAD_8INT0_1	EQU	036H
PAD_8INT0_2	EQU	001H
PAD_5T0S0_1	EQU	0CDH
PAD_5T0S0_2	EQU	090H
PAD_5T0S1_1	EQU	0CDH
PAD_5T0S1_2	EQU	090H		; ubrugt padding i v1.2
	ENDIF

; ===== Format table structure =====
; Entry[-1]=LAST_CYLINDER; entry[7] of type N = LAST_CYLINDER for type N+8.
; BIOS_CALL ofs - kald BIOS jump-table entry via WBOTE-offset
	MACRO BIOS_CALL ofs
	LD	HL,(BIOS_WBOTE)
	LD	DE,ofs
	ADD	HL,DE
	JP	(HL)

	ENDM

; BIOS_CALL_H0 ofs - som BIOS_CALL men med LD B,0 (head=0) foer JP
	MACRO BIOS_CALL_H0 ofs
	LD	HL,(BIOS_WBOTE)
	LD	DE,ofs
	ADD	HL,DE
	LD	B,000H			; head=0
	JP	(HL)

	ENDM

; BIOS_CALL_DE ofs - som BIOS_CALL men kopierer DE->BC som argument
	MACRO BIOS_CALL_DE ofs
	LD	HL,(BIOS_WBOTE)
	LD	B,D			; DE arg -> BC
	LD	C,E
	LD	DE,ofs
	ADD	HL,DE
	JP	(HL)

	ENDM


; ===== FDC FORMAT TRACK parametre =====
FMT_FM		EQU	000H		; CMD base: FM single density
FMT_MFM		EQU	040H		; CMD base: MFM double density
FMT_N0		EQU	0		; N=0: 128 bytes/sector
FMT_N1		EQU	1		; N=1: 256 bytes/sector
FMT_N2		EQU	2		; N=2: 512 bytes/sector
FMT_GPL_FM	EQU	01BH		; gap 3 for FM tracks
FMT_GPL_MFM	EQU	054H		; gap 3 for MFM data tracks
FMT_GPL_T0S1	EQU	036H		; gap 3 for MFM track 0 side 1
FMT_FILL	EQU	0E5H		; CP/M empty sector fill byte
LASTTRK_8IN	EQU	04DH		; 77 cylinders (8" drives)
LASTTRK_5IN	EQU	024H		; 36 cylinders (5.25" mini)

	STRUCT FMTENT
CMD		DB	0		; FDC cmd base: 00H=FM (+0DH->0DH), 40H=MFM (+0DH->4DH)
SECTOR_N	DB	0		; sector size code (0=128B, 1=256B, 2=512B)
SECTORS		DB	0		; sectors per track
GAP3		DB	0		; gap 3 length
FILL		DB	0		; fill byte (0E5H = CP/M empty)
PAD1		DB	0
PAD2		DB	0
LASTTRK_NEXT	DB	0		; dual-use: padding AND LAST_CYLINDER for next entry type
	ENDS

; FORMAT_TYPE: byte-offset ind i format-tabellen fra FMTENT_SSSD.
; Offset = indeks * SIZEOF(FMTENT) = indeks * 8.
; FORMAT_TYPE-vaerdien, byte-offsets og entry-labels er alle den samme stoerrelse.
FORMAT_SSSD		EQU	0	; indeks 0, offset  0
FORMAT_DSDD_8IN		EQU	FMTENT_DSDD_8IN-FMTENT_SSSD	; indeks 1, offset  8
FORMAT_MINI		EQU	FMTENT_MINI-FMTENT_SSSD	; indeks 2, offset 16
	IF VERSION == 20
; FORMAT_RC703 defineres via PAD-blokken ovenfor (forward-reference til FMTENT_RC703)
	ENDIF

	ORG	0100H

; ===== Entry point =====
	JP	MAIN			; 0100H

; ===== Variables (0103H-010FH) =====
	IF VERSION == 20
MTYPE:		DB	0		; maskine-type: 0=RC700 1=RC850 2=ITT 3=RC703
	ENDIF
TRKHI_BCD:	DB	0		; track counter hundreds BCD
TRKLO_BCD:	DB	0		; track counter tens+units BCD
	DB	0			; 0105 unused
CURRENT_SIDE:	DB	0		; current side (0 or 1)
FORMAT_TYPE:	DB	8		; format type: 0=SSSD  8=DSDD-8"  10H=DSDD-5.25"
	DB	0			; high byte of FORMAT_TYPE word (LD HL,(FORMAT_TYPE) reads 2 bytes)
DRIVE_NUM:	DB	0		; drive select (0=A, 1=B)
FIRST_DATA_CYL:	DB	0		; sides flag: 0=SS, 1=DS (also = first data cylinder)
LAST_CYLINDER:	DB	0		; last cylinder (loaded from format table at runtime)
CURRENT_CYL:	DB	0		; current cylinder
DOUBLE_SIDED:	DB	1		; double-sided flag (init=1, overwritten at runtime)
SECTOR_SIZE_N:	DB	0		; FDC N parameter (sector size code)
	IF VERSION == 20
SECTORS_PER_TRK:	DB	26	; init irrelevant (overwritten at runtime); v2.0: assembler-fill
	ELSE
SECTORS_PER_TRK:	DB	21	; init irrelevant (overwritten at runtime); v1.2: assembler-fill
	ENDIF

; ===== DMA workspace (0110H-0113H) =====
; Set at runtime by DMA_SETUP: DMA_ADDRESS<-SECTOR_ID_TABLE, DMA_BYTE_COUNT<-SECTORS_PER_TRK*4
	IF VERSION == 20
DMA_ADDRESS:	DB	26,26		; init irrelevant; v2.0: assembler-fill (1AH,1AH)
	ELSE
DMA_ADDRESS:	DB	254,32		; init irrelevant; v1.2: assembler-fill (FEH,20H)
	ENDIF
DMA_BYTE_COUNT:	DB	0,0		; DMA byte count (set to SECTORS_PER_TRK*4 at runtime)

; ===== Sector ID table buffer (SECTOR_ID_TABLE, 0114H-0193H = 128 bytes) =====
; Initial content irrelevant - overwritten at runtime. v1.2: assembler-residual, v2.0: ^Z-fill.
SECTOR_ID_TABLE:
	IF VERSION == 20
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	26,26,26,26,26,26,26,26
	DB	33,52,2,190,200,119,95,14
	DB	14,205,5,0,201,35,126,254
	DB	32,202,184,12,222,65,201,58
	DB	52,2,201,126,205,222,14,126
	DB	35,254,13,194,188,12,62,10
	DB	205,222,14,201,17,92,0,6
	ELSE
	DB	12,62,1,201,58,89,21,254
	DB	44,202,101,12,1,92,3,205
	DB	210,4,62,1,201,195,140,10
	DB	201,33,172,21,112,43,113,42
	DB	171,21,126,254,58,202,137,12
	DB	42,171,21,78,205,144,4,42
	DB	171,21,35,34,171,21,195,111
	DB	12,14,58,205,144,4,201,33
	DB	174,21,112,43,113,33,16,39
	DB	34,177,21,33,176,21,54,0
	DB	62,0,17,177,21,205,234,20
	DB	181,202,252,12,42,173,21,235
	DB	42,177,21,205,127,20,123,50
	DB	175,21,42,173,21,235,205,129
	DB	20,34,173,21,80,89,33,10
	DB	0,205,127,20,235,34,177,21
	ENDIF

	DB	77			; 0194H  LAST_CYLINDER for 8" SS/SD: 77 cylinders

; ===== Format tables (0195H-01C3H) =====
; FMTENT_MINI_T0S1: 7 bytes only - LTRKN overlaps first byte of MAIN.

; 0195  8" SS/SD      FM  N=0(128B) SC=26 GPL=1BH  LTRKN=77
FMTENT_SSSD	FMTENT {FMT_FM,FMT_N0,26,FMT_GPL_FM,FMT_FILL,PAD_SSSD_1,PAD_SSSD_2,LASTTRK_8IN}

; 019D  8" DS/DD      MFM N=2(512B) SC=15 GPL=54H  LTRKN=36
FMTENT_DSDD_8IN	FMTENT {FMT_MFM,FMT_N2,15,FMT_GPL_MFM,FMT_FILL,PAD_8IN_1,PAD_8IN_2,LASTTRK_5IN}

; 01A5  5.25" DS/DD   MFM N=2(512B) SC=9  GPL=54H
FMTENT_MINI	FMTENT {FMT_MFM,FMT_N2,9,FMT_GPL_MFM,FMT_FILL,PAD_MINI_1,PAD_MINI_2,LASTTRK_8IN}

; 01AD  8" trk0 s1    MFM N=1(256B) SC=26 GPL=36H
FMTENT_DSDD_8IN_T0S1	FMTENT {FMT_MFM,FMT_N1,26,FMT_GPL_T0S1,FMT_FILL,PAD_8INT0_1,PAD_8INT0_2,LASTTRK_5IN}

; v1.2 01B5 / v2.0 01B6  5.25" trk0 s0 FM  N=0(128B) SC=16 GPL=1BH
; v2.0: 7 bytes (no LTRKN) - FMTENT_MINI_T0S1.CMD (FMT_MFM=40H) overlapper LTRKN-position
; v1.2: 8 bytes             - LTRKN=LASTTRK_5IN=24H
	IF VERSION == 20
FMTENT_MINI_T0S0:
	DB	FMT_FM,FMT_N0,16,FMT_GPL_FM,FMT_FILL,PAD_5T0S0_1,PAD_5T0S0_2
	ELSE
FMTENT_MINI_T0S0	FMTENT {FMT_FM,FMT_N0,16,FMT_GPL_FM,FMT_FILL,PAD_5T0S0_1,PAD_5T0S0_2,LASTTRK_5IN}
	ENDIF

; v1.2 01BD / v2.0 01BD  5.25" trk0 s1 MFM N=1(256B) SC=16 GPL=36H (7 bytes)
FMTENT_MINI_T0S1:
	DB	FMT_MFM,FMT_N1,16,FMT_GPL_T0S1,FMT_FILL,PAD_5T0S1_1,PAD_5T0S1_2
						; v2.0: PAD_5T0S1_2=50H = LASTTRK_HD for FMTENT_RC703

	IF VERSION == 20
; 01C4  RC703 HD floppy  MFM N=2(512B) SC=10 GPL=0CH  (7 bytes, LTRKN overlapper MAIN)
; CMD=FMT_MFM overlapper FMTENT_MINI_T0S1 LTRKN-position; LASTTRK=PAD_5T0S1_2=50H=80
FMTENT_RC703:
	DB	FMT_MFM,FMT_N2,10,00CH,FMT_FILL,PAD_RC703_1,PAD_RC703_2
	ENDIF

; ===== CODE (01C4H) =====

; Initialiser stak og patch BIOS_WFITR med adressen paa WFITR-indgangen.
; Laes MTYPE for at vaelge maskine-banner (RC700 eller RC855).
MAIN:
	LD	SP,STACK_TOP		; 01C4
; Patch BIOS_WFITR+1 med den aktuelle WFITR-adresse (WBOTE+offset).
	LD	HL,(00001H)		; 01C7
	LD	DE,BIOS_OFS_WFITR	; 01CA
	ADD	HL,DE			; 01CD
	LD	(BIOS_WFITR+1),HL	; 01CE
; Laes MTYPE fra BIOS-datatabellen: 0=RC700, ellers RC855.
	LD	HL,(00001H)		; 01D1
	LD	DE,BIOS_OFS_MTYPE	; 01D4
	ADD	HL,DE			; 01D7
	LD	A,(HL)			; 01D8  A = MTYPE
	IF VERSION == 20
	LD	(MTYPE),A		; gem MTYPE for brug i SEL_DSDD_MINI og format-dispatch
	ENDIF
	LD	DE,S_BANNER_RC700	; "RC700 $"
	AND	A			; MTYPE == 0?
	JP	Z,.print_banner		; ja -> RC700
	IF VERSION == 20
	LD	DE,S_BANNER_RC703	; "RC703 $"
	CP	003H			; MTYPE == 3 (RC703)?
	JP	Z,.print_banner		; ja -> RC703

	ENDIF
	LD	DE,S_BANNER_RC855	; "RC855 $"
.print_banner:
	CALL	BDOS_PUTS		; 01E3
	LD	DE,S_FORMAT_HDR		; 01E6  "FORMAT UTILITY VERSION 1.2   82.03.03$"
	CALL	BDOS_PUTS		; 01E9
	IN	A,(SW1)			; 01EC  read DIP switch
	AND	080H			; 01EE  bit7: mini 5.25" drive?
	JP	NZ,SEL_DSDD_MINI	; 01F0  yes -> auto-select DS/DD mini
ASK_FORMAT_TYPE:
	LD	DE,S_FMT_TYPE		; 01F3  "FORMAT:  1=SS/SD  2=DS/DD  TYPE (1,2) ?  $"
	CALL	BDOS_PUTS		; 01F6
	CALL	BDOS_GETC		; 01F9
	CP	CTRL_C			; 01FC  ^C
	JP	Z,0			; 01FE  abort -> warm boot
	CP	'1'			; 0201  "1" = SS/SD
	JP	Z,.sel_sssd		; 0203  -> select SS/SD
	CP	'2'			; 0206  "2" = DS/DD
	JP	Z,.sel_dsdd_8in		; 0208  -> select DS/DD
	JP	ASK_FORMAT_TYPE		; 020B  invalid -> retry

.sel_sssd:
	XOR	A			; = LD A,0  020E  FORMAT_TYPE=0
	LD	(FORMAT_TYPE),A		; 020F  8" SS/SD selected
	LD	(DOUBLE_SIDED),A	; 0212  single sided
	JP	ASK_DRIVE		; 0215

.sel_dsdd_8in:
	LD	A,FORMAT_DSDD_8IN	; 0218  8" DS/DD
	LD	(FORMAT_TYPE),A		; 021A  gem valg
	JP	ASK_DRIVE		; 021D

SEL_DSDD_MINI:
	IF VERSION == 20
	LD	A,FORMAT_RC703		; v2.0: RC703 HD floppy auto-valg
	LD	(FORMAT_TYPE),A
	LD	A,(MTYPE)		; RC700 (MTYPE=0) bruger standard mini-format
	CP	000H
	JP	NZ,ASK_DRIVE		; RC703/RC850 -> brug FORMAT_RC703
	ENDIF
	LD	A,FORMAT_MINI		; RC700/v1.2: standard 5.25" DS/DD mini
	LD	(FORMAT_TYPE),A
	JP	ASK_DRIVE


ASK_DRIVE:
	LD	DE,S_SEL_DRIVE		; 0228  "SELECT DRIVE  (A/B) ?  $"
	CALL	BDOS_PUTS		; 022B
	CALL	BDOS_GETC		; 022E
	CP	CTRL_C			; 0231  ^C
	JP	Z,0			; 0233  abort -> warm boot
	IF VERSION == 20
	AND	05FH			; uppercase (v2.0)
	ELSE
	AND	0DFH			; 0236  uppercase
	ENDIF
	LD	(DRIVE_CH),A		; store for drive prompt string
	LD	C,000H			; 023B  C = drive number = 0
	CP	'A'			; 023D  "A" = drive A
	JP	Z,.store_drive		; 023F  -> C=0, drive A
	INC	C			; 0242  C = drive number = 1
	CP	'B'			; 0243  "B" = drive B
	JP	Z,.store_drive		; 0245  -> C=1, drive B
	JP	ASK_DRIVE		; 0248  invalid -> retry

.store_drive:
	LD	A,C			; 024B  A = drevnummer
	LD	(DRIVE_NUM),A		; 024C  gem drev
WAIT_RETURN_KEY:
	LD	DE,S_INSERT		; 024F  "INSERT DISK AND TYPE <RETURN>$"
	CALL	BDOS_PUTS		; 0252
	CALL	BDOS_GETC		; 0255
	CP	CTRL_C			; 0258  ^C
	JP	Z,0			; 025A  abort
	CP	CR			; 025D  Enter/Return?
	JP	NZ,WAIT_RETURN_KEY	; 025F  no -> wait
ASK_YN:
	LD	DE,S_FMT_DRIVE		; 0262  "FORMAT DISKETTE IN DRIVE X (Y/N) ? $"
	CALL	BDOS_PUTS		; 0265
	CALL	BDOS_GETC		; 0268
	CP	CTRL_C			; 026B  ^C
	JP	Z,0			; 026D  abort
	IF VERSION == 20
	AND	05FH			; uppercase (v2.0)
	ELSE
	AND	0DFH			; 0270  uppercase
	ENDIF
	CP	'N'			; "N" = no
	JP	Z,TERMINATE		; 0274  -> insert CP/M disk + exit
	CP	'Y'			; 0277  "Y" = yes
	JP	Z,DO_FORMAT		; 0279  -> begin format
	JP	ASK_YN			; 027C  invalid -> retry

; Formatering bekraeftet. Nulstil taeller, vaelg drev, hjem til spor 0.
; Check DIP-switch: 5.25" drev kraever forlaenget motor-on tid.
DO_FORMAT:
	LD	DE,S_TRKCOUNT		; 027F  "NUMBER OF FORMATTED TRACKS 000$"
	CALL	BDOS_PUTS		; 0282
	XOR	A			; 0285  = LD A,0
	LD	(TRKLO_BCD),A		; 0286  nulstil BCD-taeller lo
	LD	(TRKHI_BCD),A		; 0289  nulstil BCD-taeller hi
	LD	A,(DRIVE_NUM)		; 028C  A = drev
	LD	C,A			; 028F  C = drev (arg til SELDSK)
	CALL	BIOS_SELDSK		; 0290
	CALL	BIOS_HOME		; 0293
	IN	A,(SW1)			; 0296  read DIP switch
	AND	080H			; 0298  bit7: 1=5.25" mini drive, 0=8" maxi drive
	JP	Z,.format_dispatch	; 8" drive -> no extra delay
	IF VERSION == 20
	LD	A,(MTYPE)		; RC700/RC703 = forlaenget motor-tid
	CP	000H			; RC700?
	JP	Z,.set_mini_delay
	CP	003H			; RC703?
	JP	Z,.set_mini_delay
	LD	A,001H			; RC850/ITT: kald maskinspecifik BIOS-fn
	CALL	BIOS_RC703_FN
	LD	A,001H
	OUT	(SW1),A
	JP	P,.format_dispatch
.set_mini_delay:
	ENDIF
	LD	HL,MINI_DLY_VAL		; 5.25": extend motor-on timer
	LD	(EXCNT1),HL		; EXCNT1 <- delay ticks
; Vaelg formateringssti baseret paa FORMAT_TYPE.
; SS/SD: ingen spor-0-specialbehandling, gaa direkte til datalaesning.
; DS/DD: formater spor 0 separat (blandet taethed) foer dataspor.
.format_dispatch:
	LD	A,(FORMAT_TYPE)		; 02A3  A = format-type
	CP	FORMAT_DSDD_8IN		; 02A6  8" DS/DD?
	JP	Z,.fmt_maxi_track0	; 02A8
	CP	FORMAT_MINI		; 5.25" mini?
	JP	Z,.fmt_mini_track0
	IF VERSION == 20
	CP	FORMAT_RC703		; RC703 HD floppy?
	JP	Z,.fmt_rc703

	ENDIF
	LD	A,000H			; SS/SD: foerste dataspor = 0
	LD	(FIRST_DATA_CYL),A	; 02B2
	LD	DE,FMTENT_SSSD		; 02B5  tabel-base
	LD	HL,(FORMAT_TYPE)	; 02B8  HL = offset fra FORMAT_TYPE
	ADD	HL,DE			; 02BB  HL = format-entry
	JP	.load_fmt_params	; 02BC

; Spor 0 for 5.25" DS/DD mini: blandet taethed.
; Side 0: FM 16 sek 128B (FMTENT_MINI_T0S0)
; Side 1: MFM 16 sek 256B (FMTENT_MINI_T0S1)
.fmt_mini_track0:
	LD	A,000H			; 02BF  cylinder 0, side 0
	LD	(CURRENT_CYL),A		; 02C1
	LD	(CURRENT_SIDE),A	; 02C4
	LD	C,000H			; 02C7  C = spor 0
	CALL	BIOS_SETTRK		; 02C9
	CALL	SEEK_TRK		; 02CC
	LD	HL,FMTENT_MINI_T0S0	; 02CF  FM-entry
	CALL	BUILD_SECTAB		; 02D2
	CALL	FDC_FORMAT_TRK		; 02D5
	CALL	CHECK_RESULT		; 02D8
	LD	A,001H			; 02DB  side 1
	LD	(CURRENT_SIDE),A	; 02DD
	LD	C,000H			; 02E0  stadig spor 0
	CALL	BIOS_SETTRK		; 02E2
	CALL	SEEK_TRK		; 02E5
	LD	HL,FMTENT_MINI_T0S1	; 02E8  MFM-entry
	CALL	BUILD_SECTAB		; 02EB
	CALL	FDC_FORMAT_TRK		; 02EE
	CALL	CHECK_RESULT		; 02F1
	CALL	UPDATE_COUNTER		; 02F4
	JP	.fmt_track1_onwards	; 02F7

	IF VERSION == 20
; RC703 HD floppy: ingen blandet spor-0 taethed - formater direkte fra cylinder 0.
.fmt_rc703:
	LD	A,000H			; foerste dataspor = cylinder 0
	LD	(FIRST_DATA_CYL),A
	LD	HL,FMTENT_RC703
	JP	.load_fmt_params

	ENDIF
; Spor 0 for 8" DS/DD maxi: blandet taethed (IBM 3740-kompatibel).
; Side 0: FM 26 sek 128B (FMTENT_SSSD)
; Side 1: MFM 26 sek 256B (FMTENT_DSDD_8IN_T0S1)
.fmt_maxi_track0:
	LD	A,000H			; 02FA  cylinder 0, side 0
	LD	(CURRENT_CYL),A		; 02FC
	LD	(CURRENT_SIDE),A	; 02FF
	LD	C,000H			; 0302  C = spor 0
	CALL	BIOS_SETTRK		; 0304
	CALL	SEEK_TRK		; 0307
	LD	HL,FMTENT_SSSD		; 030A  FM-entry (IBM 3740)
	CALL	BUILD_SECTAB		; 030D
	CALL	FDC_FORMAT_TRK		; 0310
	CALL	CHECK_RESULT		; 0313
	
	LD	A,001H			; 0316  side 1
	LD	(CURRENT_SIDE),A	; 0318
	LD	C,000H			; 031B  stadig spor 0
	CALL	BIOS_SETTRK		; 031D
	CALL	SEEK_TRK		; 0320
	LD	HL,FMTENT_DSDD_8IN_T0S1	; 0323  MFM-entry
	CALL	BUILD_SECTAB		; 0326
	CALL	FDC_FORMAT_TRK		; 0329
	CALL	CHECK_RESULT		; 032C
	CALL	UPDATE_COUNTER		; 032F
; Dataspor (spor 1 og frem). Saet FIRST_DATA_CYL=1 (foerste dataspor = cylinder 1
; for DS, cylinder 0 for SS). Beregn format-entry fra FORMAT_TYPE-offset.
.fmt_track1_onwards:
	LD	A,001H			; 0332  DS: dataspor starter ved cyl 1
	LD	(FIRST_DATA_CYL),A	; 0334
	LD	DE,FMTENT_SSSD		; 0337  tabel-base
	LD	HL,(FORMAT_TYPE)	; 033A  HL = offset
	ADD	HL,DE			; 033D  HL = format-entry
; Indlaes format-parametre: CURRENT_CYL fra FIRST_DATA_CYL, LAST_CYLINDER fra entry[-1].
.load_fmt_params:
	LD	A,(FIRST_DATA_CYL)	; 033E  foerste dataspor
	LD	(CURRENT_CYL),A		; 0341  CURRENT_CYL = startcylinder
	DEC	HL			; 0344  entry[-1] = LAST_CYLINDER
	LD	A,(HL)			; 0345
	LD	(LAST_CYLINDER),A	; 0346
	INC	HL			; 0349  HL tilbage til entry
; Formater en cylinder (begge sider for DS).
; Seek -> byg sektortabel -> FDC FORMAT TRACK -> check resultat -> opdater taeller.
.format_track_loop:
	PUSH	HL			; 034A  gem format-entry ptr
	LD	A,(CURRENT_CYL)		; 034B  A = cylinder
	LD	C,A			; 034E  C = cylinder (arg til SETTRK)
	CALL	BIOS_SETTRK		; 034F
	CALL	SEEK_TRK		; 0352
	LD	A,000H			; 0355  formater side 0 foerst
	LD	(CURRENT_SIDE),A	; 0357
	POP	HL			; 035A  genhent entry ptr
	CALL	BUILD_SECTAB		; 035B
	CALL	FDC_FORMAT_TRK		; 035E
	CALL	CHECK_RESULT		; 0361
	CALL	UPDATE_COUNTER		; 0364
	LD	A,(DOUBLE_SIDED)	; 0367  A = DS-flag
	CP	000H			; 036A  enkeltsidet?
	JP	Z,.next_cylinder	; 036C  ja -> spring side 1 over
	LD	A,001H			; 036F  formater side 1
	LD	(CURRENT_SIDE),A	; 0371
	CALL	SEEK_TRK		; 0374
	CALL	BUILD_SECTAB		; 0377
	CALL	FDC_FORMAT_TRK		; 037A
	CALL	CHECK_RESULT		; 037D
; Avancer CURRENT_CYL. Slut naar CURRENT_CYL >= LAST_CYLINDER.
.next_cylinder:
	LD	A,(LAST_CYLINDER)	; 0380  B = sidste cylinder
	LD	B,A			; 0383
	LD	A,(CURRENT_CYL)		; 0384  A = aktuel cylinder
	INC	A			; 0387  A = naeste
	CP	B			; 0388  naeste >= sidste?
	LD	(CURRENT_CYL),A		; 0389  gem CURRENT_CYL (flags bevares)
	JP	P,.format_complete	; 038C  ja -> faerdig
	JP	.format_track_loop	; 038F  nej -> fortsaet

.format_complete:
	LD	DE,S_COMPLETED		; 0392  "FORMAT COMPLETED$"
	CALL	BDOS_PUTS		; 0395
	JP	ASK_CONTINUE		; 0398

; Byg sektortabel i SECTOR_ID_TABLE til brug af FDC FORMAT TRACK-kommandoen.
; Hvert element: 4 bytes (C=cylinder, H=side, R=sektornummer, N=stoerrelse).
; Saetter DMA-adressen til SECTOR_ID_TABLE og programmerer DMA-controlleren.
BUILD_SECTAB:
	PUSH	HL			; 039B  gem entry ptr
	LD	DE,SECTOR_ID_TABLE	; 039C  DMA-destination = SECTOR_ID_TABLE
	CALL	BIOS_SETDMA		; 039F
	POP	HL			; 03A2
	PUSH	HL			; 03A3  gem igen
	INC	HL			; 03A4  HL -> entry.N
	LD	A,(HL)			; 03A5  A = N
	LD	(SECTOR_SIZE_N),A	; 03A6
	INC	HL			; 03A9  HL -> entry.SC
	LD	A,(HL)			; 03AA  A = SC
	LD	(SECTORS_PER_TRK),A	; 03AB
	LD	HL,SECTOR_ID_TABLE	; 03AE  HL -> sektortabel
	LD	B,000H			; 03B1  B = sektor-taeller
; Udfyld sektortabel: en post per sektor (Cylinder, Head, Record, N-size)
.sector_loop:
	INC	B			; 03B3  B = Record (sektornummer 1..SC)
	LD	A,(CURRENT_CYL)		; 03B4  A = Cylinder
	LD	(HL),A			; 03B7  gem Cylinder
	INC	HL			; 03B8
	LD	A,(CURRENT_SIDE)	; 03B9  A = Head (side)
	LD	(HL),A			; 03BC  gem Head
	INC	HL			; 03BD
	LD	(HL),B			; 03BE  gem Record
	INC	HL			; 03BF
	LD	A,(SECTOR_SIZE_N)	; 03C0  A = N-size (0=128B 1=256B 2=512B)
	LD	(HL),A			; 03C3  gem N-size
	INC	HL			; 03C4
	LD	A,(SECTORS_PER_TRK)	; 03C5  A = SC (sektorer per spor)
	CP	B			; 03C8  alle sektorer udfyldt?
	JP	NZ,.sector_loop		; 03C9  nej -> naeste
	OR	A			; 03CC  ryd carry inden RLCA
; DMA_BYTE_COUNT = SECTORS_PER_TRK * 4 bytes (4 bytes per sektor-ID)
	LD	A,(SECTORS_PER_TRK)	; 03CD
	RLCA				; 03D0  * 2
	RLCA				; 03D1  * 4
	LD	(DMA_BYTE_COUNT),A	; 03D2  byte-antal for DMA
	CALL	DMA_SETUP		; 03D5
	POP	HL			; 03D8
	RET				; 03D9

; Program DMA-kanal 1 til at overfoere sektortabellen (SECTOR_ID_TABLE) til FDC
; under FORMAT TRACK-kommandoen. DMA koerer fra SECTOR_ID_TABLE i hukommelsen.
DMA_SETUP:
	DI				; 03DA
	LD	A,005H			; 03DB  mask kanal 1
	OUT	(DMAMAS),A		; 03DD
	LD	A,049H			; 03DF  mode: ch1 laes fra hukommelse
	OUT	(DMAMOD),A		; 03E1
	OUT	(0FCH),A		; 03E3  nulstil flip-flop
	LD	HL,SECTOR_ID_TABLE	; 03E5  DMA-adresse = SECTOR_ID_TABLE
	LD	(DMA_ADDRESS),HL	; 03E8
	LD	A,(DMA_ADDRESS)		; 03EB  lo-byte
	OUT	(DMAAD1),A		; 03EE
	LD	DE,DMA_ADDRESS		; 03F0
	INC	DE			; 03F3  -> hi-byte
	LD	A,(DE)			; 03F4
	OUT	(DMAAD1),A		; 03F5  hi-byte
	LD	A,(DMA_BYTE_COUNT)	; 03F7  byte-antal lo
	OUT	(DMAAD1H),A		; 03FA
	LD	DE,DMA_BYTE_COUNT	; 03FC
	INC	DE			; 03FF  -> hi-byte
	LD	A,(DE)			; 0400
	OUT	(DMAAD1H),A		; 0401  byte-antal hi
	LD	A,001H			; 0403  unmask kanal 1
	OUT	(DMAMAS),A		; 0405
	EI				; 0407
	RET				; 0408

; Send FDC FORMAT TRACK-kommando med parametre fra format-entry (HL):
;   cmd+MF, HD/US=(side<<2)|drive, N, SC, GPL, D
; DMA sender derefter sektortabellen (SC*4 bytes) til FDC.
FDC_FORMAT_TRK:
	DI				; 0409
	PUSH	HL			; 040A  gem entry ptr
	CALL	FDC_WAIT		; 040B
	LD	A,(HL)			; 040E  A = CMD base (FM/MFM)
	ADD	A,FDC_CMD_FMT_FM	; 040F  + 0DH = FORMAT TRACK
	OUT	(FDD),A			; 0411  send cmd
	CALL	FDC_WAIT		; 0413
; Beregn HD/US-byte: (side << 2) | drive
	OR	A			; 0416  (rydder carry)
	LD	A,(CURRENT_SIDE)	; 0417  A = side
	RLCA				; 041A  << 1
	RLCA				; 041B  << 2
	LD	B,A			; 041C  B = side<<2
	LD	A,(DRIVE_NUM)		; 041D  A = drev
	ADD	A,B			; 0420  HD/US
	OUT	(FDD),A			; 0421  send HD/US
	CALL	FDC_WAIT		; 0423
	INC	HL			; 0426  -> N
	LD	A,(HL)			; 0427
	OUT	(FDD),A			; 0428  send N
	CALL	FDC_WAIT		; 042A
	INC	HL			; 042D  -> SC
	LD	A,(HL)			; 042E
	OUT	(FDD),A			; 042F  send SC
	CALL	FDC_WAIT		; 0431
	INC	HL			; 0434  -> GPL
	LD	A,(HL)			; 0435
	OUT	(FDD),A			; 0436  send GPL
	CALL	FDC_WAIT		; 0438
	INC	HL			; 043B  -> D (fill)
	LD	A,(HL)			; 043C
	OUT	(FDD),A			; 043D  send D
	POP	HL			; 043F
	EI				; 0440
	RET				; 0441

; Vent paa FDC-interrupt via BIOS WFITR, tjek resultatbytes.
; C bit1 = write-protect fejl, B bit3-7 = andre skrivefejl.
CHECK_RESULT:
	PUSH	HL			; 0442
	CALL	BIOS_WFITR		; 0443  B=ST0, C=ST1
	LD	A,C			; 0446  A = ST1
	AND	002H			; 0447  ST1 bit1: skrivebeskyttet?
	JP	NZ,ERR_WP		; 0449
	LD	A,B			; 044C  A = ST0
	AND	0F8H			; 044D  ST0 bit3-7: andre fejl?
	JP	NZ,ERR_WRITE		; 044F
	POP	HL			; 0452
	RET				; 0453

; Inkrementer sporspor-taeller (BCD) og udskriv den nye vaerdi
; ved at overprinte de 3 tal med 3 backspace + 3 nye cifre.
UPDATE_COUNTER:
	PUSH	HL			; 0454
; BCD-inkrement af to-byte taeller (TRKHI_BCD:TRKLO_BCD)
	LD	A,(TRKLO_BCD)		; 0455
	OR	A			; 0458  saet flags
	INC	A			; 0459
	DAA				; 045A  BCD-juster
	LD	(TRKLO_BCD),A		; 045B
	JP	NC,.skip_hundreds	; 045E  intet carry -> faerdig
	LD	A,(TRKHI_BCD)		; 0461  inkrementer hundrede-cifre
	INC	A			; 0464
	LD	(TRKHI_BCD),A		; 0465
.skip_hundreds:
	LD	B,003H			; 0468  3 backspaces
; Udskriv 3 backspace-tegn (08H) for at slette de forrige cifre
.backspace_loop:
	LD	E,008H			; 046A  BS
	LD	C,002H			; 046C  BDOS fn2 = conout
	PUSH	BC			; 046E
	CALL	BDOS			; 046F
	POP	BC			; 0472
	DEC	B			; 0473
	JP	NZ,.backspace_loop	; 0474  loekke 3x
	LD	A,(TRKHI_BCD)		; 0477  hundrede-ciffer
	AND	00FH			; 047A  lav nibble
	ADD	A,030H			; 047C  -> ASCII
	LD	E,A			; 047E
	LD	C,002H			; 047F
	CALL	BDOS			; 0481  udskriv hundrede
	LD	A,(TRKLO_BCD)		; 0484
	AND	0F0H			; 0487  hoej nibble = tiere
	SRL	A			; 0489
	SRL	A			; 048B
	SRL	A			; 048D
	SRL	A			; 048F  >> 4
	ADD	A,030H			; 0491  -> ASCII
	LD	E,A			; 0493
	LD	C,002H			; 0494
	CALL	BDOS			; 0496  udskriv tier
	LD	A,(TRKLO_BCD)		; 0499
	AND	00FH			; 049C  lav nibble = enere
	ADD	A,030H			; 049E  -> ASCII
	LD	E,A			; 04A0
	LD	C,002H			; 04A1
	CALL	BDOS			; 04A3  udskriv ener
	POP	HL			; 04A6
	RET				; 04A7

; Seek til CURRENT_CYL med BIOS-verificering.
; v2.0: udvidet retry-logik - ekstra recal hvis ST0 bit4 (AT) sat.
SEEK_TRK:
	CALL	FDC_SEEK
	CALL	BIOS_WFITR		; B = ST0
; Tjek at BIOS bekraefter seek: forventet ST0 = drive | 020H
	LD	A,(DRIVE_NUM)
	ADD	A,020H			; forventet ST0: seek_end | drive
	CP	B			; matcher?
	RET	Z			; ja -> OK
	CALL	FDC_RECAL		; nej -> recalibrer
	CALL	BIOS_WFITR
	IF VERSION == 20
; v2.0: tjek ST0 bit4 (AT=Abnormal Terminate) - saet = ekstra recalibrer
	LD	A,B			; ST0 fra BIOS_WFITR
	AND	010H			; bit4: AT?
	JP	Z,.seek_retry		; nej -> proev seek direkte
	CALL	FDC_RECAL		; ja -> ekstra recalibrer
	CALL	BIOS_WFITR
.seek_retry:
	ENDIF
	CALL	FDC_SEEK		; proev seek igen
	CALL	BIOS_WFITR
	RET
ERR_WRITE:
	LD	DE,S_FMT_NOT_POSS	; 04C2  "FORMATTING NOT POSSIBLE$"
	CALL	BDOS_PUTS		; 04C5
	JP	ASK_CONTINUE		; 04C8

ERR_WP:
	LD	DE,S_FMT_NOT_POSS	; 04CB  "FORMATTING NOT POSSIBLE$"
	CALL	BDOS_PUTS		; 04CE
	LD	DE,S_WP			; 04D1  ", THE DISK IS WRITE PROTECTED$"
	CALL	BDOS_PUTS		; 04D4
	JP	ASK_CONTINUE		; 04D7

; Vent til FDC er klar til at modtage en byte (RQM=1, DIO=0).
; Polles uden timeout.
FDC_WAIT:
	IN	A,(FDC)			; 04DA  laes main status register
	AND	FDC_RQM|FDC_DIO		; 04DC  mask bit7 (RQM) + bit6 (DIO)
	CP	FDC_READY_W		; 04DE  RQM=1, DIO=0: klar til skrivning?
	JP	NZ,FDC_WAIT		; 04E0  nej -> vent
	RET				; 04E3

; Recalibrate: flyt laesehoved til spor 0.
; Kommando 07H: cmd + drive-select.
FDC_RECAL:
	CALL	FDC_WAIT		; 04E4
	LD	A,FDC_CMD_RECAL		; 04E7  kommando byte
	OUT	(FDD),A			; 04E9
	CALL	FDC_WAIT		; 04EB
	LD	A,(DRIVE_NUM)		; 04EE  drive-select (0=A, 1=B)
	OUT	(FDD),A			; 04F1
	RET				; 04F3

; Seek: flyt laesehoved til cylinder CURRENT_CYL.
; Kommando 0FH: cmd + drive-select + cylindernummer.
FDC_SEEK:
	CALL	FDC_WAIT		; 04F4
	LD	A,FDC_CMD_SEEK		; 04F7  kommando byte
	OUT	(FDD),A			; 04F9
	CALL	FDC_WAIT		; 04FB
	LD	A,(DRIVE_NUM)		; 04FE  drive-select
	OUT	(FDD),A			; 0501
	CALL	FDC_WAIT		; 0503
	LD	A,(CURRENT_CYL)		; 0506  destination cylinder
	OUT	(FDD),A			; 0509
	RET				; 050B

BIOS_WFITR:
	JP	0			; 050C

BIOS_HOME:
	BIOS_CALL BIOS_OFS_HOME		; 050F
BIOS_SETTRK:
	BIOS_CALL_H0 BIOS_OFS_SETTRK	; 0517
BIOS_SELDSK:
	BIOS_CALL BIOS_OFS_SELDSK	; 0521
BIOS_SETDMA:
	BIOS_CALL_DE BIOS_OFS_SETDMA	; 0529
	IF VERSION == 20
BIOS_RC703_FN:
	BIOS_CALL BIOS_OFS_RC703_FN	; RC703-specifik BIOS-fn (RC850: afviger)

	ENDIF
BDOS_PUTS:
	LD	C,009H			; 0533  BDOS fn9 = print $-terminated
	CALL	BDOS			; 0535
	RET				; 0538

BDOS_GETC:
	LD	C,001H			; 0539  BDOS fn1 = console input
	CALL	BDOS			; 053B
	RET				; 053E

; Formatering afsluttet. Spoerg om C=fortsaet (format en diskette mere)
; eller T=afslut (indsaet CP/M-diskette og afslut).
ASK_CONTINUE:
	LD	DE,S_TYPE_T		; 053F  "TYPE  T  TO TERMINATE  $"
	CALL	BDOS_PUTS		; 0542
	LD	DE,S_TYPE_C		; 0545  "      C  TO CONTINUE   $"
	CALL	BDOS_PUTS		; 0548
	CALL	BDOS_GETC		; 054B
	IF VERSION == 20
	AND	05FH			; uppercase (v2.0)
	ELSE
	AND	0DFH			; uppercase
	ENDIF
	CP	'C'			; "C" = Continue
	JP	Z,WAIT_RETURN_KEY	; 0552  -> format another disk
	CP	'T'			; 0555  "T" = Terminate
	JP	NZ,ASK_CONTINUE		; 0557  invalid -> retry
; Brugeren trykkede N eller T. Bed om CP/M-diskette og varm opstart.
TERMINATE:
	LD	DE,S_INSERT_CPM		; 055A  "INSERT CP/M SYSTEM DISK AND TYPE <RETURN>$"
	CALL	BDOS_PUTS		; 055D
	CALL	BDOS_GETC		; 0560
	JP	0			; 0563

; ===== String data (0566H-) =====
; BDOS fn9: strings with leading CR/LF, terminated by "$" (24H).

S_BANNER_RC700:
	DB	"RC700 $"
	IF VERSION == 20
S_BANNER_RC703:
	DB	"RC703 $"
	ENDIF
S_BANNER_RC855:
	DB	"RC855 $"
S_FORMAT_HDR:
	IF VERSION == 20
	DB	"FORMAT UTILITY VERSION 2.0   83.02.18$"
	ELSE
	DB	"FORMAT UTILITY VERSION 1.2   82.03.03$"
	ENDIF
S_FMT_NOT_POSS:
	DB	13,10,10,"FORMATTING NOT POSSIBLE$"
S_INSERT:
	DB	13,10,"INSERT DISK AND TYPE <RETURN>$"
S_COMPLETED:
	DB	13,10,"FORMAT COMPLETED$"
S_WP:
	DB	", THE DISK IS WRITE PROTECTED$"
S_INSERT_CPM:
	DB	13,10,"INSERT CP/M SYSTEM DISK AND TYPE <RETURN>$"
S_TYPE_T:
	DB	13,10,"TYPE  T  TO TERMINATE  $"
S_TYPE_C:
	DB	13,10,"      C  TO CONTINUE   $"
S_FMT_TYPE:
	DB	13,10,10,"FORMAT:  1=SS/SD  2=DS/DD  TYPE (1,2) ?  $"
S_SEL_DRIVE:
	DB	13,10,"SELECT DRIVE  (A/B) ?  $"
S_FMT_DRIVE:
	DB	13,10,"FORMAT DISKETTE IN DRIVE "
DRIVE_CH:
	DB	0			; drive letter (patched at runtime: LD (DRIVE_CH),A)
	DB	" (Y/N) ? $"
S_TRKCOUNT:
	DB	13,10,"NUMBER OF FORMATTED TRACKS 000$",0,0,0,0,0,0,0,0,0,0,0,0

PROG_END:				; v2.0: 0763H  v1.2: 0700H
STACK_TOP	EQU	PROG_END+013H	; v2.0: 0776H  v1.2: 0713H
	IF VERSION == 20
; 29 ekstra null-bytes efter PROG_END i v2.0 (samles med SAVEBIN via $-0100H)
	DB	0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
	ENDIF
	IF VERSION == 20
	SAVEBIN "bin/format20.bin",0100H,$-0100H
	ENDIF
	SAVEBIN "bin/format.bin",0100H,$-0100H	; v1.2: $=PROG_END (0 ekstra bytes)
