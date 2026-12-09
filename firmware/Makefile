BUILD_DIR ?= ../build/firmware
PYTHON ?= python3
CROSS ?= $(firstword $(foreach p,riscv32-none-elf riscv32-unknown-elf riscv64-unknown-elf,\
                     $(if $(shell command -v $(p)-gcc 2>/dev/null),$(p))))
RISCV_CC ?= $(CROSS)-gcc
RISCV_OBJCOPY ?= $(CROSS)-objcopy
RISCV_NM ?= $(CROSS)-nm
APP ?= uart_smoke
ifeq ($(APP),uart_smoke)
SOURCE := main.c
else ifneq ($(filter $(APP),dma_smoke dma_bench cdc_reset gls_smoke),)
SOURCE := apps/$(APP).c
BUILD_DIR := $(BUILD_DIR)/$(APP)
else
$(error Unknown firmware APP "$(APP)")
endif
ifeq ($(APP),dma_bench)
APP_FLAGS := -DDMA_BENCH
SYMBOLS := $(BUILD_DIR)/bench_symbols.vh
endif
RISCV_CC_FLAGS ?=
RISCV_LD_FLAGS ?=
ARCH := -march=rv32i -mabi=ilp32
CFLAGS := $(ARCH) -Os -ffreestanding -fno-builtin -fno-pic -msmall-data-limit=0 -mno-relax -Wall -Wextra -I. $(APP_FLAGS)
ELF := $(BUILD_DIR)/$(APP).elf
BIN := $(BUILD_DIR)/$(APP).bin
ROM := $(BUILD_DIR)/boot_rom.v

.PHONY: all check-tools
all: $(ROM) $(SYMBOLS)

check-tools:
	@command -v "$(RISCV_CC)" >/dev/null && command -v "$(RISCV_OBJCOPY)" >/dev/null || { \
	    echo 'RV32 bare-metal compiler and objcopy required. Set CROSS or RISCV_CC and RISCV_OBJCOPY.' >&2; exit 1; }

$(ELF): start.S $(SOURCE) uart_drv.h dma_drv.h link.ld Makefile | check-tools
	mkdir -p "$(BUILD_DIR)"
	"$(RISCV_CC)" $(RISCV_CC_FLAGS) $(CFLAGS) $(RISCV_LD_FLAGS) -nostdlib -Wl,--no-relax -T link.ld -o "$@" start.S $(SOURCE)

$(BIN): $(ELF)
	"$(RISCV_OBJCOPY)" -O binary "$<" "$@"

$(ROM): $(BIN) gen_boot_rom.py
	$(PYTHON) gen_boot_rom.py "$<" "$@"

ifneq ($(SYMBOLS),)
$(SYMBOLS): $(ELF)
	"$(RISCV_NM)" "$<" | awk '$$3 ~ /^(bench_(src|dst|background|cpu_work|cpu_work_end)|background_memory)$$/ {printf "`define %s 32\x27h%s\n", $$3, $$1}' > "$@"
	test "$$(wc -l < "$@")" -eq 6
endif
