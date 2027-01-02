# FORMAT.COM reverse-engineering
# Oracle: assembled output must be byte-identical to reference binary.
#
# Usage:
#   make          - assemble and verify v1.2
#   make clean    - remove build artifacts

SJASMPLUS = ../tools/mac/sjasmplus
REF12     = ../rcbios/sw1711_files/FORMAT.COM

.PHONY: all clean verify12

all: verify12

rcformat.bin: rcformat.asm
	$(SJASMPLUS) rcformat.asm

verify12: rcformat.bin
	cmp $(REF12) rcformat.bin && echo "rcformat v1.2: BYTE-EKSAKT OK"

clean:
	rm -f rcformat.bin rcformat.lst
