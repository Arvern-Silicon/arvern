#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Test:      inst_zicntr_absent_lower
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Description: Zicntr absent, Zihpm present, S and U modes.
#   The counter windows 0xC00/0xC80 exist (for hpmcounter3-N), so cycle,
#   time and instret (and their h halves) read 0 in M-mode. Their mcounteren
#   bits CY/TM/IR are hardwired 0, so a read from S-mode or U-mode raises
#   illegal-instruction (Priv 3.1.11), whatever mcounteren and scounteren
#   were written with.
#     Phase 1: mcounteren and scounteren written all-ones; mcounteren reads
#              back with bits [2:0] = 0.
#     Phase 2: each of the six CSRs read from U-mode, then from S-mode: one
#              illegal-instruction trap per read (per-read count slots, so a
#              missing trap cannot be hidden by a later one).
#     Phase 3: positive control: hpmcounter3 read from U-mode, no trap.
#     Phase 4: the six CSRs read from M-mode: 0, no trap.
#   Scratchpad (0x8000_0000): 0x00 illegal-trap count, 0x04 mcounteren
#   read-back, 0x10-0x3C per-read trap deltas (U then S per CSR), 0x40 the
#   positive-control delta, 0x44 the OR of the M-mode reads, 0x48 the M-mode
#   delta.
#----------------------------------------------------------------------------

.include "firmware_config.inc"

.section .text
.global main

.equ MCOUNTEREN,  0x306
.equ SCOUNTEREN,  0x106
.equ CYCLE,       0xC00
.equ TIME,        0xC01
.equ INSTRET,     0xC02
.equ HPMCOUNTER3, 0xC03
.equ CYCLEH,      0xC80
.equ TIMEH,       0xC81
.equ INSTRETH,    0xC82

main:
    j    _start

    #-------------------------------------------------------------------
    # M-mode handler: counts illegal-instruction traps, returns to M-mode
    # past the trapping instruction (mideleg = 0: S-mode traps come here)
    #-------------------------------------------------------------------
    .align 2
m_trap_handler:
    addi sp, sp, -12
    sw   t0, 8(sp)
    sw   t1, 4(sp)
    sw   t2, 0(sp)
    csrr t0, mcause
    bltz t0, h_done
    li   t1, 0x1800
    csrs mstatus, t1           # MPP = M
    li   t1, 2
    bne  t0, t1, h_adv
    lw   t2, 0x00(s1)
    addi t2, t2, 1
    sw   t2, 0x00(s1)
h_adv:
    csrr t1, mepc
    addi t1, t1, 4
    csrw mepc, t1
h_done:
    lw   t2, 0(sp)
    lw   t1, 4(sp)
    lw   t0, 8(sp)
    addi sp, sp, 12
    mret

    # Read \csr in mode \mpp (0 = U, 1 = S); store the illegal-trap delta at
    # \slot. The trap returns to M-mode at the `j`; without a trap the `j`
    # runs in the lower mode and the delta stored is 0.
.macro PROBE csr, mpp, slot
    la   t0, 101f
    csrw mepc, t0
    li   t0, 0x1800
    csrc mstatus, t0
    .if \mpp == 1
    li   t0, 0x0800
    csrs mstatus, t0
    .endif
    lw   s2, 0x00(s1)
    mret
101:
    csrr t0, \csr
    j    102f
102:
    lw   t0, 0x00(s1)
    sub  t0, t0, s2
    sw   t0, \slot(s1)
.endm

_start:
    li   sp, 0x80010000
    PMP_ALLOW_ALL
    li   s1, 0x80000000
    sw   zero, 0x00(s1)

    la   t0, m_trap_handler
    csrw mtvec, t0

    # Phase 1
    li   t0, -1
    csrw MCOUNTEREN, t0
    csrw SCOUNTEREN, t0
    csrr t0, MCOUNTEREN
    sw   t0, 0x04(s1)
    li   x31, 0x11111111

    # Phase 2
    PROBE CYCLE,    0, 0x10
    PROBE CYCLE,    1, 0x14
    PROBE TIME,     0, 0x18
    PROBE TIME,     1, 0x1C
    PROBE INSTRET,  0, 0x20
    PROBE INSTRET,  1, 0x24
    PROBE CYCLEH,   0, 0x28
    PROBE CYCLEH,   1, 0x2C
    PROBE TIMEH,    0, 0x30
    PROBE TIMEH,    1, 0x34
    PROBE INSTRETH, 0, 0x38
    PROBE INSTRETH, 1, 0x3C
    li   x31, 0x22222222

    # Phase 3: no trap expected, so the U-mode code returns with ecall
    la   t0, 201f
    csrw mepc, t0
    li   t0, 0x1800
    csrc mstatus, t0
    lw   s2, 0x00(s1)
    mret
201:
    csrr t0, HPMCOUNTER3
    lw   t1, 0x00(s1)
    sub  t1, t1, s2
    sw   t1, 0x40(s1)
    ecall                      # back to M-mode past the ecall (mcause 8)
    li   x31, 0x33333333

    # Phase 4
    lw   s2, 0x00(s1)
    csrr t1, CYCLE
    csrr t0, TIME
    or   t1, t1, t0
    csrr t0, INSTRET
    or   t1, t1, t0
    csrr t0, CYCLEH
    or   t1, t1, t0
    csrr t0, TIMEH
    or   t1, t1, t0
    csrr t0, INSTRETH
    or   t1, t1, t0
    sw   t1, 0x44(s1)
    lw   t0, 0x00(s1)
    sub  t0, t0, s2
    sw   t0, 0x48(s1)
    lw   t0, 0x48(s1)          # drain the posted stores

    li   x31, 0xdeadbeef
end_loop:
    j    end_loop
