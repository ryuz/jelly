
# setting
TOP_MODULE = tb_axi4_write_check

JELLY_TOP_DIR = ../../../../..

-include $(JELLY_TOP_DIR)/include/make/def_simulation.inc


FLAGS  = --binary -j 0
FLAGS += --assert
FLAGS += --trace-fst --trace-params --trace-structs --trace-underscore
FLAGS += -D__VERILATOR__ -D__SIMULATION__
FLAGS += -Wno-fatal
FLAGS += $(addprefix -y ,$(SIM_LIB_DIRS))

SRCS  = ../$(TOP_MODULE).sv
SRCS += ../../common/tb_axi4_wslave_checker.sv


# test scenarios (name : verilator -G options)
SCENARIOS = async sync bready_full bfifo_small unaligned0 bypass_align v1_async v1_sync v1_bfifo_small

G_async        =
G_sync         = -GAWASYNC=0 -GWASYNC=0 -GBASYNC=0
G_bready_full  = -GB_READY_RATE=100
G_bfifo_small  = -GB_READY_RATE=100 -GB_PERIOD=40.0 -GBFIFO_PTR_WIDTH=1 -GCMD_LEN_MAX=3 -GM_B_BUSY_RATE=0 -GM_B_DELAY_MAX=0
G_unaligned0   = -GALLOW_UNALIGNED=0
G_bypass_align = -GBYPASS_ALIGN=1 -GCMD_LEN_MAX=63

# v1 (jelly_axi4_write)
G_v1_async         = -DJELLY_V1 $(G_async)
G_v1_sync          = -DJELLY_V1 $(G_sync)
G_v1_bfifo_small   = -DJELLY_V1 $(G_bfifo_small)


# 追加オプション (例: make run_async GEXTRA=-GSEED=2 TAG=_s2)
GEXTRA ?=
TAG    ?=


# rules
.PHONY : all
all: $(addprefix run_,$(SCENARIOS))

build_%:
	verilator $(FLAGS) $(G_$*) $(GEXTRA) --Mdir obj_$*$(TAG) --top $(TOP_MODULE) $(SRCS) > build_$*$(TAG).log 2>&1 || (tail -30 build_$*$(TAG).log; exit 1)

run_%: build_%
	@echo "==== scenario: $*$(TAG) $(GEXTRA)"
	@./obj_$*$(TAG)/V$(TOP_MODULE) > run_$*$(TAG).log 2>&1; rc=$$?; grep "ERROR" run_$*$(TAG).log | head -5; sed -n '/^----/,/RESULT/p' run_$*$(TAG).log; exit $$rc

.PHONY : clean
clean:
	rm -rf obj_* build_*.log run_*.log

.PHONY : distclean
distclean: clean
	rm -f *.fst *.vcd
