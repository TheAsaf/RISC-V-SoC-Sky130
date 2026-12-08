BUILD_DIR ?= ../build/firmware
PYTHON ?= python3
CROSS ?= $(firstword $(foreach p,riscv32-none-elf riscv32-unknown-elf riscv64-unknown-elf,\
                     $(if $(shell command -v $(p)-gcc 2>/dev/null),$(p))))
RISCV_CC ?= $(CROSS)-gcc
RISCV_OBJCOPY ?= $(CROSS)-objcopy
RISCV_CC_FLAGS ?=
RISCV_LD_FLAGS ?=
ARCH := -march=rv32i -mabi=ilp32
CFLAGS := $(ARCH) -Os -ffreestanding -fno-builtin -fno-pic -msmall-data-limit=0 -mno-relax -Wall -Wextra
ELF := $(BUILD_DIR)/uart_smoke.elf
BIN := $(BUILD_DIR)/uart_smoke.bin
ROM := $(BUILD_DIR)/boot_rom.v

.PHONY: all check-tools
all: $(ROM)

check-tools:
	@command -v "$(RISCV_CC)" >/dev/null && command -v "$(RISCV_OBJCOPY)" >/dev/null || { \
	    echo 'RV32 bare-metal compiler and objcopy required. Set CROSS or RISCV_CC and RISCV_OBJCOPY.' >&2; exit 1; }

$(ELF): start.S main.c uart_drv.h link.ld Makefile | check-tools
	mkdir -p "$(BUILD_DIR)"
	"$(RISCV_CC)" $(RISCV_CC_FLAGS) $(CFLAGS) $(RISCV_LD_FLAGS) -nostdlib -Wl,--no-relax -T link.ld -o "$@" start.S main.c

$(BIN): $(ELF)
	"$(RISCV_OBJCOPY)" -O binary "$<" "$@"

$(ROM): $(BIN) gen_boot_rom.py
	$(PYTHON) gen_boot_rom.py "$<" "$@"
