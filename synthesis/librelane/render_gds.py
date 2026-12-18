#!/usr/bin/env python3
#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Module:    render_gds
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# File Name          : render_gds.py
# Module Description : Render the images of a hardened arvern macro: the whole
#                      layout, a close-up of the cells and the placement
#                      coloured by core block, on a dark and a light background.
#----------------------------------------------------------------------------
"""
Render the images of a LibreLane run of the arvern core.

    ./render_gds.py -rtl_config light -pdk sky130 -tag light_40ns_u40

writes results/<pdk>/<persona>/render/<tag>_{layout,detail,blocks}_{dark,light}.png:
the whole layout (metal layers), a close-up of a few rows of cells (diffusion,
poly and the first metals) and the placement coloured by core block
(floorplan_blocks.py). The layouts are drawn by KLayout in LibreLane's
container, with the PDK's layer file and the colours below.
"""
import argparse
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
IMAGE = "ghcr.io/librelane/librelane:3.0.17"
DARK, LIGHT = "#0b0f17", "#ffffff"

# per PDK: layer file, layout layers (bottom to top), close-up layers, cell LEF
PDKS = {
    "sky130": dict(
        variant="sky130A", lyp="sky130A/libs.tech/klayout/tech/sky130A.lyp",
        lef="sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef",
        metals=["68/20", "69/20", "70/20", "71/20", "72/20"],
        detail=[("65/20", "diff"), ("66/20", "poly"), ("67/20", "li"), ("68/20", "m1"), ("69/20", "m2")]),
    "ihp": dict(
        variant="ihp-sg13g2", lyp="ihp-sg13g2/libs.tech/klayout/tech/sg13g2.lyp",
        lef="ihp-sg13g2/libs.ref/sg13g2_stdcell/lef/sg13g2_stdcell.lef",
        metals=["8/0", "10/0", "30/0", "50/0", "67/0", "126/0", "134/0"],
        detail=[("1/0", "diff"), ("5/0", "poly"), ("8/0", "m1"), ("10/0", "m2"), ("30/0", "m3")]),
    "gf180": dict(
        variant="gf180mcuD", lyp="gf180mcuD/libs.tech/klayout/tech/gf180mcu.lyp",
        lef="gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/lef/gf180mcu_fd_sc_mcu7t5v0.lef",
        metals=["34/0", "36/0", "42/0", "46/0", "81/0"],
        detail=[("22/0", "diff"), ("30/0", "poly"), ("34/0", "m1"), ("36/0", "m2"), ("42/0", "m3")]),
}
# metal colours, bottom to top (the top metal carries the power straps)
METAL_DARK = ["#2f6f9f", "#8e5cc9", "#f07f2e", "#7cc0ea", "#c79bf2", "#e6eaf2", "#d9b48f"]
METAL_LIGHT = ["#9cc7e6", "#c7a8ec", "#f5a868", "#5aa2d6", "#9b6fd0", "#3a4458", "#a07850"]
DETAIL = {"diff": "#3c8d55", "poly": "#d0453a", "li": "#9aa6bd:1", "m1": "#3f8fc4", "m2": "#b07ce8", "m3": "#f07f2e"}


def default_pdk_root():
    if os.environ.get("PDK_ROOT"):
        return os.environ["PDK_ROOT"]
    local = HERE / "libraries" / "open_pdks"
    return str(local) if local.exists() else str(Path.home() / ".ciel")


def klayout(gds, lyp, out, mounts, **params):
    cmd = ["docker", "run", "--rm"]
    for m in mounts:
        cmd += ["-v", f"{m}:{m}"]
    cmd += [IMAGE, "klayout", "-b", "-r", str(HERE / "klayout_render.py"),
            "-rd", f"gds={gds}", "-rd", f"lyp={lyp}", "-rd", f"out={out}"]
    for k, v in params.items():
        cmd += ["-rd", f"{k}={v}"]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)
    print(f"  {out}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-rtl_config", "--rtl_config", default="light")
    ap.add_argument("-pdk", "--pdk", default="sky130", choices=sorted(PDKS))
    ap.add_argument("-tag", "--tag", required=True, help="the LibreLane run tag")
    ap.add_argument("-size", "--size", type=int, default=2400, help="image width in pixels")
    ap.add_argument("-detail", "--detail", default="24,15", help="close-up window in um (w,h)")
    ap.add_argument("-pdk_root", "--pdk_root", default=default_pdk_root())
    ap.add_argument("-o", "--out", default=str(HERE / "results"))
    args = ap.parse_args()

    p = PDKS[args.pdk]
    pdk_root = Path(args.pdk_root).expanduser().resolve()
    run = Path(args.out) / args.pdk / args.rtl_config / "runs" / args.tag / "final"
    gds, def_file = run / "gds" / "arvern.gds", run / "def" / "arvern.def"
    if not gds.is_file():
        sys.exit(f"error: {gds} not found")
    out = Path(args.out) / args.pdk / args.rtl_config / "render"
    out.mkdir(parents=True, exist_ok=True)
    mounts = [str(HERE), str(pdk_root), str(out.resolve())]
    lyp = pdk_root / p["lyp"]
    w, h = (float(v) for v in args.detail.split(","))

    for theme, bg, metal in (("dark", DARK, METAL_DARK), ("light", LIGHT, METAL_LIGHT)):
        cols = ",".join(f"{ld}:{metal[i]}:0" for i, ld in enumerate(p["metals"]))
        transp = "1" if theme == "dark" else "0"      # blending darkens on white: opaque layers there
        klayout(gds, lyp, out / f"{args.tag}_layout_{theme}.png", mounts, width=args.size, height=args.size,
                layers=",".join(p["metals"]), colors=cols, bg=bg, transparent=transp)
        cols = ",".join(f"{ld}:{DETAIL[k] if ':' in DETAIL[k] else DETAIL[k] + ':0'}" for ld, k in p["detail"])
        klayout(gds, lyp, out / f"{args.tag}_detail_{theme}.png", mounts, width=args.size,
                height=int(args.size * h / w), layers=",".join(ld for ld, _ in p["detail"]), colors=cols,
                size=f"{w},{h}", center="0.5,0.5", bg=bg, transparent=transp)
        blocks = out / f"{args.tag}_blocks_{theme}.png"
        subprocess.run([sys.executable, str(HERE / "floorplan_blocks.py"), str(def_file), "--lef",
                        str(pdk_root / p["lef"]), "-o", str(blocks), "--width", str(args.size), "--bg", bg,
                        "--fg", "#e6eaf2" if theme == "dark" else "#1a2233",
                        "--fill", "#202838" if theme == "dark" else "#e4e8ef"], check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
