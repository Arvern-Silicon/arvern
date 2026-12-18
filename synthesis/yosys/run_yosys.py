#!/usr/bin/env python3
#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Module:    run_yosys
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# File Name          : run_yosys.py
# Module Description : Synthesise the arvern core with Yosys on the open PDKs
#                      (sky130, gf180mcu, IHP SG13G2) for one or more personas
#                      and report the cell area of each build.
#----------------------------------------------------------------------------
"""
Synthesise the arvern core with Yosys on an open PDK's standard cells.

    ./run_yosys.py                                   # every persona, every PDK
    ./run_yosys.py -rtl_config light,classic -pdk ihp
    ./run_yosys.py -rtl_config ultra-dbg -pdk sky130 -keep_hier

The personas are those of the simulation and DC flows
(sim/rtl_sim/bin/rtl_sweep_configs.py), applied to the top level with
`chparam`. The PDKs are read from $PDK_ROOT, else libraries/open_pdks (a link to the PDKs, as `ciel`
installs them), else ~/.ciel. Each build writes results/<pdk>/<persona>/ (netlist, Yosys log,
cell statistics) and the run ends with an area table.
"""
import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
RTL = ROOT / "rtl" / "verilog"
sys.path.insert(0, str(ROOT / "sim" / "rtl_sim" / "bin"))
from rtl_sweep_configs import load_rtl_config, resolve_persona, PERSONAS  # noqa: E402

# Standard-cell library and typical corner of each PDK (the libraries LibreLane uses by default)
PDKS = {
    "sky130": ("sky130A",    "sky130_fd_sc_hd",        "lib/sky130_fd_sc_hd__tt_025C_1v80.lib"),
    "gf180":  ("gf180mcuD",  "gf180mcu_fd_sc_mcu7t5v0", "lib/gf180mcu_fd_sc_mcu7t5v0__tt_025C_5v00.lib"),
    "ihp":    ("ihp-sg13g2", "sg13g2_stdcell",          "lib/sg13g2_stdcell_typ_1p20V_25C.lib"),
}
DEFAULT_PERSONAS = ["light", "classic", "performance", "ultra"]


def default_pdk_root():
    """$PDK_ROOT, else this flow's libraries/open_pdks link (to the PDKs installed by ciel), else ~/.ciel"""
    if os.environ.get("PDK_ROOT"):
        return os.environ["PDK_ROOT"]
    local = HERE / "libraries" / "open_pdks"
    return str(local) if local.exists() else str(Path.home() / ".ciel")


def rtl_files():
    files = []
    for line in (RTL / "filelist.f").read_text().splitlines():
        line = line.strip()
        if line and not line.startswith(("//", "#")):
            files.append(str(RTL / line))
    return files


def liberty(pdk, pdk_root):
    variant, scl, lib = PDKS[pdk]
    path = Path(pdk_root) / variant / "libs.ref" / scl / lib
    if not path.is_file():
        sys.exit(f"error: {path} not found (install the PDK with ciel, or set PDK_ROOT)")
    return path


