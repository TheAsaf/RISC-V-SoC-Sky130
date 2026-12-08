# UART smoke firmware

From the repository root, run `make firmware APP=uart_smoke` with a bare-metal RISC-V GCC and objcopy on PATH. Set `CROSS` to select a compiler prefix explicitly. The build writes the ELF, ROM binary and synthesizable ROM Verilog to `build/firmware/`.

The [memory map](../docs/spec/memory-map.md) describes startup, the ROM image and the interrupt ABI.
