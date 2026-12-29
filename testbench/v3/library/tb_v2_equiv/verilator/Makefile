# setting
TOP_MODULE = tb_v2_equiv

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
SCENARIOS  = agen agen_nd awc awc_ua0 cap_size cap_sync cap_async
SCENARIOS += gate gate_det gate_det_err gate_async gate_async_det_err
SCENARIOS += syncflag syncflag_nofirst syncflag_async

G_agen               = -GTEST=0
G_agen_nd            = -GTEST=1
G_awc                = -GTEST=2
G_awc_ua0            = -GTEST=2 -GALLOW_UNALIGNED=0
G_cap_size           = -GTEST=3
G_cap_sync           = -GTEST=4 -GASYNC=0
G_cap_async          = -GTEST=4 -GASYNC=1
G_gate               = -GTEST=5
G_gate_det           = -GTEST=5 -GDETECTOR_ENABLE=1
G_gate_det_err       = -GTEST=5 -GDETECTOR_ENABLE=1 -GERROR_RATE=20
G_gate_async         = -GTEST=5 -GASYNC=1
G_gate_async_det_err = -GTEST=5 -GASYNC=1 -GDETECTOR_ENABLE=1 -GERROR_RATE=20
G_syncflag           = -GTEST=6
G_syncflag_nofirst   = -GTEST=6 -GHAS_FIRST=0
G_syncflag_async     = -GTEST=6 -GASYNC=1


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
