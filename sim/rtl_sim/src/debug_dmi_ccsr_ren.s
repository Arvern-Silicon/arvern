#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Test:      debug_dmi_ccsr_ren
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Description: DM abstract access to a custom CSR and ccsr_ren_o
#
#   The testbench halts the hart, abstract-writes custom CSR 0x7C0 (no read:
#   ccsr_ren_o stays low) and abstract-reads it back (ccsr_ren_o high), then
#   resumes; the firmware reads 0x7C0 into x20.
#----------------------------------------------------------------------------

.section .text
.global main
main:
    li   x20, 0
    li   x5,  0                 # loop counter (frozen while halted)
    li   x6,  0x00001000        # loop bound (long enough for the TB to halt mid-loop)

    li   x31, 0x11111111        # sync: about to spin (TB halts us here)
spin:
    addi x5,  x5, 1
    blt  x5,  x6, spin

    csrr x20, 0x7C0             # the value the DM wrote
    li   x31, 0xdeadbeef
end_of_test:
    nop
    j    end_of_test
