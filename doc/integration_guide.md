<h1>
  <img src="img/aRVern_light.png" alt="aRVern" align="right" width="120">
  <br>
  aRVern SoC Integration Guide
  <br clear="all">
</h1>

Reference for integrating the aRVern core into a SoC: parameters, ports and integration requirements.

---

## Table of Contents

1. [Configuration Parameters](#1-configuration-parameters)
2. [Clock](#2-clock)
3. [Reset](#3-reset)
4. [AHB Bus Interfaces](#4-ahb-bus-interfaces)
5. [Interrupt Interface](#5-interrupt-interface)
6. [NMI Interface](#6-nmi-interface-smrnmi)
7. [Custom CSR Interface](#7-custom-csr-interface)
8. [Zicntr Time Interface](#8-zicntr-time-interface)
9. [HPM Platform Events](#9-hpm-platform-events)
10. [External Debug Interface](#10-external-debug-interface)
11. [Miscellaneous Ports](#11-miscellaneous-ports)
12. [Spec Compliance Notes](#12-spec-compliance-notes)
13. [Coding Style and Tool Compatibility](#13-coding-style-and-tool-compatibility)
- [Appendix A — Port summary and tie-offs](#appendix-a--port-summary-and-tie-offs)

---

## 1. Configuration Parameters

Every optional hardware feature is selected by an instantiation parameter; none is selectable at run time.

| Parameter | Default | Legal values | Description |
|-----------|---------|--------------|-------------|
| `RV32E_EN` | `0` | `0`, `1` | `0` = RV32I (32 integer registers);<br/>`1` = RV32E (16 integer registers) |
| `M_EXTENSION` | `2` | `0`–`2` | `0` = no multiply/divide;<br/>`1` = Zmmul (multiply only); `2` = M (multiply + divide) |
| `MUL_TYPE` | `1` | `1`–`3` | Multiplier implementation (only used when `M_EXTENSION >= 1`):<br/>`1` = single-cycle;<br/>`2` = 4-cycle;<br/>`3` = 16-cycle |
| `DIV_TYPE` | `3` | `1`–`3` | Divider implementation (only used when `M_EXTENSION == 2`):<br/>`1` = radix-8 (12 cycles);<br/>`2` = radix-4 (17 cycles);<br/>`3` = radix-2 (33 cycles).<br/>These are maximum latencies: leading zero bytes of the dividend (9-bit groups for radix-8) are skipped. A divide by zero takes the full count |
| `B_EXTENSION` | `1` | `0`–`4` | Bit manipulation:<br/>`0` = none;<br/>`1` = Zbb;<br/>`2` = Zbb+Zba;<br/>`3` = Zbb+Zba+Zbs;<br/>`4` = Zbb+Zba+Zbs+Zbc |
| `C_EXTENSION` | `1` | `0`–`4` | Compressed instructions:<br/>`0` = none;<br/>`1` = Zca;<br/>`2` = Zca+Zcb;<br/>`3` = Zca+Zcb+Zcmp;<br/>`4` = Zca+Zcb+Zcmp+Zcmt |
| `SU_MODE_EN` | `0` | `0`, `1` | `0` = M-mode only — see [What `SU_MODE_EN = 0` removes](#what-su_mode_en--0-removes);<br/>`1` = M+S+U privilege modes, with **Ssdbltrp** (S-mode double trap; `menvcfgh.DTE` resets to 1; see [`traps_and_interrupts.md` §10](traps_and_interrupts.md#10-double-traps-and-the-critical-error-state)) |
| `PMP_NR` | `0` | `0`, `4`, `8`, `16` | Physical Memory Protection — number of **writable** entries. `0` = absent (`pmpcfg*`/`pmpaddr*`/`mseccfg` raise illegal-instruction; no fetch or load/store check); non-zero instantiates PMP **and Smepmp** (`mseccfg` MML/MMWP/RLB). Sixteen entries always exist architecturally; entries at or above `PMP_NR` are read-only zero, which Priv 3.7.1 permits and which software discovers by WARL probing. Granularity `G = 0`, so NA4 is selectable. See §4.6 and §4.7 |
| `ZICNTR_EN` | `1` | `0`, `1` | `0` = Zicntr absent — with `ZIHPM_NR == 0` as well, `cycle`/`time`/`instret`, `mcycle`/`minstret` and their `h` halves raise illegal-instruction; with `ZIHPM_NR > 0` the counter bank still exists: in M-mode the Zicntr offsets read 0 and ignore writes, and from S- or U-mode `cycle`/`time`/`instret` (and `h`) raise illegal-instruction, since their `mcounteren` bits are read-only 0. `time_req_o` is tied 0 either way;<br/>`1` = Zicntr present (`mcycle`, `minstret`, user shadows, `mcounteren` when `SU_MODE_EN = 1`, `time_req_o` interface active) |
| `ZIHPM_NR` | `0` | `0`–`8` | Number of hardware performance monitor counters (mhpmcounter3–mhpmcounter10); `0` disables all HPM logic |
| `CCSR_EN` | `0` | `0`, `1` | `0` = custom CSR interface absent;<br/>`1` = present (§7). |
| `DEBUG_EN` | `0` | `0`, `1` | `0` = no external debug (Debug Module, DMI bus, SBA and debug CSRs absent; debug outputs tied off);<br/>`1` = RISC-V Debug 1.0 external debug present — see §10 and `debug_interface.md`. |
| `DM_TRIGGER_NR` | `0` | `0`–`8` | Number of Sdtrig hardware triggers (`mcontrol6`). Forced to `0` when `DEBUG_EN = 0`. |
| `SINGLE_CYCLE_BRANCH` | `1` | `0`, `1` | Taken-branch latency:<br/>`0` = one bubble, registered branch target (higher clock frequency);<br/>`1` = no bubble (higher IPC; the `inst_haddr_o` branch target is a combinational function of `inst_hrdata_i`). |
| `ASYNC_RST_EN` | `1` | `0`, `1` | Reset architecture:<br/>`1` = asynchronous active-low reset (integrator must synchronise deassertion — see §3.1);<br/>`0` = synchronous reset (requires a running `hclk_i` during reset assertion, also while clock-gated in WFI — see §2.1 and §3.1). |
| `CACHE_IF_EN` | `0` | `0`, `1` | Cache sideband (§4.8):<br/>`0` = absent (outputs tied `0`, inputs ignored);<br/>`1` = present. |

The RTL carries simulation-only (`translate_off`) `$fatal` range checks on every parameter except `CACHE_IF_EN`:
an illegal value (`PMP_NR = 12`, `ZIHPM_NR = 9`, …) aborts elaboration in simulation, whereas
synthesis silently coerces it (`PMP_NR` down to the next legal count, `MUL_TYPE`/`DIV_TYPE`
to `1`, `ZIHPM_NR`/`DM_TRIGGER_NR` to 0–8, an extension level above its maximum to the
maximum, a non-zero boolean to 1).

> `mvendorid`/`marchid`/`mimpid` are not parameters: see [Core identity registers](#core-identity-registers-mvendorid--marchid--mimpid).

> The defaults above are the `classic` persona: RV32I + M + Zbb + Zca, M-mode
> only, zero-bubble branch, no PMP and no external debug. An instance with no override is
> therefore a configuration that is regressed, linted and synthesised, with published area
> figures.

### What `SU_MODE_EN = 0` removes

Firmware runs entirely in M-mode. The S-mode CSR bank (0x100–0x1BF, `satp` included) is
absent: any access raises illegal-instruction, not RAZ/WI. `mideleg`, `medeleg`,
`mcounteren`, `menvcfg` and `menvcfgh` likewise raise illegal-instruction — each exists only
to serve a lower privilege. `sret` raises illegal-instruction, `mstatus.MPP` is forced to M,
and `misa[18]` (S) and `misa[20]` (U) read 0. `HPROT[1]`/`HSMODE` on both buses signal
M-mode constantly (§4.5). `sfence.vma` raises illegal-instruction in every configuration:
the core has no address translation.

### Parameter dependencies

- `ZIHPM_NR` and `ZICNTR_EN` are independent: a `ZICNTR_EN = 0`, `ZIHPM_NR > 0` build has working HPM counters; the `ZICNTR_EN` row above says what the Zicntr CSRs then read.

Tie-offs for the ports of an absent feature: [Appendix A](#appendix-a--port-summary-and-tie-offs).

### Core identity registers (`mvendorid` / `marchid` / `mimpid`)

These three read-only CSRs identify the core, not the chip. They are hardwired
(`mvendorid`/`marchid` in `arv_csr_ids.v`; `mimpid` from the `RTL_VERSION` localparam, as
`{major, minor, patch}`, one byte each): there is no parameter, define or supported
override. The build configuration is reported separately, by `marv_cfg` (0xFFF). The
chip's identity, revision included, is the JTAG DTM `IDCODE`, which the integrator sets (see
[`arv_dtm_jtag.md`](https://arvern-silicon.com/docs/ips/arv_dtm_jtag/)).

This mirrors the ARM model: the core reports its vendor and part
(`CPUID.Implementer`/`PartNo` ≙ `mvendorid`/`marchid`), and the chip vendor's identity is
the device ID (`IDCODE`).

| CSR | Identifies | Value |
|-----|-----------|-------|
| `mvendorid` (0xF11) | **provider** of the core — Arvern Silicon | **`32'h0000_08FB`** — Arvern Silicon's JEDEC JEP106 ID (bank 18, final byte `0xFB`) |
| `marchid` (0xF12) | the **core** — aRVern microarchitecture | **54** (`32'h0000_0036`) — allocated to aRVern in the RISC-V International open-source registry (MSB=0) |
| `mimpid` (0xF13) | core **version** | `RTL_VERSION` in `arvern.v`: **minor** changes when firmware-visible behaviour changed since the previous version, **patch** when nothing did |

`mvendorid` uses the JEDEC JEP106 encoding (RISC-V Priv. §3.1.2): bits `[31:7]` = number of
`0x7F` continuation codes (JEDEC bank − 1), bits `[6:0]` = the final ID byte with the
odd-parity bit cleared, i.e.
`mvendorid = (num_0x7F_continuation_codes << 7) | (final_id_byte & 7'h7F)`.

For bank 18, final byte `0xFB`:

```
bank 18 -> 17 continuation codes            -> 17 << 7 = 0x880
final byte 0xFB, odd-parity bit stripped    -> 0x7B
mvendorid = 0x880 | 0x7B                    =  32'h0000_08FB
```

The JTAG `IDCODE` carries the same identity in a lossy 11-bit form; see
[`arv_dtm_jtag.md`](https://arvern-silicon.com/docs/ips/arv_dtm_jtag/#the-default-idcode-and-how-to-compute-your-own).

---

## 2. Clock

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `hclk_i` | in | 1 | Main processor clock |
| `hclk_en_o` | out | 1 | Clock enable output for SoC-level clock gating |

All pipeline flip-flops, CSRs, and AHB interfaces are synchronous to `hclk_i`. The core has
no internal clock gating or clock generation.

### 2.1 Clock enable (`hclk_en_o`)

`hclk_en_o` drops only when the hart is asleep in `WFI` **and both AHB managers are drained**
(`HTRANS = IDLE` with `HREADY = 1` on `inst_h*` and on `data_h*`). It stays high while any
enabled interrupt or NMI is pending, while the hart is halted in Debug Mode, while a DMI
transaction is pending (`dmi_psel_i` high), while an SBA access is in flight, and while
firmware holds `marv_ctl[3]` set (a software override that keeps the clock on). The wake
term is **combinational from `irq_*_i`, `nmi_i` and `dmi_psel_i`**: the ICG enable has an
input-pin path the integrator must time, and those pins must be `hclk_i`-synchronous
(§5, §6). The SoC can use the signal to gate `hclk_i`:

```verilog
// Example: SoC clock gate controlled by hclk_en_o
CLKGATE u_cg (.CLK(sys_clk), .EN(hclk_en_o | ~hresetn_i), .GCLK(hclk_i));
```

**Reset must reach a sleeping hart.** `hclk_en_o` stays low while the hart sleeps in
`WFI`. With `ASYNC_RST_EN = 0` a flop resets only on a clock edge, so an ICG enabled by
`hclk_en_o` alone can never reset a sleeping hart. OR the reset into the gate enable as
above, or bypass the ICG while reset is asserted. This is harmless in async-reset builds,
where it only wakes the clock during reset.

If no clock gating is required, connect `hclk_i` directly to the system clock and leave
`hclk_en_o` unconnected.

---

## 3. Reset

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `hresetn_i` | in | 1 | Active-low reset for the hart (async or sync per `ASYNC_RST_EN`). |
| `dbgresetn_i` | in | 1 | Active-low reset for the Debug Module only (`DEBUG_EN=1`). Must **survive** an `ndmreset` — see §3.2. Tie high (or to `hresetn_i`) when `DEBUG_EN=0`. |

### 3.1 Reset architecture select (`ASYNC_RST_EN`)

Every flop in the core is an instance of the `arv_dff` / `arv_dff_sinit` primitives, which
hold the only reset logic; `ASYNC_RST_EN` selects their reset style.

- **`ASYNC_RST_EN = 1` (asynchronous, default):** asynchronous assertion, synchronous
  deassertion expected at the SoC boundary (below).
- **`ASYNC_RST_EN = 0` (synchronous):** the primitives infer synchronous-reset FFs.
  **A running `hclk_i` is required during reset assertion** for the flops to initialise —
  including a hart that is asleep behind a clock gate, see §2.1.

**Async mode — external synchroniser requirement.** The reset synchroniser is *not* inside the
core. The SoC integrator must provide one such that:
- `hresetn_i` assertion (low) may be asynchronous: it resets every flop immediately.
- `hresetn_i` deassertion (high) must be **synchronous to `hclk_i`**, via at least a 2-FF synchroniser.

```verilog
// 2-FF reset synchronizer — place in SoC wrapper, NOT inside aRVern (async mode)
always @(posedge hclk or negedge por_n) begin
    if (!por_n) {hresetn_sync, hresetn_meta} <= 2'b00;
    else        {hresetn_sync, hresetn_meta} <= {hresetn_meta, 1'b1};
end
// Connect hresetn_sync to aRVern's hresetn_i
```

**Choosing.** Synchronous reset removes the recovery/removal checks and simplifies
reset-net timing closure; it needs a running clock during reset (above).

### 3.2 Debug reset domain and `ndmreset` (`DEBUG_EN = 1`)

When external debug is enabled the core has **two** reset inputs so the Debug Module can
survive a system reset the debugger itself triggers:

| Pin | Resets |
|-----|--------|
| `hresetn_i`   | the hart (pipeline, CSRs, incl. the debug CSRs and triggers) |
| `dbgresetn_i` | the Debug Module only (APB bus, `dmcontrol`/`dmstatus`, abstract engine, SBA) |

- **Power-on / full-chip reset:** assert **both** together.
- **Debugger `ndmreset`:** the SoC reset controller drives **`hresetn_i`** from the
  **`dbg_ndmreset_o`** level (= `dmcontrol.ndmreset`) while holding **`dbgresetn_i` high**,
  so the hart resets and the DM and the debug session survive.
- Tying `dbgresetn_i = hresetn_i` is legal; `ndmreset` then also resets the DM (`dmactive`
  falls and the debugger reconnects), and halt-on-reset is unavailable although
  `dmstatus.hasresethaltreq` still advertises it — prefer the split domain whenever
  `DEBUG_EN = 1`.
- Never assert `dbgresetn_i` without `hresetn_i` (Debug 1.0 §3.2; an in-flight SBA transfer
  would be cut). To reset the Debug Module alone, the debugger writes `dmactive = 0`.
- Apply the same async-mode deassertion synchroniser (§3.1) on the `dbgresetn_i` boundary.

See [`debug_interface.md` §4](debug_interface.md) for the rationale and the halt-on-reset
behaviour.

---

## 4. AHB Bus Interfaces

The core has two independent AHB-Lite manager interfaces.

| Interface | Port prefix | Purpose |
|-----------|------------|---------|
| Instruction bus | `inst_h*` | Read-only fetch; always 32-bit word transfers |
| Data bus | `data_h*` | Load/store; byte/halfword/word transfers |

This section is the pinout. Transfer semantics, byte lanes, wait states, the error
protocol and address-phase behaviour are specified in
[`memory_and_ahb.md`](memory_and_ahb.md).

### 4.1 Instruction bus ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `inst_hrdata_i` | in | 32 | Read data |
| `inst_hready_i` | in | 1 | Transfer complete; the subordinate extends the transfer when low |
| `inst_hresp_i` | in | 1 | Error response (two-cycle ERROR). Reported as a synchronous instruction access fault, `mcause = 1` — see §4.3 |
| `inst_haddr_o` | out | 32 | Fetch address, always word-aligned |
| `inst_htrans_o` | out | 2 | IDLE (`2'b00`) or NONSEQ (`2'b10`) |
| `inst_hsize_o` | out | 3 | Always word (`3'b010`) |
| `inst_hburst_o` | out | 3 | Always SINGLE (`3'b000`) |
| `inst_hwrite_o` | out | 1 | Always low |
| `inst_hwdata_o` | out | 32 | Always `32'h0` |
| `inst_hmastlock_o` | out | 1 | Always low |
| `inst_hprot_o` | out | 4 | `[3:2] = 2'b00` (non-cacheable, non-bufferable); `[1]` = privileged (fetch in M or S mode); `[0] = 0` (opcode fetch) |
| `inst_hsmode_o` | out | 1 | High while fetching in S-mode; with `HPROT[1]` it encodes M/S/U (§4.5). Connect to `HAUSER` of the AHB interconnect |

### 4.2 Data bus ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `data_hrdata_i` | in | 32 | Read data |
| `data_hready_i` | in | 1 | Transfer complete; the subordinate extends the transfer when low |
| `data_hresp_i` | in | 1 | Error response (two-cycle ERROR). On the data phase it raises a **resumable NMI** (`mncause = 0x8000_0003`), not a synchronous access fault — see §4.4 |
| `data_haddr_o` | out | 32 | Byte address of the load/store |
| `data_htrans_o` | out | 2 | IDLE (`2'b00`) or NONSEQ (`2'b10`) |
| `data_hsize_o` | out | 3 | Byte (`3'b000`), halfword (`3'b001`) or word (`3'b010`) |
| `data_hburst_o` | out | 3 | Always SINGLE (`3'b000`) |
| `data_hwrite_o` | out | 1 | High for stores, low for loads |
| `data_hwdata_o` | out | 32 | Store data; byte and halfword data is replicated across all four lanes |
| `data_hmastlock_o` | out | 1 | Always low |
| `data_hprot_o` | out | 4 | `[3:2] = 2'b00` (non-cacheable, non-bufferable); `[1]` = privileged, from the *effective* privilege (MPRV-aware); `[0] = 1` (data access) |
| `data_hsmode_o` | out | 1 | High when the effective privilege (MPRV-aware) is S-mode; with `HPROT[1]` it encodes M/S/U (§4.5). Connect to `HAUSER` of the AHB interconnect |
| `data_hmaster_o` | out | 1 | Transfer-manager tag: `1` for both phases of a Debug Module SBA (debugger) transfer, `0` for hart accesses. Tied `0` when `DEBUG_EN = 0`. Routing advice in §10.3 |

### 4.3 Notes

- Both buses issue only SINGLE, NONSEQ transfers — no burst or locked sequences.
- The core does not implement AHB split or retry responses.
- **An error must be the two-cycle AHB response.** Both managers detect an ERROR on its
  first cycle (`HRESP = 1` with `HREADY = 0`); a one-cycle `HRESP = 1` with `HREADY = 1`
  is not seen.
- `inst_hresp_i = 1` on a fetch that is executed raises an instruction access fault
  (`mcause = 1`); a PMP execute denial raises the same cause — see §4.6. An ERROR on a
  discarded speculative or prefetched fetch is dropped silently, so prefetch running off
  the end of a ROM into an unmapped region is harmless.
- **The instruction bus must not reach non-idempotent subordinates.** A subordinate is
  non-idempotent if a read can have a side effect — a FIFO that pops, a status register that
  clears on read, a peripheral that acknowledges. Map only memory-like subordinates (ROM,
  RAM, XIP flash) onto `inst_h*`. The fetch unit prefetches sequentially and speculates on
  branches, discarding what it does not use, so it reads addresses that are never executed —
  Priv 3.6.7 forbids exactly that against non-idempotent regions. The rule applies to every
  build; §4.6 adds what it means with PMP.
- **Combinational input-to-output paths at the bus ports end on the instruction bus.**
  `inst_htrans_o` is a combinational function of `inst_hready_i` (NONSEQ is presented only
  on accept cycles), and with `SINGLE_CYCLE_BRANCH = 1` `inst_haddr_o` is a combinational
  function of `inst_hrdata_i` (the branch target). `inst_haddr_o` also depends
  combinationally on `data_hready_i` (a data-bus stall releasing a fetch). An interconnect or default subordinate that
  derives `HREADYOUT` combinationally from `HTRANS` forms a loop with the first path; time
  both. `data_htrans_o` and the SBA request come from registered state.
- **Outside the bus ports, three outputs have combinational input paths.** `hclk_en_o` is a
  combinational function of `irq_m_software_i`, `irq_m_timer_i`, `irq_m_external_i`,
  `irq_platform_i`, `nmi_i`, and also of `irq_s_software_i` and `irq_s_external_i` with
  `SU_MODE_EN = 1` and of `dmi_psel_i` with `DEBUG_EN = 1` (§2.1). With `CCSR_EN = 1`,
  `ccsr_wdata_o` is a combinational function of `ccsr_rdata_i` on a CSRRS/CSRRC
  read-modify-write (§7). With `DEBUG_EN = 1`, `dmi_prdata_o` is a combinational function of
  `dmi_paddr_i` (the DMI read mux has no response register). Every other output comes from
  registered state.
- When `DEBUG_EN=1`, the Debug Module's System Bus Access (SBA) manager shares the
  **data** bus, with the hart halted **or running**: it is granted on a cycle where the
  hart issues no address phase and owns the bus for one transfer, during which the hart
  sees a wait state. SBA transfers are tagged `data_hmaster_o=1` and drive
  `HPROT = 4'b0011`, `HSMODE = 0`: they present as M-mode data accesses and bypass PMP, so
  the tag is the fabric's only means of restricting them (§10.3). See
  `debug_interface.md` §6.

### 4.4 Platform contract: data-bus errors are machine-level and non-delegable

A data-bus error is reported asynchronously, as a resumable NMI to M-mode:

- **Machine-level and non-delegable.** RNMIs are M-only by the Smrnmi definition. An
  S-mode access that receives an AHB ERROR traps to M-mode: an S-mode OS cannot handle its
  own bus faults.
- **`mcause` 5 and 7 mean a PMP denial, and nothing else.** A permission violation is
  decided before the access is issued, so it is precise and recoverable; a bus error is
  known only afterwards. Both are delegable exceptions via `medeleg[5]`/`[7]` when `PMP_NR > 0`; without PMP nothing produces cause
  5/7 and those bits read 0.
- **Instruction-bus errors are synchronous**: `inst_hresp_i` produces `mcause = 1`,
  delegable through `medeleg[1]`.

<u>Why asynchronous NMI instead of synchronous cause 5/7:</u> the error arrives in the data
phase, after the core has moved on. The core does not hold each access until its response,
so the error is not tied to a precise instruction boundary, and reporting it as a
synchronous exception would claim an attribution the hardware cannot support. See
[`spec_compliance_notes.md`](spec_compliance_notes.md) for the full rationale and the
evidence CSRs (`marv_epc` / `marv_eaddr` / `marv_estat`).

### 4.5 Privilege encoding on the AHB bus

Two signals together encode the three-level RISC-V privilege mode on each bus: `HPROT[1]`
is `1` in M-mode and S-mode and `0` in U-mode; `HSMODE` (`inst_hsmode_o` /
`data_hsmode_o`) is `1` only in S-mode. `{HPROT[1], HSMODE}` therefore reads `10` for M,
`11` for S and `00` for U (`01` never occurs). The data bus signals the *effective*
privilege (MPRV-aware); the instruction bus signals the current mode. With
`SU_MODE_EN = 0` both buses signal M-mode constantly. The decode table and wiring advice
are in [`memory_and_ahb.md` §5](memory_and_ahb.md#5-hprot-and-hsmode--privilege-encoding).

### 4.6 Platform contract: PMP and the instruction bus (`PMP_NR > 0`)

The instruction bus must not reach non-idempotent subordinates in any build (§4.3). With
`PMP_NR > 0` the same requirement also carries access control: a fetch denied by a PMP rule
is still issued on the bus, and only its *use* is suppressed. The returned parcel is refused
entry to the instruction buffer and never decoded, so no instruction executes from a
non-executable region — but the read did happen.

On a memory-only instruction bus this is invisible. Otherwise a denied fetch can trigger
the side effect the PMP rule was written to prevent.

The **data** bus carries no such requirement: the load/store checker gates the address
phase, so a denied load or store produces no bus transfer at all.

### 4.7 Protection in the fabric: `HPROT[1]` / `HSMODE` with or without PMP

The core tags every access on both buses with its privilege (`HPROT[1]` and `HSMODE`,
§4.5). A protection unit in the fabric can therefore enforce a policy per region and per
privilege level, in two ways.

**Without PMP (`SU_MODE_EN = 1`, `PMP_NR = 0`)** is a supported configuration. S/U privilege separation and in-core memory protection are independent
choices, and an integrator with a protection unit in the fabric may want the former
without the latter. What is lost is the architectural interface: software sees no
`pmpcfg`/`pmpaddr` (accesses raise illegal-instruction, not RAZ/WI), so a portable
supervisor cannot discover or program the protection.

**Alongside PMP (`PMP_NR > 0`)** — split the job by what each mechanism is good at. PMP
is precise, architecturally programmable and reports a synchronous `mcause` 5/7 with the
faulting address, but it has few entries (4/8/16) and NAPOT/TOR granularity: use it for
the memories, where regions are few and large. The peripheral space is sparse and
fine-grained — dozens of small blocks, some of them M-mode only — and would exhaust PMP
entries quickly; let the fabric gate it on `HPROT[1]`/`HSMODE` per block instead, which
costs no PMP entries and no core timing.

The [arvern-ips](https://github.com/Arvern-Silicon/arvern-ips) peripherals show the
pattern: [`ahb_interconnect`](https://arvern-silicon.com/docs/ips/ahb_interconnect/)
carries `HSMODE` on its `HAUSER` sideband next to `HPROT`, and
[`ahb_aclint`](https://arvern-silicon.com/docs/ips/ahb_aclint/),
[`ahb_plic`](https://arvern-silicon.com/docs/ips/ahb_plic/)
and [`ahb_periph_example`](https://arvern-silicon.com/docs/ips/ahb_periph_example/)
each decode `{HPROT[1], HSMODE}` into M/S/U and apply a policy inside the IP: for
example, the ACLINT's MSWI/MTIMER windows are M-only while SSWI is S-accessible. A denied
access returns a
two-cycle AHB ERROR, so the fabric needs no address-map knowledge of the policy.

A fabric denial reported as an AHB error arrives on the data bus as the RNMI of §4.4
(faulting address in `marv_eaddr`), not as `mcause` 5/7, and on the instruction bus as
`mcause` 1.

### 4.8 Cache sideband (`CACHE_IF_EN = 1`)

Six signals connect the core to caches on its two buses. With `CACHE_IF_EN = 0` the
outputs are `0` and the inputs are ignored.

| Port | Dir | Width | Description |
|---|---|---|---|
| `cache_inst_discard_o` | out | 1 | Level, from flops, meaningful during an instruction-bus data phase: the core will not use the word of that transfer (a wrong-path fetch: the target of a branch that was not taken, or the sequential fetch in flight when a redirect is confirmed). Once `1` in a data phase it stays `1` until that phase ends |
| `cache_inst_inval_o` | out | 1 | One-cycle pulse from a flop when a FENCE.I completes: invalidate the instruction cache. The refetch after FENCE.I issues its address phase in the following cycle, never in the cycle of the pulse |
| `cache_data_wbuf_empty_i` | in | 1 | `1` when no write is buffered beyond the data bus (a data-side write buffer is empty). FENCE.I, and every FENCE whose predecessor set contains W and whose successor set is not empty (`fence w,o`, `fence rw,rw`, `fence iorw,iorw`, `fence w,w`, FENCE.TSO), complete only while it is `1`; PAUSE and fences without W are unaffected. Must come from a flop and fall from the cycle after the data phase of a buffered write. Tie `1'b1` when there is no data-side buffer |
| `cache_data_clean_req_o` | out | 1 | Level from a flop, four-phase with `cache_data_clean_ack_i`: a FENCE.I asks the data side to write its modified lines back to memory. It rises once every older load and store has completed and the ack is low, and falls in the cycle after the ack is seen (or when the FENCE.I leaves decode without completing, after a trap) |
| `cache_data_clean_ack_i` | in | 1 | `1` when the clean is complete; held while the request is, low once it falls. The FENCE.I completes only after the handshake (and `cache_data_wbuf_empty_i`), so every FENCE.I takes at least two cycles more. Tie it to `cache_data_clean_req_o` when the data side never holds modified lines |
| `cache_data_wfi_clean_o` | out | 1 | Level from a flop: the hart sleeps in WFI with both buses drained (the condition that lowers `hclk_en_o`); it falls one cycle after the wake. A write-back data cache may clean its modified lines meanwhile (`arv_dcache` `wfi_clean_i`, enabled by its `FEAT.WC_EN`). Leave it open when unused |

Rules for the subordinate that uses `cache_inst_discard_o`:

- Act on it only while its own data phase is a transfer from the core's instruction
  port (the `HMASTER` recorded with the address phase), so that a transfer from another
  manager it serves in between is never affected, whatever the fabric's arbitration.
- It may then complete the transfer at once (`HREADY = 1`, any data, `OKAY`) and not
  fetch or keep the line. Ignoring the notice is always correct.
- The instruction port has one transfer outstanding at most, so the subordinate's data
  phase for a core fetch always falls within the core's own data phase, through register
  slices and bridges included; only a bridge
  that prefetches or keeps several reads outstanding needs the notice tied to `0`.

A cache whose clock is gated must still see the `cache_inst_inval_o` pulse: its clock
request must include the pulse (and, on the data side, the buffer state). The `arv_icache`
and `arv_dcache` IPs include both in their own `hclk_en_o`.

FENCE.I and FENCE keep their RISC-V meaning only if the instruction cache refills from
memory that holds every completed store. `cache_data_wbuf_empty_i` covers a write buffer.
The clean handshake covers a data cache that holds modified lines: a write-back
`arv_dcache` cleans on the request, a write-through one acks at once. A FENCE with a write
predecessor does not clean the data cache. A manager that reaches memory through the data
cache, such as the debugger's system bus access, sees the modified lines; one that
bypasses it needs the cache's own maintenance operations.

## 5. Interrupt Interface

### 5.1 Standard interrupts

| Port | Dir | MIP bit | Description |
|------|-----|---------|-------------|
| `irq_m_software_i` | in | MSIP [3] | Machine software interrupt. Typically driven by the MSWI register output of a CLINT/ACLINT. Read-only in MIP — cleared by writing the memory-mapped register. |
| `irq_s_software_i` | in | SSIP [1] | Supervisor software interrupt. Typically driven by the SSWI register output of an ACLINT. Delivered to S-mode when `mideleg.SSI = 1`. **Pulse-set** — see the note below; do not hold it high. Tie low if no S-mode SSWI source exists or in M-only systems. |
| `irq_m_timer_i` | in | MTIP [7] | Machine timer interrupt. Typically driven by the `mtime >= mtimecmp` comparator of a CLINT/ACLINT MTIMER. Read-only in MIP — cleared by writing `mtimecmp`. |
| `irq_m_external_i` | in | MEIP [11] | Machine external interrupt. Connect to the **M-mode context** output of the PLIC (context 0 for hart 0). Always delivered to M-mode regardless of `mideleg`. |
| `irq_s_external_i` | in | SEIP [9] | Supervisor external interrupt. Connect to the **S-mode context** output of the PLIC (context 1 for hart 0). Delivered to S-mode when `mideleg.SEI = 1`. Tie low if no S-mode PLIC context exists: in M-only builds `mip[9]` still mirrors the pin (it can never be enabled), so a stray high level is visible to software. |

**Input registering.** Every `irq_*_i` pin and `nmi_i` is registered once inside the core
before it reaches `mip` and the trap logic: one cycle of latency, and a single flop — not a
synchroniser. A pin that is not already `hclk_i`-synchronous needs an external 2-FF
synchroniser (§5.2, §6).

> **SSIP is pulse-set by hardware and cleared by a CSR write.** MIP[1] (SSIP) is software-writable from M-mode and, when `mideleg.SSI = 1`, from S-mode
> via `sip`. The core additionally latches a one-cycle pulse on `irq_s_software_i` into
> the SSIP flop, matching the ACLINT SSWI model: the IP emits a pulse, the core's flop
> sets, and S-mode clears it via `csrc sip, (1<<1)`. A same-cycle hardware set and
> software clear resolve to SET. Both the hardware path and the M-mode/S-mode CSR write
> paths are gated by `SU_MODE_EN`: in M-only builds `mip[1]` reads 0 and is unwritable.
> The ACLINT SSWI device holds no state: the pending bit lives in the core's `mip`.
>
> MTIP and MSIP are level inputs: `mip.MTIP` / `mip.MSIP` mirror `irq_m_timer_i` /
> `irq_m_software_i` through the input register and are not CSR-writable.

#### Connection cookbook — ACLINT / PLIC → aRVern

The `arvern-ips` `ahb_aclint` and `ahb_plic` have one output bit per hart. In a
single-hart SoC, bit 0 connects to the matching aRVern input:

| aRVern input          | Connect to                                                          |
|-----------------------|---------------------------------------------------------------------|
| `irq_m_software_i`    | `ahb_aclint.irq_m_software_o[0]`                                     |
| `irq_s_software_i`    | `ahb_aclint.irq_s_software_o[0]` (tie `1'b0` when `SU_MODE_EN=0`)    |
| `irq_m_timer_i`       | `ahb_aclint.irq_m_timer_o[0]`                                        |
| `irq_m_external_i`    | `ahb_plic.irq_m_external_o[0]`                                      |
| `irq_s_external_i`    | `ahb_plic.irq_s_external_o[0]` (tie `1'b0` when `SU_MODE_EN=0`)     |

In a multi-hart SoC, hart `h` connects to `irq_*_o[h]` of each IP; `NUM_HARTS` sizes the
IPs.

> **PLIC claim and complete.** A handler must complete only the ID its own claim
> returned. To deliver a source to S-mode under M supervision, enable it only on the
> S-context and set `mideleg.SEI=1`. See
> [`ahb_plic.md` — Claim/Complete handshake](https://arvern-silicon.com/docs/ips/ahb_plic/#claim--complete-handshake).

### 5.2 Platform interrupts

| Port | Dir | MIP bits | Description |
|------|-----|---------|-------------|
| `irq_platform_i[15:0]` | in | [31:16] | Platform-designated interrupt pending bits, mapped to MIP[31:16]. Each bit gets a unique mcause code (16, 17, …, 31). |

**When to use platform IRQs instead of the PLIC.** Platform IRQs bypass the PLIC's
priority/threshold/enable matrix and the claim/complete AHB round-trip: from
`irq_platform_i[n]` to the trap there is only the input register, the pending latch
(`mip[16+n]`) and the trap decision. Typical use cases:

- **Low-latency events** — watchdog bark, error/parity faults, DMA done, debug
  request, high-rate sample interrupts where the PLIC round-trip is a meaningful
  fraction of the ISR budget.
- **Unique mcause codes** — each `irq_platform_i[n]` traps with `mcause = 16+n`,
  letting the handler dispatch directly without a `claim` read.
- **Small SoCs without a PLIC** — up to 16 IRQs connect directly to `irq_platform_i`.
- **S-mode-delivered fast IRQs** — `mideleg[31:16]` lets each platform-IRQ bit be
  delegated to S-mode independently (same mechanism as SSI/STI/SEI).

There is no priority or threshold: when several bits are pending the handler chooses in
software (typically a `clz` over `mip[31:16] & mie[31:16]`). For more than 16 IRQs, or for
run-time priorities, use the PLIC.

**Pending bits are sticky.** `mip[31:16]` are latches, not level mirrors: a one-cycle pulse
on `irq_platform_i[n]` is remembered until software writes the bit to 0 through `mip` (or
`sip` when delegated), and the bit cannot be cleared while the pin is still high. Level and
pulse sources both work; the ISR must clear the bit (`csrc mip, …`) after the source has
dropped.

**Prefer a level held until software clears the device** for a new source: a status bit
set by the event, `irq = status & enable`, cleared by a write. A second event that arrives before the handler finishes keeps the
line high, so the interrupt is raised again and the event is not lost. A pulse source must be at least one `hclk_i`
cycle long; pulses that arrive while the bit is pending merge into one interrupt, so the
handler has to read from the device how many events occurred.

**Synchronisation.** The core has no synchroniser on `irq_platform_i` (§5.1, Input
registering): add one outside for any bit that is not a register output clocked by
`hclk_i`.

---

## 6. NMI Interface (Smrnmi)

The NMI interface is always present. If the SoC has no NMI source, tie `nmi_i` low; the
RNMI vector must still point at a valid handler, because a data-bus error also uses it
(§4.4).

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `nmi_i` | in | 1 | NMI request. Level-sensitive, active high. Sampled in the `hclk_i` domain — **synchronise it externally** if it originates in another clock domain (the core adds no metastability guard). Hold it asserted until the handler acknowledges the source (a write to the device that raised it); a pulse, or a request that drops while `NMIE = 0`, may be missed. |

When `nmi_i` is taken, the core saves state to `mnepc`/`mncause`/`mnstatus` and jumps to
the address in `marv_nmvec` (CSR 0x7FD, reset value `reset_vector_i + 4`, writable by
firmware); `mnret` resumes.

> **Firmware boot requirement.** Out of reset `mnstatus.NMIE` is 0 (no NMI and no
> interrupt is delivered) and `mstatush.MDT` is 1 (every M-mode trap is unexpected: RNMI
> divert, or `lockup_o` while `NMIE = 0`). Boot code must set NMIE (`csrsi 0x744, 8`) and
> **then** clear MDT. The sequence and its reasons are in
> [`software_guide.md` §5](software_guide.md#5-minimal-startup).

---

## 7. Custom CSR Interface

The custom CSR interface is present only when `CCSR_EN == 1`. When `CCSR_EN == 0`,
tie `ccsr_rdata_i` to `32'h0` and leave all `ccsr_*_o` ports unconnected.

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `ccsr_rdata_i` | in | 32 | Read data from the custom CSR register selected by `ccsr_bank_o` × `ccsr_reg_sel_o`. Must be valid within the same clock cycle as the CSR access (combinational response — no wait states). |
| `ccsr_bank_o` | out | 11 | **One-hot** bank select. Bit N is asserted when the CSR address falls in the Nth custom-CSR window (table below). All zeros when no CCSR access is in progress. |
| `ccsr_reg_sel_o` | out | 64 | **One-hot** register select within the addressed bank, decoded from the low 6 bits of the CSR address. Exactly one bit is asserted during a CCSR access; all zeros otherwise. |
| `ccsr_wdata_o` | out | 32 | Write data for the selected custom CSR register. |
| `ccsr_wen_o` | out | 1 | Write enable: high for one cycle during a CSR write — `csrrw`/`csrrwi` always, `csrrs`/`csrrc` with `rs1 != x0` (`csrrsi`/`csrrci` with `uimm != 0`), regardless of the operand value; low during a pure read. |
| `ccsr_ren_o` | out | 1 | Read enable: high for one cycle when the access reads the selected register — every access except `csrrw`/`csrrwi` with `rd = x0` (`csrw`/`csrwi`) and a debugger's abstract write. Low whenever `ccsr_reg_sel_o` is zero. |

| Bank | Address range | Privilege / access |
|:---:|---|---|
| 0 | `0x800–0x83F` | U-mode RW |
| 1 | `0x840–0x87F` | U-mode RW |
| 2 | `0x880–0x8BF` | U-mode RW |
| 3 | `0x8C0–0x8FF` | U-mode RW |
| 4 | `0xCC0–0xCFF` | U-mode RO |
| 5 | `0x5C0–0x5FF` | S-mode RW |
| 6 | `0x9C0–0x9FF` | S-mode RW |
| 7 | `0xDC0–0xDFF` | S-mode RO |
| 8 | `0x7C0–0x7FF` | M-mode RW |
| 9 | `0xBC0–0xBFF` | M-mode RW |
| 10 | `0xFC0–0xFFF` | M-mode RO |

Every CCSR access (read, write or read-modify-write) takes one cycle, with no wait
state: the core drives `ccsr_bank_o` and `ccsr_reg_sel_o`, plus `ccsr_wdata_o` and
`ccsr_wen_o` for a write and `ccsr_ren_o` for a read; the external logic muxes the selected register's value onto
`ccsr_rdata_i` combinationally and (if `ccsr_wen_o` is high) latches `ccsr_wdata_o` on
the next clock edge.

- **Transaction-valid signal: use `|ccsr_reg_sel_o`, not `|ccsr_bank_o`.** The core
  reserves seven addresses inside the M-mode banks for its own CSRs — `0x7FD`–`0x7FF`
  (`marv_nmvec`, `marv_estat`, `marv_ctl`; bank 8) and `0xFFC`–`0xFFF` (`marv_epc`,
  `marv_eaddr`, `reset_vector`, `marv_cfg`; bank 10). At those addresses it asserts
  `ccsr_bank_o` (and `ccsr_wen_o` on a write) but **masks `ccsr_reg_sel_o` to all-zeros**:
  the core consumes the access internally and ignores `ccsr_rdata_i`. Gating on
  `|ccsr_reg_sel_o` excludes them; gating on `|ccsr_bank_o` also fires on the core's own CSRs. A peripheral
  register placed at one of the seven addresses is unreachable. The core's own custom CSRs
  are described in [`arvern_instructions.md`](arvern_instructions.md).
- **Read side effects follow `ccsr_ren_o`.** The Zicsr rule: a `csrrw`/`csrrwi` with
  `rd = x0` "shall not read the CSR and shall not cause any of the side effects that might
  occur on a CSR read". The core keeps `ccsr_ren_o` low on such an access (and on a
  debugger's abstract write) while it selects and writes the register as usual, so a
  register that pops or clears on read does so only when `ccsr_ren_o` is high. Registers
  without read side effects can ignore it.
- **`ccsr_rdata_i` is always sampled on the access cycle**, so the external read mux must
  return the data in that same cycle, with no register stage — a flop here breaks reads of the pre-existing value during a
  read-modify-write.
- **The core enforces access rules; the peripheral does not need to.** Privilege
  (`csr[9:8]`), read-only windows (`csr[11:10] = 11`) and illegal accesses are checked
  before any select is asserted: a failing access raises an illegal-instruction exception
  and asserts no bank, select or write enable. With `SU_MODE_EN = 0` the S-mode windows (banks 5,
  6, 7) remain accessible from M-mode, unlike the standard S-mode CSRs; a peripheral that
  should not expose them leaves those registers out (in `arv_custom_csr`,
  `NR_SUP_RW = NR_SUP_RO = 0`).

![Custom CSR interface protocol](img/arv_custom_csr_interface.svg)

**Reading the waveform.** Three back-to-back CCSR accesses targeting different banks:

1. `csrrw x12, 0xBC0, x10` — M-mode RW window. The core asserts `ccsr_bank_o[9]`
   (`0xBC0-0xBFF`), `ccsr_reg_sel_o[0]` (lowest register in the bank),
   `ccsr_wdata_o = 0xDEADBEEF` (from `x10`), `ccsr_wen_o = 1` and, as `rd = x12` takes
   the old value, `ccsr_ren_o = 1`. The peripheral drives
   the old register value `0x12345678` on `ccsr_rdata_i` combinationally — the core
   writes that to `x12` and the peripheral updates its register on the next clock edge.
2. `csrrs x12, 0xDC3, x0` — S-mode RO window. `csrrs` with `rs1 = x0` is a pure read, so
   `ccsr_wen_o` stays low while `ccsr_bank_o[7]` (`0xDC0-0xDFF`) and `ccsr_reg_sel_o[3]`
   are asserted, with `ccsr_ren_o`. The peripheral drives `0x9ABCDEF0`; the core captures it in `x12`. The
   register's value is unchanged.
3. `csrrw x12, 0x897, x11` — U-mode RW window. Same shape as access 1, but in
   `ccsr_bank_o[2]` (`0x880-0x8BF`), register 23.

`ccsr_bank_o`, `ccsr_reg_sel_o`, `ccsr_wen_o` and `ccsr_ren_o` are all-zeros outside a CCSR access;
`ccsr_wdata_o` is meaningful only while `ccsr_wen_o` is high.

**Reference implementation.** The
[`arv_custom_csr`](https://github.com/Arvern-Silicon/arvern-ips/tree/main/arv_custom_csr)
IP of `arvern-ips` is the peripheral side: combinational read mux, per-register
write-enable decode, and read-write and read-only register groups for each of the three
privilege levels, over all eleven banks. Use it as a template.

---

## 8. Zicntr Time Interface

The time interface is active only when `ZICNTR_EN == 1`. When `ZICNTR_EN == 0`, tie
`time_gnt_i` low and `time_val_i` to any value.

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `time_req_o` | out | 1 | Level request: high while a `time`/`timeh` CSR read waits for a timer value; drops on the cycle the read completes. Never asserts when `time_gnt_i` is tied high. |
| `time_gnt_i` | in | 1 | Grant: asserted — pulsed or held — while `time_val_i` presents the current real-time counter value. Registered inside the core; the read completes one cycle after the grant is seen. |
| `time_val_i` | in | 64 | Real-time counter value, **owned and held by the timer** (the timer owns any CDC). Read **live** on the completion cycle — there is no core-side capture register — so it must stay stable from the grant cycle until `time_req_o` deasserts. |

The `time`/`timeh` CSRs are read-only views of the SoC real-time counter (typically the
ACLINT `mtime` register). The handshake lets the timer absorb clock-domain-crossing latency
while keeping `time_val_i` off the core's critical path. The value read can differ by one
tick from the counter at the instant of the read; this is architecturally fine — `time`
only requires a monotonic wall clock.

**Contract.**

- A read completes only on a grant observed while its own request is outstanding: a grant
  that arrives after a trap has killed the request produces no completion, and a stale grant
  cannot complete a later read.
- A new request is raised only after the previous grant has been observed low , so
  consecutive `time`/`timeh` reads each pay the timer's grant latency, the RV32
  `csrr timeh; csrr time; csrr timeh` retry loop included. In return no read can return a
  value left over from an earlier grant.
- The number of cycles between request and grant is the timer's to choose; the core makes
  no timing assumption.

Three grant styles are supported:

**Tied grant (free-running `hclk_i`-synchronous counter):** tie `time_gnt_i = 1'b1` and
wire `time_val_i` straight to the counter. No request is ever issued and the read completes
with **zero stall** from the live synchronous value.

**Pulse grant (the `ahb_aclint` IP):** on `time_req_o` the timer pulses `time_gnt_i` for
one cycle with a valid `time_val_i` and holds the value until the next refresh.
`ahb_aclint` grants one `hclk` after the request (two cycles total for a `csrr time`), or
after its MTIME mirror revalidates out of reset.

**Hold grant (counter in another clock domain):** a small peripheral FSM asserts
`time_gnt_i` and drives `time_val_i`, holds both until it observes `time_req_o` deasserted,
then returns to idle (its synchroniser may be powered down between requests).

---

## 9. HPM Platform Events

The HPM event interface is used only when `ZIHPM_NR > 0`. When `ZIHPM_NR == 0`, tie
`hpm_platform_events_i` to `8'h0`.

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `hpm_platform_events_i[7:0]` | in | 8 | Platform event inputs. Event-selector value `0x0B + n` in any `mhpmevent3–10` selects bit `n`; the input is sampled every cycle and the selecting counter increments on every cycle the bit is high. |

Any counter may select any of the eight events. To count *events*, drive one-cycle strobes;
a held level counts *cycles*. The core does not synchronise the inputs: add 2-FF
synchronisers for sources in another clock domain. The full selector table is in
[`arvern_instructions.md`](arvern_instructions.md#hardware-performance-counters-zihpm).

---

## 10. External Debug Interface

Present only when `DEBUG_EN == 1`: a RISC-V Debug 1.0 Debug Module whose DMI is exposed as
an **APB4 completer**, with abstract register access to GPRs and CSRs, and System Bus Access
(SBA) for memory; there is no program buffer. When `DEBUG_EN == 0` every output below is
tied off and every input ignored.

The DMI is synchronous to `hclk_i` (PCLK = `hclk_i`, PRESETn = `dbgresetn_i`). The Debug
Transport Module (DTM) is the APB requester: it sits **outside** the core, connects
point-to-point, and comes from `arvern-ips` (JTAG, cJTAG, UART or I2C).

This section is the pinout and the SoC-integration requirements; the protocol, the DMI
register map, the abstract commands and the hart-side CSRs are in
[`debug_interface.md`](debug_interface.md).

### 10.1 DMI bus ports (APB4 completer)

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `dmi_psel_i` | in | 1 | APB select. |
| `dmi_penable_i` | in | 1 | APB enable (ACCESS phase). |
| `dmi_paddr_i` | in | 9 | APB byte address; DM register index = `dmi_paddr_i[8:2]`. |
| `dmi_pwrite_i` | in | 1 | `1` = write, `0` = read. |
| `dmi_pwdata_i` | in | 32 | Write data. |
| `dmi_pprot_i` | in | 3 | APB protection; ignored. |
| `dmi_pready_o` | out | 1 | APB ready (the DM uses 1 wait state). |
| `dmi_prdata_o` | out | 32 | Read data. |
| `dmi_pslverr_o` | out | 1 | APB transfer error — always `0`; command and bus errors are reported in `abstractcs.cmderr` / `sbcs.sberror`. |

### 10.2 Status and reset-request ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `dbg_ndmreset_o` | out | 1 | `dmcontrol.ndmreset` — system-reset request (level). Drive `hresetn_i` from it; see §3.2. |
| `dbg_debug_mode_o` | out | 1 | Hart is in Debug Mode. |
| `dbg_halted_o` | out | 1 | Hart has halted: in Debug Mode, with the pipeline drained (no access or write-back in flight) and `dpc` captured. From a flop: one cycle after the core's internal status, which the Debug Module reads directly. |
| `dbg_stoptime_o` | out | 1 | `dcsr.stoptime` & Debug Mode: freeze the platform `mtime` while high (pairs with the §8 time interface). |

The data-bus SBA tag `data_hmaster_o` is documented with the data bus — see §4.2.

### 10.3 Integration requirements

- **Reset domains / `ndmreset`.** `dbgresetn_i` must survive the `ndmreset` the debugger
  triggers — see §3.2.
- **Drive the APB requester from an always-on domain.** The SoC may gate `hclk_i`
  during WFI sleep (`hclk_en_o`, §2.1); that gate must **not** stop whatever drives
  `dmi_psel_i`. The core requests its clock while `dmi_psel_i` is high, so a debugger can
  halt a sleeping, clock-gated hart, but a requester clocked by the gated clock would
  deadlock. Clock the DTM's `hclk`-side logic from the ungated clock.
- **Confine SBA with `data_hmaster_o`.** SBA transfers bypass PMP (§4.3), so the tag is
  the only means of confining debugger accesses to specific regions.

  **Carrying the tag through the bundled `ahb_interconnect`.** Every variant ORs
  manager-supplied bits into the HMASTER it assigns, one enable parameter per manager.
  Connect `data_hmaster_o` to a tagged bit of the data port's HMASTER input, for example
  bit 3 with the default IDs: hart data accesses then reach subordinates as HMASTER
  `4'h1` and SBA transfers as `4'h9`, and a subordinate confines the debugger by
  decoding it. See
  [`ahb_interconnect.md` — Manager-supplied HMASTER bits](https://arvern-silicon.com/docs/ips/ahb_interconnect/#manager-supplied-hmaster-bits).
  The [fused fabric](https://arvern-silicon.com/docs/ips/ahb_interconnect/#fused-fabric)'s executable memories do not receive HMASTER; confine SBA there
  upstream of the fabric.

---

## 11. Miscellaneous Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `hartid_i` | in | 8 | Hart identifier. Drives the `mhartid` CSR read value. Set to `8'h0` for a single-hart system. |
| `reset_vector_i` | in | 32 | Initial PC after reset deassertion, typically the start of boot ROM. Must be stable from before `hresetn_i` deasserts until at least one `hclk_i` edge after it (normally a constant). Bits [1:0] are ignored (note below). It also seeds `marv_nmvec` (`+4`), `mtvec` (`+8`) and `stvec` (`+12`, `SU_MODE_EN = 1`), so until firmware reprograms them the boot image must provide: `+0` reset entry, `+4` RNMI / double-trap vector, `+8` M-mode trap vector, `+12` S-mode trap vector. |
| `lockup_o` | out | 1 | Smdbltrp critical-error signal: an M-mode double trap arrived with `mnstatus.NMIE=0`, so it could not divert to the RNMI handler. Execution has stopped and no architectural state changed. Sticky — only `hresetn_i` clears it. The RISC-V spec leaves the platform response open; treat it as fatal and route it to a watchdog reset controller. A debugger can still halt the hart and read the post-mortem. |

> **`reset_vector_i[1:0]` are ignored.** The core loads `{reset_vector_i[31:2], 2'b00}` into
> the program counter, and the `0xFFE` reset-vector CSR reads back that word-aligned value.
> Tie the low bits to `2'b00`.

---

## 12. Spec Compliance Notes

Where the RISC-V specifications leave a behaviour unspecified, implementation-defined or optional, aRVern's
choices are recorded in **[`spec_compliance_notes.md`](spec_compliance_notes.md)**: each
entry gives the behaviour, the spec basis and where to look in the RTL and tests. Two entries concern the integrator
directly: data-bus errors are reported as a resumable NMI, never as `mcause` 5/7 (§4.4),
and `mcycle` freezes while the hart sleeps in `WFI` behind the SoC clock gate (§2.1) —
`time` is the wall clock, `mcycle` counts clocked cycles.

---

## 13. Coding Style and Tool Compatibility

The RTL is **Verilog-2001 (IEEE 1364-2001)**, without SystemVerilog constructs, so that it
compiles in tools that do not fully support SystemVerilog, open-source simulators and older
synthesis front-ends included.

The only SystemVerilog usage is the
simulation-only `$fatal` parameter checks under `translate_off` (§1). The constructs the RTL
uses and avoids, and why, are in
[`microarchitecture.md` §14](microarchitecture.md#14-rtl-coding-style).

### For integrators adding wrapper logic

The restriction applies only to the core files under `rtl/verilog/`: SoC wrapper code
around aRVern may be SystemVerilog.

---

## Appendix A — Port summary and tie-offs

Every top-level port, grouped by function, with the tie-off to use when the feature is
absent. "Present" names the parameter that makes the port meaningful: the port exists in
every build, and when the feature is absent the core ties its outputs off and ignores its
inputs.

| Port | Dir | Width | Present | Tie-off when unused | Section |
|---|:-:|:-:|---|---|:-:|
| `hclk_i` | in | 1 | always | — | §2 |
| `hclk_en_o` | out | 1 | always | leave open if no clock gating | §2.1 |
| `hresetn_i` | in | 1 | always | — | §3 |
| `dbgresetn_i` | in | 1 | always | `1'b1` (or `hresetn_i`) when `DEBUG_EN = 0` | §3.2 |
| `inst_hrdata_i`, `inst_hready_i`, `inst_hresp_i` | in | 32, 1, 1 | always | — | §4.1 |
| `inst_haddr_o`, `inst_htrans_o`, `inst_hsize_o`, `inst_hburst_o`, `inst_hwrite_o`, `inst_hwdata_o`, `inst_hmastlock_o`, `inst_hprot_o`, `inst_hsmode_o` | out | 32, 2, 3, 3, 1, 32, 1, 4, 1 | always | `inst_hsmode_o` may be left open if the fabric does not decode privilege | §4.1 |
| `data_hrdata_i`, `data_hready_i`, `data_hresp_i` | in | 32, 1, 1 | always | — | §4.2 |
| `data_haddr_o`, `data_htrans_o`, `data_hsize_o`, `data_hburst_o`, `data_hwrite_o`, `data_hwdata_o`, `data_hmastlock_o`, `data_hprot_o`, `data_hsmode_o`, `data_hmaster_o` | out | 32, 2, 3, 3, 1, 32, 1, 4, 1, 1 | always | `data_hmaster_o` is constant `0` when `DEBUG_EN = 0` | §4.2 |
| `irq_m_software_i`, `irq_m_timer_i`, `irq_m_external_i` | in | 1 each | always | `1'b0` if no source | §5.1 |
| `irq_s_software_i`, `irq_s_external_i` | in | 1 each | always | `1'b0` when `SU_MODE_EN = 0` or no S-mode source | §5.1 |
| `irq_platform_i` | in | 16 | always | `16'h0` | §5.2 |
| `nmi_i` | in | 1 | always | `1'b0` (the RNMI vector must still be valid — data-bus errors use it) | §6 |
| `ccsr_rdata_i` | in | 32 | `CCSR_EN = 1` | `32'h0` | §7 |
| `ccsr_bank_o`, `ccsr_reg_sel_o`, `ccsr_wdata_o`, `ccsr_wen_o`, `ccsr_ren_o` | out | 11, 64, 32, 1, 1 | `CCSR_EN = 1` | leave open | §7 |
| `time_req_o` | out | 1 | `ZICNTR_EN = 1` | leave open | §8 |
| `time_gnt_i`, `time_val_i` | in | 1, 64 | `ZICNTR_EN = 1` | `1'b0`, any value (`1'b1` + counter for a tied grant) | §8 |
| `hpm_platform_events_i` | in | 8 | `ZIHPM_NR > 0` | `8'h0` | §9 |
| `dmi_psel_i`, `dmi_penable_i`, `dmi_paddr_i`, `dmi_pwrite_i`, `dmi_pwdata_i`, `dmi_pprot_i` | in | 1, 1, 9, 1, 32, 3 | `DEBUG_EN = 1` | all `0` | §10.1 |
| `dmi_pready_o`, `dmi_prdata_o`, `dmi_pslverr_o` | out | 1, 32, 1 | `DEBUG_EN = 1` | leave open | §10.1 |
| `dbg_ndmreset_o`, `dbg_debug_mode_o`, `dbg_halted_o`, `dbg_stoptime_o` | out | 1 each | `DEBUG_EN = 1` | leave open | §10.2 |
| `cache_inst_discard_o`, `cache_inst_inval_o` | out | 1 each | `CACHE_IF_EN = 1` | leave open | §4.8 |
| `cache_data_wbuf_empty_i` | in | 1 | `CACHE_IF_EN = 1` | `1'b1` | §4.8 |
| `cache_data_clean_req_o` | out | 1 | `CACHE_IF_EN = 1` | loop back to `cache_data_clean_ack_i` | §4.8 |
| `cache_data_clean_ack_i` | in | 1 | `CACHE_IF_EN = 1` | `cache_data_clean_req_o` | §4.8 |
| `cache_data_wfi_clean_o` | out | 1 | `CACHE_IF_EN = 1` | leave open | §4.8 |
| `hartid_i` | in | 8 | always | `8'h0` for a single hart | §11 |
| `reset_vector_i` | in | 32 | always | boot-ROM base, bits `[1:0]` = `2'b00` | §11 |
| `lockup_o` | out | 1 | always | route to the watchdog / reset controller; leave open only if a critical error may hang silently | §11 |
