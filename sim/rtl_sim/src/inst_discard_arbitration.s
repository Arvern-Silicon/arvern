#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          Test:      inst_discard_arbitration
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Description: discard notice against data-port traffic on the other memory.
#   One kernel, run twice: from ROM (fetches on ROM, loads from ROM and SRAM_X)
#   and copied into SRAM_X (fetches on SRAM_X, the same loads). Between its
#   loads it executes not-taken branches, whose speculatively fetched targets
#   are discarded, so discarded fetch data phases overlap data-port loads on the
#   other subordinate. Every load must return the real word: a notice applied
#   to a data-port transfer poisons it and the sums come out wrong.
#----------------------------------------------------------------------------

.equ KCOPY,  0x80002000
.equ TCOPY,  0x80003000
.equ ITERS,  256

.section .text
.global main

main:
	li   sp, 0x80010000
	csrw mstatush, x0           # Smdbltrp: MDT resets to 1
	csrci mstatus, 8            # MIE=0: no IRQ inside the kernel

	# copy the table into SRAM_X
	la   t0, table
	li   t1, TCOPY
	li   t2, 16
1:	lw   t3, 0(t0)
	sw   t3, 0(t1)
	addi t0, t0, 4
	addi t1, t1, 4
	addi t2, t2, -1
	bnez t2, 1b

	li   x31, 0x11111111        # sync: testbench pins the wait states

	# run 1: kernel in ROM
	la   a0, table
	li   a1, TCOPY
	li   a2, ITERS
	call kernel
	mv   s6, s0
	mv   s7, s1

	# copy the kernel into SRAM_X
	la   t0, kernel
	la   t4, kernel_end
	li   t1, KCOPY
2:	lw   t3, 0(t0)
	sw   t3, 0(t1)
	addi t0, t0, 4
	addi t1, t1, 4
	bltu t0, t4, 2b
	fence.i

	# run 2: kernel in SRAM_X
	la   a0, table
	li   a1, TCOPY
	li   a2, ITERS
	li   t0, KCOPY
	jalr ra, 0(t0)
	mv   s8, s0
	mv   s9, s1

	li   x31, 0xdeadbeef

end_of_test:
	nop
	j    end_of_test

# Position independent (only PC-relative branches); a0 = ROM table,
# a1 = SRAM_X table, a2 = iterations. Returns s0 = sum of ROM words,
# s1 = sum of SRAM_X words.
	.align 2
kernel:
	li   s0, 0
	li   s1, 0
	li   t0, 0
kloop:
	andi t1, t0, 15
	slli t1, t1, 2
	add  t2, a0, t1
	add  t4, a1, t1
	beq  a2, x0, kfail          # never taken: its target fetch is discarded ...
	lw   t3, 0(t2)              # ... while this data-port load from ROM runs
	beq  a2, x0, kfail
	lw   t5, 0(t4)              # data-port load from SRAM_X
	beq  t3, x0, kfail          # never taken (no zero word)
	beq  t5, x0, kfail
	add  s0, s0, t3
	add  s1, s1, t5
	addi t0, t0, 1
	blt  t0, a2, kloop
	ret
kfail:
	li   x31, 0xbadbad00
	j    kfail
	.align 2
kernel_end:

.section .rodata
	.align 2
table:
	.word 0x01010101, 0x02020202, 0x03030303, 0x04040404
	.word 0x05050505, 0x06060606, 0x07070707, 0x08080808
	.word 0x09090909, 0x0a0a0a0a, 0x0b0b0b0b, 0x0c0c0c0c
	.word 0x0d0d0d0d, 0x0e0e0e0e, 0x0f0f0f0f, 0x10101010
