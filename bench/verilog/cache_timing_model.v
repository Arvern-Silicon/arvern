//----------------------------------------------------------------------------
//          _    _           Family:    aRVern
//         / \__/ \          Module:    cache_timing_model
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// File Name          : cache_timing_model.v
// Module Description : Bench-only timing model of an I-cache and a D-side
//                      unit in front of the bench memories. It holds tags,
//                      no data: the data still comes from the memories, so
//                      the model is transparent by construction and only
//                      changes how many wait states each transfer gets.
//                        + I-side (instruction port, HMASTER = 4'h0):
//                          direct-mapped, hit = 0 wait states, miss = I_P,
//                          the line allocated on the miss (wrong-path
//                          fetches included, unless the core drops the fetch:
//                          q_discard_i in its data phase undoes the allocation,
//                          as an I-cache that does not validate the line);
//                          inval_i (FENCE.I) invalidates every I-side line
//                        + D-side (data port 4'h1 and SBA 4'h9: HMASTER[0] = 1):
//                          direct-mapped, write-through, no write-allocate;
//                          read hit = 0, read miss = D_P plus the write
//                          buffer's backlog; a write waits only while the
//                          WB_DEPTH-entry buffer is full (WB_W cycles of
//                          memory-port time per write)
//                        + SHARED_PORT: one memory port for I fills, D fills,
//                          the buffer drain and prefetches (a miss waits for
//                          the port); I_PF: next-line prefetch on an I miss or
//                          on a hit on the prefetch in flight (one in flight);
//                          PF_ABORT: a demand miss cancels a prefetch in flight
//                        + Q query ports, one per memory subordinate; a
//                          query is valid in its address phase and the
//                          answer is combinational
//                      Enabled from tb_arvern / ahb_bus_system by
//                      ARV_TB_ICACHE / ARV_TB_DCACHE; the sizes and
//                      penalties come from ARV_TB_CACHE_* defines.
//----------------------------------------------------------------------------

