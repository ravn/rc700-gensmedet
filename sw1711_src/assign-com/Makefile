SJASMPLUS = ../../tools/mac/sjasmplus
REF       = ../../rcbios/sw1711_files/ASSIGN.COM

.PHONY: all verify clean

all: verify

assign.bin: assign.asm
	$(SJASMPLUS) assign.asm

verify: assign.bin
	cmp $(REF) assign.bin && echo "v1.0: BYTE-EKSAKT OK"

clean:
	rm -f assign.bin
