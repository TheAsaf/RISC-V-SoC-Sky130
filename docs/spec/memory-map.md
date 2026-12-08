# Memory map and boot

| Byte address range | Region |
|---|---|
| `0x0000_0000–0x0000_1fff` | 8 KiB read-only boot ROM |
| `0x0001_0000–0x0001_03ff` | 1 KiB writable SRAM with byte strobes. Latency depends on the memory variant. |
| `0x2000_0000–0x2000_000f` | UART MMIO |
| `0x2000_0100` | PicoRV32 sticky bus-fault status |
| `0x2000_1000–0x2000_101f` | DMA control and status registers |
| Other addresses | AHB-Lite error, translated to zero data and sticky fault on the CPU port |

The ROM holds the reset jump at `0x0` and IRQ jump at `0x10`. Startup copies the ROM load image of `.data` to SRAM, clears `.bss`, and installs a 16-byte-aligned stack at `0x0001_0400`. The linker reserves 256 bytes for the stack and rejects overlapping writable sections or ROM overflow. The SRAM has no synthesized power-up contents.

Build `make firmware APP=uart_smoke` to link the RV32I ELF, extract the ROM image, and generate `build/firmware/boot_rom.v`. The simulator and synthesis consume the same generated Verilog. Instruction and initialized data bytes share the ROM. SRAM holds mutable data and the stack.

PicoRV32 uses its IRQ q-registers to hold return PC and pending bits. The ISR saves all ABI caller-saved registers, keeps the stack aligned for C, and returns with `retirq`. The UART drives level-sensitive bit 3. DMA drives level-sensitive bit 4. The smoke firmware transmits `UV` after startup checks, then `P` after an external UART interrupt returns and the register-context probe passes.
