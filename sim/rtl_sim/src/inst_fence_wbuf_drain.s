#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Test:      inst_fence_wbuf_drain
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Description: FENCE against the D-side write buffer (CACHE_IF_EN = 1). Each
#   iteration stores, then executes every FENCE flavour: five with a write
#   predecessor and a non-empty successor set (must wait for
#   cache_data_wbuf_empty_i) and two without (fence r,r and PAUSE: must not).
#----------------------------------------------------------------------------

.equ BUF,    0x81000100
.equ ITERS,  64

.section .text
.global main

main:
	csrw mstatush, x0           # Smdbltrp: MDT resets to 1
	csrci mstatus, 8
	li   s0, BUF
	li   s1, ITERS
	li   s2, 0
	li   x31, 0x11111111        # sync: testbench enables the random buffer-busy
loop:
	sw   s2, 0(s0)
	fence w, o
	sw   s2, 4(s0)
	fence rw, rw
	sw   s2, 8(s0)
	fence iorw, iorw
	sw   s2, 12(s0)
	fence w, w
	sw   s2, 16(s0)
	fence.tso
	sw   s2, 20(s0)
	fence r, r
	sw   s2, 24(s0)
	.word 0x0100000F            # pause (fence w,0)
	addi s2, s2, 1
	blt  s2, s1, loop
	li   x31, 0xdeadbeef

end_of_test:
	nop
	j    end_of_test
