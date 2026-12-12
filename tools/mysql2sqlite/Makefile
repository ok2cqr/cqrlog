# Copies a CQRLOG log from MySQL/MariaDB into an SQLite log file.
#
# Plain fpc, like src/core: the tool needs sqldb and the shared units from
# src/core, not the LCL.  Compiled units go to lib/, the binary stays here.

FPC        ?= fpc
UNAME_S    := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
MACFLAGS    = -WM11.0
endif
# -O1: FPC 3.2.2 on aarch64 miscompiles TParam.AsFloat at -O2
FPCFLAGS   ?= -O1 -vw $(MACFLAGS)
UNITPATHS   = -Fu. -Fu../../src/core
OUTPUT      = -FUlib -FE.
BIN         = mysql2sqlite

.PHONY: all clean

all: $(BIN)

$(BIN): mysql2sqlite.lpr $(wildcard ../../src/core/*.pas)
	@mkdir -p lib
	$(FPC) $(FPCFLAGS) $(UNITPATHS) $(OUTPUT) -o$(BIN) mysql2sqlite.lpr

clean:
	rm -rf lib $(BIN)
