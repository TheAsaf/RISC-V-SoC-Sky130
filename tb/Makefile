# Directed simulation. Bash pipefail preserves the simulator's status through tee.
SHELL := /bin/bash
PIPEFAIL := set -o pipefail;

BUILD_DIR ?= ../build/tb
RTL_DIR := ../rtl
FIRMWARE ?= ../firmware/firmware.hex
IVERILOG ?= iverilog
VVP ?= vvp

UART_RTL := $(addprefix $(RTL_DIR)/,uart_tx.v uart_rx.v sync_fifo.v uart_top.v)
SOC_RTL := $(UART_RTL) $(addprefix $(RTL_DIR)/,picorv32.v soc_sram.v soc_bus.v soc_top.v)
UART_BIN := $(BUILD_DIR)/uart_sim
SOC_BIN := $(BUILD_DIR)/soc_sim

.PHONY: all sim soc wave soc_wave clean
all: sim soc

sim: $(UART_BIN)
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./uart_sim 2>&1 | tee simulation_results.txt

soc: $(SOC_BIN) $(FIRMWARE)
	@$(PIPEFAIL) cd "$(BUILD_DIR)" && "$(VVP)" ./soc_sim "+firmware=$(abspath $(FIRMWARE))" 2>&1 | tee soc_results.txt

$(UART_BIN): $(UART_RTL) uart_top_tb.v
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s uart_top_tb -o "$@" $^

$(SOC_BIN): $(SOC_RTL) soc_top_tb.v
	mkdir -p "$(BUILD_DIR)"
	$(IVERILOG) -g2012 -Wall -Wno-timescale -s soc_top_tb -o "$@" $^

wave: sim
	gtkwave "$(BUILD_DIR)/uart_top_tb.vcd" &

soc_wave: soc
	gtkwave "$(BUILD_DIR)/soc_top_tb.vcd" &

clean:
	rm -f "$(UART_BIN)" "$(SOC_BIN)" "$(BUILD_DIR)/uart_top_tb.vcd" \
	      "$(BUILD_DIR)/soc_top_tb.vcd" "$(BUILD_DIR)/simulation_results.txt" \
	      "$(BUILD_DIR)/soc_results.txt"
