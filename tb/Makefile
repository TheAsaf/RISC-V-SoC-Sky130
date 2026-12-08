# Directed simulation. Bash pipefail preserves failures through tee.
SHELL := /bin/bash
PIPEFAIL := set -o pipefail;
MEM ?= ff-comb
BUILD_DIR ?= ../build/tb
VARIANT_DIR := $(BUILD_DIR)/$(MEM)
PDK_ROOT ?= $(HOME)/.ciel
VERILATOR ?= verilator
RTL_DIR := ../rtl
ROM ?= ../build/firmware/boot_rom.v
IVERILOG ?= iverilog
VVP ?= vvp
FLAGS := -g2012 -Wall -Wno-timescale
UART_RTL := $(addprefix $(RTL_DIR)/,uart_tx.v uart_rx.v sync_fifo.v uart_top.v)
BUS_RTL := $(wildcard $(RTL_DIR)/bus/*.v)
MEM_RTL := $(wildcard $(RTL_DIR)/mem/*.v)
CDC_RTL := $(wildcard $(RTL_DIR)/cdc/*.v) $(RTL_DIR)/uart_cdc_bridge.v
DMA_RTL := $(wildcard $(RTL_DIR)/dma/*.v)
SOC_RTL := $(UART_RTL) $(BUS_RTL) $(MEM_RTL) $(DMA_RTL) $(CDC_RTL) $(addprefix $(RTL_DIR)/,picorv32.v soc_top.v) $(ROM)
UART_PHASE1_ADAPTER := $(BUILD_DIR)/baseline/soc_bus.v
PHASE1 := c97df1aa7eba951561e8ee65d8c76b9400f252b2
MODEL := $(PDK_ROOT)/sky130A/libs.ref/sky130_sram_macros/verilog/sky130_sram_1kbyte_1rw1r_32x256_8.v
ifeq ($(MEM),ff-comb)
IMPL := 0
else ifeq ($(MEM),ff-reg)
IMPL := 1
else ifeq ($(MEM),macro-reg)
IMPL := 2
else
$(error MEM must be ff-comb, ff-reg or macro-reg)
endif
ifeq ($(IMPL),2)
RUN_SRAM := ./sram_obj/Vsram_tb
RUN_BOOT := ./boot_obj/Vcold_boot_tb
BOOT_RANDOM := +sram-seed=136130 +verilator+rand+reset+2 +verilator+seed+136130
else
RUN_SRAM := "$(VVP)" ./sram_tb
RUN_BOOT := "$(VVP)" ./cold_boot_tb
BOOT_RANDOM := +sram-seed=136130
endif
BASELINE := 7de97c73699fdbdb86e2729457f9f2758f9071a9

.PHONY: unit-cdc cdc-reset-dma unit-dma dma-all-modes dma-bench all sim soc unit unit-uart unit-bus unit-sram cold-boot-uart uart-irq-context baseline-collisions wave soc_wave clean
all: sim soc

sim: $(BUILD_DIR)/uart_sim
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_sim 2>&1 | tee simulation_results.txt

soc: $(BUILD_DIR)/soc_sim
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./soc_sim 2>&1 | tee soc_results.txt

unit: unit-uart

unit-uart: $(BUILD_DIR)/uart_collision_tb $(BUILD_DIR)/uart_mmio_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_collision_tb 2>&1 | tee uart_collision.log
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_mmio_tb 2>&1 | tee uart_mmio.log

unit-cdc: $(BUILD_DIR)/uart_cdc_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_cdc_tb 2>&1 | tee uart-cdc-unit.log

$(BUILD_DIR)/uart_cdc_tb: unit/uart_cdc_tb.v $(CDC_RTL) $(RTL_DIR)/bus/uart_apb.v $(UART_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s uart_cdc_tb -o "$@" $^

unit-dma: $(BUILD_DIR)/dma_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./dma_tb 2>&1 | tee dma_unit.log

$(BUILD_DIR)/dma_tb: unit/dma_tb.v $(DMA_RTL) $(BUS_RTL) $(UART_RTL) $(CDC_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s dma_tb -o "$@" $^

unit-bus: $(BUILD_DIR)/ahbl_apb_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./ahbl_apb_tb 2>&1 | tee ahbl_apb.log

unit-sram: $(VARIANT_DIR)/sram_tb
	@$(PIPEFAIL) cd "$(VARIANT_DIR)" && $(RUN_SRAM) 2>&1 | tee sram.log

cold-boot-uart: $(VARIANT_DIR)/cold_boot_tb
	@$(PIPEFAIL) cd "$(VARIANT_DIR)" && $(RUN_BOOT) 2>&1 | tee cold_boot_default.log
	@$(PIPEFAIL) cd "$(VARIANT_DIR)" && $(RUN_BOOT) $(BOOT_RANDOM) 2>&1 | tee cold_boot_random.log

uart-irq-context: $(VARIANT_DIR)/cold_boot_tb
	@$(PIPEFAIL) cd "$(VARIANT_DIR)" && $(RUN_BOOT) +irq-context 2>&1 | tee irq_context_default.log
	@$(PIPEFAIL) cd "$(VARIANT_DIR)" && $(RUN_BOOT) +irq-context $(BOOT_RANDOM) 2>&1 | tee irq_context_random.log

baseline-collisions:
	mkdir -p "$(BUILD_DIR)/baseline"
	@set -e; for file in uart_top uart_tx uart_rx sync_fifo; do \
	  git show "$(BASELINE):rtl/$$file.v" > "$(BUILD_DIR)/baseline/$$file.v"; done
	$(IVERILOG) $(FLAGS) -s uart_collision_tb -o "$(BUILD_DIR)/baseline/uart_collision_tb" \
	  unit/uart_collision_tb.v "$(BUILD_DIR)"/baseline/*.v
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && { \
	  "$(VVP)" ./baseline/uart_collision_tb 2>&1 | tee baseline_collisions.log; \
	  codes=("$$?" "$${PIPESTATUS[@]}"); \
	  printf 'baseline pipeline=%d vvp=%d tee=%d\n' "$${codes[@]}" | tee -a baseline_collisions.log; \
	  test "$${codes[0]}" = 1 && test "$${codes[1]}" = 1 && test "$${codes[2]}" = 0 && \
	  grep -q '^FAIL RX collision' baseline_collisions.log && \
	  grep -q '^FAIL W1C collision' baseline_collisions.log; }

$(BUILD_DIR)/uart_sim: uart_top_tb.v $(UART_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s uart_top_tb -o "$@" $^

$(BUILD_DIR)/soc_sim: soc_top_tb.v e2e/cold_boot_tb.v $(SOC_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s soc_top_tb -o "$@" $^

$(BUILD_DIR)/ahbl_apb_tb: unit/ahbl_apb_tb.v $(BUS_RTL) $(MEM_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s ahbl_apb_tb -o "$@" $^

VFLAGS := --binary --timing -CFLAGS -std=c++20 --timescale 1ns/1ps --x-initial unique -Wno-fatal -DTEST_MEM_IMPL=$(IMPL)
ifeq ($(IMPL),2)
VFLAGS += -DSRAM_MACRO_SIM
endif

ifneq ($(strip $(SIM_CXX)),)
VFLAGS += --compiler gcc -MAKEFLAGS 'CXX=$(SIM_CXX) LINK=$(SIM_CXX) CFG_CXXFLAGS_NO_UNUSED= CFG_CXXFLAGS_WEXTRA= CFG_CXXFLAGS_PCH_I=-include CFG_GCH_IF_CLANG='
endif

ifeq ($(IMPL),2)
$(VARIANT_DIR)/sram_tb: unit/sram_tb.v $(RTL_DIR)/bus/ahbl_lanes.v $(MEM_RTL) $(MODEL)
	mkdir -p "$(VARIANT_DIR)"
	@$(PIPEFAIL) "$(VERILATOR)" $(VFLAGS) --top-module sram_tb --Mdir "$(abspath $(VARIANT_DIR))/sram_obj" $^ 2>&1 | tee "$(VARIANT_DIR)/sram_compile.log"
	touch "$@"

$(VARIANT_DIR)/cold_boot_tb: e2e/cold_boot_tb.v $(SOC_RTL) $(MODEL)
	mkdir -p "$(VARIANT_DIR)"
	@$(PIPEFAIL) "$(VERILATOR)" $(VFLAGS) --top-module cold_boot_tb --Mdir "$(abspath $(VARIANT_DIR))/boot_obj" $^ 2>&1 | tee "$(VARIANT_DIR)/boot_compile.log"
	touch "$@"
else
$(VARIANT_DIR)/sram_tb: unit/sram_tb.v $(RTL_DIR)/bus/ahbl_lanes.v $(MEM_RTL)
	mkdir -p "$(VARIANT_DIR)"
	$(IVERILOG) $(FLAGS) -DTEST_MEM_IMPL=$(IMPL) -s sram_tb -o "$@" $^

$(VARIANT_DIR)/cold_boot_tb: e2e/cold_boot_tb.v $(SOC_RTL)
	mkdir -p "$(VARIANT_DIR)"
	$(IVERILOG) $(FLAGS) -DTEST_MEM_IMPL=$(IMPL) -DSRAM_SIM_RANDOM_INIT -s cold_boot_tb -o "$@" $^
endif

$(BUILD_DIR)/uart_collision_tb: unit/uart_collision_tb.v $(UART_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s uart_collision_tb -o "$@" $^

CDC_DIR := $(VARIANT_DIR)/cdc-reset
SMOKE_DIR := $(VARIANT_DIR)/dma-smoke
BENCH_DIR := $(VARIANT_DIR)/dma-bench
BENCH_SYMBOLS := ../build/firmware/dma_bench/bench_symbols.vh
ifeq ($(IMPL),2)
DMA_MODEL := $(MODEL)
SMOKE_RUN := ./obj/Vdma_soc_tb
CDC_RUN := ./obj/Vcdc_reset_dma_tb
$(CDC_DIR)/cdc_reset_dma_tb: e2e/cdc_reset_dma_tb.v $(SOC_RTL) $(DMA_MODEL)
	mkdir -p "$(CDC_DIR)"
	@$(PIPEFAIL) "$(VERILATOR)" $(VFLAGS) --trace --top-module cdc_reset_dma_tb --Mdir "$(abspath $(CDC_DIR))/obj" $^ 2>&1 | tee "$(CDC_DIR)/compile.log"
	touch "$@"

$(SMOKE_DIR)/dma_soc_tb: e2e/dma_soc_tb.v $(SOC_RTL) $(DMA_MODEL)
	mkdir -p "$(SMOKE_DIR)"
	@$(PIPEFAIL) "$(VERILATOR)" $(VFLAGS) --trace --top-module dma_soc_tb --Mdir "$(abspath $(SMOKE_DIR))/obj" $^ 2>&1 | tee "$(SMOKE_DIR)/compile.log"
	touch "$@"
else
SMOKE_RUN := "$(VVP)" ./dma_soc_tb
CDC_RUN := "$(VVP)" ./cdc_reset_dma_tb
$(CDC_DIR)/cdc_reset_dma_tb: e2e/cdc_reset_dma_tb.v $(SOC_RTL)
	mkdir -p "$(CDC_DIR)"
	$(IVERILOG) $(FLAGS) -DTEST_MEM_IMPL=$(IMPL) -s cdc_reset_dma_tb -o "$@" $^

$(SMOKE_DIR)/dma_soc_tb: e2e/dma_soc_tb.v $(SOC_RTL)
	mkdir -p "$(SMOKE_DIR)"
	$(IVERILOG) $(FLAGS) -DTEST_MEM_IMPL=$(IMPL) -s dma_soc_tb -o "$@" $^
endif

cdc-reset-dma: $(CDC_DIR)/cdc_reset_dma_tb
	@$(PIPEFAIL) cd "$(CDC_DIR)" && $(CDC_RUN) 2>&1 | tee cdc-reset-dma.log

dma-all-modes: $(SMOKE_DIR)/dma_soc_tb
	@$(PIPEFAIL) cd "$(SMOKE_DIR)" && $(SMOKE_RUN) 2>&1 | tee dma-smoke.log

$(BENCH_DIR)/dma_soc_tb: e2e/dma_soc_tb.v bench/dma_counters.v $(SOC_RTL) $(DMA_MODEL) $(BENCH_SYMBOLS)
	mkdir -p "$(BENCH_DIR)"
	@$(PIPEFAIL) "$(VERILATOR)" $(VFLAGS) +incdir+$(dir $(BENCH_SYMBOLS)) -DDMA_BENCH --top-module dma_soc_tb --Mdir "$(abspath $(BENCH_DIR))/obj" $(filter %.v,$^) 2>&1 | tee "$(BENCH_DIR)/compile.log"
	touch "$@"

dma-bench: $(BENCH_DIR)/dma_soc_tb
	@$(PIPEFAIL) cd "$(BENCH_DIR)" && ./obj/Vdma_soc_tb 2>&1 | tee dma-bench.log
	python3 ../scripts/collect_bench.py "$(BENCH_DIR)"

$(UART_PHASE1_ADAPTER):
	mkdir -p "$(BUILD_DIR)/baseline"
	git show "$(PHASE1):rtl/soc_bus.v" > "$@.tmp" && mv "$@.tmp" "$@"

$(BUILD_DIR)/uart_mmio_tb: unit/uart_mmio_tb.v $(UART_RTL) $(UART_PHASE1_ADAPTER)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s uart_mmio_tb -o "$@" $^

$(ROM):
	$(MAKE) -C ../firmware all

wave: sim
	gtkwave "$(BUILD_DIR)/uart_top_tb.vcd" &

soc_wave: soc
	gtkwave "$(BUILD_DIR)/soc_top_tb.vcd" &

clean:
	rm -f "$(BUILD_DIR)/uart_sim" "$(BUILD_DIR)/soc_sim" "$(BUILD_DIR)/cold_boot_tb" \
	      "$(BUILD_DIR)/uart_mmio_tb" "$(BUILD_DIR)/uart_collision_tb" "$(BUILD_DIR)"/*.vcd
