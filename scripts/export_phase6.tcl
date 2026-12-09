set out $::env(SIGNOFF_BUILD)
read_db $out/routed.odb
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
write_cdl -include_fillers -masters [list $::env(SKY130_SC_CDL) $::env(SRAM_SPICE)] $out/schematic-top.cdl
write_cdl -include_fillers -masters [list $::env(SKY130_SC_SPICE) $::env(SRAM_SPICE)] $out/schematic-top.spice
write_verilog -include_pwr_gnd $out/powered.v
