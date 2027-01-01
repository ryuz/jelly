
# setting
TOP_MODULE = tb_axi4_read_nd_check

JELLY_TOP_DIR = ../../../../..

-include $(JELLY_TOP_DIR)/include/make/def_simulation.inc


FLAGS  = --binary -j 0
FLAGS += --assert
FLAGS += --trace-fst --trace-params --trace-structs --trace-underscore
FLAGS += -D__VERILATOR__ -D__SIMULATION__
FLAGS += -Wno-fatal
FLAGS += $(addprefix -y ,$(SIM_LIB_DIRS))

SRCS  = ../$(TOP_MODULE).sv
SRCS += $(JELLY_TOP_DIR)/testbench/v3/bus/common/tb_axi4_rslave_checker.sv


# test scenarios (name : verilator -G options)
SCENARIOS  = async sync casync_only arasync_only rready_full unaligned0 byte_addr rgb24 noflag
SCENARIOS += cross_multi cross_multi_ua0 bus32
SCENARIOS += v2_async v2_sync v2_casync_only v2_arasync_only v2_unaligned0

G_async           =
G_sync            = -GARASYNC=0 -GRASYNC=0 -GCASYNC=0
G_casync_only     = -GARASYNC=0 -GRASYNC=0 -GCASYNC=1
G_arasync_only    = -GARASYNC=1 -GRASYNC=0 -GCASYNC=0
G_rready_full     = -GR_READY_RATE=100 -GC_READY_RATE=100
G_unaligned0      = -GALLOW_UNALIGNED=0
G_byte_addr       = -GBYTE_ADDR=1
G_rgb24           = -GS_RDATA_WIDTH=24 -GBYTE_ADDR=1
G_noflag          = -GHAS_RFLAG=0 -GCHECK_FLAGS=0

# 1 ラインが境界を複数回跨ぐ構成 (旧実装は 1 回しか分割できない)
G_cross_multi     = -GAXI4_DATA_WIDTH=256 -GLEN0_MAX=3000 -GLEN1_MAX=3 -GLEN2_MAX=1 -GCMD_NUM=20
G_cross_multi_ua0 = $(G_cross_multi) -GALLOW_UNALIGNED=0
G_bus32           = -GAXI4_DATA_WIDTH=32

# v2 (jelly2_axi4_read_nd) 比較用
# v2 は aligned 時に s_rfirst/s_rlast を出さず, s_c もバースト単位で出るので検査しない
G_v2_unaligned0      = -DJELLY_V2 $(G_unaligned0) -GCHECK_FLAGS=0 -GCHECK_COMPLETION=0
G_v2_async           = -DJELLY_V2 $(G_async)
G_v2_sync            = -DJELLY_V2 $(G_sync)
# v2 は C 側 syncflag の ASYNC に CASYNC ではなく ARASYNC||RASYNC を使っていた
G_v2_casync_only     = -DJELLY_V2 $(G_casync_only)
G_v2_arasync_only    = -DJELLY_V2 $(G_arasync_only)
# 期待 FAIL (旧実装の境界分割は 1 回のみ)
G_v2_cross_multi_ua0 = -DJELLY_V2 $(G_cross_multi_ua0) -GCHECK_FLAGS=0 -GCHECK_COMPLETION=0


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
