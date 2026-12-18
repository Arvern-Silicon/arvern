#!/usr/bin/env python3
#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Module:    run_librelane
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# File Name          : run_librelane.py
# Module Description : Harden the arvern core as a macro with LibreLane
#                      (synthesis, floorplan, placement, clock tree, routing,
#                      signoff) on an open PDK, for one persona.
#----------------------------------------------------------------------------
"""
Harden the arvern core as a macro with LibreLane on an open PDK.

    ./run_librelane.py -rtl_config light -pdk sky130
    ./run_librelane.py -rtl_config classic -pdk ihp -clock_period 20 -util 45

The persona's parameters (sim/rtl_sim/bin/rtl_sweep_configs.py) reach Yosys
through SYNTH_PARAMETERS. LibreLane runs in its container (--dockerized) with
the PDK from $PDK_ROOT, else libraries/open_pdks (a link to the PDKs, as `ciel`
installs them), else ~/.ciel. Each run
writes results/<pdk>/<persona>/ (config.json and LibreLane's runs/<tag>/,
with the GDS, the netlists and the timing reports) and prints the area,
utilisation and worst slack.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
RTL = ROOT / "rtl" / "verilog"
sys.path.insert(0, str(ROOT / "sim" / "rtl_sim" / "bin"))
from rtl_sweep_configs import load_rtl_config, resolve_persona, PERSONAS  # noqa: E402

PDK_VARIANT = {"sky130": "sky130A", "gf180": "gf180mcuD", "ihp": "ihp-sg13g2"}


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


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-rtl_config", "--rtl_config", default="light", help="persona (default: %(default)s)")
    ap.add_argument("-pdk", "--pdk", default="sky130", choices=sorted(PDK_VARIANT))
    ap.add_argument("-clock_period", "--clock_period", type=float, default=40.0,
                    help="clock period in ns given to the flow (default: %(default)s)")
    ap.add_argument("-io_delay", "--io_delay", type=float, default=10.0,
                    help="input and output delay of the bus ports, %% of the period (default: %(default)s)")
    ap.add_argument("-util", "--util", type=float, default=40.0, help="core utilisation in %% (default: %(default)s)")
    ap.add_argument("-density", "--density", type=float, default=None,
                    help="placement density in %% (default: utilisation + 10)")
    ap.add_argument("-tag", "--tag", default=None, help="run tag (default: <persona>_<period>ns)")
    ap.add_argument("-pdk_root", "--pdk_root", default=default_pdk_root(),
                    help="PDK root (default: $PDK_ROOT, else libraries/open_pdks, else ~/.ciel)")
    ap.add_argument("-librelane", "--librelane", default=os.environ.get("LIBRELANE", "librelane"),
                    help="LibreLane command (default: librelane on PATH, or $LIBRELANE)")
    ap.add_argument("-set", "--set", action="append", default=[], metavar="VAR=VALUE",
                    help="extra LibreLane variable (repeatable; VALUE parsed as JSON when it can be)")
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count(), help="threads (default: all)")
    ap.add_argument("-o", "--out", default=str(HERE / "results"))
    args = ap.parse_args()

    if args.rtl_config not in [n for n, _ in PERSONAS]:
        sys.exit(f"error: unknown persona '{args.rtl_config}'")
    exe = shutil.which(args.librelane) or args.librelane
    if not Path(exe).exists():
        sys.exit("error: librelane not found (pip install librelane, or set LIBRELANE)")

    params = load_rtl_config(ROOT / "sim" / "rtl_sim" / "run" / "run_config.json")
    _, cfg = resolve_persona(args.rtl_config, params)
    out = Path(args.out) / args.pdk / args.rtl_config
    out.mkdir(parents=True, exist_ok=True)

    config = {
        "DESIGN_NAME": "arvern",
        "VERILOG_FILES": rtl_files(),
        "VERILOG_INCLUDE_DIRS": [str(RTL)],
        "SYNTH_PARAMETERS": [f"{k}={v}" for k, v in sorted(cfg.items())],
        "CLOCK_PORT": "hclk_i",
        "CLOCK_PERIOD": args.clock_period,
        "PNR_SDC_FILE": str(HERE / "arvern.sdc"),
        "SIGNOFF_SDC_FILE": str(HERE / "arvern.sdc"),
        "IO_DELAY_CONSTRAINT": args.io_delay,
        # antenna repair by diodes only: the global router's jumper insertion can fail on this design
        "GRT_ANTENNA_REPAIR_DIODE_ONLY": True,
        "DRT_THREADS": args.jobs,                       # the detailed router otherwise takes every CPU
        "FP_SIZING": "relative",
        "FP_CORE_UTIL": args.util,
        "PL_TARGET_DENSITY_PCT": args.density if args.density else min(args.util + 10, 90),
        # the linter sees the RTL with its default parameters; the core's own lint flows cover every persona
        "RUN_LINTER": False,
    }
    for item in args.set:
        var, _, val = item.partition("=")
        try:
            config[var] = json.loads(val)
        except json.JSONDecodeError:
            config[var] = val
    (out / "config.json").write_text(json.dumps(config, indent=2) + "\n")

    tag = args.tag or f"{args.rtl_config}_{args.clock_period:g}ns"
    cmd = [exe, "--docker-no-tty", "--docker-mount", str(ROOT), "--dockerized",   # container options first
           "--pdk-root", str(Path(args.pdk_root).expanduser().resolve()),     # the real folder, which Docker mounts
           "--pdk", PDK_VARIANT[args.pdk],
           "--run-tag", tag, "--overwrite", "--hide-progress-bar", "-j", str(args.jobs), str(out / "config.json")]
    print(" ".join(cmd), flush=True)
    rc = subprocess.run(cmd, cwd=out).returncode

    metrics = out / "runs" / tag / "final" / "metrics.json"
    if metrics.is_file():
        m = json.loads(metrics.read_text())
        keys = ["design__die__area", "design__core__area", "design__instance__area",
                "design__instance__utilization", "design__instance__count",
                "timing__setup__ws", "timing__setup__wns", "timing__hold__ws",
                "route__drc_errors", "magic__drc_error__count", "design__lvs_error__count"]
        print(f"\n{args.pdk} {args.rtl_config} at {args.clock_period:g} ns:")
        for k in keys:
            if k in m:
                print(f"  {k:34s} {m[k]}")
    return rc


if __name__ == "__main__":
    sys.exit(main())
