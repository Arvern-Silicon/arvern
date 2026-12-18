#----------------------------------------------------------------------------
#          _    _           Family:    aRVern System IPs
#         / \__/ \          File:      arvern.sdc
#        /   /\   \         --------------------------------------------
#    ===/   /=========      Copyright: (c) 2026, aRVern-dev
#      /   / RV \   \       Contact:   arvernsilicon@gmail.com
#     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
#
# SPDX-License-Identifier: BSD-3-Clause
# Full license text is available in the LICENSE file at the repository root.
#----------------------------------------------------------------------------
# Timing constraints of the arvern core hardened as a macro (LibreLane).
# One clock, hclk_i. The bus ports get IO_DELAY_CONSTRAINT percent of the
# period on each side: the rest of the AHB-Lite cycle belongs to the system
# around the macro, which owns that budget. The resets are false paths
# (synchronised in the system; the core's flops take them asynchronously or
# through their reset logic, per ASYNC_RST_EN).
#----------------------------------------------------------------------------
set period $::env(CLOCK_PERIOD)
set clk    [get_ports $::env(CLOCK_PORT)]
create_clock -name hclk -period $period $clk
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [get_clocks hclk]
set_clock_transition  $::env(CLOCK_TRANSITION_CONSTRAINT)  [get_clocks hclk]
set_propagated_clock  [get_clocks hclk]

set io_delay [expr {$period * $::env(IO_DELAY_CONSTRAINT) / 100.0}]
set resets   [get_ports -quiet {hresetn_i dbgresetn_i}]
set inputs   {}
foreach p [all_inputs] {
    set n [get_full_name $p]
    if {$n ne $::env(CLOCK_PORT) && $n ne "hresetn_i" && $n ne "dbgresetn_i"} {
        lappend inputs $p
    }
}
set_input_delay  $io_delay -clock hclk $inputs
set_output_delay $io_delay -clock hclk [all_outputs]
if {[llength $resets]} {
    set_false_path -from $resets
}

set drv [split $::env(SYNTH_DRIVING_CELL) "/"]
set_driving_cell -lib_cell [lindex $drv 0] -pin [lindex $drv 1] $inputs
set_load [expr {$::env(OUTPUT_CAP_LOAD) / 1000.0}] [all_outputs]
set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]

set derate [expr {$::env(TIME_DERATING_CONSTRAINT) / 100.0}]
set_timing_derate -early [expr {1.0 - $derate}]
set_timing_derate -late  [expr {1.0 + $derate}]
