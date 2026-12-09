# Sky130 HD rails and the OpenRAM macro abutment pins in a common domain.
add_global_connection -net VDD -pin_pattern {^(VPWR|VPB)$} -power
add_global_connection -net VSS -pin_pattern {^(VGND|VNB)$} -ground
add_global_connection -net VDD -inst_pattern {.*u_macro$} -pin_pattern {^vccd1$} -power
add_global_connection -net VSS -inst_pattern {.*u_macro$} -pin_pattern {^vssd1$} -ground
global_connect
set_voltage_domain -name CORE -power VDD -ground VSS
define_pdn_grid -name core -voltage_domain CORE -pins {met5} -starts_with POWER
if {[info exists ::env(PHASE6)]} {
    add_pdn_stripe -grid core -layer met1 -width 0.48 -followpins
    add_pdn_connect -grid core -layers {met1 met4}
}
add_pdn_stripe -grid core -layer met4 -width 1.6 -pitch 100 -offset 20 -spacing 25
add_pdn_stripe -grid core -layer met5 -width 3.0 -pitch 80 -offset 20 -spacing 30
add_pdn_connect -grid core -layers {met4 met5}
define_pdn_grid -macro -instances [list $macro_path] -name sram_grid -halo {4 4}
add_pdn_connect -grid sram_grid -layers {met4 met5}
pdngen
