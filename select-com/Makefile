SJASMPLUS = ../tools/mac/sjasmplus
REF       = ../rcbios/sw1711_files/SELECT.COM

.PHONY: all verify clean

all: verify

rcselect.bin: rcselect.asm
	$(SJASMPLUS) rcselect.asm

verify: rcselect.bin
	cmp $(REF) rcselect.bin && echo "rcselect v1.0: BYTE-EKSAKT OK"

clean:
	rm -f rcselect.bin
