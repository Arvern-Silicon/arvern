//----------------------------------------------------------------------------
//          _    _           Family:    aRVern System IPs
//         / \__/ \          Test:      inst_fence_wbuf_drain
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Description: FENCE against the D-side write buffer (see the .s). With
//   cache_data_wbuf_empty_i low at random: a write-ordering FENCE never issues
//   while it is 0; fence r,r and PAUSE issue regardless (seen at least once).
//----------------------------------------------------------------------------

wire        fence_issue = dut.arv_decode_inst.id_instruction_request_o &
                          dut.arv_decode_inst.id_instruction_valid_i   &
                          dut.arv_decode_inst.id_opcode_fence;
wire [31:0] fence_word  = dut.arv_decode_inst.id_std_instruction;
wire        fence_pw    = fence_word[24] & (|fence_word[23:20]);
reg  [31:0] fence_last;
integer     n_pw, n_free_busy, n_viol;

initial begin n_pw = 0; n_free_busy = 0; n_viol = 0; fence_last = 32'h0; end

// count each fence once: on the cycle it leaves ID (request & valid), keyed by its word
always @(posedge dut_hclk)
   if (hresetn && fence_issue) begin
      if (fence_pw) begin
         n_pw = n_pw + 1;
         if (!wbuf_empty) begin
            n_viol = n_viol + 1;
            $display("ERROR: write-ordering FENCE 0x%08h issued while cache_data_wbuf_empty_i = 0 %t ns", fence_word, $time);
            error = error + 1;
         end
      end else if (!wbuf_empty)
         n_free_busy = n_free_busy + 1;
   end

initial
   begin
      @(posedge free_clk);
      @(posedge hresetn);
      wait(probes_cpu.x31 == 32'h11111111);
      wbuf_empty_rand_en = 1'b1;

      wait(probes_cpu.x31 == 32'hdeadbeef);
      wbuf_empty_rand_en = 1'b0;
      repeat(3) @(posedge free_clk);

      if (n_pw < 320) begin
         $display("ERROR: %0d write-ordering FENCE issues seen, expected at least 320 %t ns", n_pw, $time);
         error = error + 1;
      end
      if (n_free_busy == 0) begin
         $display("ERROR: fence r,r / PAUSE never issued with the buffer busy: they wait when they should not %t ns", $time);
         error = error + 1;
      end
      $display("INFO:  %0d write-ordering FENCE issues, %0d fence r,r / PAUSE issued with the buffer busy %t ns", n_pw, n_free_busy, $time);

      random_irq_enable = 0;
      repeat(20) @(posedge free_clk);
      stimulus_done = 1;
   end
