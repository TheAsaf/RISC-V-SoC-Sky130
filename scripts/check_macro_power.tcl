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

