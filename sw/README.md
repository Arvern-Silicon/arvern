<p align="center">
  <img src="../doc/img/aRVern_light.png" alt="aRVern" width="180">
</p>

# aRVern core support library

*CSR access and a small trap / interrupt layer for bare-metal M-mode firmware on the
aRVern core.*

It implements the rules of [doc/traps_and_interrupts.md](https://arvern-silicon.com/docs/core/traps_and_interrupts/)
and [doc/software_guide.md](https://arvern-silicon.com/docs/core/software_guide/).

---

## Layout

```
sw/
├── include/
│   ├── arvern_csr.h      CSR read / write / set / clear, aRVern CSR numbers,
│   │                     mstatus / mie / mip / mcause / mncause / marv_estat fields,
│   │                     interrupt enable / save / restore, wfi
│   ├── arvern_cpu.h      build discovery: marchid, misa and marv_cfg decoded
│   └── arvern_irq.h      trap and interrupt API
└── src/
    ├── arvern_trap.S     trap entry (mtvec, direct mode) and RNMI entry (marv_nmvec)
    └── arvern_irq.c      handler tables and C dispatch
```

The peripheral drivers live with their IPs (`arvern-ips/<ip>/sw/`) and do not depend on
this library.

---

## Using it

```make
ARV_SW  = <path>/arvern/sw
SRCS   += $(ARV_SW)/src/arvern_irq.c $(ARV_SW)/src/arvern_trap.S
CFLAGS += -I$(ARV_SW)/include
```

```c
#include "arvern_irq.h"

static void on_timer(uint32_t cause) { /* re-arm the ACLINT compare ... */ }

int main(void)
{
    arv_irq_init();                    /* NMIE, MDT, mie = 0, mtvec, marv_nmvec, RNMI stack */
    arv_irq_attach(IRQ_M_TIMER, on_timer);
    arv_irq_enable(IRQ_M_TIMER);       /* mie.MTIE */
    arv_irq_global_enable();           /* mstatus.MIE */
    for (;;)
        arv_wfi();
}
```

Platform interrupts (`irq_platform_i[n]`) are causes `IRQ_PLATFORM(n)` = 16 + n. Their
pending bits are **latched**: a handler clears the request in the device first, then
calls `arv_irq_clear_pending(cause)`.

Build discovery: `arv_cpu_probe()` identifies the core (`marchid`) and decodes `misa` and
`marv_cfg` into the synthesised configuration (M level and multiplier / divider type, B
and C levels, S/U modes, counters, PMP entries, debug and triggers), so firmware adapts
to the build without probing CSRs and catching traps. A driver can also read here a core
option that its IP was built to match: in the reference SoCs the ACLINT has an S-mode
software interrupt when the core has S-mode (`su_mode`).

Exception handlers are attached with `arv_exc_attach(cause, fn)`; `fn(cause, mepc, mtval)`
returns the PC to resume at. `arv_irq_disable()`, `arv_irq_pending()`, `arv_irq_save()` /
`arv_irq_restore()` and the `arv_csr_*` accessors are declared in the headers.

---

## Behaviour

- **Boot order.** Out of reset the hart cannot take a trap: `mnstatus.NMIE` must be set
  before `mstatush.MDT` is cleared. `arv_irq_init()` does both, through `arv_irq_boot()`,
  and may be called even if the startup code has already done so.
- **One entry, C dispatch.** The trap entry saves the caller-saved registers (RV32E or
  RV32I), passes `mcause`, `mepc`, `mtval` to the dispatcher and writes back the PC it
  returns. Interrupts resume at `mepc`; an exception handler returns the PC to resume at
  (`mepc + 4` or `+ 2` to skip the faulting instruction).
- **No nesting.** Handlers run with interrupts masked and `mstatush.MDT` set, as the
  hardware leaves them. A trap inside a handler is therefore a double trap, which the
  core diverts to the RNMI entry with the cause in `mncause[4:0]`. The default NMI
  handler records it in `arv_trap_last` and stops: `mepc` is not overwritten.
- **RNMIs.** The NMI entry runs on a private stack (pointer held in `mnscratch`; 256 bytes
  by default, set by `ARV_NMI_STACK_WORDS`). The default handler records `marv_epc` /
  `marv_eaddr` in `arv_trap_last` and clears `marv_estat`, then resumes, after a data-bus
  error (`mncause = 0x80000003`). It also resumes after a pin NMI. It stops on a double
  trap (above). An application that wants to replay a restartable access or
  report errors attaches its own handler with `arv_nmi_attach()`.
- **Unhandled traps.** An interrupt with no handler has its `mie` bit cleared (so it
  cannot fire again) and is recorded; an exception with no handler is recorded and stops.
  `arv_trap_last` holds the last one for a debugger.
- **Vectored mode** is not used: the C dispatch table costs a few instructions per
  interrupt but keeps a single entry point.
