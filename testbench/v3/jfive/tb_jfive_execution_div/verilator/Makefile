JELLY_TOP_DIR = ../../../../..
include $(JELLY_TOP_DIR)/include/make/def_simulation.inc

TOP_MODULE = tb_top
FLAGS = --binary --timing --assert -j 4
FLAGS += $(addprefix -y ,$(SIM_LIB_DIRS))

all: build run

.PHONY: build run clean
build:
	verilator $(FLAGS) --top-module $(TOP_MODULE) ../$(TOP_MODULE).sv

run:
	./obj_dir/V$(TOP_MODULE)

clean:
	rm -rf obj_dir
