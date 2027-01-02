SJASMPLUS = ../tools/mac/sjasmplus

REF_SELECT   = ../rcbios/sw1711_files/SELECT.COM
REF_ASSIGN   = ../rcbios/sw1711_files/ASSIGN.COM
REF_AUTOEXEC = ../rcbios/sw1711_files/AUTOEXEC.COM
REF_FORMAT12 = ../rcbios/sw1711_files/FORMAT.COM
REF_FORMAT20 = ../rc703-div-bios-typer/format.com

.PHONY: all verify clean

all: verify

select.bin: select.asm
	$(SJASMPLUS) select.asm

assign.bin: assign.asm
	$(SJASMPLUS) assign.asm

autoexec.bin: autoexec.asm
	$(SJASMPLUS) autoexec.asm

format12.bin format20.bin: format.asm
	$(SJASMPLUS) format.asm
	mv format.bin format12.bin
	$(SJASMPLUS) -DVERSION=20 format.asm

verify: select.bin assign.bin autoexec.bin format12.bin format20.bin
	cmp $(REF_SELECT)   select.bin   && echo "select   v1.0: BYTE-EKSAKT OK"
	cmp $(REF_ASSIGN)   assign.bin   && echo "assign   v1.0: BYTE-EKSAKT OK"
	cmp $(REF_AUTOEXEC) autoexec.bin && echo "autoexec v1.0: BYTE-EKSAKT OK"
	cmp $(REF_FORMAT12) format12.bin && echo "format   v1.2: BYTE-EKSAKT OK"
	cmp $(REF_FORMAT20) format20.bin && echo "format   v2.0: BYTE-EKSAKT OK"

clean:
	rm -f select.bin assign.bin autoexec.bin format.bin format12.bin format20.bin
