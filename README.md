# RISC-V SoC on Sky130

A PicoRV32 RV32I core boots from a generated on-chip ROM and services a memory-mapped UART interrupt. The UART has independent eight-entry TX and RX FIFOs, optional parity and sticky error reporting. The project targets the Sky130 HD standard-cell library.

- [Memory map, ROM boot and interrupt ABI](docs/spec/memory-map.md)
- [UART registers and transaction semantics](docs/spec/uart.md)
- [Pinned Linux implementation environment](openlane/soc/README.md)
- [Upgrade plan](docs/upgrade-plan.md)

```sh
make firmware APP=uart_smoke
make unit SUITE=uart
make e2e TEST=cold-boot-uart MEM=ff-comb
make e2e TEST=uart-irq-context MEM=ff-comb
make legacy-regression
```

The firmware build requires bare-metal RISC-V GCC and objcopy. The directed simulation uses Icarus Verilog. The cold-boot tests drive reset and the UART pins, exercise startup with unknown and randomized SRAM, and check an interrupt return with live registers.
