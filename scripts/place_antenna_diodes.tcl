# Use sinks from the measured detailed-route report, where global estimates
# missed the final metal geometry. Preserve all signal endpoints.
set block [ord::get_db_block]
set master [[ord::get_db] findMaster sky130_fd_sc_hd__diode_2]
if {$master eq "NULL"} { error "antenna diode master unavailable" }
set targets [open $::env(ANTENNA_TARGETS) r]
set count 0
while {[gets $targets line] >= 0} {
    if {$line eq "" || [string index $line 0] eq "#"} { continue }
    lassign $line expected path
    set split_pos [string last / $path]
    set receiver [$block findInst [string range $path 0 [expr {$split_pos - 1}]]]
    if {$receiver eq "NULL"} { error "antenna receiver $path not found" }
    set sink [$receiver findITerm [string range $path [expr {$split_pos + 1}] end]]
    if {$sink eq "NULL" || [$sink getNet] eq "NULL" || [[$sink getNet] getName] ne $expected} {
        error "antenna target $path no longer belongs to $expected"
    }
    set diode [odb::dbInst_create $block $master TARGETED_ANTENNA_[incr count]]
    [$diode findITerm DIODE] connect [$sink getNet]
    lassign [$receiver getLocation] x y
    $diode setLocation $x $y
    $diode setPlacementStatus PLACED
    puts "TARGETED_ANTENNA $expected $path [$diode getName]"
}
close $targets
if {$count == 0} { error "empty detailed-route antenna target list" }
global_connect
detailed_placement -max_displacement {10 10}
check_placement
