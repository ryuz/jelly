
# setting
TOP_MODULE = tb_dma_stream_offset_check

JELLY_TOP_DIR = ../../../../..

-include $(JELLY_TOP_DIR)/include/make/def_simulation.inc


FLAGS  = --binary -j 0
FLAGS += --assert
FLAGS += --trace-fst --trace-params --trace-structs --trace-underscore
FLAGS += -D__VERILATOR__ -D__SIMULATION__
FLAGS += -Wno-fatal
FLAGS += $(addprefix -y ,$(SIM_LIB_DIRS))

SRCS  = ../$(TOP_MODULE).sv
SRCS += $(JELLY_TOP_DIR)/testbench/v2/bus/common/tb_axi4_wslave_checker.sv


# test scenarios (name : verilator -G options)
SCENARIOS = async sync nobusy v1_async v1_sync

G_async  =
G_sync   = -GASYNC=0
G_nobusy = -GAW_BUSY_RATE=0 -GW_BUSY_RATE=0 -GB_BUSY_RATE=0 -GR_BUSY_RATE=0

# v1 (jelly_dma_stream_write/read) : IRQ は対象外
G_v1_async = -DJELLY_V1 -GCHECK_IRQ=0
G_v1_sync  = -DJELLY_V1 -GCHECK_IRQ=0 -GASYNC=0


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
