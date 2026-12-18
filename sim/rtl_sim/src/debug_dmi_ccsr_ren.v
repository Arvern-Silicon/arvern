//----------------------------------------------------------------------------
//          _    _           Family:    aRVern System IPs
//         / \__/ \          Test:      debug_dmi_ccsr_ren
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Description: a DM abstract write of a custom CSR raises no ccsr_ren_o, an
//              abstract read does
//----------------------------------------------------------------------------

integer to;

localparam [6:0] DMI_DATA0      = 7'h04;
localparam [6:0] DMI_DMCONTROL  = 7'h10;
localparam [6:0] DMI_DMSTATUS   = 7'h11;
localparam [6:0] DMI_ABSTRACTCS = 7'h16;
localparam [6:0] DMI_COMMAND    = 7'h17;

localparam [31:0] DMC_DMACTIVE   = 32'h00000001;
localparam [31:0] DMC_HALTREQ    = 32'h80000000;
localparam [31:0] DMC_RESUMEREQ  = 32'h40000000;
localparam [31:0] DMC_ACKHAVERST = 32'h10000000;
localparam [31:0] DMS_ALLHALTED    = 32'h00000200;
localparam [31:0] DMS_ALLRESUMEACK = 32'h00020000;
localparam [31:0] ACS_BUSY   = 32'h00001000;
localparam [31:0] ACS_CMDERR = 32'h00000700;

// Access Register, aarsize=2, transfer=1, [16] write, regno = CSR address
localparam [31:0] CMD_WR_7C0 = 32'h00230000 | 32'h000007C0;
localparam [31:0] CMD_RD_7C0 = 32'h00220000 | 32'h000007C0;

localparam [31:0] VAL = 32'h6D0C5A11;

integer sel_ren, sel_nren, wen_n;
reg     counting;

initial begin
    sel_ren = 0; sel_nren = 0; wen_n = 0; counting = 1'b0;
end

always @(negedge free_clk)
    if ((hresetn === 1'b1) && counting && (ccsr_reg_sel != 64'h0)) begin
        if (ccsr_ren) sel_ren  = sel_ren  + 1;
        else          sel_nren = sel_nren + 1;
        if (ccsr_wen) wen_n    = wen_n    + 1;
    end

task acmd;
    input [31:0] cmd;
    begin
        dmi_write(DMI_COMMAND, cmd);
        to = 0;
        dmi_read(DMI_ABSTRACTCS);
        while (((dmi_readval & ACS_BUSY) !== 32'h0) && (to < 200)) begin
            dmi_read(DMI_ABSTRACTCS);
            to = to + 1;
        end
        if ((dmi_readval & (ACS_BUSY | ACS_CMDERR)) !== 32'h0) begin
            $display("ERROR: abstract command %h: abstractcs=%h %t ns", cmd, dmi_readval, $time);
            error = error + 1;
        end
    end
endtask

task window;
    input [8*24-1:0] what;
    input integer    exp_ren;
    input integer    exp_nren;
    input integer    exp_wen;
    begin
        if ((sel_ren != exp_ren) || (sel_nren != exp_nren) || (wen_n != exp_wen)) begin
            $display("ERROR: %0s: select cycles with ren %0d, without %0d, wen %0d (expected %0d, %0d, %0d)",
                     what, sel_ren, sel_nren, wen_n, exp_ren, exp_nren, exp_wen);
            error = error + 1;
        end else
            $display("PASS:  %0s: select cycles with ren %0d, without %0d, wen %0d", what, sel_ren, sel_nren, wen_n);
        sel_ren = 0; sel_nren = 0; wen_n = 0;
    end
endtask

initial begin
    @(posedge free_clk);
    @(posedge hresetn);

    @(probes_cpu.x31==32'h11111111);
    dmi_write(DMI_DMCONTROL, DMC_DMACTIVE);
    dmi_write(DMI_DMCONTROL, DMC_DMACTIVE | DMC_ACKHAVERST);
    dmi_write(DMI_DMCONTROL, DMC_DMACTIVE | DMC_HALTREQ);
    to = 0;
    dmi_read(DMI_DMSTATUS);
    while (((dmi_readval & DMS_ALLHALTED) === 32'h0) && (to < 200)) begin
        dmi_read(DMI_DMSTATUS);
        to = to + 1;
    end
    if ((dmi_readval & DMS_ALLHALTED) === 32'h0) begin
        $display("ERROR: hart did not halt %t ns", $time);
        error = error + 1;
    end

    // Abstract write: the CSR is written, not read
    dmi_write(DMI_DATA0, VAL);
    counting = 1'b1;
    acmd(CMD_WR_7C0);
    counting = 1'b0;
    window("abstract write of 0x7C0", 0, 1, 1);

    // Abstract read: the CSR is read, not written
    dmi_write(DMI_DATA0, 32'h0);
    counting = 1'b1;
    acmd(CMD_RD_7C0);
    counting = 1'b0;
    window("abstract read of 0x7C0", 1, 0, 0);
    dmi_read(DMI_DATA0);
    if (dmi_readval !== VAL) begin
        $display("ERROR: abstract read of 0x7C0 returned %h (expected %h)", dmi_readval, VAL);
        error = error + 1;
    end else $display("PASS:  abstract read of 0x7C0 returned %h", dmi_readval);

    dmi_write(DMI_DMCONTROL, DMC_DMACTIVE | DMC_RESUMEREQ);
    to = 0;
    dmi_read(DMI_DMSTATUS);
    while (((dmi_readval & DMS_ALLRESUMEACK) === 32'h0) && (to < 200)) begin
        dmi_read(DMI_DMSTATUS);
        to = to + 1;
    end

    @(probes_cpu.x31==32'hdeadbeef);
    check_cpu_reg(20, VAL);

    repeat(20) @(posedge free_clk);
    stimulus_done = 1;
end
