# Phase 2 SRAM integration

The memory scoreboard drives the same data-phase interface for all three variants. FF combinational SRAM completes each read or write in one data-phase cycle. FF registered and macro registered SRAM launch once and complete in two data-phase cycles. The real macro samples controls on the rising clock edge and returns data or commits a write after the falling edge. The wrapper only acknowledges on the following rising edge. Its spare read port is disabled and has a tied clock and address.

Reset aborts a pending response and prevents a new launch. A synchronous write already launched can persist. Each test checks both reset before launch and clearing the outstanding state. The FF variants run unknown and randomized power-up tests in Icarus. The locked macro behavior model runs in Verilator with default and randomized power-up storage.

The pinned Linux run maps `ff-comb`, `ff-reg`, and `macro-reg` with the same SoC sources and standard-cell Liberty. The historical Phase 1 netlist stays with its qualified commit. The full macro SoC OpenDB checks real Liberty linkage, a clock-to-output timing arc, macro LEF obstructions, and both special-routed supplies. A companion OpenROAD floorplan places every macro signal pin and reports pin access separately from the still-unplaced SoC standard cells.

The only macro timing corner in this qualification is TT, 1.8 V, 25 °C. Floorplan qualification does not establish routed timing closure.
