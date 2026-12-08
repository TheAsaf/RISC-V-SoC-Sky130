# Minimal OpenDB harness for the locked SRAM macro.
read_lef $::env(SKY130_TECH_LEF)
read_lef $::env(SKY130_SC_LEF)
read_lef $::env(SRAM_LEF)
read_liberty $::env(SKY130_SC_LIB)
read_liberty $::env(SRAM_LIB)
read_verilog tb/macro/macro_floorplan_top.v
link_design macro_floorplan_top
initialize_floorplan -site unithd -die_area {0 0 700 600} -core_area {20 20 680 580}
make_tracks
place_macro -macro_name u_sram -location {100 100} -orientation R0
place_pins -hor_layers met3 -ver_layers met2

add_global_connection -net VDD -inst_pattern {^u_sram$} -pin_pattern {^vccd1$} -power
add_global_connection -net VSS -inst_pattern {^u_sram$} -pin_pattern {^vssd1$} -ground
global_connect
set_voltage_domain -name CORE -power VDD -ground VSS
define_pdn_grid -name core -voltage_domain CORE -pins {met5} -starts_with POWER
add_pdn_stripe -grid core -layer met5 -width 3.0 -pitch 80 -offset 20 -spacing 30
define_pdn_grid -macro -instances {u_sram} -name sram_grid -halo {2 2}
add_pdn_connect -grid sram_grid -layers {met4 met5}
pdngen

set block [ord::get_db_block]
set inst [$block findInst u_sram]
if {$inst == "NULL" || [[$inst getMaster] getName] != "sky130_sram_1kbyte_1rw1r_32x256_8"} {
    error "missing SRAM instance or incorrect LEF master"
}
set signals 0
foreach iterm [$inst getITerms] {
    set pin [[$iterm getMTerm] getName]
    set net [$iterm getNet]
    if {$net == "NULL"} {
        error "unconnected macro pin $pin"
    }
    if {$pin eq "vccd1" || $pin eq "vssd1"} {
        set supply [expr {$pin eq "vccd1" ? "VDD" : "VSS"}]
        if {[$net getName] ne $supply || [llength [$net getSWires]] == 0} {
            error "macro supply $pin is not on $supply special routing"
        }
        continue
    }
    set bterm [$block findBTerm $pin]
    if {$bterm == "NULL" || [$bterm getNet] ne $net || [llength [$bterm getBPins]] == 0} {
        error "macro signal $pin lacks a placed top-level pin on the same net"
    }
    incr signals
}

if {$signals != 121} {
    error "unexpected number of connected SRAM signal pins: $signals"
}
check_power_grid -net VDD
check_power_grid -net VSS
set_routing_layers -signal met1-met4
pin_access
write_db build/macro/floorplan.odb
write_def build/macro/floorplan.def
puts "PASS: SRAM placed; $signals placed signal pin connections; VDD and VSS PDN connectivity"
