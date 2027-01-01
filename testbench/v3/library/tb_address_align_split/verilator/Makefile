# setting
TOP_MODULE = tb_address_align_split

JELLY_TOP_DIR = ../../../../..

-include $(JELLY_TOP_DIR)/include/make/def_simulation.inc


FLAGS  = --binary -j 0
FLAGS += --assert
FLAGS += --trace-fst --trace-params --trace-structs --trace-underscore
FLAGS += -D__VERILATOR__ -D__SIMULATION__
FLAGS += -Wno-fatal
FLAGS += $(addprefix -y ,$(SIM_LIB_DIRS))

SRCS  = ../$(TOP_MODULE).sv


# test scenarios (name : verilator -G options)
#  1 回跨ぎで収まる構成 : u0 u2 u4
#  複数回跨ぐ構成       : u5 u6 small_align len16 noreg off0
SCENARIOS = u0 u2 u4 u5 u6 small_align len16 noreg off0

G_u0          = -GUNIT_SIZE=0
G_u2          = -GUNIT_SIZE=2
G_u4          = -GUNIT_SIZE=4
G_u5          = -GUNIT_SIZE=5
G_u6          = -GUNIT_SIZE=6
G_small_align = -GUNIT_SIZE=2 -GALIGN=6
G_len16       = -GUNIT_SIZE=2 -GLEN_BITS=16 -GNUM=1000
G_noreg       = -GUNIT_SIZE=6 -GS_REG=0
G_off0        = -GUNIT_SIZE=6 -GLEN_OFFSET=0


# 追加オプション (例: make run_agen GEXTRA=-GSEED=2 TAG=_s2)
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
