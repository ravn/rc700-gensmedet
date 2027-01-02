SJASMPLUS = ../tools/mac/sjasmplus
ZMAC      = ../zmac/bin/zmac
ZMACFLAGS = -8 --dri

REF_SELECT   = ../rcbios/sw1711_files/SELECT.COM
REF_ASSIGN   = ../rcbios/sw1711_files/ASSIGN.COM
REF_AUTOEXEC = ../rcbios/sw1711_files/AUTOEXEC.COM
REF_FORMAT12 = ../rcbios/sw1711_files/FORMAT.COM
REF_FORMAT20 = ../rc703-div-bios-typer/format.com
REF_SYSGEN   = ../sysgen/SYSGEN.ORG
REF_RCSYSGEN = ../sysgen/RCSYSGEN.COM

.PHONY: all verify clean

all: verify

bin/select.bin: select.asm | bin
	$(SJASMPLUS) select.asm

bin/assign.bin: assign.asm | bin
	$(SJASMPLUS) assign.asm

bin/autoexec.bin: autoexec.asm | bin
	$(SJASMPLUS) autoexec.asm

bin/format12.bin bin/format20.bin: format.asm | bin
	$(SJASMPLUS) format.asm
	mv bin/format.bin bin/format12.bin
	$(SJASMPLUS) -DVERSION=20 format.asm

bin/sysgen_dri.cim bin/sysgen_rc.cim: sysgen.asm | bin
	$(ZMAC) $(ZMACFLAGS) sysgen.asm
	cp zout/sysgen.cim bin/sysgen_dri.cim
	$(ZMAC) $(ZMACFLAGS) -DRC sysgen.asm
	cp zout/sysgen.cim bin/sysgen_rc.cim

bin:
	mkdir -p bin

verify: bin/select.bin bin/assign.bin bin/autoexec.bin bin/format12.bin bin/format20.bin bin/sysgen_dri.cim bin/sysgen_rc.cim
	cmp $(REF_SELECT)   bin/select.bin      && echo "select      v1.0: BYTE-EKSAKT OK"
	cmp $(REF_ASSIGN)   bin/assign.bin      && echo "assign      v1.0: BYTE-EKSAKT OK"
	cmp $(REF_AUTOEXEC) bin/autoexec.bin    && echo "autoexec    v1.0: BYTE-EKSAKT OK"
	cmp $(REF_FORMAT12) bin/format12.bin    && echo "format      v1.2: BYTE-EKSAKT OK"
	cmp $(REF_FORMAT20) bin/format20.bin    && echo "format      v2.0: BYTE-EKSAKT OK"
	$(ZMAC) $(ZMACFLAGS) $(REF_SYSGEN) && cmp zout/SYSGEN.cim bin/sysgen_dri.cim && echo "sysgen      DRI:  BYTE-EKSAKT OK"
	cmp $(REF_RCSYSGEN) bin/sysgen_rc.cim  && echo "sysgen      RC:   BYTE-EKSAKT OK"

clean:
	rm -rf bin zout
