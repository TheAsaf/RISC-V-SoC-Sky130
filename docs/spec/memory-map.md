# Phase 1 memory map and boot

| Byte address range | Region |
|---|---|
| `0x0000_0000–0x0000_07ff` | 2 KiB read-only boot ROM |
| `0x1000_0000–0x1000_03ff` | 1 KiB writable SRAM, byte strobes and combinational reads |
| `0x2000_0000–0x2000_000f` | UART MMIO |
| Other addresses | Acknowledge and return zero |

The ROM holds the reset jump at `0x0` and IRQ jump at `0x10`. Startup copies the ROM load image of `.data` to SRAM, clears `.bss`, and installs a 16-byte-aligned stack at `0x1000_0400`. The linker reserves 256 bytes for the stack and rejects overlapping writable sections or ROM overflow. The SRAM has no synthesized power-up contents.

Build `make firmware APP=uart_smoke` to link the RV32I ELF, extract the ROM image, and generate `build/firmware/boot_rom.v`. The simulator and synthesis consume the same generated Verilog. Instruction and initialized data bytes share the ROM. SRAM holds mutable data and the stack.

PicoRV32 uses its IRQ q-registers to hold return PC and pending bits. The ISR saves all ABI caller-saved registers, keeps the stack aligned for C, and returns with `retirq`. The UART drives bit 3. Bit 4 is reserved and tied low. Both use the level-sensitive setting. The smoke firmware transmits `UV` after startup checks, then `P` after an external UART interrupt returns and the register-context probe passes.
