//----------------------------------------------------------------------------
//          _    _           Family:    aRVern System IPs
//         / \__/ \          Test:      inst_zcmp_sp_walk
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Description: CM.PUSH / CM.POP sp walk -- see inst_zcmp_sp_walk.s. Arms the
//              bench executable-SRAM alias, then checks the firmware's
//              verdict: 99 compares, no mismatch, two misaligned traps
//              (store 6, load 4).
//----------------------------------------------------------------------------

initial begin
    @(posedge free_clk);
    @(posedge hresetn);

    // Part 2 traps on purpose: misaligned store and load
    error_on_exception = 0;

    @(probes_cpu.x31==32'h11111111);
    ahb_bus_system_inst.sram_x_alias_en = 1'b1;

    @(probes_cpu.x31==32'hdeadbeef);
    ahb_bus_system_inst.sram_x_alias_en = 1'b0;
    random_irq_enable = 0;
    check_cpu_reg(14, 32'd99);          // a4: compares
    check_cpu_reg(15, 32'd0);           // a5: mismatches
    check_cpu_reg(17, 32'd0);           // a7: first failing code
    check_cpu_reg(16, 32'd2);           // a6: traps
    check_cpu_reg(28, 32'd6);           // t3: store address misaligned
    check_cpu_reg(29, 32'd4);           // t4: load address misaligned

    repeat(20) @(posedge free_clk);
    stimulus_done = 1;
end
