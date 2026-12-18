//----------------------------------------------------------------------------
//          _    _           Family:    aRVern System IPs
//         / \__/ \          Test:      inst_csr_ccsr_ren   
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Description: ccsr_ren_o low for CSRRW/CSRRWI with rd=x0, high for every
//              other custom-CSR access, never high without a register select
//----------------------------------------------------------------------------

integer ren_cnt [0:3];
integer nren_cnt[0:3];
integer wen_cnt [0:3];
integer ren_without_sel;
integer grp;

initial begin
    for (grp = 0; grp < 4; grp = grp + 1) begin
        ren_cnt[grp] = 0; nren_cnt[grp] = 0; wen_cnt[grp] = 0;
    end
    ren_without_sel = 0;
end

// The group the firmware is in (x31 marker), 0 outside the groups
wire [1:0] cur_grp = (probes_cpu.x31 == 32'h00000001) ? 2'd1 :
                     (probes_cpu.x31 == 32'h00000002) ? 2'd2 :
                     (probes_cpu.x31 == 32'h00000003) ? 2'd3 : 2'd0;

always @(negedge free_clk)
    if (hresetn === 1'b1) begin
        if (ccsr_ren & (ccsr_reg_sel == 64'h0))
            ren_without_sel = ren_without_sel + 1;
        if (ccsr_reg_sel != 64'h0) begin
            if (ccsr_ren) ren_cnt [cur_grp] = ren_cnt [cur_grp] + 1;
            else          nren_cnt[cur_grp] = nren_cnt[cur_grp] + 1;
        end
        if (ccsr_wen) wen_cnt[cur_grp] = wen_cnt[cur_grp] + 1;
    end

task expect_cnt;
    input [8*40-1:0] what;
    input integer    got;
    input integer    lo;
    input integer    hi;
    begin
        if ((got < lo) || (got > hi)) begin
            $display("ERROR: %0s: %0d cycle(s), expected %0d to %0d", what, got, lo, hi);
            error = error + 1;
        end else
            $display("PASS:  %0s: %0d cycle(s)", what, got);
    end
endtask

initial begin
    @(posedge free_clk);
    @(posedge hresetn);

    @(probes_cpu.x31==32'hdeadbeef);
    random_irq_enable = 0;
    repeat(40) @(posedge free_clk);

    // Group 1: csrw/csrwi to custom CSRs: selected and written, never read
    expect_cnt("group 1 select with ren (csrw)",     ren_cnt[1],  0, 0);
    expect_cnt("group 1 select without ren (csrw)",  nren_cnt[1], 3, 1000);
    expect_cnt("group 1 write enables",              wen_cnt[1],  3, 1000);
    // Group 2: every access reads
    expect_cnt("group 2 select with ren",            ren_cnt[2],  7, 1000);
    expect_cnt("group 2 select without ren",         nren_cnt[2], 0, 0);
    // Group 3: no custom register selected
    expect_cnt("group 3 select with ren",            ren_cnt[3],  0, 0);
    expect_cnt("group 3 select without ren",         nren_cnt[3], 0, 0);
    expect_cnt("ren without a register select",      ren_without_sel, 0, 0);

    // The values: the rd=x0 writes landed, the reads returned the old values
    check_cpu_reg(10, 32'h13572468);
    check_cpu_reg(11, 32'h00000005);
    check_cpu_reg(12, 32'h00C0FFEE);
    check_cpu_reg(13, 32'h0F0F0F0F);
    check_cpu_reg(14, 32'h13572468);
    check_cpu_reg(15, 32'h13572468);
    check_cpu_reg(16, 32'h5F5F0F0F);

    repeat(20) @(posedge free_clk);
    stimulus_done = 1;
end
