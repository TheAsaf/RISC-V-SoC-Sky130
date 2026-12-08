read_lef $::env(SKY130_TECH_LEF)
read_lef $::env(SKY130_SC_LEF)
read_lef $::env(SRAM_LEF)
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
read_verilog $::env(MAPPED_VERILOG)
link_design soc_top
read_sdc openlane/soc/soc_top.sdc

set block [ord::get_db_block]
set macros {}
foreach inst [$block getInsts] {
    if {[[$inst getMaster] getName] eq $::env(SRAM_CELL)} { lappend macros $inst }
}
if {[llength $macros] != 1} { error "expected exactly one linked SRAM instance" }
set macro [lindex $macros 0]
set macro_path [$macro getName]
set sta_macro [get_cells $macro_path]
set lib_cell [get_lib_cells -of_objects $sta_macro]
if {[llength $lib_cell] != 1 || [get_name $lib_cell] ne $::env(SRAM_CELL)} {
    error "the SRAM instance is missing its Liberty timing cell"
}
set clk_pin [get_pins $macro_path/clk0]
set data_pin [get_pins [format {%s/dout0[0]} $macro_path]]
if {[llength $clk_pin] != 1 || [llength $data_pin] != 1 ||
    [llength [get_timing_edges -from $clk_pin -to $data_pin]] == 0} {
    error "the linked SRAM instance is missing the clk0-to-dout0 timing arc"
}
puts "PASS: linked SRAM Liberty and instance clock-to-data timing arc at TT 1.8 V 25 C"

initialize_floorplan -site unithd -die_area $::env(DIE_AREA) -core_area $::env(CORE_AREA)
make_tracks
place_macro -macro_name $macro_path -location $::env(MACRO_LOCATION) -orientation R0
place_pins -hor_layers met3 -ver_layers met2
source openlane/soc/pdn_macro.tcl

foreach {pin supply} {vccd1 VDD vssd1 VSS} {
    set iterm [$macro findITerm $pin]
    if {$iterm eq "NULL"} { error "SRAM supply pin $pin is missing" }
    set net [$iterm getNet]
    if {$net eq "NULL" || [$net getName] ne $supply || [llength [$net getSWires]] == 0} {
        error "SRAM $pin is not connected to a special-routed $supply"
    }
}
check_power_grid -net VDD -floorplanning
check_power_grid -net VSS -floorplanning
puts "PASS: SRAM vccd1/VDD and vssd1/VSS connected to the SoC PDN"

set master [$macro getMaster]
set obstruction_count [llength [$master getObstructions]]
if {$obstruction_count == 0} { error "no SRAM routing obstructions loaded from LEF" }
puts "PASS: loaded $obstruction_count SRAM LEF routing obstructions"
set units [$block getDefUnits]
set die [$block getDieArea]
set core [$block getCoreArea]
puts "METRIC macro_width_um=[expr {double([$master getWidth])/$units}] macro_height_um=[expr {double([$master getHeight])/$units}]"
puts "METRIC floorplan_die_area_um2=[expr {double([$die dx])*[$die dy]/$units/$units}] floorplan_core_area_um2=[expr {double([$core dx])*[$core dy]/$units/$units}]"
write_db $::env(FLOORPLAN_DIR)/floorplan.odb
write_def $::env(FLOORPLAN_DIR)/floorplan.def
