JELLY_TOP_DIR = ../../../../..
TOP_MODULE = tb_main

SRCS  = ../$(TOP_MODULE).sv
SRCS += $(JELLY_TOP_DIR)/rtl/v2/library/jelly2_ram_dualport.sv
SRCS += $(JELLY_TOP_DIR)/rtl/v3/library/jelly3_ram_dualport.sv

.PHONY: all build run clean
all: build run

build:
	verilator --binary --timing --assert --top-module $(TOP_MODULE) $(SRCS)

run:
	./obj_dir/V$(TOP_MODULE)

clean:
	rm -rf obj_dir
