#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          File:      klayout_render.py
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# KLayout batch script (klayout -b -r): render a GDS to a PNG with the PDK's
# layer colours, a chosen set of layers and an optional zoom window.
# Variables (klayout -rd name=value): gds, lyp, out, width, height,
# layers ("l/d,l/d,..."), box ("x1,y1,x2,y2" in um) or size ("w,h" in um) around
# center ("fx,fy", fractions of the cell; default 0.5,0.5), else the whole cell,
# colors ("l/d:#rrggbb:stipple,..."), bg (background colour), oversampling.
#----------------------------------------------------------------------------
import pya

width  = int(globals().get("width", "2400"))
height = int(globals().get("height", "2400"))
keep   = {tuple(int(v) for v in s.split("/")) for s in globals().get("layers", "").split(",") if s}
box    = [float(v) for v in globals().get("box", "").split(",") if v]
bg     = globals().get("bg", "#0b0f17")
osamp  = int(globals().get("oversampling", "3"))
transp = globals().get("transparent", "1") == "1"   # overridden layers blend with the ones below
# "l/d:#rrggbb:dither,..." overrides the colour (and the stipple index) of a layer
style  = {}
for s in globals().get("colors", "").split(","):
    if s:
        ld, col, *dith = s.split(":")
        style[tuple(int(v) for v in ld.split("/"))] = (int(col.lstrip("#"), 16), int(dith[0]) if dith else 0)

view = pya.LayoutView()
view.load_layout(gds, 0)
view.load_layer_props(lyp)
view.max_hier()
view.set_config("background-color", bg)
view.set_config("grid-visible", "false")
view.set_config("text-visible", "false")
view.set_config("cell-box-visible", "false")

it = view.begin_layers()
while not it.at_end():
    node = it.current()
    ld = (node.source_layer, node.source_datatype)
    if keep:
        node.visible = ld in keep
    if ld in style:
        col, dith = style[ld]
        node.fill_color = col
        node.frame_color = col
        node.dither_pattern = dith
        node.width = 0
        node.transparent = transp
    it.next()

whole = view.cellview(0).cell.dbbox()
size = [float(v) for v in globals().get("size", "").split(",") if v]   # "w,h" um around "center" (fractions)
if box:
    target = pya.DBox(box[0], box[1], box[2], box[3])
elif size:
    fx, fy = [float(v) for v in globals().get("center", "0.5,0.5").split(",")]
    cx, cy = whole.left + fx * whole.width(), whole.bottom + fy * whole.height()
    target = pya.DBox(cx - size[0] / 2, cy - size[1] / 2, cx + size[0] / 2, cy + size[1] / 2)
else:
    target = whole
view.zoom_box(target)
view.save_image_with_options(out, width, height, 0, osamp, 0, target, False)
