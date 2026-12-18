<h1>
  <img src="img/aRVern_light.png" alt="aRVern" align="right" width="120">
  <br>
  aRVern Synthesis Guide
  <br clear="all">
</h1>

---

## Table of Contents

**Part I — Results**

1. [Introduction](#1-introduction)
2. [Area Results](#2-area-results)

**Part II — Methodology**

3. [Flow Overview](#3-flow-overview)
4. [Quick Start](#4-quick-start)
5. [Library Flavour (`LIB_FLAVOR`)](#5-library-flavour-lib_flavor)
6. [Constraints](#6-constraints)
7. [DFT Insertion](#7-dft-insertion)
8. [RTL-Config Sweep](#8-rtl-config-sweep)
9. [Closing Timing — Critical Paths](#9-closing-timing--critical-paths)
10. [Waivers](#10-waivers)
11. [Output Files](#11-output-files)
12. [Beyond Synthesis (P&R notes)](#12-beyond-synthesis-pr-notes)
13. [Lint Flows](#13-lint-flows)
14. [Open-PDK Flows (Yosys, LibreLane)](#14-open-pdk-flows-yosys-librelane)

---

## 1. Introduction

This guide gives the area of the reference personas (Part I), then describes the bundled
Synopsys Design Compiler flow under `synthesis/synopsys/` (Part II): library selection
(`LIB_FLAVOR`), constraints, DFT, the RTL-configuration sweep, timing closure, and the two
lint flows that share the sweep set.

It targets **ASIC and FPGA implementers**. For SoC integration (ports, IRQ,
AHB) see [`integration_guide.md`](integration_guide.md). FPGA builds of a complete SoC are
in the [`arvern-soc` examples](https://arvern-silicon.com/docs/soc/).

The personas' parameters are defined in
[`benchmarking_guide.md` §1.2](benchmarking_guide.md#12-arvern-personas), which reports
benchmark scores for the same personas.

---

## 2. Area Results

**Measurement basis.** Every number in this section comes from the same library,
constraints and flow (`compile_ultra -scan -no_autoungroup`, then `optimize_netlist -area`,
scan inserted), with the default asynchronous reset. Areas are in kGates: NAND2
equivalents of the library's smallest NAND2 cell. They are pre-layout estimates that
depend on the library and the tool; compare the ratios between personas and between rows.

### 2.1 Per-persona headline

| Persona | Total area | Flop count |
|---|---:|---:|
| **Light** | 29.9 kGates | ~1,530 |
| **Classic** | 46.8 kGates | ~2,190 |
| **Performance** | 61.6 kGates | ~2,610 |
| **Ultra** | 72.8 kGates | ~3,170 |

### 2.2 Per-module area breakdown

Produced by `./run_syn -rtl_config light,classic,performance,ultra` ([§8](#8-rtl-config-sweep)).

|  |                                                    **Light** |                                                 **Classic** |                                              **Performance** |                                                    **Ultra** |
|---|---:|---:|---:|---:|
| **Configuration** | <i>RV32E<br/>no debug<br/>Zmmul (16c)<br/>M-only<br/>Zca<br/>no PMP<br/><br/></i> | <i>RV32I<br/>no debug<br/>1c MUL + 33c DIV<br/>M-only<br/>Zca<br/>Zbb<br/>Zicntr<br/>no PMP</i> | <i>RV32I<br/>no debug<br/>1c MUL + 12c DIV<br/>M+S+U<br/>Zca + Zcb<br/>full B<br/>Zicntr<br/>PMP ×4</i> | <i>RV32I<br/>no debug<br/>1c MUL + 12c DIV<br/>M+S+U<br/>full C<br/>full B<br/>Zicntr + Zihpm×4<br/>PMP ×8</i> |
| Integer Register File | 8.1 | 15.8 | 15.8 | 15.9 |
| ALU<br/>*(incl. enabled B-ext sub-extensions)* | 1.2 | 2.0 | 5.8 | 5.9 |
| MUL / DIV<br/>*(M-extension, when present)* | 2.1 | 7.8 | 10.3 | 10.1 |
| Instruction Decode<br/>*(unified RV32I/E + C)* | 5.4 | 5.5 | 5.8 | 6.2 |
| Instruction Fetch<br/>*(prefetch buffer; PMP fetch checker when `PMP_NR > 0`)* | 4.4 | 4.3 | 5.9 | 7.1 |
| Load/Store Unit<br/>*(PMP load/store checker when `PMP_NR > 0`)* | 1.7 | 1.7 | 3.0 | 4.5 |
| CSR core<br/>*(mtraps + ids + decode + read-mux, incl. Smrnmi; S-mode bank and PMP CSRs when present)* | 6.8 | 6.9 | 12.1 | 14.4 |
| CSR Zicntr<br/>*(cycle / instret + U-mode shadows)* | 0.0 | 2.6 | 2.7 | 2.6 |
| CSR Zihpm<br/>*(mhpmcounter3–N + event selectors)* | 0.0 | 0.0 | 0.0 | 4.8 |
| UOP Sequencer<br/>*(Zcmp / Zcmt, when present)* | 0.0 | 0.0 | 0.0 | 1.1 |
| **Total (aRVern)** | **29.9** | **46.8** | **61.6** | **72.8** |
| Sequential cells (flop count) | ~1,530 | ~2,190 | ~2,610 | ~3,170 |

> The synchronous-reset saving is a row of §2.4; its trade-offs are in §9.3.

### 2.3 Debug subsystem area cost

External debug is off in the four base personas. Each has a `<persona>-dbg` twin that
differs only by `DEBUG_EN=1` and a trigger count (**0 / 2 / 4 / 8** for Light / Classic /
Performance / Ultra), so the cost of debug is `<persona>-dbg` − `<persona>`.

| Debug feature | Area cost |
|---|---:|
| **External debug** (`DEBUG_EN=1`) — DM core + DMI APB completer + SBA manager + hart debug CSRs | **~4.4 kGates** |
| **Each Sdtrig HW trigger** (one `DM_TRIGGER_NR` increment) | **~1.0 kGates** |

The `-dbg` twins (kGates, same basis as §2.2):

| Persona | Triggers (`DM_TRIGGER_NR`) | Base | `-dbg` total | Δ debug |
|---|---:|---:|---:|---:|
| Light | 0 | 29.9 | 34.3 | 4.4 |
| Classic | 2 | 46.8 | 53.6 | 6.8 |
| Performance | 4 | 61.6 | 70.2 | 8.6 |
| Ultra | 8 | 72.8 | 86.4 | 13.6 |

- **`DEBUG_EN=1` = 4.4 kGates** = Δ(Light): Light-dbg has no trigger, so the whole
  difference is the DM/DMI/SBA/CSR interface (composition below).
- **Per trigger ≈ 1.0 kGates** — the "Debug Triggers" module row, which excludes
  the interface, gives 0.96 (Classic) / 0.97 (Performance) / 1.05 (Ultra) kGates per
  trigger. A trigger is `tdata2` (32 flops) plus two 32-bit equal/NAPOT address
  comparators (execute and load/store paths).

Composition of the `DEBUG_EN=1` interface, from the Light-dbg per-module report:

| Component | kGates |
|---|---:|
| Debug Module core | 1.6 |
| Debug SBA (System Bus Access manager) | 1.3 |
| Debug CSRs (hart-side `dcsr` / `dpc`) | 0.8 |
| **Debug modules subtotal** | **3.7** |
| Core-side debug logic (regfile abstract-access port + decode / CSR gating) | ~0.7 |
| **Total (`DEBUG_EN=1` = Δ Light)** | **~4.4** |

A `-dbg` twin is 14–19 % larger than its base persona (Light +15 %, Classic +15 %,
Performance +14 %, Ultra +19 %). §2.4 gives the same two costs measured on the smallest
and on the full configuration.

> Two design choices keep the interface small: DMI `PRDATA` is driven combinationally (no
> response register), and `dpc` is captured directly at debug entry (no entry-PC shadow
> register).

### 2.4 Feature cost

What each configuration parameter costs, measured two ways because feature costs are
**not additive**: a feature added to a minimal core and the same feature removed from a
full one do not cost the same gates (the PMP checkers scale with S-mode, the Zcb
sign/zero-extend ops share the Zbb datapath, the S-mode CSR bank grows with Zicntr). The two
columns bracket the real cost of a feature in your own configuration:

- **+ on Light** — the `light` persona with this one feature added (or one implementation
  choice changed).
- **− from Full** — the full-featured regression default (`sim/rtl_sim/run/run_config.json`)
  with this one feature removed (or changed).

A `—`
means the step does not exist from that end (the feature is already at that value in
the base). "Lands in" names the `report.area_analysis.txt` module rows that carry the
delta.

| Feature step | + on Light | − from Full | Lands in |
|---|---:|---:|---|
| RV32I register file (`RV32E_EN` 0, vs RV32E) | +7.6 | +7.5 | Integer Register File |
| Zmmul multiplier (`M_EXTENSION` 1, vs none) | +2.4 | +5.8 | MUL / DIV |
| Divider, radix-2 / 33 cycles (`M_EXTENSION` 2, `DIV_TYPE` 3, vs Zmmul) | +1.4 | +2.3 | MUL / DIV |
| Divider radix-4 / 17 cycles (`DIV_TYPE` 2, vs radix-2) | +0.8 | +1.0 | MUL / DIV |
| Divider radix-8 / 12 cycles (`DIV_TYPE` 1, vs radix-2) | +2.3 | +2.4 | MUL / DIV |
| Multiplier 4-cycle (`MUL_TYPE` 2, vs 16-cycle) | +1.1 | +1.3 | MUL / DIV |
| Multiplier single-cycle (`MUL_TYPE` 1, vs 16-cycle) | +3.4 | +4.1 | MUL / DIV |
| Zbb (`B_EXTENSION` 1) | +1.0 | +0.8 | ALU |
| + Zba (`B_EXTENSION` 2) | +0.4 | +0.7 | ALU |
| + Zbs (`B_EXTENSION` 3) | +0.1 | -0.1 | ALU |
| + Zbc (`B_EXTENSION` 4) | +3.3 | +3.4 | ALU |
| Zca (`C_EXTENSION` 1, vs no compressed) | +2.0 | +1.9 | Instruction Decode, Instruction Fetch |
| + Zcb (`C_EXTENSION` 2) | -0.0 | +0.0 | Instruction Decode |
| + Zcmp (`C_EXTENSION` 3) | +1.5 | +2.0 | UOP Sequencer, Instruction Decode |
| + Zcmt (`C_EXTENSION` 4) | +0.9 | +1.1 | UOP Sequencer |
| S + U modes (`SU_MODE_EN` 1) | +3.2 | +4.0 | CSR core |
| PMP 4 entries, M-only core (`PMP_NR` 4) | +4.6 | — | Instruction Fetch, Load/Store Unit, CSR core |
| PMP 8 entries, M-only core | +8.7 | — | same |
| PMP 16 entries, M-only core | +16.7 | — | same |
| PMP 4 entries with S + U | +4.7 | +4.7 | same |
| PMP 8 entries with S + U | +8.9 | +9.1 | same |
| PMP 16 entries with S + U | +17.0 | +17.4 | same |
| Zicntr (`ZICNTR_EN` 1) | +2.7 | +3.2 | CSR Zicntr |
| Zihpm, 1 counter (`ZIHPM_NR` 1) | +1.2 | +1.5 | CSR Zihpm |
| Zihpm, 4 counters | +4.6 | +5.1 | CSR Zihpm |
| Zihpm, 8 counters | +9.2 | +9.9 | CSR Zihpm |
| External debug, no triggers (`DEBUG_EN` 1) | +4.4 | — | Debug Module core, Debug SBA, Debug CSRs |
| + 1 Sdtrig trigger (`DM_TRIGGER_NR` 1) | +1.3 | +1.6 | Debug Triggers |
| + 2 Sdtrig triggers | +2.3 | +2.5 | Debug Triggers |
| + 4 Sdtrig triggers | +4.2 | +4.6 | Debug Triggers |
| + 8 Sdtrig triggers | +8.1 | +8.7 | Debug Triggers |
| Custom CSR interface (`CCSR_EN` 1) | +0.1 | +0.3 | CSR core |
| One-bubble branch (`SINGLE_CYCLE_BRANCH` 0) | -1.2 | -1.7 | Instruction Fetch, Instruction Decode |
| Synchronous reset (`ASYNC_RST_EN` 0) | -2.0 | -5.0 | every module (smaller flops) |

Where the two columns differ, the gap is the interaction. The multiplier is the clearest
case: adding Zmmul costs +2.4 kGates on Light (whose `MUL_TYPE` is the 16-cycle
implementation) but +5.8 removing it from Full (single-cycle) — the extension and the
implementation choice are separate rows for that reason. PMP is the opposite: 4 entries
cost +4.6 on an M-only core and +4.7 with S+U, so the Smepmp/S-mode logic is a small part
of it and the entry count dominates (about +4.1 per additional four entries). The external-debug
row has no "− from Full" value: the default build has four triggers, so removing
`DEBUG_EN` alone is not a single step. §2.3 measures it from the personas.

The "+ on Light" column does not sum to a persona total: Ultra is Light plus fifteen of
these steps, whose costs on Light add up to 71.2 kGates against a measured 72.8 (+1.6).
The two are close here, but nothing guarantees it. To size a configuration that is
neither a persona nor one step away from one, synthesise it (§8, `-rtl_config`).

To reproduce the left column: `./run_syn -rtl_config light,<ofat-light labels…>` (labels
from `./run_syn -list_configs`, e.g. `ofat-light:SU_MODE_EN=1.PMP_NR=4`). The right
column: the `ofat:` entries of the same list. `doc_area_tables.py --features` then renders
this table from `results_sweep/`.

---

## 3. Flow Overview

The flow, under `synthesis/synopsys/`, runs `dc_shell`:

```
run_syn ─▶ dc_shell-t -f synthesis.tcl
                    │
                    ├─▶ library.tcl           (technology library, gated by LIB_FLAVOR)
                    ├─▶ read.tcl              (RTL files + analyze)
                    ├─▶ constraints.tcl       (clock + path groups)
                    ├─▶ constraints_ports.tcl (per-port I/O delays)
                    ├─▶ compile_ultra         (with optional scan + DFT)
                    └─▶ report_*.tcl          (timing / area / RTL-config reports)
```

`read.tcl` sources two generated files:

- `rtl_params.tcl` — the RTL parameter values, generated by `gen_rtl_params.py`
  from `sim/rtl_sim/run/run_config.json`.
- `submit_syn.tcl` — the RTL source-file list, generated by
  `flatten_filelist.py --format tcl` from `rtl/verilog/filelist.f`.

A plain `./run_syn` therefore synthesises the parameters and the file list of the
simulation regression. Without `rtl_params.tcl`, `read.tcl` elaborates the
module-declaration defaults and says so.

A run creates the `WORK/` design library and the `alib-52/` cache next to the scripts
(both gitignored) and **wipes `./results/`** at its start; copy anything you want to keep
before re-running.

---

## 4. Quick Start

### Prerequisites

Synopsys Design Compiler (`dc_shell`) must be on `$PATH`.

The repository contains only a library template,
`synthesis/synopsys/libraries/setup_lib_example.tcl`. Create the default flavour file,
`setup_lib_default.tcl`, from it before the first run (it names your technology, so it is
not in the repository):

```bash
cd synthesis/synopsys
cp libraries/setup_lib_example.tcl libraries/setup_lib_default.tcl
$EDITOR libraries/setup_lib_default.tcl    # .db paths, library names, opcons, period
```

Naming it `setup_lib_default.tcl` makes it the default; any other
`setup_<flavor>.tcl` is selected with `-lib <flavor>` (§5). Without a flavour file
`./run_syn` stops with "Unknown library flavor".

### Commands

```bash
cd synthesis/synopsys

./run_syn                                        # default flavor (lib_default), config from run_config.json
./run_syn -lib lib_a                             # target your own library flavor "lib_a"
./run_syn -lib lib_b -i                          # interactive — leaves dc_shell open
./run_syn -rtl_config classic                    # one persona (or a sweep index)
./run_syn -rtl_config light,classic,performance,ultra   # several — snapshot per config
./run_syn -rtl_config ultra -with_sync_reset     # same persona, ASYNC_RST_EN forced to 0
./run_syn -lib lib_c -rtl_sweep                  # sweep every RTL config
```

Results are written to `./results/` (one configuration) or `./results_sweep/` (several).

| Flag | Meaning |
|---|---|
| `-lib <flavor>` | Library flavour: sources `libraries/setup_<flavor>.tcl` (default `lib_default`) |
| `-i` / `-noquit` / `--interactive` | Keep `dc_shell` open after synthesis |
| `-rtl_config N\|NAME[,…]` | Synthesise one or more sweep configurations, by 1-based index, persona name (`light`, `classic`, `performance`, `ultra`, `<persona>-dbg`) or feature-cost name (`ofat-light:<label>`, §2.4). Output directories: §8 |
| `-rtl_sweep` | Every config in the shared sweep set (§8) |
| `-with_sync_reset` | Force `ASYNC_RST_EN=0` on top of the selected config (§9.3) |
| `-list_configs` | Print the sweep numbering and exit |

---

## 5. Library Flavour (`LIB_FLAVOR`)

The top-level scripts never name a library: `LIB_FLAVOR` selects one.

### How it works

`./run_syn -lib <flavor>` exports `LIB_FLAVOR=<flavor>`. The `library.tcl`
script reads the env var and sources `./libraries/setup_<flavor>.tcl`:

```tcl
if {[info exists ::env(LIB_FLAVOR)]} {
    set LIB_FLAVOR $::env(LIB_FLAVOR)
} else {
    set LIB_FLAVOR "lib_default"
}
source "./libraries/setup_${LIB_FLAVOR}.tcl"
```

### What a setup file does

A setup file is a `namespace eval <flavor> { … }` block of `variable` declarations;
`library.tcl` reads the variables from that namespace, so plain `set` lines do not work.
From `setup_lib_example.tcl`:

```tcl
namespace eval lib_example {
    variable LIB_WC_FILE   "<worst-case library>.db"
    variable LIB_WC_NAME   "<worst-case library name>"
    variable LIB_BC_FILE   "<best-case library>.db"
    variable LIB_BC_NAME   "<best-case library name>"
    variable LIB_WC_OPCON  "<worst-case operating condition>"
    variable LIB_BC_OPCON  "<best-case operating condition>"
    variable LIB_WIRE_LOAD "<wire-load model>"
    variable NAND2_NAME    "<smallest NAND2 cell>"
    variable CLOCK_PERIOD  <target clock period in ns>
}
```

| Variable | Meaning |
|---|---|
| `LIB_WC_FILE` / `LIB_BC_FILE` | Worst-case / best-case `.db` file(s); become `target_library` / `link_library`. `LIB_WC_FILE` may be a Tcl list (multi-Vt) |
| `LIB_WC_NAME` / `LIB_BC_NAME` | Worst-case / best-case library logical name |
| `LIB_WC_OPCON` / `LIB_BC_OPCON` | Operating condition names within the library |
| `LIB_WIRE_LOAD` | Wire-load model |
| `NAND2_NAME` | Smallest NAND2 cell: the unit of the kGates figures |
| `CLOCK_PERIOD` | Target clock period, in ns |

`synthesis.tcl` consumes these:

```tcl
set_operating_conditions -max $LIB_WC_OPCON -max_library $LIB_WC_NAME \
                         -min $LIB_BC_OPCON -min_library $LIB_BC_NAME
set_wire_load_mode top
set_wire_load_model -name $LIB_WIRE_LOAD -max -library $LIB_WC_NAME
```

### Adding a new technology

```bash
cp ./libraries/setup_lib_example.tcl ./libraries/setup_my_flavor.tcl
$EDITOR ./libraries/setup_my_flavor.tcl    # set lib names, opcons, period
./run_syn -lib my_flavor
```

Symlink the foundry `.db` files into `./libraries/`; a `.gitignore` rule covers the links.

---

## 6. Constraints

### Clock

`constraints.tcl` creates the single core clock from `hclk_i`:

```tcl
create_clock -name "hclk" -period "$CLOCK_PERIOD" \
             -waveform "0 [expr $CLOCK_PERIOD/2]" [get_ports hclk_i]
```

`CLOCK_PERIOD` comes from the library setup file (§5); `constraints.tcl` uses its built-in
default only when that file sets none.

### Path groups

`constraints.tcl` defines five path groups:

| Group | Paths |
|---|---|
| `REGIN` | All inputs (except `hclk_i`) → first flop |
| `REGOUT` | Last flop → all outputs |
| `FEEDTHROUGH_INST2INST` | Instruction bus inputs → instruction bus outputs (the single-cycle branch path) |
| `FEEDTHROUGH_DATA2INST` | Data bus inputs → instruction bus outputs (`data_hready_i` → `inst_haddr_o`: a data-bus stall releasing a fetch) |
| `FEEDTHROUGH_OTHER` | Every other input → output combinational path |

`FEEDTHROUGH_INST2INST` holds the **critical path of the design** when
`SINGLE_CYCLE_BRANCH = 1`; `FEEDTHROUGH_DATA2INST` holds the next one.

### Port I/O delays

`constraints_ports.tcl` sets per-port `set_input_delay` and `set_output_delay` as a
fraction of `CLOCK_PERIOD`: AHB inputs at 50–55 % (instruction bus 50 %, data bus 55 %),
AHB outputs at 30 %, interrupt, cache and HPM inputs at 40 %, `time_val_i`/`time_gnt_i` and
`ccsr_rdata_i` at 60 %, the other CCSR ports at 30–40 %, DMI 50 % in / 40 % out,
`reset_vector_i` at 20 %, and the synchronous reset at 40 %. Adjust them to your fabric's
timing budget.

---

## 7. DFT Insertion

DFT is **on by default** (`WITH_DFT = 1` in `synthesis.tcl`): multiplexed scan, three chains.

```tcl
set_dft_signal -view existing_dft -type ScanClock -port hclk_i    -timing [list 45 55]
# hresetn_i (and dbgresetn_i on DEBUG_EN=1 builds) is declared as an async
# DFT Reset ONLY when ASYNC_RST_EN=1:
if {$RTL_PARAM_ASYNC_RST_EN} {
    set_dft_signal -view existing_dft -type Reset -port hresetn_i -active 0
    if {$RTL_PARAM_DEBUG_EN} {
        set_dft_signal -view existing_dft -type Reset -port dbgresetn_i -active 0
    }
}

set_dft_insertion_configuration -preserve_design_name true
set_scan_configuration -style multiplexed_flip_flop
set_scan_configuration -clock_mixing mix_clocks
set_scan_configuration -chain_count 3
```

The reset declaration depends on the reset style. With `ASYNC_RST_EN=1`, `hresetn_i` (and
`dbgresetn_i` when `DEBUG_EN=1`) is an asynchronous control and is declared as a DFT
`Reset`, held inactive during scan shift. With synchronous reset it is ordinary data,
which the scan mux bypasses during shift: declaring it as a `Reset` would be wrong, and can
leave asynchronous-reset cells in the netlist (`check_reset_style_pt.tcl` finds them).

### To use a different DFT style

| Want | Edit |
|---|---|
| More / fewer chains | `-chain_count N` |
| Different scan style | `-style …` |
| Add `scan_enable` / `scan_mode` ports | Uncomment the `set_dft_signal` lines provided in `synthesis.tcl` |
| Disable DFT | Set `WITH_DFT = 0` at the top of `synthesis.tcl` |

The flow writes a test protocol (`results/<DESIGN_NAME>.spf`) for ATPG.

---

## 8. RTL-Config Sweep

`./run_syn -rtl_sweep` runs synthesis across **every config** in the shared
sweep set defined by `sim/rtl_sim/bin/rtl_sweep_configs.py` (the same set used by
`./run_lint --sweep` and `./run_all -rtl_sweep`).

Each configuration's outputs are written to `./results_sweep/<NN>_<label>/`, with its
parameters in `rtl_params.tcl`. One summary line is printed per configuration:

```
Config  1: WNS=<slack> TNS=<slack> gates=<k> warn=<n> err=<n> waive=<n> - RV32E_EN=0, M_EXTENSION=2, ...
```

| Field | Meaning |
|---|---|
| `WNS` | Worst Negative Slack (post-DFT) |
| `TNS` | Total Negative Slack |
| `gates` | NAND2-equivalent gate count |
| `warn` / `err` | Counts of dc_shell messages |
| `waive` | Of those warnings, how many matched `waivers.txt` |

### Selective sweep

`./run_syn -rtl_config 1,4,15` runs only those configurations and writes them to
`results_sweep/<NN>_<label>/`. Persona names may replace or accompany indices
(`-rtl_config 14,light,ultra-dbg`); a persona is written to
`results_sweep/persona_<name>/`. A **single** entry (`-rtl_config 4` or
`-rtl_config classic`) writes `./results/`, like a plain run.

### Mapping config indices to features

`./run_syn -list_configs` prints each index with its label; the numbering is the one
`./run_all -list_configs` prints.

---

## 9. Closing Timing — Critical Paths

Two parameters dominate the achievable clock frequency: `SINGLE_CYCLE_BRANCH` and `MUL_TYPE`.

### 9.1 `SINGLE_CYCLE_BRANCH`

| Value | Effect on clock frequency | Effect on IPC |
|---|---|---|
| `1` (default) | Lower — `inst_hrdata → branch decode → inst_haddr` is combinational | zero-bubble taken branch |
| `0` | **Higher** — registered branch target | one bubble per taken branch |

Both settings are correct with any compliant AHB-Lite subordinate: in neither does the
instruction-bus address phase span a wait state
([`memory_and_ahb.md` §6](memory_and_ahb.md#6-wait-states)). The choice only trades
frequency against IPC.

With `SINGLE_CYCLE_BRANCH = 1` the critical path is in the `FEEDTHROUGH_INST2INST` group (§6):

```tcl
report_timing -group FEEDTHROUGH_INST2INST -delay max -path full -max_paths 10
```

### 9.2 `MUL_TYPE` (and `DIV_TYPE`)

| `MUL_TYPE` | Cycles | Effect on clock frequency | Area |
|---:|---:|---|---|
| 1 | 1 | Lowest (whole 32×32 in one cycle) | Largest — §2.4 |
| 2 | 4 | Medium | Medium |
| 3 | 16 | Highest | Smallest |

If the single-cycle multiplier is the critical path, compare with the other `MUL_TYPE` values: the sweep set (§8) contains them.

Every `DIV_TYPE` is an iterative divider (radix-8, radix-4 or radix-2; up to 12, 17 or 33 cycles),
so the divide never forms a single-cycle path. A higher radix retires more quotient bits per
cycle and adds logic depth to each iteration.

### 9.3 Other dials

| Parameter | Effect |
|---|---|
| `B_EXTENSION` (esp. `>= 4`, the Zbc CLMUL tree) | Adds ALU depth on the EX path; area in [§2.4](#24-feature-cost) |
| `C_EXTENSION = 4` (Zcmp + Zcmt) | Adds the UOP sequencer and its CSR (`jvt`); no impact on the main critical path; area in §2.4 |
| `ZIHPM_NR` | No timing impact (64-bit counters are registered); area per counter in §2.4 |
| `ASYNC_RST_EN = 0` (sync reset) | Smaller flops (no asynchronous clear/preset pin); saving in §2.4. `hresetn_i` becomes a *timed* high-fanout net (constrained in `constraints_ports.tcl`), where the asynchronous reset is false-pathed. Clock and synchroniser requirements: `integration_guide.md` §3.1. |

### 9.4 `arv_dff` register primitive — flatten before compile

Every flop in the design is an instance of the `arv_dff` or `arv_dff_sinit` primitive, an
enabled flop whose reset style is set by `ARST_EN` (`integration_guide.md` §3.1). What
follows applies to both: the `ungroup` filter is `ref_name =~ arv_dff*`.

**The problem.** The flow runs `compile_ultra -no_autoungroup` to keep the `arv_*` module
boundaries for the per-module area report ([§2.2](#22-per-module-area-breakdown)), DFT
and ECO. If the `arv_dff` wrappers are kept as well (or ungrouped only *during* compile,
with `set_ungroup … true`), DC maps each one to a **native load-enable scan cell** before
it sees the surrounding logic: **≈+6% area at identical timing** on the Ultra persona
(table below), with the same flop count and larger cells.

**What the flow does.** `synthesis.tcl` runs `ungroup -flatten` on every `arv_dff`
instance right after `read.tcl`, *before* the constraints and `compile_ultra`, so that DC
chooses each flop's cell in its context.

**When the explicit ungroup matters.** Only with `-no_autoungroup`. The four
combinations, on the Ultra persona with asynchronous reset, in a separate run from §2
(compare the differences, not the absolute values):

| `arv_dff` | `compile_ultra` | Area |
|---|---|---:|
| not ungrouped | `-no_autoungroup` | 77.1 kGates |
| **ungrouped** (this flow) | `-no_autoungroup` | **72.7 kGates** |
| not ungrouped | autoungroup | 72.5 kGates |
| ungrouped | autoungroup | 72.9 kGates |

Without `-no_autoungroup`, `compile_ultra` dissolves `arv_dff` by itself and the explicit
ungroup changes almost nothing. But autoungroup also flattens *other* small `arv_*` blocks,
not always the same ones, which removes rows from the
[§2.2](#22-per-module-area-breakdown) per-module breakdown. The flow accepts 0.2 kGates
(~0.3%) over the autoungroup minimum to keep a predictable hierarchy.

---

## 10. Waivers

`waivers.txt` carries one extended-regex pattern per line. Any `Warning:`
line in `synthesis.log` matching a pattern is rewritten with a `[WAIVED]`
prefix and counted separately in the per-config summary (`waive=N`).

Format:

```
# This is a comment
^Warning:.*MV-201 Clock signal.*hclk_i.*
^Warning:.*UID-401 Reset signal.*hresetn_i.*
# Inline ' #notes' are stripped:
^Warning:.*SVR-3  # known DFT pattern in some older library kits
```

The patterns are applied to the log after `dc_shell` finishes.

Waive a warning only once it is understood. A configuration passes when its count of
unwaived warnings is zero.

---

## 11. Output Files

After a single-config run, `./results/` contains:

| File | What |
|---|---|
| `<DESIGN>.gate.v` | Mapped gate-level Verilog netlist |
| `<DESIGN>.ddc` | Saved DC database (for re-loading in dc_shell) |
| `<DESIGN>.svf` | Set verification format (for formal equivalence) |
| `<DESIGN>.spf` | Test protocol (for ATPG / DFT) |
| `report.timing` | `check_timing` output |
| `report.check_timing_pre` | `check_timing` before compile |
| `report.paths.max.<GROUP>` | 200 worst setup paths per path group (`FEEDTHROUGH_INST2INST`, `FEEDTHROUGH_DATA2INST`, `FEEDTHROUGH_OTHER`, `REGIN`, `REGOUT`, `hclk`) |
| `report.full_paths.max.<GROUP>` | Full path detail for the top 5 per group |
| `report.paths.min` / `report.full_paths.min` | Hold paths, same two levels of detail |
| `report.timing_analysis.txt` | Per-group WNS/TNS summary (source of the `WNS=` / `TNS=` fields) |
| `report.area` / `report.full_area` | Cell area (flat + hierarchical), with NAND2 equivalent appended |
| `report.area_analysis.txt` | Per-module kGates breakdown — the source of §2's tables and of the `gates=` field |
| `report.refs` | `report_reference` (instance map by cell type) |
| `report.constraints` | Constraint violations |
| `report.check` | `check_design` output (from `read.tcl`) |
| `report.dft_*` | DFT reports (scan configuration, chains, coverage, violations) |
| `synthesis.log` | Full dc_shell log (with `[WAIVED]` annotations) |
| `rtl_params.tcl` | Snapshot of the RTL parameters that built this netlist |

`submit_syn.tcl`, the flattened file list (§3), stays in the working directory.

---

## 12. Beyond Synthesis (P&R notes)

The DC flow stops at the gate-level netlist; the open-source flow of [§14](#14-open-pdk-flows-yosys-librelane) continues through place and route on the open PDKs. Notes for the place-and-route hand-off:

- **Single clock domain.** The core has no internal clock-domain crossing. The SoC
  supplies the reset synchroniser and, for asynchronous sources, the `nmi_i` /
  `irq_platform_i` synchronisers.
- **Clock gating.** Drive the SoC's ICG from `hclk_en_o | ~hresetn_i` and place it just
  outside the core; [`integration_guide.md` §2.1](integration_guide.md#21-clock-enable-hclk_en_o)
  explains the reset term.
- **Scan chains.** Three by default; the P&R flow may reorder them.
- **Reset.** Async-assert / sync-deassert; the SoC supplies the synchroniser. In the DC
  flow `hresetn_i` (and `dbgresetn_i`) are false-pathed when `ASYNC_RST_EN=1` and timed
  as inputs at 40 % of the period when `ASYNC_RST_EN=0` (`constraints_ports.tcl`);
  reset-tree balancing is a P&R task.

---

## 13. Lint Flows

Two lint flows use the sweep set and numbering of §8 (`./run_syn -list_configs`); both
must be clean on every configuration.

**Verilator lint**: `sim/rtl_sim/run/run_lint` (`verilator --lint-only`), described in
[`simulation_guide.md` §5](simulation_guide.md#5-linting); waivers in
`sim/rtl_sim/run/waivers.vlt`.

**VC Static signoff lint** — `lint/vc_static/run_vclint`:

| Flag | Meaning |
|---|---|
| `-rtl_config <idx\|persona>` | One config, by sweep index or persona name |
| `-rtl_sweep` | Every config in the sweep set |
| `-lang` | Add the LANGUAGE_CHECK ruleset — run it with `-j 1`; that checker deadlocks with `-j > 1` |
| `-top`, `-raw`, `-no_params`, `-i` | Top module override, raw (unfiltered) report, no parameter overrides, interactive shell |

Rules are in `rules.tcl`, waivers in `waivers.tcl`, results under
`lint/vc_static/results/` (single) or `results_sweep/` (sweep). The full option list is
in `lint/vc_static/README.md`.

One VC Static rule that Verilator and Icarus do not enforce: a wire must be declared before
the instance or `assign` that reads it.

## 14. Open-PDK Flows (Yosys, LibreLane)

Two open-source flows, for designers without the commercial tools, run on three open
PDKs: SkyWater sky130 (`sky130_fd_sc_hd`), IHP SG13G2 (`sg13g2_stdcell`) and
GlobalFoundries gf180mcu (`gf180mcu_fd_sc_mcu7t5v0`). Both take the personas of §8 by
name. The PDKs are installed with `ciel`; each flow finds them through its
`libraries/open_pdks` link, as the DC flow finds its libraries through
`synthesis/synopsys/libraries/` (§5).

**Yosys** (`synthesis/yosys/run_yosys.py`) maps the flattened core to each library at its
typical corner and reports the cell area:

| Persona | sky130 (mm²) | IHP SG13G2 (mm²) | gf180mcu (mm²) |
|---|---|---|---|
| `light` | 0.111 | 0.205 | 0.341 |
| `classic` | 0.193 | 0.353 | 0.596 |
| `performance` | 0.246 | 0.447 | 0.764 |
| `ultra` | 0.284 | 0.521 | 0.882 |

These are cell areas before placement, from the run described in
[`synthesis/yosys/README.md`](../synthesis/yosys/README.md). IHP's cells are taller than
sky130's at the same node, and gf180mcu's 5 V library is the largest.

**LibreLane** (`synthesis/librelane/run_librelane.py`) hardens the core as a macro: synthesis,
floorplan, placement, clock tree, routing, then signoff (extraction, multi-corner timing,
DRC, LVS), in LibreLane's container. `arvern.sdc` constrains the macro: one clock, the bus
ports at a share of the period (`-io_delay`), the resets as false paths. `render_gds.py`
draws the result:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="img/librelane_sky130_light_layout_dark.webp">
    <img src="img/librelane_sky130_light_layout_light.webp" alt="The light persona hardened on sky130: the routing of the five metal layers and the power straps" width="430">
  </picture>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="img/librelane_sky130_light_blocks_dark.webp">
    <img src="img/librelane_sky130_light_blocks_light.webp" alt="The same macro, its standard cells coloured by core block: register file, fetch, decode, ALU, multiplier, load/store, CSRs" width="430">
  </picture>
</p>
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="img/librelane_sky130_light_detail_dark.webp">
    <img src="img/librelane_sky130_light_detail_light.webp" alt="A close-up of a few rows of standard cells: diffusion, poly, local interconnect and the first two metals" width="870">
  </picture>
</p>

The `light` persona on sky130: the macro's metal layers, its cells coloured by core
block, and a close-up of a few rows of cells. Options, outputs and the image script are in
[`synthesis/librelane/README.md`](../synthesis/librelane/README.md).

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="img/librelane_light_three_pdks_dark.webp">
    <img src="img/librelane_light_three_pdks_light.webp" alt="The light persona hardened on sky130, IHP SG13G2 and gf180mcu, drawn at the same scale" width="870">
  </picture>
</p>

The same persona hardened on the three PDKs with the same settings, drawn at the same
scale.

---

## See Also

- [`benchmarking_guide.md`](benchmarking_guide.md) — benchmark scores for the same personas
- [`integration_guide.md`](integration_guide.md) — ports, parameters and reset / clock requirements
- [`simulation_guide.md`](simulation_guide.md) — the shared `sim/rtl_sim/bin/rtl_sweep_configs.py` configuration set
- `lint/vc_static/README.md` — VC Static flow reference
- `synthesis/synopsys/synthesis.tcl` — the top-level flow
- `synthesis/synopsys/libraries/setup_lib_example.tcl` — template for adding a new library
- [`synthesis/yosys/README.md`](../synthesis/yosys/README.md), [`synthesis/librelane/README.md`](../synthesis/librelane/README.md) — the open-PDK flows
