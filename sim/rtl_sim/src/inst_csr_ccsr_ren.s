#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Test:      inst_csr_ccsr_ren   
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Description: custom-CSR read enable follows the Zicsr read rule
#
#   A CSRRW/CSRRWI with rd=x0 must not read the CSR: ccsr_ren_o stays low on
#   that access, while every other custom-CSR access (CSRRW/CSRRWI with
#   rd!=x0, CSRRS/CSRRC/CSRRSI/CSRRCI with any rs1/uimm) raises it. Each
#   group of accesses sits between two x31 markers; the testbench counts the
#   select cycles with and without ccsr_ren_o per group, and checks every
#   cycle that ccsr_ren_o never rises without a register select (core-owned
#   addresses 0x7FD-0x7FF and 0xFFC-0xFFF, standard CSRs).
#----------------------------------------------------------------------------

.section .text
.global main
main:
    jal   t0, _random_irq_init

    li    x31, 0xFFFFFFFF          # sync: init done

    # Group 1: writes that do not read (rd = x0)
    li    x31, 0x00000001
    li    x7, 0x13572468
    csrw  0x7C0, x7                # csrrw  x0, 0x7C0, x7
    csrwi 0x7C1, 5                 # csrrwi x0, 0x7C1, 5
    li    x8, 0x00C0FFEE
    csrw  0x800, x8
    nop
    nop

    # Group 2: accesses that read
    li    x31, 0x00000002
    csrr  x10, 0x7C0               # csrrs  x10, 0x7C0, x0
    li    x9, 0x0F0F0F0F
    csrrw x11, 0x7C1, x9           # read and write
    csrrwi x12, 0x800, 3           # read and write
    li    x3, 0x5A5A0000
    csrrs x13, 0x7C1, x3           # read-modify-write
    csrrc x14, 0x7C0, x0           # read, no write
    csrrsi x15, 0x7C0, 0           # read, no write
    csrrci x16, 0x7C1, 1           # read-modify-write
    nop
    nop

    # Group 3: standard and core-owned CSRs only: no select, no read enable
    li    x31, 0x00000003
    csrr  x17, mstatus
    csrr  x18, 0x7FF               # marv_ctl, core-owned inside bank 8
    csrr  x19, 0xFFF               # marv_cfg, core-owned inside bank 10
    csrw  mtval, x3
    nop
    nop

    li    x31, 0xdeadbeef
end_loop:
    j     end_loop
