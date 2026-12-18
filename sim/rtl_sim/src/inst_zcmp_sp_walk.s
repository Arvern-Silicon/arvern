#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Test:      inst_zcmp_sp_walk
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Description: CM.PUSH / CM.POP with sp walking bits 0, 1 and 4..31
#
#   Unpriv Zcmp (cm.push): "addr = sp - bytes; for each reg in rlist: addr +=
#   XLEN/8; mem[addr] = reg"; (cm.pop) "addr = sp + sp_offset - bytes" -- the
#   push/pop base is sp itself, whatever its value.
#
#   Part 1 -- aligned sp at arbitrary high addresses. With the bench alias
#   (ahb_bus_system_inst.sram_x_alias_en, armed by the .v) every otherwise-
#   unmapped address >= 0x1000 reaches the executable SRAM on its low 16 bits,
#   so sp = X | 0x8000 always lands at SRAM offset 0x7FF8..0x7FFC:
#     walking ones  (1<<k) | 0x8000, k = 16..31 (k = 25 -> +bit 20 clear of
#                   the ACLINT, k = 29 -> +bit 24 clear of the ROM, k = 31 =
#                   the real SRAM)
#     walking zeros (~(1<<k) & 0xFFFF0000) | 0x8000, k = 16..31
#   Per base: cm.push {ra, s0}, -16 then cm.pop {ra, s0}, 16 with ra/s0
#   clobbered in between; ra, s0 and sp must come back.
#
#   Part 2 -- misaligned sp (bits 0 and 1). The first access of the sequence
#   is misaligned: cm.push with sp = 0x8000_8001 raises a store address
#   misaligned exception (mcause 6), cm.pop with sp = 0x8000_8002 a load
#   address misaligned exception (mcause 4). The handler resumes after the
#   instruction.
#
#   Results: a4 = compares (99), a5 = mismatches (0), a7 = first failing
#   code (step*16 + check), a6 = traps (2), t3/t4 = the two trap mcauses.
#----------------------------------------------------------------------------

.equ MNSTATUS,      0x744
.equ MSTATUSH,      0x310
.equ RA_VAL,        0x13579BDF
.equ S0_VAL,        0x2468ACE0

.section .text
.global main

main:
    j    _start

    .align 2
m_handler:
    csrr t0, mcause
    bnez a6, 1f
    mv   t3, t0
    j    2f
1:  mv   t4, t0
2:  addi a6, a6, 1
    csrw mepc, a2                   # resume at the step's return point
    mret

.macro CHK i, code, ra_, rb_
    addi a4, a4, 1
    beq  \ra_, \rb_, 9f
    addi a5, a5, 1
    bnez a7, 9f
    li   a7, (\i << 4) | \code
9:
.endm

.macro SP_STEP i, base
    li   a0, \base
    li   ra, RA_VAL + \i
    li   s0, S0_VAL + \i
    mv   sp, a0
    cm.push {ra, s0}, -16
    li   ra, 0
    li   s0, 0
    cm.pop {ra, s0}, 16
    mv   a1, sp
    li   sp, 0x80010000
    li   t0, RA_VAL + \i
    CHK  \i, 1, ra, t0
    li   t0, S0_VAL + \i
    CHK  \i, 2, s0, t0
    CHK  \i, 3, a1, a0
.endm

_start:
    csrsi MNSTATUS, 8               # Smdbltrp boot: NMIE = 1 first
    csrw MSTATUSH, x0               # then MDT = 0
    la   t0, m_handler
    csrw mtvec, t0
    li   sp, 0x80010000

    li   a4, 0
    li   a5, 0
    li   a6, 0
    li   a7, 0
    li   t3, 0
    li   t4, 0

    li   x31, 0x11111111            # sync: alias armed by the .v from here
    li   t0, 10                     # let the bench arm it
1:  addi t0, t0, -1
    bnez t0, 1b

    SP_STEP  0, 0x00018000          # walking one,  bit 16
    SP_STEP  1, 0x00028000          # walking one,  bit 17
    SP_STEP  2, 0x00048000          # walking one,  bit 18
    SP_STEP  3, 0x00088000          # walking one,  bit 19
    SP_STEP  4, 0x00108000          # walking one,  bit 20
    SP_STEP  5, 0x00208000          # walking one,  bit 21
    SP_STEP  6, 0x00408000          # walking one,  bit 22
    SP_STEP  7, 0x00808000          # walking one,  bit 23
    SP_STEP  8, 0x01008000          # walking one,  bit 24
    SP_STEP  9, 0x02108000          # walking one,  bit 25 (ACLINT -> +bit 20)
    SP_STEP 10, 0x04008000          # walking one,  bit 26
    SP_STEP 11, 0x08008000          # walking one,  bit 27
    SP_STEP 12, 0x10008000          # walking one,  bit 28
    SP_STEP 13, 0x21008000          # walking one,  bit 29 (ROM -> +bit 24)
    SP_STEP 14, 0x40008000          # walking one,  bit 30
    SP_STEP 15, 0x80008000          # walking one,  bit 31 (the real SRAM)
    SP_STEP 16, 0xFFFE8000          # walking zero, bit 16
    SP_STEP 17, 0xFFFD8000          # walking zero, bit 17
    SP_STEP 18, 0xFFFB8000          # walking zero, bit 18
    SP_STEP 19, 0xFFF78000          # walking zero, bit 19
    SP_STEP 20, 0xFFEF8000          # walking zero, bit 20
    SP_STEP 21, 0xFFDF8000          # walking zero, bit 21
    SP_STEP 22, 0xFFBF8000          # walking zero, bit 22
    SP_STEP 23, 0xFF7F8000          # walking zero, bit 23
    SP_STEP 24, 0xFEFF8000          # walking zero, bit 24
    SP_STEP 25, 0xFDFF8000          # walking zero, bit 25
    SP_STEP 26, 0xFBFF8000          # walking zero, bit 26
    SP_STEP 27, 0xF7FF8000          # walking zero, bit 27
    SP_STEP 28, 0xEFFF8000          # walking zero, bit 28
    SP_STEP 29, 0xDFFF8000          # walking zero, bit 29
    SP_STEP 30, 0xBFFF8000          # walking zero, bit 30
    SP_STEP 31, 0x7FFF8000          # walking zero, bit 31

    # Part 2: misaligned sp, bit 0 (store) then bit 1 (load)
    la   a2, 1f
    li   sp, 0x80008001
    cm.push {ra, s0}, -16
1:  li   sp, 0x80010000
    la   a2, 2f
    li   sp, 0x80008002
    cm.pop {ra, s0}, 16
2:  li   sp, 0x80010000
    li   t0, 2
    CHK  32, 1, a6, t0
    li   t0, 6
    CHK  32, 2, t3, t0
    li   t0, 4
    CHK  32, 3, t4, t0

    li   x31, 0xdeadbeef

end_of_test:
    nop
    j    end_of_test
