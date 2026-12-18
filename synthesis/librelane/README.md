# LibreLane: the core hardened as a macro

`run_librelane.py` takes the aRVern core through the whole open-source
implementation flow with LibreLane: synthesis (Yosys), floorplan, placement, clock
tree, routing (OpenROAD) and signoff (parasitic extraction, multi-corner static
timing, DRC with Magic and KLayout, LVS with Netgen). The result is a macro: a GDS,
its LEF, the netlists and the timing reports.

## Requirements

- LibreLane (`pip install librelane`) and Docker: the flow runs in LibreLane's container.
- The PDKs, installed with `ciel` at the versions LibreLane lists in its
  `pdk_hashes.yaml`, in the folder that `libraries/open_pdks` links to (see
  [`libraries/README.md`](libraries/README.md)), in `$PDK_ROOT`, or in `~/.ciel`.

## Usage

```bash
./run_librelane.py -rtl_config light -pdk sky130
./run_librelane.py -rtl_config classic -pdk ihp -clock_period 50
```

| Option | Meaning |
|---|---|
| `-rtl_config` | the persona (default `light`) |
| `-pdk` | `sky130`, `gf180` or `ihp` |
| `-clock_period` | the clock period given to the flow, in ns |
| `-io_delay` | input and output delay of the bus ports, in % of the period (default 10) |
| `-util` | core utilisation in % (default 40, which routes the core's edge pins without congestion) |
| `-density` | placement density in % (default: utilisation + 10) |
| `-set VAR=VALUE` | any other LibreLane variable (repeatable) |
| `-j` | threads, for the flow and the detailed router (default: all) |
| `-tag` | the run tag (default `<persona>_<period>ns`) |

The persona's parameters reach Yosys through `SYNTH_PARAMETERS`. Each run writes
`results/<pdk>/<persona>/config.json` and LibreLane's `runs/<tag>/`, whose `final/`
folder holds the GDS, the netlists, the parasitics and `metrics.json` (area, timing
per corner, DRC and LVS counts).

## Constraints

[`arvern.sdc`](arvern.sdc) constrains the macro: one clock on `hclk_i`; the bus ports
get `-io_delay` percent of the period on each side, the rest of the AHB-Lite cycle
belonging to the system around the macro; the resets are false paths. LibreLane's
clock uncertainty, transition and derating settings apply.

## Useful settings

- Antenna repair is by diodes only (`GRT_ANTENNA_REPAIR_DIODE_ONLY`): the global
  router's jumper insertion can fail on some placements of this design.
- `-set SYNTH_HIERARCHY_MODE=deferred_flatten`: each block is synthesised on its own
  and the netlist flattened afterwards, so every cell keeps its block in its name
  (`arv_alu_inst....`), which `floorplan_blocks.py` uses for exact block colours.

## Images

```bash
./render_gds.py -rtl_config light -pdk sky130 -tag light_40ns
```

writes `results/<pdk>/<persona>/render/`, each on a dark and a light background:

- `<tag>_layout_*.png`: the whole macro, its metal layers;
- `<tag>_detail_*.png`: a close-up of a few rows of cells (diffusion, poly, first metals);
- `<tag>_blocks_*.png`: the placed cells coloured by core block (`floorplan_blocks.py`).

The layouts are drawn by KLayout in LibreLane's container (`klayout_render.py`), with
the PDK's layer file and the colours set in `render_gds.py`.
