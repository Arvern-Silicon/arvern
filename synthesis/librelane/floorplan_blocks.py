#!/usr/bin/env python3
#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Module:    floorplan_blocks
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# File Name          : floorplan_blocks.py
# Module Description : Draw the placed standard cells of a hardened arvern
#                      macro coloured by the core block they belong to.
#----------------------------------------------------------------------------
"""
Draw the placement of a hardened arvern macro, each standard cell coloured by
the core block it belongs to (fetch, decode, register file, ALU, ...).

    ./floorplan_blocks.py results/sky130/light/runs/<tag>/final/def/arvern.def \\
        --lef <PDK>/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef -o blocks.png

With SYNTH_HIERARCHY_MODE=deferred_flatten, the cells keep their block in
their names (arv_alu_inst....) and the colouring is exact. After a flat
synthesis only the nets keep the names of the RTL: a cell is then given the
block of the named nets it drives or reads, and the other cells take the
majority block of their neighbours, one step at a time from every block
(nets of more than 40 pins, such as the clock and the reset, are left out):
an estimate.
"""
import argparse
import re
import sys
from collections import Counter, defaultdict

from PIL import Image, ImageDraw, ImageFont

BLOCKS = [  # (net-name prefix, label, colour)
    ("arv_alu_inst.WITH_MULDIV", "Multiply / divide", (240, 127, 46)),
    ("arv_int_registers_inst",   "Register file",     (124, 192, 234)),
    ("arv_fetch_inst",           "Fetch",             (199, 155, 242)),
    ("arv_decode_inst",          "Decode",            (233, 196, 106)),
    ("arv_alu_inst",             "ALU",               (231, 111, 81)),
    ("arv_load_store_inst",      "Load / store",      (102, 194, 165)),
    ("arv_csr_top_inst",         "CSRs and traps",    (141, 160, 203)),
    ("arv_uop_sequencer_inst",   "Zcmp sequencer",    (252, 141, 186)),
    ("arv_debug_dm_inst",        "Debug module",      (166, 216, 84)),
]
OTHER = (110, 118, 136)
FILLER = re.compile(r"(fill|tap|decap|diode|PHY_|TAP_|FILLER|ANTENNA)", re.I)


def block_of_net(name):
    name = name.lstrip("\\")
    for i, (prefix, _, _) in enumerate(BLOCKS):
        if name.startswith(prefix + ".") or name.startswith(prefix + "\\"):
            return i
    return None


def read_lef_sizes(path):
    sizes, macro = {}, None
    for line in open(path):
        t = line.split()
        if not t:
            continue
        if t[0] == "MACRO":
            macro = t[1]
        elif t[0] == "SIZE" and macro:
            sizes[macro] = (float(t[1]), float(t[3]))
    return sizes


def read_def(path):
    text = open(path).read()
    units = float(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))
    die = [float(v) / units for v in re.search(r"DIEAREA \( (-?\d+) (-?\d+) \) \( (-?\d+) (-?\d+) \)", text).groups()]
    comps = {}
    sec = text[text.index("\nCOMPONENTS"):text.index("END COMPONENTS")]
    for m in re.finditer(r"-\s+(\S+)\s+(\S+)[^;]*?\+\s+(?:PLACED|FIXED)\s+\(\s*(-?\d+)\s+(-?\d+)\s*\)\s+(\S+)", sec):
        comps[m.group(1)] = (m.group(2), float(m.group(3)) / units, float(m.group(4)) / units, m.group(5))
    nets = []
    sec = text[text.index("\nNETS"):text.index("END NETS")]
    for chunk in sec.split(";"):
        m = re.search(r"-\s+(\S+)", chunk)
        if not m:
            continue
        head = chunk.split("+", 1)[0]
        pins = [c for c, _ in re.findall(r"\(\s*(\S+)\s+(\S+)\s*\)", head) if c != "PIN"]
        nets.append((m.group(1), pins))
    return die, comps, nets


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("def_file")
    ap.add_argument("--lef", required=True, help="the standard-cell library LEF (cell sizes)")
    ap.add_argument("-o", "--out", default="blocks.png")
    ap.add_argument("--width", type=int, default=2400, help="image width in pixels")
    ap.add_argument("--bg", default="#0b0f17")
    ap.add_argument("--fg", default="#e6eaf2", help="legend text colour")
    ap.add_argument("--fill", default="#202838", help="colour of the filler, tap and decap cells")
    args = ap.parse_args()

    sizes = read_lef_sizes(args.lef)
    die, comps, nets = read_def(args.def_file)

    label = {}
    for c in comps:                                       # exact: synthesis kept the block in the cell name
        b = block_of_net(c)
        if b is not None:
            label[c] = b
    exact = len(label) > len(comps) // 10
    if not exact:                                         # estimate: through the named nets
        votes = defaultdict(Counter)
        adj = defaultdict(set)
        for name, pins in nets:
            b = block_of_net(name)
            if b is not None:
                for c in pins:
                    votes[c][b] += 1
            if 1 < len(pins) <= 40:
                for c in pins:
                    adj[c].update(pins)
        for c, v in votes.items():
            label[c] = v.most_common(1)[0][0]
        for _ in range(60):                               # fronts grow one step at a time from every block
            new = {}
            for c in comps:
                if c in label or FILLER.search(comps[c][0]):
                    continue
                v = Counter(label[n] for n in adj[c] if n in label)
                if v:
                    new[c] = v.most_common(1)[0][0]
            if not new:
                break
            label.update(new)

    w_um, h_um = die[2] - die[0], die[3] - die[1]
    scale = args.width / w_um
    legend_h = 70
    img = Image.new("RGB", (args.width, int(h_um * scale) + legend_h), args.bg)
    d = ImageDraw.Draw(img)
    used = Counter()
    for c, (cell, x, y, orient) in comps.items():
        cw, ch = sizes.get(cell, (0, 0))
        if orient in ("E", "W", "FE", "FW"):
            cw, ch = ch, cw
        x0, y1 = (x - die[0]) * scale, (die[3] - y) * scale
        box = [x0, y1 - ch * scale, x0 + max(cw * scale - 0.6, 0.6), y1 - 0.6]
        if FILLER.search(cell):
            col = args.fill
        elif c in label:
            col = BLOCKS[label[c]][2]
            used[label[c]] += cw * ch
        else:
            col = OTHER
        d.rectangle(box, fill=col)

    try:
        font = ImageFont.truetype("/System/Library/Fonts/Supplemental/Arial.ttf", 26)
    except OSError:
        font = ImageFont.load_default()
    x, y = 20, int(h_um * scale) + 22
    for i, (_, name, col) in enumerate(BLOCKS):
        if not used[i]:
            continue
        d.rectangle([x, y, x + 24, y + 24], fill=col)
        d.text((x + 34, y - 1), name, fill=args.fg, font=font)
        x += 34 + int(d.textlength(name, font=font)) + 34
    img.save(args.out)
    print(f"{args.out}: {len(comps)} cells, {len(label)} assigned to a block "
          f"({'from the cell names' if exact else 'estimated through the nets'})")


if __name__ == "__main__":
    sys.exit(main())
