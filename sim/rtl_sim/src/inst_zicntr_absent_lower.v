//----------------------------------------------------------------------------
//          _    _           Family:    aRVern System IPs
//         / \__/ \          Test:      inst_zicntr_absent_lower
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Description: Zicntr absent with Zihpm and S/U present: cycle/time/instret
//              (and h) trap from S-mode and U-mode, read 0 from M-mode; their
//              mcounteren bits read 0. See the .s header.
//----------------------------------------------------------------------------

reg [31:0] zal_v;
integer    zal_i;

initial begin
    @(posedge free_clk);
    @(posedge hresetn);
    error_on_exception = 0;      // the illegal-instruction traps are the stimulus

    @(probes_cpu.x31==32'h11111111);
    repeat(40) @(posedge free_clk);
    zal_v = ahb_bus_system_inst.sram_x_inst.mem[32'h04/4];
    $display("INFO:  mcounteren read back 0x%08h %t ns", zal_v, $time);
    if (zal_v[2:0] !== 3'b000) begin
        $display("ERROR: mcounteren[2:0] reads 0x%0h, expected 0 (CY/TM/IR hardwired 0 without Zicntr) %t ns", zal_v[2:0], $time);
        error = error + 1;
    end else begin
        $display("PASS:  mcounteren[2:0] reads 0 %t ns", $time);
    end
    if (zal_v[3] !== 1'b1) begin
        $display("ERROR: mcounteren[3] reads 0, expected 1 (hpmcounter3 present) %t ns", $time);
        error = error + 1;
    end

    @(probes_cpu.x31==32'hdeadbeef);
    repeat(40) @(posedge free_clk);
    // One illegal-instruction trap per S/U read of cycle/time/instret(h)
    for (zal_i = 0; zal_i < 12; zal_i = zal_i + 1)
        check_mem_value((32'h10 + 4*zal_i)/4, 32'd1);
    check_mem_value(32'h40/4, 32'd0);    // U-mode hpmcounter3: no trap
    check_mem_value(32'h44/4, 32'd0);    // M-mode reads: 0
    check_mem_value(32'h48/4, 32'd0);    // M-mode reads: no trap
    check_mem_value(32'h00/4, 32'd12);   // total illegal traps

    repeat(20) @(posedge free_clk);
    stimulus_done = 1;
end
