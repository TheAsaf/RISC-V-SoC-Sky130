# UART collision counterexample

The original UART from commit `7de97c73699fdbdb86e2729457f9f2758f9071a9` loses a newly arriving byte and a newly latched error when software reads or clears the corresponding register on the same edge. The original source is retrieved from Git during replay. [Original RTL](https://github.com/TheAsaf/RISC-V-SoC-Sky130/blob/7de97c73699fdbdb86e2729457f9f2758f9071a9/rtl/uart_top.v)

| Edge | Original behavior | Corrected behavior |
|---|---|---|
| RX read and arrival | The read sees the old byte. The RX latch receives the new byte, but the later nonblocking assignment clears `rx_ready`. | The RX FIFO pops the old head and pushes the new byte on the same edge. The new byte remains readable. |
| STATUS W1C and a framing event | The framing event schedules a set. The later W1C assignment clears that same flag. | The next error state is `(errors & ~accepted_clear_mask) | new_events`, which keeps the new event set. |

The [Phase 1 fix](https://github.com/TheAsaf/RISC-V-SoC-Sky130/commit/864af76) introduced the RX FIFO and set-dominant W1C. The current CDC bridge also gives delivered error events priority over software clears. [Corrected UART module](../../rtl/uart_top.v) · [CDC register bridge](../../rtl/uart_cdc_bridge.v)

```sh
make reproduce-bug BUG=uart-rx-read-arrival
python3 scripts/verify_phase5.py formal-counterexample
make formal FORMAL_CASE=uart_regs
```

The directed replay compiled both designs with exit `0`. The original simulation exited `1` after both named collision failures. The corrected simulation exited `0` after both named passes. The replay wrapper verifies these exact outcomes and retains the waveforms. SMTBMC with Z3 reached the original W1C assertion failure at step 44 using a 4-clock UART bit period. The corrected W1C property passed PDR, and an independent cover task reached the collision stimulus.

[Original formal VCD](uart-w1c-original.vcd) · [CI for commit `57fa8bd6aebe226c1b395c6c8a635a4cd25cc9fe`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307453764) · [Logs and traces](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48307453764/artifacts/16285952387)

The final pinned run reproduced the original failure and passed the corrected proof. [Final verification run at commit `02d8844e79178bc3cad7760c8d035f0c4d6580ea`](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414543) · [Raw logs, exit codes, JUnit and VCDs](https://github.com/TheAsaf/RISC-V-SoC-Sky130/actions/runs/48311414543/artifacts/16289316574)

![Original UART W1C counterexample from SMTBMC](../images/uart-w1c-counterexample.png)

The two asserted signals at step 42 mark the simultaneous hardware event and software clear. At step 43 the readback bit is low. SMTBMC reports the sampled assertion failure at step 44. [Trace, replay and figure command](../portfolio.md#formal-counterexample)
