read_db $::env(CDC_OUT)/routed.odb
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
read_sdc openlane/soc/soc_top.sdc
source scripts/report_phase6.tcl
