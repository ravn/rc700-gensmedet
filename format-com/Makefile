# FORMAT.COM reverse-engineering — samlet kildetekst v1.2 og v2.0
# Oracle: assembled output must be byte-identical to reference binary.
#
# Usage:
#   make            - assemble and verify v1.2
#   make verify20   - assemble and verify v2.0
#   make both       - verify both versions
#   make clean      - remove build artifacts

SJASMPLUS = ../tools/mac/sjasmplus
REF12     = ../rcbios/sw1711_files/FORMAT.COM
REF20     = ../rc703-div-bios-typer/format.com

.PHONY: all both clean verify12 verify20

all: verify12

both: verify12 verify20

rcformat12.bin: rcformat.asm
	$(SJASMPLUS) rcformat.asm
	mv rcformat.bin rcformat12.bin

rcformat20.bin: rcformat.asm
	$(SJASMPLUS) -DVERSION=20 rcformat.asm

verify12: rcformat12.bin
	cmp $(REF12) rcformat12.bin && echo "rcformat v1.2: BYTE-EKSAKT OK"

verify20: rcformat20.bin
	cmp $(REF20) rcformat20.bin && echo "rcformat v2.0: BYTE-EKSAKT OK"

clean:
	rm -f rcformat12.bin rcformat20.bin rcformat.lst
