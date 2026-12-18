<h1>
  <img src="img/aRVern_light.png" alt="aRVern" align="right" width="120">
  <br>
  aRVern Software Developer Guide
  <br clear="all">
</h1>

For firmware and OS bring-up on the aRVern core: toolchain and ABI, boot, linker layout,
CSR access, traps, counters, PMP, and the firmware-visible consequences of the choices
recorded in [`spec_compliance_notes.md`](spec_compliance_notes.md).

C code that implements these rules (CSR access, build discovery, a trap / interrupt layer)
is in [`sw/`](../sw/README.md); the interrupt-related IPs have their own drivers. §14 shows
how to combine them.

For the full ISA / CSR reference, see
[`arvern_instructions.md`](arvern_instructions.md).
For traps and IRQs in depth, see
[`traps_and_interrupts.md`](traps_and_interrupts.md).

---

## Table of Contents

1. [Toolchain and ABI](#1-toolchain-and-abi)
2. [Boot Flow](#2-boot-flow)
3. [Memory Map (testbench SoC)](#3-memory-map-testbench-soc)
4. [Linker Script](#4-linker-script)
5. [Minimal Startup](#5-minimal-startup)
6. [CSR Access — Idioms and Caveats](#6-csr-access--idioms-and-caveats)
7. [Build Discovery and aRVern CSRs](#7-build-discovery-and-arvern-csrs)
8. [Trap Handler Skeleton](#8-trap-handler-skeleton)
9. [Data-Bus Errors (RNMI)](#9-data-bus-errors-rnmi)
10. [WFI Usage](#10-wfi-usage)
11. [Counters (Zicntr / Zihpm)](#11-counters-zicntr--zihpm)
12. [Physical Memory Protection (PMP / Smepmp)](#12-physical-memory-protection-pmp--smepmp)
13. [RV32E Programming Notes](#13-rv32e-programming-notes)
14. [C Support Library and IP Drivers](#14-c-support-library-and-ip-drivers)

---

## 1. Toolchain and ABI

### Default toolchain

| Item | Value |
|---|---|
| Triple | `riscv-none-elf` (xPack) |
| Default optimisation | `-O2` (set in `run_config.json`: `simulation_guide.md` §7.2) |
| `MARCH_STD` (std mode, full B, default RTL config) | `rv32im_zbb_zba_zbs_zbc_zicsr_zifencei` |
| `MARCH_COMP` (compressed mode, `INST_MODE=COMP_MODE`) | `rv32imc_zbb_zba_zbs_zbc_zcb_zcmp_zcmt_zicsr_zifencei` |
| `MABI` | `ilp32` (or `ilp32e` when `RV32E_EN == 1`) |

Every test build writes the `-march` and `-mabi` strings to
`sim/rtl_sim/run/march_config.sh`. Source it from your own Makefile to use the same flags
(`src-c/hello_world/Makefile` shows the `INST_MODE` selection):

```bash
source sim/rtl_sim/run/march_config.sh
echo $MARCH_STD $MABI    # rv32im_zbb_zba_zbs_zbc_zicsr_zifencei ilp32
```

### Alternative toolchains

The `gcc` and `clang` toolchain profiles are described in
[`simulation_guide.md` §1.5](simulation_guide.md#15-alternative-toolchains). With the `gcc`
profile (`riscv-gnu-toolchain`), `zcmp` and `zcmt` are removed from both `-march` strings,
so no `cm.*` instruction is emitted.

### ABI

aRVern uses the **standard RISC-V ELF psABI** (RV32 ilp32 / ilp32e), without deviation.

| Register | ABI name | Role | Saved by |
|---|---|---|---|
| x0 | zero | Hardwired zero | — |
| x1 | ra | Return address | Caller |
| x2 | sp | Stack pointer | Callee |
| x3 | gp | Global pointer | — |
| x4 | tp | Thread pointer | — |
| x5–x7 | t0–t2 | Temporaries | Caller |
| x8 | s0 / fp | Saved / frame pointer | Callee |
| x9 | s1 | Saved | Callee |
| x10–x11 | a0–a1 | Arg / return value | Caller |
| x12–x15 | a2–a5 | Arguments | Caller |
| x16–x17 | a6–a7 | Arguments (RV32I only) | Caller |
| x18–x27 | s2–s11 | Saved (RV32I only) | Callee |
| x28–x31 | t3–t6 | Temporaries (RV32I only) | Caller |

> In **RV32E mode** (`RV32E_EN == 1`) x16–x31 are absent. Use the `ilp32e` ABI
> and the `rv32e[m][c]…` `-march` string (§13).

---

## 2. Boot Flow

On reset:

1. `hresetn_i` is asserted: every flop resets.
2. On the first clock edge after `hresetn_i` deasserts the PC takes
   `reset_vector_i[31:2]`; bits `[1:0]` are ignored, so the reset PC is
   word-aligned.
3. The fetch unit issues the first instruction fetch on the instruction AHB
   bus at that address. Privilege is M-mode (`2'b11`).
4. Execution starts when the instruction bus returns the first word.

**The core has no boot ROM.** The SoC must provide executable memory on the instruction
bus at `reset_vector_i`. Firmware can read its own reset vector back from
the `reset_vector` CSR (0xFFE, §7).

### Test-SoC reset vector

The bundled testbench (`bench/verilog/tb_arvern.v`) ties `reset_vector_i =
32'h2000_0000`, the start of the test boot ROM (§3).

---

## 3. Memory Map (testbench SoC)

The testbench SoC has this map (`bench/verilog/ahb_decoder.v`):

| Region | Range | Size | Notes |
|---|---|---|---|
| ROM (`.text`, `.rodata`, `.data` load image) | `0x2000_0000`–`0x2000_FFFF` | 64 KiB | The only preloaded memory |
| SRAM_X (executable) | `0x8000_0000`–`0x8000_FFFF` | 64 KiB | `.data` / `.bss` / stack |
| SRAM_NX (non-executable) | `0x8100_0000`–`0x8100_FFFF` | 64 KiB | Not contiguous with SRAM_X |
| SRAM_LO_X (executable) | `0x0000_0000`–`0x0000_0FFF` | 4 KiB | Present only with `ARV_TB_SRAM_LO_X_EN`, which the arch-test flow defines (PMP TOR-from-0 tests); unmapped in the directed tests |
| ACLINT (mtime / msip / sswi) | `0x0200_0000`–`0x0200_FFFF` | 64 KiB | |
| PLIC | `0x0C00_0000`–`0x0C3F_FFFF` | 4 MiB | |
| `ahb_periph_example` #0 / #1 / #2 | `0x1004_0000`, `0x1004_1000`, `0x1004_2000` | 128 B each | Used by some trap tests |

Every SRAM is zero at time 0: startup code must copy `.data` from its ROM load address (§4).

This map belongs to the testbench, **not** to the core. An SoC may place ROM and RAM
anywhere, provided `reset_vector_i` points at executable memory and `sp` is set to writable
memory before any C code runs.

---

## 4. Linker Script

The per-program scripts under `sim/rtl_sim/src-c/<test>/link.ld` are the ones
to copy for C code. `hello_world/link.ld`, comments and the `/DISCARD/` section left out:

```
ENTRY(_start)

MEMORY
{
    ROM  (rx)  : ORIGIN = 0x20000000, LENGTH = 32K
    SRAM (rwx) : ORIGIN = 0x80000000, LENGTH = 32K
}

SECTIONS
{
    .text : {
        *(.init)
        *(.text*)
        *(.rodata*)
        *(.srodata*)
    } > ROM

    .data : {
        *(.data*)
    } > SRAM AT > ROM          /* runtime in SRAM, init values in ROM */

    .bss (NOLOAD) : {
        *(.bss*)
        *(COMMON)
    } > SRAM

    __romdatastart    = LOADADDR(.data);
    __datastart       = ADDR(.data);
    __romdatacopysize = SIZEOF(.data);
}
```

For your SoC, set the `MEMORY` origins and lengths to those of your boot ROM and RAM. The three trailing symbols feed the `.data` copy in the
startup code; add `__bssstart` / `__bssend` for the `.bss` clear.

`hello_world/startup.S` is a three-instruction stub (§5). The benchmark
programs use a complete crt0 (`src-c/dhrystone_v2.1/startup.S` with its
`link.ld`) that copies `.data` from ROM and clears `.bss` — copy that pair,
not the stub. The minimal `sim/rtl_sim/bin/link.ld` is used only for the
assembly tests.

---

## 5. Minimal Startup

The stub used by `sim/rtl_sim/src-c/hello_world/startup.S`:

```asm
.section .init
.globl _start
_start:
    la sp, stack_top      # stack pointer
    call main             # call C main
    j .                   # hang on return

.section .bss
.space 4096               # 4 KiB stack
.globl stack_top
stack_top:
```

> This stub is **not trap-safe**: it neither sets `mnstatus.NMIE` nor clears
> `mstatush.MDT`, so the first trap, even an `ecall`, puts the hart into the
> critical-error state (`lockup_o`). Use it only for code that never traps.

The three vectors reset to consecutive words after the reset entry: `marv_nmvec` at
`reset_vector + 4`, `mtvec` at `+8`, `stvec` at `+12` (`SU_MODE_EN = 1`). An image that
starts with one 32-bit jump per word therefore has valid vectors from its first
instruction, without writing a vector CSR. With the C extension, force 4-byte jumps: a
bare `j` would assemble to `c.j`:

```asm
.section .init
.globl _start
    .option push
    .option norvc
    j _start              # reset_vector + 0   reset entry
    j rnmi_handler        # reset_vector + 4   RNMI / double-trap  (marv_nmvec)
    j trap_handler        # reset_vector + 8   M-mode trap          (mtvec)
    j strap_handler       # reset_vector + 12  S-mode trap          (stvec, SU_MODE_EN = 1)
    .option pop
_start:
```

Terminology: an **RNMI** (Smrnmi resumable NMI) is delivered through `marv_nmvec`
with its own CSR bank (0x740–0x744) and returns with `mnret`. An **unexpected
trap** is a trap into M-mode taken while `mstatush.MDT = 1`, or while the hart
runs in M-mode with `mnstatus.NMIE = 0`. It is **diverted** to the RNMI handler
if NMIE = 1, and otherwise enters the **critical-error state**: execution
stops and `lockup_o` asserts until reset. The full rules are in
[`traps_and_interrupts.md` §10](traps_and_interrupts.md#10-double-traps-and-the-critical-error-state).

A boot sequence that leaves the hart able to take traps does the following, in
this order:

| Step | Action | Why |
|---|---|---|
| 1 | `sp`, `gp` | Stack and `.sdata` relaxation |
| 2 | Clear `.bss`, copy `.data` | SRAM is uninitialised at reset |
| 3 | Write `mtvec`, `marv_nmvec` (0x7FD), `mnscratch` (0x740) | Trap vector, RNMI/double-trap vector, private RNMI stack. Optional for the two vectors if the image starts with the jump table above |
| 4 | `csrsi 0x744, 8` — `mnstatus.NMIE = 1` | **Required on every build.** NMIE resets to 0; while it is 0, all interrupts are masked and every trap taken in M-mode leads to the critical-error state. Must precede step 6 |
| 5 | `SU_MODE_EN = 1` only: decide `menvcfgh.DTE` | Resets to 1 (S-mode double-trap protection on). Clear it for spec-literal horizontal delegation, or leave it and clear `sstatus.SDT` in the S-mode handler prologue. With DTE = 1, a trap into S taken while `sstatus.SDT` is still set (the handler has not cleared it yet) is redirected to M as a double trap: `mcause` = 16, `mtval2` = the original cause |
| 6 | `csrw mstatush, x0` — `MDT = 0` | MDT resets to 1; while set, a trap into M is an unexpected double trap and `mstatus.MIE` cannot be set. Step 4 must already be done |
| 7 | Enable interrupts (`mie`, `mstatus.MIE`) | Last — a write of `MIE = 1` is dropped while MDT = 1 |

```asm
.section .init
.globl _start
_start:
    # 1. Stack and global pointer
    la sp, _stack_top
    .option push
    .option norelax
    la gp, __global_pointer$
    .option pop

    # 2. Clear .bss (copy .data likewise, from __romdatastart to __datastart)
    la t0, __bss_start
    la t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:

    # 3. Trap vectors and the RNMI stack
    la   t0, _trap_handler
    csrw mtvec, t0
    la   t0, _rnmi_handler
    csrw 0x7FD, t0             # marv_nmvec -- RNMI and (Smdbltrp) double-trap handler
    la   t0, _rnmi_stack_top
    csrw 0x740, t0             # mnscratch = RNMI stack pointer (an RNMI cannot trust sp)

    # 4. REQUIRED, before step 6: arm NMIE
    csrsi 0x744, 8             # mnstatus.NMIE = 1

    # 5. SU_MODE_EN=1 only: DTE policy (bit 27 > imm5, so csrc rather than csrci)
    # li   t0, (1 << 27)
    # csrc 0x31A, t0           # menvcfgh.DTE = 0 -> spec-literal horizontal delegation
    #    An Ssdbltrp-aware OS leaves DTE=1 and clears sstatus.SDT in its S-mode
    #    trap-handler prologue, after saving sepc/scause/sstatus:
    #        li   t0, (1 << 24)
    #        csrc sstatus, t0   # SDT = 0 -> handler is re-entrant again

    # 6. Clear MDT (resets to 1 on every build)
    csrw 0x310, x0             # mstatush = 0 -> MDT = 0

    # 7. Enable interrupts (if the OS wants them on at start)
    # csrsi mstatus, 0x8       # MIE = 1
    # li    t0, (1<<11)|(1<<7) # MEIE | MTIE
    # csrw  mie, t0

    call main
    j .
```

Replace `_stack_top`, `_rnmi_stack_top`, `__bss_start`, `__bss_end`, `__global_pointer$` with
symbols your linker script defines.

With `SU_MODE_EN = 0` (the `arvern.v` default), `mcounteren`, `menvcfg`, `menvcfgh`,
`medeleg` and `mideleg` raise illegal-instruction: do not access them. `marv_cfg[2]` (§7)
reports `SU_MODE_EN`.

---

## 6. CSR Access — Idioms and Caveats

### Standard idioms

```asm
csrr  rd, csr          # Read CSR
csrw  csr, rs          # Write CSR (rs1)
csrs  csr, rs          # Set bits   (read, |mask, write)
csrc  csr, rs          # Clear bits (read, &~mask, write)
csrwi csr, imm         # Write immediate (imm5)
csrsi csr, imm         # Set bits immediate
csrci csr, imm         # Clear bits immediate
```

`csrr` is `csrrs rd, csr, x0`. The write forms have `rd = x0`; `csrrw`/`csrrwi`
with `rd = x0` do not read the CSR, so they trigger no read side effect.

### CSR-access trap rules

| Trap | Trigger |
|---|---|
| Illegal-instruction (cause 2) | CSR address outside every implemented window; write to a read-only CSR; access from insufficient privilege; a CSR a build parameter removes (S-mode bank, `mcounteren`/`menvcfg*`/`medeleg`/`mideleg` at `SU_MODE_EN = 0`; `pmpcfg*`/`pmpaddr*`/`mseccfg` at `PMP_NR = 0`; counters at `ZICNTR_EN = 0` with `ZIHPM_NR = 0`) |
| No trap: reads 0, writes ignored | An unimplemented address *inside* an implemented window — see the [bank-level decode entry](spec_compliance_notes.md#non-existent-csrs-in-known-banks-read-as-0-razwi-do-not-trap). |

In practice, a mistyped CSR address inside an implemented window (the 0x300 bank, for
example) does not trap.

### FENCE and memory-mapped registers

A `FENCE` that names any I/O bit (`PI`/`PO`/`SI`/`SO` — including a bare `fence`,
which assembles to `fence iorw,iorw`) holds dispatch until every outstanding
data-bus access has completed; `fence rw,rw`, `FENCE.TSO` and `PAUSE` do not
drain. The drain makes a store to a memory-mapped register visible to a
subsequent read of a CSR that aliases it — `sw` to ACLINT MTIME followed by
`csrr time`, for instance. RVWMO does not require that (a CSR read is not a
memory operation), so portable firmware reads the location back through MMIO instead. A
fence that names no I/O bit does not wait. Encodings: [`arvern_instructions.md`](arvern_instructions.md).

---

## 7. Build Discovery and aRVern CSRs

### Identifying the core

Read `marchid` first: aRVern reports `0x36` (54), with `mvendorid` = `0x08FB`.
`marv_cfg` (0xFFF) is meaningful only after that check: on another core the address is a
different custom CSR, or raises illegal-instruction. `mimpid` (0xF13) gives the **RTL
version** as `{major, minor, patch}`, one byte each (`[7:0]` reserved 0).

### `marv_cfg` (0xFFF)

`marv_cfg` reports what was synthesised, at finer granularity than `misa` can
express — extension *levels* rather than presence bits, counter and trigger
counts, and the multiplier/divider choice. Reading it once at boot avoids
probing CSRs and catching traps. Field layout: `CACHE_IF_EN` `[28]`, `C_EXTENSION` level `[26:24]`,
`B_EXTENSION` level `[22:20]`, `mul_type` `[19:18]`, `div_type` `[17:16]`,
`ZIHPM_NR` `[15:12]`, `DM_TRIGGER_NR` `[11:8]`, `PMP_NR` `[7:6]`
(0 = none, 1 = 4, 2 = 8, 3 = 16), `SINGLE_CYCLE_BRANCH` `[5]`, `ASYNC_RST_EN`
`[4]`, `ZICNTR_EN` `[3]`, `SU_MODE_EN` `[2]`, `DEBUG_EN` `[1]`, `CCSR_EN`
`[0]`. The full table is in
[`arvern_instructions.md`](arvern_instructions.md#arvern-specific-built-in-csrs).

```asm
    csrr t0, 0xFFF             # marv_cfg
    srli t1, t0, 20            # B_EXTENSION level in t1[2:0]
    andi t1, t1, 0x7           #   4 => Zbc present (clmul/clmulh/clmulr will execute)
    srli t2, t0, 12            # ZIHPM_NR in t2[3:0]
    andi t2, t2, 0xF
```

Reserved bits read zero but may become fields, so mask the field you want
rather than comparing whole words.

`misa.B` and `misa.M` are set only for the complete extensions: B = Zba + Zbb + Zbs
(Unpriv ch. 29), M = multiply and divide (Zmmul is a subset, Unpriv §12.3). A Zbb-only or
Zmmul build reads B = 0 / M = 0; the exact level is in `marv_cfg`.

### aRVern custom CSRs

All are present whatever `CCSR_EN` is. With `CCSR_EN = 0` the rest of 0x7C0–0x7FF reads 0 and ignores writes.

| CSR | Addr | Access | Reset | Notes |
|---|---|---|---|---|
| `marv_nmvec` | 0x7FD | MRW | `reset_vector + 4` | RNMI and Smdbltrp-divert vector, `[1:0]` read-only 0 |
| `marv_estat` | 0x7FE | MRW / W1C | 0 | `{uop_sourced[4], restartable[3], overrun[2], store[1], valid[0]}`; write `0x5` clears (§9) |
| `marv_ctl` | 0x7FF | MRW | `0x7` | `[0]` IRQ kills in-flight MUL/DIV, `[1]` IRQ kills an in-flight Zcmp push/pop, `[2]` post-xRET IRQ/NMI re-entry guard, `[3]` `wfi_clkgate_dis`. Semantics in [`traps_and_interrupts.md` §9](traps_and_interrupts.md#9-core-feature-control-marv_ctl) |
| `marv_epc` | 0xFFC | MRO | 0 | PC of the access that took the data-bus error |
| `marv_eaddr` | 0xFFD | MRO | 0 | Its address |
| `reset_vector` | 0xFFE | MRO | — | `{reset_vector_i[31:2], 2'b00}` — the base of the `+4 / +8 / +12` default vectors |
| `marv_cfg` | 0xFFF | MRO | — | Build configuration (above) |

---

## 8. Trap Handler Skeleton

Vectored mode (`mtvec[0] = 1`) puts **interrupts** at `mtvec_base + 4 × cause`;
exceptions and double traps always take the direct entry. Direct mode
(`mtvec[0] = 0`) sends everything to a single entry. The support library's
`arvern_trap.S` / `arvern_irq.c` (§14) implement such an entry with C dispatch and keep
`mstatush.MDT` set in handlers (no nesting). The skeleton below is the alternative: a
re-entrant handler that clears MDT once the trap state is saved. A direct-mode handler:

```asm
.balign 4
.globl _trap_handler
_trap_handler:
    # Save caller-saved + arg registers (RV32E: omit a6-a7 and t3-t6),
    # plus mepc and mstatus: a nested trap overwrites them once MDT is cleared
    addi sp, sp, -72
    sw   ra,  60(sp)
    sw   t0,  56(sp)
    sw   t1,  52(sp)
    sw   t2,  48(sp)
    sw   a0,  44(sp)
    sw   a1,  40(sp)
    sw   a2,  36(sp)
    sw   a3,  32(sp)
    sw   a4,  28(sp)
    sw   a5,  24(sp)
    sw   a6,  20(sp)
    sw   a7,  16(sp)
    sw   t3,  12(sp)
    sw   t4,   8(sp)
    sw   t5,   4(sp)
    sw   t6,   0(sp)

    # Snapshot the trap state BEFORE becoming re-entrant
    csrr a0, mcause            # a0 = mcause
    csrr a1, mepc              # a1 = faulting / next PC
    csrr a2, mtval             # a2 = faulting address (0 for illegal-instr/ECALL/EBREAK/IRQ)
    csrr t0, mstatus
    sw   a1,  64(sp)           # mepc
    sw   t0,  68(sp)           # mstatus (MPP, MPIE)

    # Smdbltrp: hardware set mstatush.MDT on entry. Until it is cleared, ANY
    # further trap here is an unexpected double trap. Clear it once mepc/mcause
    # /mtval/mstatus are safely in registers or on the stack -- not before.
    csrw 0x310, x0             # mstatush = 0 -> MDT = 0, handler is re-entrant

    call c_trap_handler        # C dispatch; returns the PC to resume at in a0
                               # (mepc for an interrupt, the next instruction
                               # to skip a handled exception)

    # Not re-entrant again until mret: a trap while mepc/mstatus are being
    # restored would lose them
    li   t0, 0x400
    csrs 0x310, t0             # mstatush.MDT = 1
    csrw mepc, a0
    lw   t0,  68(sp)
    csrw mstatus, t0

    # Restore
    lw   ra,  60(sp)
    lw   t0,  56(sp)
    # ... (rest)
    addi sp, sp, 72

    mret                       # also clears MDT
```

A handler tests `mcause[31]` (interrupt), then dispatches on `mcause[4:0]`:

| `mcause` | Event | aRVern specifics |
|---:|---|---|
| 0 | Instruction address misaligned | Reachable only with `C_EXTENSION = 0` |
| 1 | Instruction access fault | PMP execute denial, or an instruction-bus error response |
| 2 | Illegal instruction | Includes absent-CSR access, `sfence.vma` (every build), U-mode `wfi` |
| 3 | Breakpoint | `ebreak`; with `DEBUG_EN = 1` and `dcsr.ebreakm/s/u` set, `ebreak` enters Debug Mode instead and no trap is taken ([`debug_interface.md` §7](debug_interface.md#7-hart-side-debug-csrs)) |
| 4 / 6 | Load / store address misaligned | |
| 5 / 7 | Load / store access fault | **PMP denial only** (`PMP_NR > 0`); a data-bus error is never reported here (§9) |
| 8 / 9 / 11 | `ecall` from U / S / M | |
| 12–15 | Page faults | Never raised — no MMU |
| 16 | Double trap (Ssdbltrp) | `mtval2` holds the original cause code; `SU_MODE_EN = 1` |
| Interrupts 1 / 3 / 5 / 7 / 9 / 11 | SSI / MSI / STI / MTI / SEI / MEI | |
| Interrupts 16–31 | Platform IRQs (`irq_platform_i`) | |

`mtval` and priority details: [`traps_and_interrupts.md` §2](traps_and_interrupts.md#2-synchronous-exceptions).

### Interrupt-source semantics

- `MEIP` / `MTIP` / `MSIP` are level bits driven by the pins.
- `mip.SSIP` is set by a one-cycle pulse on `irq_s_software_i` (ACLINT SSWI)
  and stays set until software clears it through `mip` or, when delegated, `sip`: an IPI
  handler must clear it.
- `mip[31:16]` platform IRQs are sticky: set by `irq_platform_i`, cleared only
  by a write to `mip` (or `sip` when delegated).
- `STIP` and the `SEIP` software bit are writable through `mip` only;
  `sip` reads them but ignores writes.

Details: [`traps_and_interrupts.md` §3](traps_and_interrupts.md#3-standard-interrupts-mip--mie)
and [§4](traps_and_interrupts.md#4-platform-interrupts-mip3116).

### RNMI handler

Its address is in `marv_nmvec` (0x7FD, reset value `reset_vector + 4`, §7). It has the
structure of the trap handler and ends in `MNRET`, with three differences.

**The vector is shared.** An RNMI and a diverted double trap (Smdbltrp) both enter here;
only `mncause[31]` tells them apart:

| `mncause` | Meaning |
|---|---|
| `0x8000_0002` | external RNMI pin |
| `0x8000_0003` | data-bus error — `marv_epc`/`marv_eaddr`/`marv_estat` describe it |
| `0x0000_00xx` | **double trap**; bits [4:0] are the cause of the diverted trap |

**Nothing may trap inside the handler.** RNMI entry clears `mnstatus.NMIE`,
and a trap taken in M-mode with NMIE = 0 leads to the critical-error state (§5). Until
`mnret`, the handler must not execute `ecall` or `ebreak`, access unmapped or PMP-denied
memory, or do anything else that can fault. `mstatus.MPRV` is also ignored while NMIE = 0.

**`MNRET` does not always clear MDT.** It clears it only when returning *below*
M. A diverted double trap sets `MNPP = M`, so returning from it leaves MDT set and the next
trap is diverted here again. Clear MDT explicitly.

```asm
.balign 4
.globl _rnmi_handler
_rnmi_handler:
    # An RNMI can land anywhere, so do not trust sp. mnscratch (0x740) holds a
    # private save area pointer that boot code installed.
    csrrw sp, 0x740, sp        # swap in the RNMI stack, stash the interrupted sp

    # Save every caller-saved register: the calls below clobber them
    # (RV32E: omit a6-a7 and t3-t6)
    addi sp, sp, -64
    sw   ra,  60(sp)
    sw   t0,  56(sp)
    sw   t1,  52(sp)
    sw   t2,  48(sp)
    sw   a0,  44(sp)
    sw   a1,  40(sp)
    sw   a2,  36(sp)
    sw   a3,  32(sp)
    sw   a4,  28(sp)
    sw   a5,  24(sp)
    sw   a6,  20(sp)
    sw   a7,  16(sp)
    sw   t3,  12(sp)
    sw   t4,   8(sp)
    sw   t5,   4(sp)
    sw   t6,   0(sp)

    csrr t0, 0x742             # mncause
    bgez t0, rnmi_double_trap  # bit 31 clear -> Smdbltrp divert, not an RNMI

    # --- real RNMI: 2 = pin, 3 = data-bus error
    andi t1, t0, 0xFF
    li   t0, 3
    bne  t1, t0, rnmi_pin
    #     bus error: marv_epc (0xFFC) / marv_eaddr (0xFFD) / marv_estat (0x7FE)
    #     name the faulting access. See section 9.
rnmi_pin:
    call c_rnmi_handler
    j    rnmi_exit

rnmi_double_trap:
    # mtval and mtval2 are NOT provided on a divert -- the precipitating cause
    # is in mncause[4:0] and mnepc holds the faulting PC. Recovery is
    # policy: panic, or repair and resume.
    call c_double_trap_handler

rnmi_exit:
    # REQUIRED before returning into M-mode, or the next trap re-enters here.
    csrw 0x310, x0             # mstatush = 0 -> MDT = 0

    lw   ra,  60(sp)
    lw   t0,  56(sp)
    lw   t1,  52(sp)
    lw   t2,  48(sp)
    lw   a0,  44(sp)
    lw   a1,  40(sp)
    lw   a2,  36(sp)
    lw   a3,  32(sp)
    lw   a4,  28(sp)
    lw   a5,  24(sp)
    lw   a6,  20(sp)
    lw   a7,  16(sp)
    lw   t3,  12(sp)
    lw   t4,   8(sp)
    lw   t5,   4(sp)
    lw   t6,   0(sp)
    addi sp, sp, 64
    csrrw sp, 0x740, sp        # restore the interrupted sp
    mnret                      # .word 0x70200073 if the assembler lacks Smrnmi
```

See [`integration_guide.md` §6](integration_guide.md#6-nmi-interface-smrnmi)
for the pin contract.

---

## 9. Data-Bus Errors (RNMI)

A **data**-bus error (an AHB error response on a load or store) is delivered as a
resumable NMI with `mncause = 0x8000_0003`, **not** as `mcause = 5/7`: causes 5 and 7
always mean a PMP denial (`PMP_NR > 0`, §12). An instruction-bus error is a synchronous
`mcause = 1`.

Three CSRs describe the faulting access; they are captured together, so they are always
consistent:

| CSR | Address | Meaning |
|---|---|---|
| `marv_epc`   | 0xFFC | PC of the instruction whose access faulted |
| `marv_eaddr` | 0xFFD | the address that faulted |
| `marv_estat` | 0x7FE | `{uop_sourced[4], restartable[3], overrun[2], store[1], valid[0]}` |

`marv_estat.valid` and `.overrun` are **write-1-to-clear**: write `0x5` before returning.
The **first** fault is kept: a second error while `valid` is set only sets `overrun`.

### `mnepc` is a resume point; replay is opt-in

`mnepc` points **past** the faulting access, so a plain `MNRET` makes forward progress;
a retry by default would loop on a permanent bus error. A handler that wants to retry
writes `mnepc` itself:

```asm
    csrr  t0, 0x7FE            # marv_estat
    andi  t1, t0, 0x8          # restartable?
    beqz  t1, no_replay
    csrr  t1, 0xFFC            # marv_epc = the faulting macro-op
    csrw  0x741, t1            # mnepc <- replay it
no_replay:
    li    t0, 0x5
    csrw  0x7FE, t0            # W1C valid|overrun
    mnret
```

**When the NMI interrupted a trap handler, resume it; do not replay.** An interrupt can
abort a `cm.push`/`cm.pop`: its `mepc` then names the `cm.*` instruction, which executes
again after the handler. If an access of that same instruction takes a bus error at that
moment, the interrupt is still taken, and the NMI arrives inside the interrupt handler
with `restartable = 1`. Resume there (`MNRET` to `mnepc`): the instruction replays when
the interrupt handler returns, whereas a replay from `marv_epc` would execute it in the
handler's context. Replay only when `mnepc` is in the interrupted program, not in a trap
handler.

### `restartable` is exact — and one case is never restartable

`marv_estat.restartable` is 1 only while the instruction that **issued** the faulting
access has not completed. A `cm.push` whose last store faults *after* the instruction
completed reads `0`: replaying it would decrement `sp` a second time.

**Zcmt table reads always read `restartable = 0`.** Re-executing a `cm.jt` re-reads
the same table entry and takes the same hard error. In this case `mnepc` is the
address of the `cm.jt` **itself**: the jump target was never read, so there is no correct
place to continue. **A plain `MNRET` therefore loops.** After a bus error on a Zcmt table
read, the handler must stop, or write `mnepc` itself.

---

## 10. WFI Usage

```asm
# Park CPU until any enabled IRQ or NMI fires
wfi
```

WFI drains the pipeline and stalls; it is **not** a trap (`mcause` is not updated).

- If an interrupt is taken on wake, `mepc` is the address after the `wfi`, so `MRET`
  resumes past it.
- While the hart sleeps, `hclk_en_o` is low. If the SoC gates the core clock with it,
  `mcycle` stops. Set `marv_ctl[3]` (`wfi_clkgate_dis`, §7) to keep the clock, and
  `mcycle`, running.

**Wake-up**: any pending source enabled in `mie` (`(mip & mie) != 0`, even with
`mstatus.MIE = 0`), a pending NMI (pin or data-bus error, with `mnstatus.NMIE = 1`) or a
debug halt request. With no source enabled, WFI never returns: set `mie` and the devices
first.

**Privilege**: U-mode WFI raises illegal-instruction regardless of `mstatus.TW`
(the bounded time limit is 0); S-mode WFI sleeps unless `TW = 1`. An RTOS idle
task must run in M or S mode, or request idle through an `ecall`. Table in
[`traps_and_interrupts.md` §8](traps_and_interrupts.md#8-wfi-sleep-and-wake).

---

## 11. Counters (Zicntr / Zihpm)

Available when `ZICNTR_EN == 1` (cycle / time / instret) and `ZIHPM_NR > 0`
(HPM counters 3–10). With `ZICNTR_EN = 0` and `ZIHPM_NR = 0` the counter CSRs
are absent and `rdcycle` traps.

### M-mode access (`mcycle` / `mhpmcounter*`)

```asm
csrr   t0, mcycle
csrr   t1, mcycleh        # for 64-bit value, take care of carry
csrr   t2, minstret
```

`time` / `timeh` are served by the SoC timer over the `time_req/gnt`
interface and are the only CSR reads that can stall.

### U-mode access (read-only shadows)

U-mode access to `cycle` / `time` / `instret` (and the HPM shadows) requires
the corresponding bit in **both `mcounteren` and `scounteren`**; otherwise the read raises
illegal-instruction. S-mode access is gated by `mcounteren` alone.

```asm
# M-mode: enable user-mode cycle + instret reads
li    t0, 0x5                  # bit 0 = cycle, bit 2 = instret
csrw  mcounteren, t0
```

`SU_MODE_EN = 0` builds: `mcounteren` does not exist (illegal-instruction);
there is no lower privilege to gate.

### `mcountinhibit`

```asm
# Freeze mcycle without disabling Zicntr entirely (debugging)
csrsi  mcountinhibit, 0x1      # bit 0 stops mcycle
csrci  mcountinhibit, 0x1      # restart it
```

Bit 1 (`time`) is hardwired 0.

### Programming an HPM counter (`ZIHPM_NR > 0`)

```asm
li    t0, 0x5
csrw  mhpmevent3, t0           # event 5 = branch taken
csrw  mhpmcounter3, x0         # clear
csrci mcountinhibit, 0x8       # bit 3 = counter 3 runs
# ... region under test ...
csrr  t1, mhpmcounter3
```

Event codes (`0x01`–`0x12`: pipeline stalls, branches, loads/stores,
exceptions, interrupts, platform events) are tabulated in
[`arvern_instructions.md`](arvern_instructions.md#hardware-performance-counters-zihpm).
Counters above `ZIHPM_NR` read 0 and ignore writes, without trapping.

### 64-bit read pattern

To read a consistent 64-bit value from the two 32-bit halves:

```asm
1:  csrr  t0, cycleh
    csrr  t1, cycle
    csrr  t2, cycleh
    bne   t0, t2, 1b           # high half rolled over during read → retry
```

### Accepted deviations

- `mcycle` **stops during WFI sleep** when the SoC gates the clock (§10).
- `minstret` counts an instruction whose data access later returns a bus error (RNMI,
  §9): it had completed. An instruction that takes a synchronous exception is not
  counted, as Unpriv Zicntr requires.

Both are in [`spec_compliance_notes.md`](spec_compliance_notes.md).

---

## 12. Physical Memory Protection (PMP / Smepmp)

Present when `PMP_NR != 0`. With `PMP_NR = 0` the PMP CSRs raise illegal-instruction: read
`marv_cfg[7:6]` first (`0` = none, `1` = 4, `2` = 8, `3` = 16), or probe with a trap
handler installed.

### How PMP works

<details>
<summary>New to PMP? What it protects</summary>

Physical Memory Protection lets machine-mode firmware decide which addresses less
privileged code may read, write or execute. Each *entry* describes one address range
and its permissions; every load, store and instruction fetch is checked against the
entries, a load or store before it reaches the bus and an instruction before it executes. A typical use: the firmware gives a user-mode task
its own code (read and execute) and data (read and write) and nothing else, so a bug
or an attack in the task cannot touch the firmware, its stack or the peripherals.

</details>

An entry is a `pmpaddr` register (the address, shifted right by 2) and a byte of a
`pmpcfg` register (the permissions `R`, `W`, `X`, the lock `L`, and the address-matching
mode `A`). The mode `A` says how `pmpaddr` describes the range: `NA4` is a single 4-byte granule,
`NAPOT` a naturally aligned power of two of at least 8 bytes with its size in the trailing
ones of `pmpaddr`, and `TOR` the range from the previous entry's `pmpaddr` up to this
one's (any range of whole granules). The calculator below encodes a region and checks
accesses against the rules of this section.

![Animation of the PMP calculator: a region is encoded into pmpaddr and pmpcfg values, then accesses are checked against an example policy, showing the lowest-numbered match, locking and the no-match rule](anim/pmp_calc.gif "interactive:pmp-calc")

*On the [documentation website](https://arvern-silicon.com/docs/core/software_guide/) this calculator is interactive: enter any region and
any access.*

### Discovering the usable entry count

The sixteen entries always exist; those at or above `PMP_NR` are read-only zero. To find
the count, write a non-zero `A` and read it back (Priv 2.3.3):

```asm
    li   t0, 0x18              # A = NAPOT
    csrw pmpcfg0, t0
    csrr t1, pmpcfg0
    beqz t1, no_pmp            # read back zero => entry 0 is not writable
```

### Writing a rule

Shift the byte address right by 2; for NAPOT, the trailing ones then give the size:

```asm
    # 16-byte NAPOT region at 0x80000400, read-only, locked
    li   t0, 0x80000400
    srli t0, t0, 2
    ori  t0, t0, 1             # one trailing 1 => 16 bytes
    csrw pmpaddr0, t0
    li   t0, 0x99              # L | A=NAPOT | R
    csrw pmpcfg0, t0
```

With `A = NAPOT`: no trailing ones = 8 bytes, one = 16, two = 32, and so on.
For a 4-byte region use `A = NA4` (selectable because `G = 0`).

For **TOR**, entry `g` spans `[pmpaddr[g-1], pmpaddr[g])` — the lower bound is the
*previous* entry's `pmpaddr`, whatever that entry's `A` field: an `A=OFF` entry can supply
a bound.

A write to any `pmpcfg*` / `pmpaddr*` / `mseccfg` takes effect at once: the next
instruction is fetched again and checked against the new rules. No `fence.i` is needed
(and `sfence.vma` raises illegal-instruction on every build).

### Rules that matter in practice

- **Lowest-numbered match wins**: a later entry cannot widen what an
  earlier one denied. Put specific rules first and catch-alls last.
- **An unlocked rule does not bind M-mode.** `pmpcfg.L` makes a rule apply to
  machine mode as well; without it, M-mode ignores the entry.
- **Locking is one-way.** Once `L` is set, that entry's `pmpcfg` *and* `pmpaddr` are
  read-only until reset, unless `mseccfg.RLB` is set. A locked TOR entry also freezes the
  `pmpaddr` below it, since that register is its lower bound.
- **No match is not the same as no rules.** If any entry is implemented, an S/U access that
  matches nothing is **denied**. Machine mode is allowed unless `mseccfg.MMWP`. Firmware
  that installs a rule and then drops to U-mode with no rule covering the U-mode code faults
  on the first instruction.

### Smepmp (`mseccfg`, 0x747)

Three bits: `MML` (bit 0) and `MMWP` (bit 1) can be set but not cleared, and `RLB` (bit 2)
can no longer be set once it is 0 and a rule is locked. Only a reset clears `MML` and
`MMWP`.

- **`MMWP`** makes machine mode an allowlist: an M-mode access matching no rule faults.
- **`MML`** replaces the permission meaning of `L`/`R`/`W`/`X` with the truth table of Priv
  6.2.1 — `R=0,W=1` becomes the Shared-Region marker rather than a reserved encoding, and
  M-mode execute is withdrawn on a no-match. With `MML` set, a `pmpcfg` write that would
  create a locked rule granting M-mode execute is **ignored** unless `RLB` is set, which is
  why boot code sets `RLB` while installing such rules and clears it afterwards. The
  restriction is applied per entry: the other bytes of the same `pmpcfg` word are
  written, so read the register back.

### Handling the faults

A denial raises cause **5** (load), **7** (store) or **1** (instruction fetch), with `mtval`
holding the faulting address. All three can be delegated through `medeleg`, so an S-mode kernel
can program PMP for its U-mode tasks and handle the faults itself.

For a 32-bit instruction whose two halves fall in different regions, `mepc` holds the
instruction's address and `mtval` the address of the half that could not be fetched.

A load or store denied by PMP produces **no bus transfer**, so a denied store writes
nothing. A denied *fetch* is issued on the bus but never executed; see
[`integration_guide.md` §4.6](integration_guide.md#46-platform-contract-pmp-and-the-instruction-bus-pmp_nr--0)
for what that requires of the platform.

---

## 13. RV32E Programming Notes

When `RV32E_EN == 1`:

- Only x0–x15 exist: a6–a7, s2–s11 and t3–t6 are absent.
- Use `-march=rv32e… -mabi=ilp32e`.
- An instruction that names x16–x31 does not trap: the register reads 0 and writes are
  dropped ([`spec_compliance_notes.md`](spec_compliance_notes.md#rv32e-reserved-registers-x16x31-read-0--writes-dropped-no-trap-rv32e_en1)).

**Building an RV32E test in the regression:**

```bash
./run inst_rv32e_basic -e_mode
```

`-e_mode` builds the RTL with `RV32E_EN = 1` and the test with `rv32e…` / `ilp32e` for
that run ([`simulation_guide.md` §4.2](simulation_guide.md#42-flags)).

---

## 14. C Support Library and IP Drivers

Firmware does not have to start from the skeletons above: the core and the IPs come with
C code.

| Layer | Where | What it does |
|---|---|---|
| Core support library | [`arvern/sw/`](../sw/README.md) | CSR access and the aRVern CSR map (`arvern_csr.h`), build discovery from `marchid`, `misa` and `marv_cfg` (`arvern_cpu.h`), and the trap / interrupt layer (`arvern_irq.h`): one trap entry and one RNMI entry with per-cause C handlers, the Smdbltrp boot sequence (§5, [`traps_and_interrupts.md`](traps_and_interrupts.md)), default handlers for unhandled traps and data-bus errors (§9) |
| IP drivers | `arvern-ips/<ip>/sw/` for [`ahb_aclint`](https://github.com/Arvern-Silicon/arvern-ips/tree/main/ahb_aclint/sw), [`ahb_plic`](https://github.com/Arvern-Silicon/arvern-ips/tree/main/ahb_plic/sw) and [`ahb_periph_example`](https://github.com/Arvern-Silicon/arvern-ips/tree/main/ahb_periph_example/sw) | Register map (`<ip>_regs.h`) and a driver for that IP: timer, software interrupts and delays; PLIC priorities, enables, claim / complete; the example peripheral's registers and delegation |

The application supplies the rest, its **board support**: the base addresses, the
IP parameters a driver cannot read from the hardware, and which interrupt line goes
where (`irq_platform_i[n]`, PLIC source numbers).

The two are independent: an IP driver accesses only its IP's registers, and the core
library knows no IP. All of it is C11, needs no `malloc` and no libc beyond the
freestanding headers, and builds for RV32E. With
`-ffunction-sections -fdata-sections -Wl,--gc-sections` an application links only what it
calls.

### Building

Add the sources and include directories of the pieces the application uses:

```make
ARV_SW     = <path>/arvern/sw
IPS        = <path>/arvern-ips
SRCS      += $(ARV_SW)/src/arvern_trap.S $(ARV_SW)/src/arvern_irq.c \
             $(IPS)/ahb_aclint/sw/src/ahb_aclint.c $(IPS)/ahb_plic/sw/src/ahb_plic.c
CFLAGS    += -I$(ARV_SW)/include -I$(IPS)/ahb_aclint/sw/include -I$(IPS)/ahb_plic/sw/include \
             -ffunction-sections -fdata-sections
LDFLAGS   += -Wl,--gc-sections
```

`-march` / `-mabi` follow the core build (§1); the trap entry saves the RV32E or the
RV32I register set according to them.

### Putting them together

The core library takes the trap and calls a C handler per cause; the handler uses the
IP driver to service and clear the device. A timer tick through the ACLINT and an
external interrupt through the PLIC:

```c
#include "arvern_irq.h"
#include "ahb_aclint.h"
#include "ahb_plic.h"

static aclint_t clint;
static plic_t   plic;
static unsigned ctx_m;

static void on_timer(uint32_t cause)              /* mip.MTIP: level, cleared by the device */
{
    (void) cause;
    aclint_timer_set_rel(&clint, 0u, aclint_ms_to_ticks(&clint, 10u));
}

static void on_source(uint32_t src, void *arg)    /* one PLIC source */
{
    (void) arg;
    (void) src;                                   /* service device 'src', drop its request line */
}

static void on_external(uint32_t cause)           /* mip.MEIP */
{
    (void) cause;
    while (plic_dispatch(&plic, ctx_m, on_source, 0) > 0)
        ;
}

int main(void)
{
    arv_irq_init();                               /* boot sequence, mtvec, marv_nmvec */

    const aclint_config_t ccfg = { .base = 0x02000000u, .num_harts = 1u,
                                   .sswi = false, .mtime_hz = 32768u };
    const plic_config_t   pcfg = { .base = 0x0C000000u, .num_sources = 31u,
                                   .num_harts = 1u, .prio_bits = 3u, .su_mode = false };
    aclint_init(&clint, &ccfg);
    plic_init(&plic, &pcfg);
    plic_context(&plic, 0u, false, &ctx_m);
    /* plic_set_priority() / plic_enable() for each source used */

    arv_irq_attach(IRQ_M_TIMER, on_timer);
    arv_irq_attach(IRQ_M_EXT,   on_external);
    aclint_timer_set_rel(&clint, 0u, aclint_ms_to_ticks(&clint, 10u));
    arv_irq_enable(IRQ_M_TIMER);
    arv_irq_enable(IRQ_M_EXT);
    arv_irq_global_enable();

    for (;;)
        arv_wfi();
}
```

A device wired straight to `irq_platform_i[n]` instead of the PLIC is attached as cause
`IRQ_PLATFORM(n)`. Its pending bit is latched: the handler clears the request in the
device first, then calls `arv_irq_clear_pending(cause)` (see the platform-interrupt section of
[`traps_and_interrupts.md`](traps_and_interrupts.md)).

Handlers run with interrupts masked; the library does not nest. The default RNMI handler
resumes after a data-bus error; an application that replays or reports such errors
attaches its own with `arv_nmi_attach()` (§9). The library's behaviour is described in
[`sw/README.md`](../sw/README.md), each driver's in its IP's `sw/` README; the headers list
every function.

---

## See Also

- [`integration_guide.md`](integration_guide.md) — pinout, reset / boot, AHB contract
- [`traps_and_interrupts.md`](traps_and_interrupts.md) — traps and interrupts in full
- [`arvern_instructions.md`](arvern_instructions.md) — ISA + CSR reference
- [`spec_compliance_notes.md`](spec_compliance_notes.md) — every firmware-visible deviation
- [`../sw/README.md`](../sw/README.md) — core support library
