//----------------------------------------------------------------------------
//          _    _           Family:    aRVern
//         / \__/ \          Bench:     cache_port_arb
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Bench (ARV_TB_RC_SHARED): N cache_mem_nat models behind one memory port. A
// model may take a request only while no model serves one (busy_i), and one
// requester at a time, round-robin from the one after the last granted.
//----------------------------------------------------------------------------
module cache_port_arb #(
    parameter               N = 4
) (
    input  wire             clk_i,
    input  wire             rst_n_i,
    input  wire     [N-1:0] req_i,               // a request offered to model k
    input  wire     [N-1:0] busy_i,              // model k serves a request
    output reg      [N-1:0] gnt_o                // model k may take its request now
);

integer          last;
integer          k, j;
reg              found;

always @(*) begin
    gnt_o = {N{1'b0}};
    found = 1'b0;
    if (busy_i == {N{1'b0}})
        for (k = 1; k <= N; k = k + 1) begin
            j = (last + k) % N;
            if (req_i[j] && !found) begin gnt_o[j] = 1'b1; found = 1'b1; end
        end
end

always @(posedge clk_i or negedge rst_n_i) begin
    if (!rst_n_i) last <= N - 1;
    else for (k = 0; k < N; k = k + 1) if (gnt_o[k] && req_i[k]) last <= k;
end

endmodule