def synthesise(persona, params, pdk, lib, out, keep_hier):
    out.mkdir(parents=True, exist_ok=True)
    chparam = " ".join(f"-set {k} {v}" for k, v in sorted(params.items()))
    flatten = "" if keep_hier else "-flatten"
    script = f"""
read_verilog -defer -I{RTL} {' '.join(rtl_files())}
chparam {chparam} arvern
hierarchy -check -top arvern
synth -top arvern {flatten}
dfflibmap -liberty {lib}
abc -liberty {lib}
opt_clean -purge
hilomap -singleton -hicell {{HI}} -locell {{LO}}
tee -o {out}/stat.txt stat -liberty {lib}
write_verilog -noattr {out}/arvern_{pdk}_{persona}.v
"""
    # tie cells per library: the name of the constant-1/0 cell and its output pin
    ties = {"sky130": ("sky130_fd_sc_hd__conb_1 HI", "sky130_fd_sc_hd__conb_1 LO"),
            "gf180": ("gf180mcu_fd_sc_mcu7t5v0__tieh Z", "gf180mcu_fd_sc_mcu7t5v0__tiel ZN"),
            "ihp": ("sg13g2_tiehi L_HI", "sg13g2_tielo L_LO")}[pdk]
    script = script.replace("{HI}", ties[0]).replace("{LO}", ties[1])
    (out / "synth.ys").write_text(script)
    with open(out / "yosys.log", "w") as log:
        rc = subprocess.run(["yosys", "-q", "-s", str(out / "synth.ys")], stdout=log, stderr=subprocess.STDOUT).returncode
    if rc:
        return None
    stat = (out / "stat.txt").read_text()
    area = re.search(r"Chip area for (?:top )?module '\\?arvern':\s*([\d.]+)", stat)
    cells = re.search(r"^\s*(\d+)\s+\S+\s+cells\s*$", stat, re.M)
    flop_n = 0
    for n, cell in re.findall(r"^\s*(\d+)\s+\S+\s+(\S+)\s*$", stat, re.M):
        if re.search(r"__(e?s?dff?)|^sg13g2_s?df", cell):     # flip-flops of the three libraries
            flop_n += int(n)
    return {"area": float(area.group(1)) if area else None,
            "cells": int(cells.group(1)) if cells else None,
            "flops": flop_n or None}


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-rtl_config", "--rtl_config", default=",".join(DEFAULT_PERSONAS),
                    help="comma-separated personas (default: %(default)s)")
    ap.add_argument("-pdk", "--pdk", default="all", help="sky130, gf180, ihp or all (default: all)")
    ap.add_argument("-pdk_root", "--pdk_root", default=default_pdk_root(),
                    help="PDK root (default: $PDK_ROOT, else libraries/open_pdks, else ~/.ciel)")
    ap.add_argument("-keep_hier", "--keep_hier", action="store_true", help="keep the module hierarchy")
    ap.add_argument("-o", "--out", default=str(HERE / "results"))
    args = ap.parse_args()

    params = load_rtl_config(ROOT / "sim" / "rtl_sim" / "run" / "run_config.json")
    personas = [p.strip() for p in args.rtl_config.split(",") if p.strip()]
    known = [n for n, _ in PERSONAS]
    for p in personas:
        if p not in known:
            sys.exit(f"error: unknown persona '{p}' (known: {', '.join(known)})")
    pdks = list(PDKS) if args.pdk == "all" else [args.pdk]
    for p in pdks:
        if p not in PDKS:
            sys.exit(f"error: unknown PDK '{p}' (sky130, gf180, ihp)")

    rows = []
    for pdk in pdks:
        lib = liberty(pdk, args.pdk_root)
        for persona in personas:
            _, cfg = resolve_persona(persona, params)
            out = Path(args.out) / pdk / persona
            print(f"  {pdk:7s} {persona:16s} ...", end="", flush=True)
            r = synthesise(persona, cfg, pdk, lib, out, args.keep_hier)
            if r is None:
                print(f" FAILED (see {out}/yosys.log)")
                rows.append((pdk, persona, None))
                continue
            print(f" {r['area'] / 1e6:.4f} mm2, {r['cells']} cells, {r['flops']} flops")
            rows.append((pdk, persona, r))

    lines = ["| PDK | Persona | Cell area (mm²) | Cells | Flip-flops |", "|---|---|---|---|---|"]
    for pdk, persona, r in rows:
        if r is None:
            lines.append(f"| {pdk} | {persona} | failed | | |")
        else:
            lines.append(f"| {pdk} | {persona} | {r['area'] / 1e6:.4f} | {r['cells']} | {r['flops']} |")
    table = "\n".join(lines) + "\n"
    Path(args.out).mkdir(parents=True, exist_ok=True)
    (Path(args.out) / "summary.md").write_text(table)
    print("\n" + table)
    return 1 if any(r is None for _, _, r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
