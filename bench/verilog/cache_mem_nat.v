//----------------------------------------------------------------------------
//          _    _           Family:    aRVern
//         / \__/ \          Bench:     cache_mem_nat
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Bench model of one request/burst port (arv_sdram_controller protocol) on a
// word array owned by the parent (a bench ROM or SRAM macro): one request at a
// time; a read returns its first word LAT cycles after the grant, then one
// every BEAT cycles (wrapping or incrementing, last flagged); a write is
// granted with its first word, the later ones are taken one every BEAT
// cycles. Every word is read from, or written to, the array when it moves.
// Power-on reset only, like the controller.
//----------------------------------------------------------------------------
module cache_mem_nat #(
    parameter               AW   = 30,           // request word-address width
    parameter               IW   = 12,           // array index width (the low address bits)
    parameter               LAT  = 6,            // grant to first read word, cycles (>= 1)
    parameter               BEAT = 1             // cycles per later word, read and write (>= 1)
) (
    input  wire             clk_i,
    input  wire             rst_n_i,

    input  wire             req_valid_i,
    output wire             req_ready_o,
    input  wire    [AW-1:0] req_addr_i,
    input  wire       [4:0] req_len_i,
    input  wire             req_write_i,
    input  wire             req_wrap_i,
    input  wire             wvalid_i,
    output wire             wready_o,
    input  wire      [31:0] wdata_i,
    input  wire       [3:0] wstrb_i,
    output reg              rvalid_o,
    output reg       [31:0] rdata_o,
    output reg              rlast_o,
    output wire             rerr_o,
    output wire             busy_o,             // a request in progress (read words or write words to come)
    input  wire             rtrunc_i,           // truncate hint: the read ends after the words already in flight

    output wire    [IW-1:0] arr_ra_o,           // array read index (combinational data in)
    input  wire      [31:0] arr_rd_i,
    output wire             arr_we_o,           // array write this cycle (with strobes)
    output wire    [IW-1:0] arr_wa_o,
    output wire      [31:0] arr_wd_o,
    output wire       [3:0] arr_ws_o
);

reg     [AW-1:0] r_addr;
reg        [4:0] r_left;
reg        [4:0] r_len;
reg              r_wrap;
reg              r_tr;                           // the hint has capped this read
localparam [4:0] TR_LAG = (LAT + BEAT - 1) / BEAT;  // words a controller has commanded ahead (its pipeline)
integer          r_wait;
integer          w_wait;
reg     [AW-1:0] w_addr;
reg        [4:0] w_left;
reg        [4:0] w_len;

wire             busy    = (r_left != 5'd0) || (w_left != 5'd0);
wire       [4:0] len_n   = (req_len_i == 5'd0) ? 5'd16 : req_len_i;
assign req_ready_o = req_valid_i && !busy && (!req_write_i || wvalid_i);
wire             grant   = req_valid_i && req_ready_o;
assign wready_o    = ((w_left != 5'd0) && (w_wait == 0)) || (grant && req_write_i);
wire             wtake   = wvalid_i && wready_o;
assign rerr_o      = 1'b0;
assign busy_o      = busy;

function [AW-1:0] nxt;                           // the controller's next-word rule
    input [AW-1:0] a;
    input          wrap;
    input    [4:0] len;
    reg      [3:0] m;
    reg   [AW-1:0] inc;
    begin
        m   = len[3:0] - 4'd1;
        inc = a + 1'b1;
        nxt = wrap ? {a[AW-1:4], (a[3:0] & ~m) | (inc[3:0] & m)} : inc;
    end
endfunction

assign arr_ra_o = r_addr[IW-1:0];
assign arr_we_o = wtake;
assign arr_wa_o = (w_left != 5'd0) ? w_addr[IW-1:0] : req_addr_i[IW-1:0];
assign arr_wd_o = wdata_i;
assign arr_ws_o = wstrb_i;

always @(posedge clk_i or negedge rst_n_i) begin
    if (!rst_n_i) begin
        r_left <= 5'd0; r_len <= 5'd0; r_wrap <= 1'b0; r_addr <= {AW{1'b0}}; r_wait <= 0; r_tr <= 1'b0;
        w_left <= 5'd0; w_len <= 5'd0; w_addr <= {AW{1'b0}}; w_wait <= 0;
        rvalid_o <= 1'b0; rdata_o <= 32'h0; rlast_o <= 1'b0;
    end else begin
        rvalid_o <= 1'b0;
        rlast_o  <= 1'b0;
        if (grant && !req_write_i) begin
            r_addr <= req_addr_i; r_left <= len_n; r_len <= len_n; r_wrap <= req_wrap_i;
            r_wait <= LAT - 1; r_tr <= 1'b0;
        end else if (r_left != 5'd0) begin
            if (rtrunc_i && !r_tr && (r_left > TR_LAG)) begin  // (at least one word, the ones in flight)
                r_left <= TR_LAG; r_tr <= 1'b1;
            end else if (r_wait > 0) r_wait <= r_wait - 1;
            else begin
                rvalid_o <= 1'b1;
                rdata_o  <= arr_rd_i;
                rlast_o  <= (r_left == 5'd1);
                r_left   <= r_left - 5'd1;
                r_addr   <= nxt(r_addr, r_wrap, r_len);
                r_wait   <= BEAT - 1;
            end
        end
        if (grant && req_write_i) begin
            w_left <= len_n - 5'd1;                  // the first word moves with the grant
            w_len  <= len_n;
            w_addr <= req_addr_i + 1'b1;
            w_wait <= BEAT - 1;
        end else if (wtake) begin
            w_left <= w_left - 5'd1;
            w_addr <= w_addr + 1'b1;
            w_wait <= BEAT - 1;
        end else if (w_wait > 0) begin
            w_wait <= w_wait - 1;
        end
    end
end

endmodule
