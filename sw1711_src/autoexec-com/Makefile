SJASMPLUS = ../../tools/mac/sjasmplus
REF       = ../../rcbios/sw1711_files/AUTOEXEC.COM

.PHONY: all verify clean

all: verify

autoexec.bin: autoexec.asm
	$(SJASMPLUS) autoexec.asm

verify: autoexec.bin
	cmp $(REF) autoexec.bin && echo "v1.0: BYTE-EKSAKT OK"

clean:
	rm -f autoexec.bin
