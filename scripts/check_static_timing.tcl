# Check the actual routed drivers of pins that are outside synchronous timing.
read_db $::env(SIGNOFF_BUILD)/routed.odb
set block [ord::get_db_block]

proc single_output {net} {
    if {$net eq "NULL"} { error "missing net on static timing endpoint" }
    set drivers {}
    foreach term [$net getITerms] {
        if {[$term getIoType] eq "OUTPUT"} { lappend drivers $term }
    }
    if {[llength $drivers] != 1} { error "expected a single driver on [$net getName]" }
    return [lindex $drivers 0]
}

proc verify_tie {term level} {
    if {$term eq "NULL"} { error "missing pin on a static timing endpoint" }
    set driver [single_output [$term getNet]]
    if {[[[$driver getInst] getMaster] getName] ne "sky130_fd_sc_hd__conb_1" ||
        [[$driver getMTerm] getName] ne $level} {
        error "expected a direct $level tie on [$term getName]"
    }
}

foreach stem {u_reset.reset_meta u_apb.u_uart.u_link.u_sys_reset.reset_meta u_apb.u_uart.u_link.u_uart_reset.reset_meta} {
    set driver [single_output [$block findNet $stem]]
    set reg [$driver getInst]
    if {[[$driver getMTerm] getName] ne "Q" || ![string match *dfrtp* [[$reg getMaster] getName]]} {
        error "expected reset synchronizer flop at $stem"
    }
    verify_tie [$reg findITerm D] HI
    puts "STATIC_ALLOW endpoints [$reg getName]/D"
}

set path u_bus.u_sram.g_macro.u_mem.u_macro
set inst [$block findInst $path]
verify_tie [$inst findITerm csb1] HI
puts "STATIC_ALLOW endpoints $path/csb1"
verify_tie [$inst findITerm clk1] LO
puts "STATIC_ALLOW unclocked $path/clk1"
for {set bit 0} {$bit < 8} {incr bit} {
    set name [format {addr1[%d]} $bit]
    verify_tie [$inst findITerm $name] LO
    puts "STATIC_ALLOW endpoints $path/$name"
}
