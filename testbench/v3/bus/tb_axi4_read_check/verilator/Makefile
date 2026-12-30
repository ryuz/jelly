
# setting
TOP_MODULE = tb_axi4_read_check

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
SCENARIOS  = async sync rready_full unaligned0 bypass_align byte_addr rgb24 rfifo_small
SCENARIOS += cross_multi cross_multi_ua0 cross_small_align bus32 bus8 wide_s
SCENARIOS += v2_unaligned0

G_async        =
G_sync         = -GARASYNC=0 -GRASYNC=0 -GCASYNC=0
G_rready_full  = -GR_READY_RATE=100 -GC_READY_RATE=100
G_unaligned0   = -GALLOW_UNALIGNED=0
G_bypass_align = -GBYPASS_ALIGN=1 -GCMD_LEN_MAX=63
G_byte_addr    = -GBYTE_ADDR=1
G_rgb24        = -GS_RDATA_WIDTH=24 -GBYTE_ADDR=1
# R FIFO は最大バースト長(256)以上が必要
G_rfifo_small  = -GRFIFO_PTR_WIDTH=8 -GM_R_BUSY_RATE=0 -GM_R_DELAY_MAX=0 -GR_READY_RATE=30

# 1 バーストが境界を複数回跨ぐ構成 (旧実装は 1 回しか分割できない)
G_cross_multi       = -GAXI4_DATA_WIDTH=256 -GCMD_LEN_MAX=4095 -GCMD_NUM=150
G_cross_multi_ua0   = -GAXI4_DATA_WIDTH=256 -GCMD_LEN_MAX=4095 -GCMD_NUM=150 -GALLOW_UNALIGNED=0
G_cross_small_align = -GAXI4_ALIGN=8 -GCMD_LEN_MAX=1023 -GCMD_NUM=200
G_bus32             = -GAXI4_DATA_WIDTH=32 -GCMD_LEN_MAX=1023 -GCMD_NUM=200
G_bus8              = -GAXI4_DATA_WIDTH=8 -GALLOW_UNALIGNED=0 -GCMD_LEN_MAX=255 -GCMD_NUM=100
G_wide_s            = -GAXI4_DATA_WIDTH=32 -GS_RDATA_WIDTH=64 -GBYTE_ADDR=1

# v2 (jelly2_axi4_read) 比較用
G_v2_async          = -DJELLY_V2 $(G_async)
G_v2_byte_addr      = -DJELLY_V2 $(G_byte_addr)
# v2 は aligned 時に s_rfirst/s_rlast を出さず, s_c もバースト単位で出るので検査しない
G_v2_unaligned0     = -DJELLY_V2 $(G_unaligned0) -GCHECK_FLAGS=0 -GCHECK_COMPLETION=0
G_v2_cross_multi_ua0 = -DJELLY_V2 $(G_cross_multi_ua0) -GCHECK_FLAGS=0 -GCHECK_COMPLETION=0
# 期待 FAIL (v2 は aligned 時に s_rfirst/s_rlast が出ない, s_c がバースト単位になる)
G_v2_unaligned0_flags = -DJELLY_V2 $(G_unaligned0)
G_v2_rgb24          = -DJELLY_V2 $(G_rgb24)
# 期待 FAIL (v2 は width_convert の align_s が逆向きで非アラインアドレスを正しく読めない)
#   v2_async v2_byte_addr v2_rgb24
# 期待 FAIL (旧実装の境界分割は 1 回のみ)
#   v2_cross_multi_ua0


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
