# rv32_soc RTL structure

| Module | Role |
|---|---|
| `soc_top` | Instantiates CPU, bus, memory and UART. Synchronizes reset release and exposes the UART interrupt. |
| `picorv32` | Upstream RV32I CPU with a 32-bit native memory interface. |
| `soc_bus` | Combinational address decoding, memory response routing and UART MMIO adaptation. |
| `soc_sram` | 256×32 writable array with byte strobes and a combinational read. |
| `boot_rom` | Generated 2 KiB read-only firmware image. |
| `uart_top` | UART MMIO registers, TX/RX FIFOs and IRQ. |
| `uart_tx`, `uart_rx` | Frame serialization, receive sampling and parity. |
| `sync_fifo` | Single-clock queue with a fall-through read. |

### uart_tx

<p align="center">
  <img src="images/struct_uart_tx.svg" width="900" alt="uart_tx RTL structure" />
</p>

5-state FSM: `IDLE → START → DATA(8) → PARITY? → STOP`.
Key registers: `baud_cnt [15:0]`, `bit_idx [2:0]`, `shift_reg [7:0]`, `parity_bit`, `state [2:0]`.
The `baud_tick` wire gates all state transitions — all paths are single-clock.

### uart_rx

<p align="center">
  <img src="images/struct_uart_rx.svg" width="900" alt="uart_rx RTL structure" />
</p>

Matching RX FSM with 2-FF input synchroniser (`rx_meta → rx_sync`).
Half-baud sampling: `half_baud_tick` centres the sample point.
Outputs `rx_data [7:0]`, `rx_valid`, `frame_err`, `parity_err` as single-cycle pulses.

### sync_fifo

<p align="center">
  <img src="images/struct_sync_fifo.svg" width="680" alt="sync_fifo RTL structure" />
</p>

Extra-pointer-bit scheme: `wr_ptr` and `rd_ptr` are `ADDR_WIDTH+1` bits wide.
The MSB tracks the wrap count — `full` when MSBs differ and lower bits match;
`empty` when the full pointers are equal. Read is combinational (fall-through).

---

## FIFO pointers

Each pointer has one extra bit. Equal pointers identify an empty queue. Equal address bits with distinct wrap bits identify a full queue. The read value is visible at the current head address.

`docs/show_rtl_struct.ys` generates RTL-level `yosys show` graphs. See the [implementation summary](reports/design_summary.md) for the Sky130-mapped synthesis commands.
