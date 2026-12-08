# UART register and transaction semantics

The four register offsets are byte addresses relative to `0x2000_0000`. Register fields occupy lane 0 and reads zero-extend the selected byte.

| Offset | Register | Behavior on an accepted request |
|---|---|---|
| `0x0` | TX_DATA | Write queues one byte. While full, wait for the serializer to take a byte. |
| `0x4` | RX_DATA | Read returns and pops the oldest byte. Empty reads return zero immediately. |
| `0x8` | STATUS | Read FIFO and error state. Write ones in bits 4–6 to clear sticky errors. |
| `0xC` | CTRL | Bits 0, 1 and 2 set parity enable, odd parity and RX IRQ enable. |

| STATUS bit | Meaning |
|---:|---|
| 0 | TX busy |
| 1 | TX FIFO empty |
| 2 | TX FIFO full |
| 3 | RX ready, retained for compatibility |
| 4 | Sticky framing error |
| 5 | Sticky parity error |
| 6 | Sticky RX overrun |
| 7 | RX FIFO empty |

A request has a side effect only on the edge that accepts it. TX and RX use eight entries each. A simultaneous pop and push returns the old head and admits the arrival, including at full occupancy. An empty read concurrent with arrival returns zero and leaves the new byte queued. Overrun drops the newest arrival and preserves the entire queue. Frames with a parity or stop error do not enter the FIFO. If both faults occur, both sticky bits set.

The byte strobes, including those derived by PicoRV32 for byte and halfword stores, qualify writes. All stores excluding lane 0 acknowledge without a UART side effect. On reads, PicoRV32 presents a word-aligned address and extracts subwords internally. Firmware should access RX_DATA at its aligned offset, since a subword RX_DATA read within that word still requests a pop.

TX captures parity settings when the serializer takes the byte. RX captures them when the synchronized line first presents a candidate start bit. A CTRL write on the same edge as either capture applies to subsequent frames. The IRQ is level-sensitive while enabled and RX is nonempty.
