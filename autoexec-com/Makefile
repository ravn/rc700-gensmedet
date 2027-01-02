SJASMPLUS = ../tools/mac/sjasmplus
REF       = ../rcbios/sw1711_files/AUTOEXEC.COM

.PHONY: all verify clean

all: verify

rcautoexec.bin: rcautoexec.asm
	$(SJASMPLUS) rcautoexec.asm

verify: rcautoexec.bin
	cmp $(REF) rcautoexec.bin && echo "rcautoexec v1.0: BYTE-EKSAKT OK"

clean:
	rm -f rcautoexec.bin
