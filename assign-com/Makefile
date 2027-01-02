SJASMPLUS = ../tools/mac/sjasmplus
REF       = ../rcbios/sw1711_files/ASSIGN.COM

.PHONY: all verify clean

all: verify

rcassign.bin: rcassign.asm
	$(SJASMPLUS) rcassign.asm

verify: rcassign.bin
	cmp $(REF) rcassign.bin && echo "rcassign v1.0: BYTE-EKSAKT OK"

clean:
	rm -f rcassign.bin
