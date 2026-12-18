# Changelog

All notable changes to the aRVern core are listed here. Versions follow
[Semantic Versioning](https://semver.org/); `RTL_VERSION` in `rtl/verilog/arvern.v` (read back
through `mimpid`) carries the number of the last release that changed the RTL.

## Versions

| Version | Date |
|---|---|
| [1.1.0](#v1.1.0) | Dec 18, 2026 |
| [1.0.2](#v1.0.2) | Nov 14, 2026 |
| [1.0.1](#v1.0.1) | Oct 5, 2026 |
| [1.0.0](#v1.0.0) | Oct 2, 2026 |
| [0.1.0-preview](#v0.1.0-preview) | Jun 24, 2026 |

<a id="v1.1.0"></a>

## 1.1.0

Adds an optional cache sideband for instruction and data caches. The core is smaller
(−7 to −11 % area on the reference personas) and divides faster. No instruction or CSR
is added or removed; the differences an integrator or a debugger can see are listed
under "Upgrading".

### Added

- **Cache sideband**, `CACHE_IF_EN` (default `0`): six ports that connect the core to an
  instruction cache and a data cache.
  - `cache_inst_discard_o` marks a fetch whose word the core will not use.
  - `cache_inst_inval_o` pulses when a FENCE.I completes.
  - `cache_data_wbuf_empty_i` holds FENCE.I and write-ordering FENCEs until the data
    side has no buffered write.
  - `cache_data_clean_req_o` / `cache_data_clean_ack_i` let a FENCE.I ask a write-back
    data cache to clean its dirty lines.
  - `cache_data_wfi_clean_o` tells the data cache that the hart sleeps in WFI with both
    buses drained, so it can clean meanwhile.

  See [`doc/integration_guide.md` §4.8](doc/integration_guide.md#48-cache-sideband-cache_if_en--1).
- **`marv_cfg[28]` reports `CACHE_IF_EN`** (`cache_if` in `arvern_cpu.h`), so software
  can tell whether FENCE.I and WFI reach a cache.
- **Custom CSR read enable**, `ccsr_ren_o` (with `CCSR_EN=1`): high when an access reads
  the selected custom CSR, low for a write that does not read it (`csrrw` / `csrrwi`
  with rd = `x0`, a debugger's abstract write). Use it to qualify read side effects
  ([`doc/integration_guide.md` §7](doc/integration_guide.md#7-custom-csr-interface)).
- **Open-PDK flows**: Yosys synthesis on sky130, gf180 and IHP SG13G2
  (`synthesis/yosys`), and the core hardened as a macro with LibreLane, from synthesis to
  GDS and signoff (`synthesis/librelane`). See
  [`doc/synthesis_guide.md` §14](doc/synthesis_guide.md#14-open-pdk-flows-yosys-librelane).

### Changed

- **Smaller core.** On the same synthesis flow the persona totals fall from 32.0 / 51.5
  / 69.1 / 81.6 to 29.9 / 46.8 / 61.6 / 72.8 kGates (Light / Classic / Performance /
  Ultra), with no change in cycle counts: branches compare in EX instead of through
  dedicated register-file read ports, and the ALU shares one rotator between shifts,
  rotates and bit-field operations
  ([`doc/synthesis_guide.md` §2](doc/synthesis_guide.md#2-area-results)).
- **Faster division.** The divider skips the leading zero bytes of the dividend: a short
  dividend takes as few as 9 cycles instead of 33 (radix-2), 5 instead of 17 (radix-4)
  and 3 instead of 12 (radix-8). The maximum latencies are unchanged, and a divide by
  zero takes the full count.
- **JALR fast path.** A call's write of `x1` now refreshes the JALR shadow register, so
  more returns take the fast path.
- **HPM event 0x02 (LSU stall)** counts data-bus wait states only; the stall of a load
  feeding the next load or store address is no longer counted.
- **`dcsr.stopcount` and `dcsr.stoptime` reset to 1.** A plain halt now freezes the
  counters and drives `dbg_stoptime_o`, so the SoC can freeze `mtime` while the hart is
  halted ([`doc/debug_interface.md`](doc/debug_interface.md)).
- **`dbg_halted_o` is registered**: it rises and falls one cycle later than in 1.0.x.

### Fixed

- **Instruction access fault after WFI.** A fetch fault (PMP or bus) on the instruction
  after a WFI could be taken while the hart was asleep, leaving the WFI state set inside
  the handler. The fault now waits for the wake-up.
- **Counters without Zicntr.** With `ZICNTR_EN=0`, `ZIHPM_NR>0` and `SU_MODE_EN=1`, a
  read of `cycle`, `time` or `instret` (or a high half) from S- or U-mode returned 0. It
  now raises illegal-instruction, since the `mcounteren` bits of absent counters are
  read-only 0 (Priv 3.1.11). M-mode still reads 0.
- **FuseSoC core file.** `arvern.core` now lists `arv_csr_pmp.v` and `arv_pmp_check.v`;
  without them, its `lint` target and any FuseSoC build of the core failed to elaborate.

### Documentation

- Benchmark scores and area tables re-measured on this release: Dhrystone 1.96 / 2.01 /
  2.01 DMIPS/MHz and Embench 1.27 / 1.32 / 1.33 on Classic / Performance / Ultra at `-O2`
  ([`doc/benchmarking_guide.md`](doc/benchmarking_guide.md),
  [`doc/synthesis_guide.md` §2](doc/synthesis_guide.md#2-area-results)). The
  `SINGLE_CYCLE_BRANCH=0` column (§3.1) is a real `SCB=0` measurement, with its recipe in
  §6.4 and §7.2.
- Documents use the AMBA 5 terms (manager / subordinate, requester / completer).
- Interactive figures (pipeline, PMP calculator, trap flow), shown as GIFs on GitHub.

### Upgrading from 1.0.x

1. The core has six new ports. Without caches, leave `CACHE_IF_EN=0`: the four outputs
   stay open and the two inputs are ignored (tie-offs in
   [`doc/integration_guide.md` Appendix A](doc/integration_guide.md#appendix-a--port-summary-and-tie-offs)).
2. `DIV` / `REM` latency now depends on the magnitude of the dividend: constant-time
   code must not divide secret values. `MUL` / `MULH*` latency stays data-independent.
3. Software that reads HPM event 0x02 sees lower counts on code where a load feeds the
   next load or store address.
4. With `DEBUG_EN=1`, the counters stop while the hart is halted, and so does `mtime` when
   `dbg_stoptime_o` is wired to the timer. A debugger that wants them to keep running
   clears `dcsr` bits 10 and 9, and clears them again after every hart reset.
5. `dbg_halted_o` changes one cycle later; logic that pairs it with another debug status
   output in the same cycle must allow for it.
6. With `CCSR_EN=1`, connect `ccsr_ren_o` to custom CSRs that have read side effects, or
   leave it open.

`mimpid` reads `0x01010000`. The FuseSoC core is `arvern:cpu:arvern:1.1.0`.

<a id="v1.0.2"></a>

## 1.0.2

Verification and tooling release: no RTL change, so `mimpid` still reads 1.0.1. Drop-in
for 1.0.1.

### Added

- **Instruction trace controls** (simulation plusargs): a cycle window (`+trace_from`,
  `+trace_to`), firmware markers (`+trace_mark`, with `+trace_start` / `+trace_stop`
  between two marker values) and `+trace_collapse`, which logs a short repeating loop
  (a status poll) twice and summarises the rest in one `# repeat:` line. A load or store
  that made no bus access is marked `# no bus access`
  ([trace format](doc/asphalt_trace_format.md)).
- **Fixed memory wait states in the testbench:** `ROM_WS_N` and `SRAM_WS_N` set a fixed
  number of wait states instead of the random ones; `runsim.py` passes caller-supplied
  defines from `SIMULATION_USER_DEFINES`.

### Changed

- Coverage tooling (`cov_const.py`, every repository's copy): the parameters of a
  configuration are set with one `chparam`, so a design whose packed parameters depend on
  another one elaborates without passing through an inconsistent intermediate set.

### Fixed

- Coverage tooling (`cov_html.py`, every repository's copy): the HTML report now matches
  `cov_report.py`. It counted each toggle bit twice (Verilator records both directions)
  and missed `label@column` branch names, so correct waivers showed as stale. The page
  title names its own repository, so every copy is byte-identical again.

<a id="v1.0.1"></a>

## 1.0.1

Adds a C support library for firmware. Bug fixes. No port, parameter or CSR change.

### Added

- **`sw/`: core support library.** CSR access macros and the aRVern CSR map
  (`arvern_csr.h`), build discovery from `marchid`, `misa` and `marv_cfg`
  (`arvern_cpu.h`), and a trap / interrupt layer: one trap entry and one RNMI entry with
  per-cause C handlers, the Smdbltrp boot sequence, and default handlers for unhandled traps
  and data-bus errors (`arvern_irq.h`). The peripheral drivers live with their IPs in
  `arvern-ips`.

### Fixed

- **Platform interrupts, pending clear.** A write clearing a `mip[31:16]` / `sip[31:16]` bit
  was refused while the store that cleared the device was still in flight, or in the cycle
  after its `irq_platform_i` line dropped, so the handler could be taken a second time. A
  `mip` / `sip` write now waits for an older load or store to complete.
- **Platform interrupts in WFI.** A one-cycle pulse on `irq_platform_i` arriving while the
  core had gated its clock in WFI was lost: an enabled interrupt did not wake the hart, and a
  disabled one never reached its pending bit.
- **Level interrupts after a clearing access.** A handler that cleared its source with a store
  and then executed `mret` (or set `mstatus.MIE` / `mie`) could take the interrupt again: the
  store could still be in flight, and the core sees the line one cycle after the device drops
  it. After an `mret` / `sret` / `mnret` or an interrupt-enabling CSR write, no interrupt is
  now taken until the loads and stores issued before it have completed.
- **`marv_estat`.** A data-bus error in the cycle in which software cleared `valid` was recorded as an
  overrun with no evidence; it is now captured as a new first fault.
- **Execute triggers.** A write to `tdata1`, `tdata2` or `tcontrol` was seen by the trigger
  logic one instruction late: the instruction right after a disarm could still take a
  breakpoint, and the one right after an arm was missed. The instruction after a trigger CSR
  write now waits one cycle.
- **`mcontrol6.hit0`** was set by an execute match that a halt request, a single step or a
  reset-halt pre-empted (the trigger did not fire).
- **Debug halt status.** The hart could report halted (`dmstatus.allhalted`, `haltsum0`) in
  the cycle a load or store left EX, before that access had completed: under memory wait
  states the status then dropped again for a few cycles, and an abstract command started in
  that window could race the access. Halted is now reported once the access has completed.
- **`dmstatus.allresumeack`.** A `resumereq` write to a hart that was not halted did not clear
  the resume acknowledge.

### Documentation

- **Software guide §14** (`doc/software_guide.md`): how the support library, the IP
  drivers of `arvern-ips` and the application's board support fit together, with a
  build recipe and an example (ACLINT timer and PLIC external interrupt).

### Upgrading from 1.0.0

Drop-in replacement; `mimpid` reads `0x01000100`. The FuseSoC core is
`arvern:cpu:arvern:1.0.1`.

<a id="v1.0.0"></a>

## 1.0.0

First stable release. Adds external debug, memory protection and double-trap handling to the
0.1.0-preview core, and closes verification: riscv-arch-test on every reference persona, 100 %
structural code coverage, and signoff lint on 58 configurations.

### Added

- **External debug (RISC-V Debug 1.0)**, `DEBUG_EN`: frozen-hart Debug Module with halt / resume /
  single-step, abstract register access, system bus access (hart halted or running), reset-halt,
  and **Sdtrig** with 0–8 triggers (`DM_TRIGGER_NR`). New ports: an APB4 DMI completer (`dmi_*`)
  with its own reset (`dbgresetn_i`), `dbg_ndmreset_o`, `dbg_halted_o`, `dbg_debug_mode_o`,
  `dbg_stoptime_o`, and `data_hmaster_o`, which tags debugger accesses on the data bus. The
  JTAG, cJTAG, UART and I2C transports are in `arvern-ips` (`arv_dtm`). See
  [`doc/debug_interface.md`](doc/debug_interface.md).
- **Physical memory protection**, `PMP_NR` = 0 / 4 / 8 / 16 entries, with **Smepmp**. Checked on
  instruction fetch (including Zcmt table reads) and on load/store.
- **Smdbltrp** (always) and **Ssdbltrp** (with `SU_MODE_EN=1`): an unexpected trap in M-mode
  diverts to the RNMI handler or enters the critical-error state reported on `lockup_o`.
- **Data-bus errors** are reported as a resumable NMI (`mncause` = 0x80000003) with evidence
  registers `marv_epc`, `marv_eaddr` and `marv_estat`, including the restartability of an
  interrupted Zcmp sequence.
- **Configuration and control CSRs**: `marv_cfg` reports the build configuration to firmware;
  `marv_ctl` (0x7FF) holds the interrupt-kill and WFI clock-gating policy; `marv_nmvec` holds
  the NMI vector. `mimpid` reports `RTL_VERSION`.
- **Verification**:
  - riscv-arch-test (ACT4) flow under [`sim/arch_test/`](sim/arch_test/README.md);
  - Verilator line / branch / toggle coverage flow (`run_cov`), at 100 % with every exclusion
    argued in `sim/rtl_sim/run/waivers_cov.md`;
  - VC Static signoff lint (`lint/vc_static/`);
  - a 58-configuration RTL sweep for the regression and both lint flows;
  - about 425 directed tests.
- FuseSoC core file `arvern.core`.

### Changed

- **Smrnmi is always present.** The NMI vector comes from `marv_nmvec`. At reset the vectors form
  a jump table after the reset entry: `marv_nmvec` = `reset_vector + 4`, `mtvec` = `+ 8`,
  `stvec` = `+ 12`.
- **`SU_MODE_EN=0` removes S-mode completely.** The S-mode CSRs, `mideleg`, `medeleg`,
  `mcounteren` and `menvcfg[h]` are absent and raise illegal-instruction (they were RAZ/WI), and
  `sret` is illegal.
- **`lockup_o`** now reports the Smdbltrp critical-error state, which only a reset clears.
- **The default configuration** of `arvern.v` is the Classic persona: RV32I, M (1-cycle multiplier,
  33-cycle divider), Zbb, Zca, Zicntr, M-mode only. The persona definitions were revised and their
  benchmark scores and area re-measured; see the README and
  [`doc/benchmarking_guide.md`](doc/benchmarking_guide.md).
- **The run scripts' exit status** now reflects the simulation verdict (`sim_result.txt`), so
  scripts and multi-test runs see real failures.

### Removed

- The `nmi_vector_i` port (replaced by `marv_nmvec`).
- The `NMI_EN` parameter (Smrnmi is always present).
- The `MVENDORID` parameter: the core reports its own `mvendorid`.
- The `irqkill_cfg` CSR (replaced by `marv_ctl`).
- `doc/characterization_guide.md`, superseded by `doc/benchmarking_guide.md` and
  `doc/synthesis_guide.md`.

### Fixed

- Many corner cases in the interaction of traps, interrupts, debug entry, PMP and Zcmp / Zcmt
  sequences, found by design reviews and coverage-driven verification. Every fix comes with a
  directed test.

### Upgrading from 0.1.0-preview

1. Remove `nmi_vector_i`, `NMI_EN` and `MVENDORID` from the instantiation. Program the NMI
   vector through `marv_nmvec`, or rely on its reset value.
2. Tie the new debug ports inactive when `DEBUG_EN=0`, or connect an `arv_dtm`.
3. If you relied on the old defaults, set `M_EXTENSION` and `SU_MODE_EN` explicitly.
4. Firmware: run the Smdbltrp boot sequence (`csrsi 0x744, 8`, then `csrw mstatush, x0`),
   replace `irqkill_cfg` accesses with `marv_ctl`, and handle data-bus errors in the RNMI
   handler ([`doc/software_guide.md`](doc/software_guide.md)).

<a id="v0.1.0-preview"></a>

## 0.1.0-preview

Initial hardware baseline preview: the open-source repository baseline, build tooling and a
basic architectural verification setup. A pre-release for early architectural evaluation and
integration testing; features, internal interfaces and register structures were subject to
change before the first stable release.
