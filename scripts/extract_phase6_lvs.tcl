gds readonly true
gds rescale false
gds read $::env(PHASE6_GDS)
load soc_top
select top cell
extract do local
extract no capacitance
extract no coupling
extract no resistance
extract all
ext2spice lvs
ext2spice -o extracted.spice
quit -noprompt
