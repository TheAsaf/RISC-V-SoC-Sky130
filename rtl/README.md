# SoC RTL

The top level is `soc_top.v`. Its reset synchronizer distributes reset to the PicoRV32 core and the UART. The single-clock data path uses the CPU's native request/ready handshake. `soc_bus.v` decodes generated boot ROM, writable SRAM and UART MMIO.

- [Module structure](../docs/physical_structure.md)
- [Memory map, startup and IRQ](../docs/spec/memory-map.md)
- [UART transactions, FIFO behavior and error flags](../docs/spec/uart.md)
