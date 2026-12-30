
# setting
TOP_MODULE = tb_dma_video_read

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
SCENARIOS = async ssync_lasync sync nobusy arlen255 rgb24 cross_multi cross_small_align

G_async         =
G_ssync_lasync  = -GAXI4S_ASYNC=0 -GAXI4L_ASYNC=1
G_sync          = -GAXI4S_ASYNC=0 -GAXI4L_ASYNC=0
G_nobusy        = -GSINK_READY_RATE=100 -GM_AR_BUSY_RATE=0 -GM_R_BUSY_RATE=0 -GM_R_DELAY_MAX=0
G_arlen255      = -GARLEN_MAX=255 -GIMG_WIDTH=200 -GIMG_HEIGHT=6
G_rgb24         = -GPIXEL_BYTES=3 -GARLEN_MAX=63 -GIMG_WIDTH=101

# 1 バーストが境界を複数回跨ぐ構成 (旧実装は境界分割が 1 回のみ)
G_cross_multi       = -GARLEN_MAX=255 -GAXI4_DATA_BITS=256 -GIMG_WIDTH=3000 -GIMG_HEIGHT=4 -GTIMEOUT_US=20000
G_cross_small_align = -GARLEN_MAX=255 -GAXI4_ALIGN=8 -GIMG_WIDTH=600 -GIMG_HEIGHT=5 -GTIMEOUT_US=20000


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
