
# setting
TOP_MODULE = tb_dma_video_write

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
SCENARIOS = async ssync_lasync sync nobusy awlen255 offset_update cross_multi cross_small_align

# auto_addr + offset 更新 (レビュー指摘 #4 の回帰テスト)
G_offset_update = -GTEST_OFFSET_UPDATE=1

G_async         =
G_ssync_lasync  = -GAXI4S_ASYNC=0 -GAXI4L_ASYNC=1
G_sync          = -GAXI4S_ASYNC=0 -GAXI4L_ASYNC=0
G_nobusy        = -GSRC_VALID_RATE=100 -GM_AW_BUSY_RATE=0 -GM_W_BUSY_RATE=0 -GM_B_BUSY_RATE=0 -GM_B_DELAY_MAX=0
G_awlen255      = -GAWLEN_MAX=255 -GIMG_WIDTH=200 -GIMG_HEIGHT=6

# 1 バーストが境界を複数回跨ぐ構成 (旧実装は境界分割が 1 回のみ)
G_cross_multi       = -GAWLEN_MAX=255 -GAXI4_DATA_BITS=256 -GIMG_WIDTH=3000 -GIMG_HEIGHT=4 -GTIMEOUT_US=20000
G_cross_small_align = -GAWLEN_MAX=255 -GAXI4_ALIGN=8 -GIMG_WIDTH=600 -GIMG_HEIGHT=5 -GTIMEOUT_US=20000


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
	@./obj_$*$(TAG)/V$(TOP_MODULE) > run_$*$(TAG).log 2>&1; rc=$$?; grep -E "ERROR|\[check\]" run_$*$(TAG).log | head -12; sed -n '/^----/,/RESULT/p' run_$*$(TAG).log; exit $$rc

.PHONY : clean
clean:
	rm -rf obj_* build_*.log run_*.log

.PHONY : distclean
distclean: clean
	rm -f *.fst *.vcd
	rm -f axi*.txt
