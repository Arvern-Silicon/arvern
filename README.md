<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)"
            srcset="doc/img/aRVern_dark_title.png">
    <img src="doc/img/aRVern_light_title.png" alt="aRVern" width="500">
  </picture>
</p>


<p align="center">
  Open-source, configurable <strong>RV32I[E]MBC</strong> RISC-V processor core.
</p>

---

## What is aRVern?

**aRVern** is a single-issue, in-order, 4-stage (IF / ID / EX / WB) 32-bit RISC-V core in **Verilog-2001**, licensed **BSD-3-Clause**. It targets small-to-mid SoCs that want Cortex-M4-class performance, which it reaches from the Classic persona up. Its instruction and data ports are AHB-Lite managers, so it connects directly to an AHB-Lite fabric.

Every option beyond the base pipeline is a parameter. The defaults of `arvern.v` are the **Classic** persona, one of the four reference configurations [below](#cost-by-persona): RV32I, M, Zbb, Zca, Zicntr, M-mode only. Companion repositories: [`arvern-ips`](https://github.com/Arvern-Silicon/arvern-ips) (AHB-Lite IP: interconnect, ROM / SRAM controllers, ACLINT, PLIC, custom-CSR peripheral, debug transport modules), [`arvern-soc`](https://github.com/Arvern-Silicon/arvern-soc) (reference SoCs built from the two) and [`arvern-tools`](https://github.com/Arvern-Silicon/arvern-tools) (Python host tools for the debug links).

## What it supports

- **ISA**: RV32I or RV32E base; Zicsr and Zifencei always; **M** or **Zmmul**; **B** as Zbb / +Zba / +Zbs / +Zbc; **C** as Zca / +Zcb / +Zcmp / +Zcmt.
- **Arithmetic options**: 1-, 4- or 16-cycle multiplier; 12-, 17- or 33-cycle divider (fewer cycles for a short dividend); zero- or one-bubble taken branch (IPC against clock frequency).
- **Privilege**: M-mode always; optional **M + S + U** (S-mode has trap delegation but no MMU).
- **Memory protection**: optional **PMP + Smepmp**, 0 / 4 / 8 / 16 entries, checked on instruction fetch and on load/store.
- **Traps and interrupts**: machine and supervisor interrupts with delegation, 16 platform interrupt lines, **Smrnmi** resumable NMI, **Smdbltrp** and **Ssdbltrp** double-trap handling with a critical-error output for a watchdog. By default an interrupt aborts an in-flight multiply, divide or Zcmp push/pop (`marv_ctl`), so no multi-cycle instruction adds to the interrupt latency. The timer and interrupt controllers (ACLINT, PLIC) are in `arvern-ips`.
- **Counters**: **Zicntr** (cycle / time / instret) and **Zihpm** (0–8 event counters), both optional.
- **External debug**: optional **RISC-V Debug 1.0** Debug Module (frozen hart, no program buffer): halt / resume / single-step, abstract register access, system bus access, **Sdtrig** with 0–8 triggers. JTAG, UART, I2C and cJTAG transport modules live in `arvern-ips`. Host tools for each transport: [`doc/debug_interface.md`](https://arvern-silicon.com/docs/core/debug_interface/).
- **Buses**: the access privilege is exported on both AHB-Lite buses, so a fabric can enforce protection without PMP.
- **Vendor extensibility**: optional custom-CSR interface: the SoC adds its own CSRs without modifying the core.
- **Power**: clock-enable output for SoC-level clock gating during `WFI` sleep.
- **Identity**: registered `mvendorid` / `marchid` / `mimpid`, plus a `marv_cfg` CSR that reports the build configuration to firmware.
- **Reset**: asynchronous or synchronous reset selected by one parameter.
- **Portability**: no SystemVerilog in the RTL apart from the simulation-only `$fatal` parameter checks. Regressed on Icarus Verilog and Verilator; the run scripts also support Questa, NC-Verilog and VCS. A FuseSoC core file (`arvern.core`) is at the repository root.

## Maturity

- **Directed regression**: about 440 directed assembly tests, each run across up to 36 timing variants (random wait states on ROM / SRAM / peripherals, random ALU stalls, three interconnect variants, random interrupt injection); the base variant of the whole suite also runs on 59 RTL configurations. CoreMark, Dhrystone and Embench-IoT run separately, as benchmarks.
- **Conformance**: passes the official [RISC-V Architectural Certification Tests](https://github.com/riscv/riscv-arch-test) (ACT4) on all four personas: 620 tests, no waivers. The result, and what the suite does not cover: [`doc/spec_compliance_notes.md`](https://arvern-silicon.com/docs/core/spec_compliance_notes/#architectural-certification-result-riscv-arch-test).
- **Code coverage**: 100 % line, branch and toggle coverage (Verilator) over three coverage configurations; every exclusion is justified in [`sim/rtl_sim/run/waivers_cov.md`](sim/rtl_sim/run/waivers_cov.md).
- **Lint**: Verilator lint and VC Static signoff lint, both clean on all 59 configurations.
- **Synthesis**: no error and no unwaived warning on all four personas through the bundled Design Compiler flow.

## Release notes

Latest release: **1.1.0**. Changes and upgrade notes per release: [`CHANGELOG.md`](CHANGELOG.md).

## Cost by persona

Four reference **personas** span the parameter range. Common to all: single-cycle taken branch (`SINGLE_CYCLE_BRANCH=1`), xPack `riscv-none-elf-gcc` with newlib, zero-wait-state ROM and SRAM, `-O2`. Area: same library and constraints for every persona, scan inserted. Full parameter sets: [`doc/benchmarking_guide.md` §1.2](https://arvern-silicon.com/docs/core/benchmarking_guide/#12-arvern-personas). Scores at `-Os` and `-O3`: [§2.2](https://arvern-silicon.com/docs/core/benchmarking_guide/#22-optimisation-sensitivity-4-personas--3--o-levels).

| Persona | **Light** | **Classic** | **Performance** | **Ultra** |
|---|---:|---:|---:|---:|
| **Configuration** | <i>RV32E<br/>no debug<br/>Zmmul(16c)<br/>M-only<br/>no PMP<br/>Zca<br/><br/><br/></i> | <i>RV32I<br/>no debug<br/>1c MUL + 33c DIV<br/>M-only<br/>no PMP<br/>Zca<br/>Zbb<br/>Zicntr<br/></i> | <i>RV32I<br/>no debug<br/>1c MUL + 12c DIV<br/>M+S+U<br/>PMP ×4<br/>Zca + Zcb<br/>full B<br/>Zicntr<br/></i> | <i>RV32I<br/>no debug<br/>1c MUL + 12c DIV<br/>M+S+U<br/>PMP ×8<br/>full C<br/>full B<br/>Zicntr + Zihpm×4</i> |
| CoreMark<br/> CoreMark / MHz ↑ | 2.10 | 3.09 | 3.58 | 3.55 |
| Dhrystone 4mcu<br/>DMIPS / MHz ↑ | 1.63 | 1.96 | 2.01 | 2.01 |
| Embench-IoT<br/>Geomean speed ↑ | 0.72 | 1.27 | 1.32 | 1.33 |
| Area<br/>NAND2-equiv. kgates ↓ | _30_ | _47_ | _62_ | _73_ |

> **Any other configuration** is supported. The cost of each option, measured one
> feature at a time on the smallest and on the fullest build, is in
> [`doc/synthesis_guide.md` §2.4](https://arvern-silicon.com/docs/core/synthesis_guide/#24-feature-cost). External debug
> (`DEBUG_EN=1`) adds **~4.4 kgates** plus **~1.0 kgates** per
> Sdtrig trigger ([§2.3](https://arvern-silicon.com/docs/core/synthesis_guide/#23-debug-subsystem-area-cost)).

Per-benchmark scores and methodology: [`doc/benchmarking_guide.md`](https://arvern-silicon.com/docs/core/benchmarking_guide/). Per-module area: [`doc/synthesis_guide.md` §2](https://arvern-silicon.com/docs/core/synthesis_guide/#2-area-results).

## Try it in ten minutes

The testbench uses ROM, SRAM, interconnect and peripheral IP from `arvern-ips`, checked out **next to** this repository (`../arvern-ips`). Prerequisites are Icarus Verilog, the xPack RISC-V GCC and Python 3 ([`doc/simulation_guide.md` §1](https://arvern-silicon.com/docs/core/simulation_guide/#1-prerequisites)).

```bash
git clone https://github.com/Arvern-Silicon/arvern.git
git clone https://github.com/Arvern-Silicon/arvern-ips.git
cd arvern/sim/rtl_sim/run
./run hello_world
```

The run takes seconds and ends with `SIMULATION PASSED`. Set `VERILOG_SIMULATOR=verilator|vsim|ncverilog|vcs` to use another simulator; `./run_all -fast` runs the whole directed suite. `./run_lint` (lint) and `./run_benchmark dhrystone_4mcu` (a benchmark) need Verilator as well, and `run_benchmark` the Python `zstandard` package.

## Where to go next

| Reader | Documents |
|---|---|
| **SoC integrator** — wiring the core into a chip or FPGA | [`doc/integration_guide.md`](https://arvern-silicon.com/docs/core/integration_guide/) — parameters, ports, reset architecture, IRQ / NMI / CCSR / debug wiring · [`doc/memory_and_ahb.md`](https://arvern-silicon.com/docs/core/memory_and_ahb/) — the AHB-Lite contract: transfer types, byte lanes, error responses, privilege encoding · [`doc/synthesis_guide.md`](https://arvern-silicon.com/docs/core/synthesis_guide/) — the Design Compiler flow, constraints, DFT, per-persona and per-module area |
| **Firmware developer** — bare-metal or RTOS code on the core | [`doc/software_guide.md`](https://arvern-silicon.com/docs/core/software_guide/) — ABI, boot flow, linker layout, CSR idioms, trap-handler skeleton, the C support library and the IP drivers · [`sw/README.md`](https://arvern-silicon.com/docs/core/sw/) — the C support library: CSR access, build discovery, trap / interrupt layer · [`doc/traps_and_interrupts.md`](https://arvern-silicon.com/docs/core/traps_and_interrupts/) — exception causes, interrupt priority, delegation, NMI, double traps, WFI · [`doc/spec_compliance_notes.md`](https://arvern-silicon.com/docs/core/spec_compliance_notes/) — the conformance result and every implementation-defined choice; read before shipping · [`doc/debug_interface.md`](https://arvern-silicon.com/docs/core/debug_interface/) — hart-side debug CSRs and `ebreak` behaviour |
| **Debug-tool / DTM author** — OpenOCD, probe or transport bring-up | [`doc/debug_interface.md`](https://arvern-silicon.com/docs/core/debug_interface/) — DMI protocol, Debug Module register map, abstract commands, system bus access, Sdtrig |
| **Verification contributor** — writing or running tests | [`doc/simulation_guide.md`](https://arvern-silicon.com/docs/core/simulation_guide/) — prerequisites, the `run` scripts, waveforms, debug tooling · [`doc/verification_guide.md`](https://arvern-silicon.com/docs/core/verification_guide/) — test conventions, the x31 sync mechanism, the test registry, regression policy · [`doc/asphalt_trace_format.md`](https://arvern-silicon.com/docs/core/asphalt_trace_format/) — the per-instruction trace format · [`doc/benchmarking_guide.md`](https://arvern-silicon.com/docs/core/benchmarking_guide/) — what the benchmarks measure and how to compare fairly · [`sim/arch_test/README.md`](sim/arch_test/README.md) — the riscv-arch-test flow |
| **Core designer / reviewer** — modifying or auditing the RTL | [`doc/microarchitecture.md`](https://arvern-silicon.com/docs/core/microarchitecture/) — block diagram, pipeline, decoder, CSR topology, critical paths · [`doc/arvern_instructions.md`](https://arvern-silicon.com/docs/core/arvern_instructions/) — instruction inventory and full CSR map · [`doc/spec_compliance_notes.md`](https://arvern-silicon.com/docs/core/spec_compliance_notes/) — why each deviation is legal and which test guards it |

The RISC-V specification PDFs the documents cite are under [`doc/specs/`](doc/specs/).

## Licence

BSD 3-Clause — see [`LICENSE`](LICENSE).

---

<p align="center">
  <a href="https://github.com/Arvern-Silicon">github.com/Arvern-Silicon</a>
  &nbsp;·&nbsp;
  <a href="mailto:arvernsilicon@gmail.com">arvernsilicon@gmail.com</a>
</p>
