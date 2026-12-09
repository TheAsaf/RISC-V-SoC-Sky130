# Area is computed from placed OpenDB masters in database units.
read_db $::env(METRICS_DB)
set block [ord::get_db_block]
set units [$block getDefUnits]
set die [$block getDieArea]
set core [$block getCoreArea]
set macro_area 0
set filler_area 0
set filler_cells 0
set cell_area 0
set cells 0
set clock_buffers 0
foreach inst [$block getInsts] {
    set master [$inst getMaster]
    set area [expr {double([$master getWidth])*[$master getHeight]/$units/$units}]
    if {[$master isBlock]} {
        set macro_area [expr {$macro_area+$area}]
    } elseif {[string match FILLER_* [$inst getName]]} {
        incr filler_cells
        set filler_area [expr {$filler_area+$area}]
    } else {
        incr cells
        set cell_area [expr {$cell_area+$area}]
        if {[string match clkbuf_* [$inst getName]]} { incr clock_buffers }
    }
}
puts [format {AREA {"die_um2":%.4f,"core_um2":%.4f,"standard_cells_um2":%.4f,"macro_um2":%.4f,"filler_um2":%.4f,"standard_cells":%d,"fillers":%d,"cts_clock_buffers":%d}} \
    [expr {double([$die dx])*[$die dy]/$units/$units}] \
    [expr {double([$core dx])*[$core dy]/$units/$units}] $cell_area $macro_area $filler_area $cells $filler_cells $clock_buffers]
