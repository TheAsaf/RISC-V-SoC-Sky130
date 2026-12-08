layout = RBA::Layout.new
layout.read($gds)
cell = layout.cell($macro)
raise "macro #{$macro} is missing from GDS" unless cell && cell.is_top?

bbox = cell.bbox
width = bbox.width * layout.dbu
height = bbox.height * layout.dbu
tolerance = layout.dbu
if (width - $lef_width.to_f).abs > tolerance || (height - $lef_height.to_f).abs > tolerance
  raise "GDS and LEF footprints differ for #{$macro}"
end
puts "PASS: SRAM GDS top cell and footprint agree with LEF"