`include "timescale.v"

module cache_timing_model #(
    parameter       Q         = 3,          // query ports
    parameter       I_EN      = 1,          // I-side modelled (else 0 wait states)
    parameter       D_EN      = 1,          // D-side modelled (else 0 wait states)
    parameter       I_LINES   = 8,          // I-cache lines (power of 2)
    parameter       D_LINES   = 8,          // D-cache lines (power of 2)
    parameter       LINE_B    = 32,         // line size in bytes (power of 2)
    parameter       I_P       = 9,          // I-side miss penalty (wait states)
    parameter       D_P       = 9,          // D-side read-miss penalty (wait states)
    parameter       WB_DEPTH  = 4,          // write buffer entries
    parameter       WB_W      = 3,          // memory-port cycles per buffered write
    parameter       P_RAND    = 0,          // 1: each miss penalty uniform in 1..P
    parameter       SHARED_PORT = 0,        // 1: misses and prefetches share one memory port
    parameter       I_PF      = 0,          // 1: I-side next-line prefetch (implies SHARED_PORT)
    parameter       PF_ABORT  = 0           // 1: a demand miss cancels the prefetch in flight
) (
    input  wire              clk_i,
    input  wire              rstn_i,
    input  wire      [Q-1:0] q_valid_i,     // address phase of a transfer (hsel & hready & htrans[1])
    input  wire   [Q*32-1:0] q_addr_i,
    input  wire      [Q-1:0] q_write_i,
    input  wire    [Q*4-1:0] q_hmaster_i,
    input  wire      [Q-1:0] q_discard_i,   // data phase of a fetch the core drops (qualified per port)
    input  wire              inval_i,       // core's cache_inst_inval_o: every I-side line invalid
    output reg    [Q*32-1:0] q_ws_o,        // wait states for that transfer
    output wire              busy_o         // clock request: buffered writes or a prefetch still to drain
);

localparam      LB    = $clog2(LINE_B);
localparam      IIB   = $clog2(I_LINES);
localparam      DIB   = $clog2(D_LINES);

reg      [31:0] i_tag  [0:I_LINES-1];       // line address (addr >> LB)
reg             i_vld  [0:I_LINES-1];
reg      [31:0] d_tag  [0:D_LINES-1];
reg             d_vld  [0:D_LINES-1];
integer         backlog;                    // write-buffer work left, memory-port cycles

// statistics (read by tests and printed at the end of a run)
integer         n_i_acc, n_i_miss, n_d_rd, n_d_miss, n_d_wr, n_wb_stall_cyc, n_i_undo;
integer         n_pf_issue, n_pf_used, n_pf_unused, n_pf_abort, n_pf_inflight_hit, n_port_wait_i, n_port_wait_d;

// shared memory port and the prefetch in flight
localparam      PORT  = (SHARED_PORT != 0) || (I_PF != 0);
integer         now_c, port_free, pf_done, pf_prev_free;
reg             pf_v;
reg      [31:0] pf_line;
reg             pf_mark [0:I_LINES-1];      // line brought by a prefetch, not used yet

// per port: the I-side allocation made by the fetch now in its data phase
reg             pa_v   [0:Q-1];
reg      [31:0] pa_idx [0:Q-1];
reg             pa_ovl [0:Q-1];
reg      [31:0] pa_otg [0:Q-1];

integer         k;
initial begin
    for (k = 0; k < I_LINES; k = k + 1) begin i_vld[k] = 1'b0; i_tag[k] = 32'h0; end
    for (k = 0; k < D_LINES; k = k + 1) begin d_vld[k] = 1'b0; d_tag[k] = 32'h0; end
    backlog    = 0;
    n_i_acc    = 0; n_i_miss  = 0; n_d_rd      = 0; n_d_miss     = 0; n_d_wr            = 0;    n_wb_stall_cyc = 0; n_i_undo      = 0;
    n_pf_issue = 0; n_pf_used = 0; n_pf_unused = 0; n_pf_abort   = 0; n_pf_inflight_hit = 0;    n_port_wait_i  = 0; n_port_wait_d = 0;
    now_c      = 0; port_free = 0; pf_done     = 0; pf_prev_free = 0; pf_v              = 1'b0; pf_line        = 32'h0;
    for (k = 0; k < I_LINES; k = k + 1) pf_mark[k] = 1'b0;
    for (k = 0; k < Q; k = k + 1) begin pa_v[k] = 1'b0; pa_idx[k] = 0; pa_ovl[k] = 1'b0; pa_otg[k] = 0; end
end

function integer pen;
    input integer p;
    begin
        pen = (P_RAND != 0) ? $urandom_range(1, p) : p;
    end
endfunction

// port start for a demand miss now: after the port is free, or at once when it
// cancels the prefetch in flight
function integer port_start;
    input dummy;
    integer f;
    begin
        f = port_free;
        if ((PF_ABORT != 0) && pf_v) f = pf_prev_free;
        port_start = (f > now_c) ? (f - now_c) : 0;
    end
endfunction

function integer i_wait;
    input [31:0] ln;
    begin
        if ((I_PF != 0) && pf_v && (pf_line == ln))
            i_wait = (pf_done > now_c) ? (pf_done - now_c) : 0;
        else
            i_wait = port_start(1'b0) + I_P;
    end
endfunction

// combinational answer (the penalty of a random-latency miss is drawn at the edge
// that takes the address phase, see below; the answer uses the drawn value)
reg      [31:0] line;
reg             dside;
reg             ihit, dhit;
integer         wb_free_at;                 // backlog above which a write waits
integer         q;
reg      [31:0] drawn_i [0:Q-1];
reg      [31:0] drawn_d [0:Q-1];
initial for (q = 0; q < Q; q = q + 1) begin drawn_i[q] = I_P; drawn_d[q] = D_P; end

always @(*) begin
    wb_free_at = (WB_DEPTH - 1) * WB_W;
    for (q = 0; q < Q; q = q + 1) begin
        line  = q_addr_i[q*32 +: 32] >> LB;
        dside = q_hmaster_i[q*4 + 0];
        ihit  = i_vld[line[IIB-1:0]] && (i_tag[line[IIB-1:0]] == line);
        dhit  = d_vld[line[DIB-1:0]] && (d_tag[line[DIB-1:0]] == line);
        if (!dside)
            q_ws_o[q*32 +: 32] = (I_EN == 0 || ihit) ? 32'd0 : (PORT ? i_wait(line) : drawn_i[q]);
        else if (D_EN == 0)
            q_ws_o[q*32 +: 32] = 32'd0;
        else if (q_write_i[q])
            q_ws_o[q*32 +: 32] = (backlog > wb_free_at) ? (backlog - wb_free_at) : 32'd0;
        else
            q_ws_o[q*32 +: 32] = dhit ? 32'd0 : ((PORT ? (port_start(1'b0) + D_P) : drawn_d[q]) + backlog);
    end
end

// issue a next-line prefetch whose fill starts at 'from' (the line is not cached)
task pf_issue;
    input [31:0] ln;
    input integer from;
    begin
        if (!(i_vld[ln[IIB-1:0]] && (i_tag[ln[IIB-1:0]] == ln))) begin
            pf_v         = 1'b1;
            pf_line      = ln;
            pf_prev_free = from;
            pf_done      = from + I_P;
            port_free    = pf_done;
            n_pf_issue   = n_pf_issue + 1;
        end
    end
endtask

// state update at the edge that takes each address phase
reg      [31:0] uline;
reg             udside, uihit, udhit;
integer         stall, w;
integer         n_i_inval;
initial n_i_inval = 0;

always @(posedge clk_i) begin
    if (backlog > 0) backlog = backlog - 1;
    if (rstn_i && inval_i && (I_EN != 0)) begin
        for (k = 0; k < I_LINES; k = k + 1) begin i_vld[k] = 1'b0; pf_mark[k] = 1'b0; end
        if (PORT) pf_v = 1'b0;
        for (k = 0; k < Q; k = k + 1) pa_v[k] = 1'b0;
        n_i_inval = n_i_inval + 1;
    end
    // a prefetch whose fill has completed becomes a valid line
    if (PORT && pf_v && (now_c >= pf_done)) begin
        if (i_vld[pf_line[IIB-1:0]] && pf_mark[pf_line[IIB-1:0]]) n_pf_unused = n_pf_unused + 1;
        i_vld[pf_line[IIB-1:0]]   = 1'b1;
        i_tag[pf_line[IIB-1:0]]   = pf_line;
        pf_mark[pf_line[IIB-1:0]] = 1'b1;
        pf_v                      = 1'b0;
    end
    for (q = 0; q < Q; q = q + 1) begin
        if (rstn_i && q_discard_i[q] && pa_v[q]) begin
            i_vld[pa_idx[q]] = pa_ovl[q];
            i_tag[pa_idx[q]] = pa_otg[q];
            pa_v[q]          = 1'b0;
            n_i_undo         = n_i_undo + 1;
        end
        if (rstn_i && q_valid_i[q]) begin
            pa_v[q] = 1'b0;
            uline  = q_addr_i[q*32 +: 32] >> LB;
            udside = q_hmaster_i[q*4 + 0];
            uihit  = i_vld[uline[IIB-1:0]] && (i_tag[uline[IIB-1:0]] == uline);
            udhit  = d_vld[uline[DIB-1:0]] && (d_tag[uline[DIB-1:0]] == uline);
            if (!udside && I_EN != 0) begin
                n_i_acc = n_i_acc + 1;
                if (uihit && pf_mark[uline[IIB-1:0]]) begin
                    n_pf_used = n_pf_used + 1;
                    pf_mark[uline[IIB-1:0]] = 1'b0;
                end
                if (!uihit && PORT && pf_v && (pf_line == uline)) begin
                    // demand hit on the prefetch in flight: wait for it, then go on streaming
                    n_pf_inflight_hit = n_pf_inflight_hit + 1;
                    n_pf_used         = n_pf_used + 1;
                    w = i_wait(uline);
                    n_port_wait_i = n_port_wait_i + w;
                    i_vld[uline[IIB-1:0]] = 1'b1;
                    i_tag[uline[IIB-1:0]] = uline;
                    pf_mark[uline[IIB-1:0]] = 1'b0;
                    pf_v = 1'b0;
                    if (I_PF != 0) pf_issue(uline + 1, now_c + w);
                end else if (!uihit) begin
                    n_i_miss = n_i_miss + 1;
                    if (PORT) begin
                        w = i_wait(uline);
                        n_port_wait_i = n_port_wait_i + (w - I_P);
                        if ((PF_ABORT != 0) && pf_v) begin n_pf_abort = n_pf_abort + 1; pf_v = 1'b0; end
                        port_free = now_c + w;
                        if (pf_mark[uline[IIB-1:0]] && i_vld[uline[IIB-1:0]]) n_pf_unused = n_pf_unused + 1;
                        pf_mark[uline[IIB-1:0]] = 1'b0;
                        if ((I_PF != 0) && !pf_v) pf_issue(uline + 1, port_free);
                    end
                    pa_v[q]   = 1'b1;
                    pa_idx[q] = uline[IIB-1:0];
                    pa_ovl[q] = i_vld[uline[IIB-1:0]];
                    pa_otg[q] = i_tag[uline[IIB-1:0]];
                    i_vld[uline[IIB-1:0]] = 1'b1;
                    i_tag[uline[IIB-1:0]] = uline;
                end
                drawn_i[q] = pen(I_P);
            end else if (udside && D_EN != 0) begin
                if (q_write_i[q]) begin
                    n_d_wr = n_d_wr + 1;
                    stall = (backlog > (WB_DEPTH - 1) * WB_W) ? (backlog - (WB_DEPTH - 1) * WB_W) : 0;
                    n_wb_stall_cyc = n_wb_stall_cyc + stall;
                    backlog = backlog + WB_W;
                end else begin
                    n_d_rd = n_d_rd + 1;
                    if (!udhit) begin
                        n_d_miss = n_d_miss + 1;
                        if (PORT) begin
                            w = port_start(1'b0);
                            n_port_wait_d = n_port_wait_d + w;
                            if ((PF_ABORT != 0) && pf_v) begin n_pf_abort = n_pf_abort + 1; pf_v = 1'b0; end
                            port_free = now_c + w + backlog + D_P;
                        end
                        d_vld[uline[DIB-1:0]] = 1'b1;
                        d_tag[uline[DIB-1:0]] = uline;
                        backlog = 0;                    // drained before the fill
                    end
                end
                drawn_d[q] = pen(D_P);
            end
        end
    end
    now_c = now_c + 1;
end

assign busy_o = (backlog != 0) || (PORT && pf_v);

endmodule
