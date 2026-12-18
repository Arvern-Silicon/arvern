# Yosys synthesis on the open PDKs

`run_yosys.py` synthesises the aRVern core with Yosys on the standard cells of
three open PDKs and reports the cell area of each build. The personas are those of
the simulation and DC flows (`sim/rtl_sim/bin/rtl_sweep_configs.py`).

| PDK | Standard cells | Corner |
|---|---|---|
| `sky130` | `sky130_fd_sc_hd` | typical, 25 °C, 1.80 V |
| `gf180` | `gf180mcu_fd_sc_mcu7t5v0` | typical, 25 °C, 5.00 V |
| `ihp` | `sg13g2_stdcell` (IHP SG13G2) | typical, 25 °C, 1.20 V |

## Requirements

- Yosys on the `PATH`.
- The PDKs, installed with `ciel` (`pip install ciel`), in the folder that
  `libraries/open_pdks` links to (see [`libraries/README.md`](libraries/README.md)),
  in `$PDK_ROOT`, or in `~/.ciel`.

## Usage

```bash
./run_yosys.py                                    # every persona, every PDK
./run_yosys.py -rtl_config light,classic -pdk ihp
./run_yosys.py -rtl_config ultra-dbg -pdk sky130 -keep_hier
```

| Option | Meaning |
|---|---|
| `-rtl_config` | comma-separated personas (default `light,classic,performance,ultra`) |
| `-pdk` | `sky130`, `gf180`, `ihp` or `all` (default) |
| `-pdk_root` | the PDK root (default: `$PDK_ROOT`, else `libraries/open_pdks`, else `~/.ciel`) |
| `-keep_hier` | keep the module hierarchy in the netlist |
| `-o` | the results folder (default `results/`) |

Each build writes `results/<pdk>/<persona>/`: the netlist, the Yosys script and log,
and the cell statistics (`stat.txt`). The run ends with an area table, also written to
`results/summary.md`.

The flow maps to the typical-corner library of each PDK (`dfflibmap`, `abc`), ties
constants to the library's tie cells and reports the cell area of the flattened core.
It does not time the netlist: timing comes from the place-and-route flow in
[`../librelane`](../librelane/README.md).
