# Directed simulation. Bash pipefail preserves failures through tee.
SHELL := /bin/bash
PIPEFAIL := set -o pipefail;
BUILD_DIR ?= ../build/tb
RTL_DIR := ../rtl
ROM := ../build/firmware/boot_rom.v
IVERILOG ?= iverilog
VVP ?= vvp
FLAGS := -g2012 -Wall -Wno-timescale
UART_RTL := $(addprefix $(RTL_DIR)/,uart_tx.v uart_rx.v sync_fifo.v uart_top.v)
BUS_RTL := $(RTL_DIR)/soc_bus.v
SOC_RTL := $(UART_RTL) $(BUS_RTL) $(addprefix $(RTL_DIR)/,picorv32.v soc_sram.v soc_top.v) $(ROM)
BASELINE := 7de97c73699fdbdb86e2729457f9f2758f9071a9

.PHONY: all sim soc unit cold-boot-uart uart-irq-context baseline-collisions wave soc_wave clean
all: sim soc

sim: $(BUILD_DIR)/uart_sim
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_sim 2>&1 | tee simulation_results.txt

soc: $(BUILD_DIR)/soc_sim
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./soc_sim 2>&1 | tee soc_results.txt

unit: $(BUILD_DIR)/uart_collision_tb $(BUILD_DIR)/uart_mmio_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_collision_tb 2>&1 | tee uart_collision.log
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_mmio_tb 2>&1 | tee uart_mmio.log

cold-boot-uart: $(BUILD_DIR)/cold_boot_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./cold_boot_tb 2>&1 | tee cold_boot_unknown.log
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./cold_boot_tb +sram-seed=136130 2>&1 | tee cold_boot_random.log

uart-irq-context: $(BUILD_DIR)/cold_boot_tb
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./cold_boot_tb +irq-context 2>&1 | tee uart_irq_context_unknown.log
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./cold_boot_tb +irq-context +sram-seed=136130 2>&1 | tee uart_irq_context_random.log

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

$(BUILD_DIR)/cold_boot_tb: e2e/cold_boot_tb.v $(SOC_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -DSRAM_SIM_RANDOM_INIT -s cold_boot_tb -o "$@" $^

$(BUILD_DIR)/uart_collision_tb: unit/uart_collision_tb.v $(UART_RTL)
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) $(FLAGS) -s uart_collision_tb -o "$@" $^

$(BUILD_DIR)/uart_mmio_tb: unit/uart_mmio_tb.v $(UART_RTL) $(BUS_RTL)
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
