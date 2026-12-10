"""Check separation of the top-level supply networks on the routed GDS metal stack."""

import os
from pathlib import Path

import pya


def main():
    layout = pya.Layout()
    layout.read(str(Path(os.environ["SIGNOFF_BUILD"]) / "routed.gds"))
    top = layout.cell("soc_top")
    if top is None:
        raise ValueError("routed GDS has no soc_top")
    labels = {"VDD": [], "VSS": []}
    for shape in top.shapes(layout.layer(72, 5)).each():
        if shape.is_text() and shape.text.string in labels:
            labels[shape.text.string].append(shape.text.trans.disp)
    extractor = pya.LayoutToNetlist(pya.RecursiveShapeIterator(layout, top, []))
    metals = {layer: extractor.make_polygon_layer(layout.layer(layer, 20), f"wire{layer}")
              for layer in range(67, 73)}
    for metal in metals.values():
        extractor.connect(metal)
    for layer in range(67, 72):
        cut = extractor.make_polygon_layer(layout.layer(layer, 44), f"cut{layer}")
        extractor.connect(cut, metals[layer])
        extractor.connect(cut, metals[layer + 1])
    extractor.extract_netlist()
    rails = {}
    for name, positions in labels.items():
        nets = [extractor.probe_net(metals[72], pos) for pos in positions]
        if not nets or any(net is None for net in nets):
            raise ValueError(f"{name} labels are absent or have no met5 geometry")
        keys = {(net.circuit().name, net.cluster_id) for net in nets}
        if len(keys) != 1:
            raise ValueError(f"{name} labels are distributed across multiple networks")
        rails[name] = keys.pop()
    if rails["VDD"] == rails["VSS"]:
        raise ValueError("VDD and VSS share a network in the streamed li1-to-met5 geometry")
    print("PASS: streamed GDS VDD and VSS are separate on li1 through met5")


main()
