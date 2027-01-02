SJASMPLUS = ../../tools/mac/sjasmplus
REF       = ../../rcbios/sw1711_files/SELECT.COM

.PHONY: all verify clean

all: verify

select.bin: select.asm
	$(SJASMPLUS) select.asm

verify: select.bin
	cmp $(REF) select.bin && echo "v1.0: BYTE-EKSAKT OK"

clean:
	rm -f select.bin
