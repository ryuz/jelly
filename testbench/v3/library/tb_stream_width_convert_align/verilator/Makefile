
# setting
TOP_MODULE = tb_stream_width_convert_align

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
SCENARIOS  = s16m4_as s16m4_as_be s4m16_as s4m16_as_be s3m2_as s16m4_am s4m16_am s4m16_am_be s16m4_asam s4m8_asam_be
SCENARIOS += $(addprefix v2_,s16m4_as s16m4_as_be s4m16_as s4m16_as_be s3m2_as s16m4_am s4m16_am s4m16_am_be s16m4_asam s4m8_asam_be)

G_s16m4_as      = -GS_NUM=16 -GM_NUM=4  -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=0
G_s16m4_as_be   = -GS_NUM=16 -GM_NUM=4  -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=0 -GENDIAN=1
G_s4m16_as      = -GS_NUM=4  -GM_NUM=16 -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=0
G_s4m16_as_be   = -GS_NUM=4  -GM_NUM=16 -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=0 -GENDIAN=1
G_s3m2_as       = -GS_NUM=3  -GM_NUM=2  -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=0
G_s16m4_am      = -GS_NUM=16 -GM_NUM=4  -GUSE_ALIGN_S=0 -GUSE_ALIGN_M=1
G_s4m16_am      = -GS_NUM=4  -GM_NUM=16 -GUSE_ALIGN_S=0 -GUSE_ALIGN_M=1
G_s4m16_am_be   = -GS_NUM=4  -GM_NUM=16 -GUSE_ALIGN_S=0 -GUSE_ALIGN_M=1 -GENDIAN=1
G_s16m4_asam    = -GS_NUM=16 -GM_NUM=4  -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=1
G_s4m8_asam_be  = -GS_NUM=4  -GM_NUM=8  -GUSE_ALIGN_S=1 -GUSE_ALIGN_M=1 -GENDIAN=1

# v2 (jelly2_stream_width_convert) 比較用
G_v2_s16m4_as      = -DJELLY_V2 $(G_s16m4_as)
G_v2_s16m4_as_be   = -DJELLY_V2 $(G_s16m4_as_be)
G_v2_s4m16_as      = -DJELLY_V2 $(G_s4m16_as)
G_v2_s4m16_as_be   = -DJELLY_V2 $(G_s4m16_as_be)
G_v2_s3m2_as       = -DJELLY_V2 $(G_s3m2_as)
G_v2_s16m4_am      = -DJELLY_V2 $(G_s16m4_am)
G_v2_s4m16_am      = -DJELLY_V2 $(G_s4m16_am)
G_v2_s4m16_am_be   = -DJELLY_V2 $(G_s4m16_am_be)
G_v2_s16m4_asam    = -DJELLY_V2 $(G_s16m4_asam)
G_v2_s4m8_asam_be  = -DJELLY_V2 $(G_s4m8_asam_be)


# 追加オプション (例: make run_s16m4_as GEXTRA=-GSEED=2 TAG=_s2)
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
