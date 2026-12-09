"""Render the routed GDS with the Sky130 layer properties in KLayout."""

import os
import pya

directory = os.environ["SIGNOFF_BUILD"]
view = pya.LayoutView()
view.load_layout(f"{directory}/routed.gds", 0)
view.load_layer_props(os.environ["SKY130_LYP"])
view.max_hier()
view.zoom_fit()
view.save_image(f"{directory}/routed-layout.png", 1500, 1300)
