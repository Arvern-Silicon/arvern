//----------------------------------------------------------------------------
//          _    _           Family:    aRVern System IPs
//         / \__/ \          Test:      inst_discard_arbitration
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Description: discard notice against data-port traffic (see the .s). Random
//   wait states on ROM and SRAM_X stretch both kinds of data phase so they
//   overlap; each sum is 16 passes over the 16-word table = 0x88888880.
//----------------------------------------------------------------------------

integer n_disc;
initial n_disc = 0;
always @(posedge dut_hclk) if (hresetn && cache_inst_discard && inst_hready) n_disc = n_disc + 1;

initial
   begin
      @(posedge free_clk);
      @(posedge hresetn);

      wait(probes_cpu.x31 == 32'h11111111);
      @(negedge free_clk);
      s_rom_number_ws       = 4;
      s_rom_random_ws_en    = 1;
      s_sram_x_number_ws    = 4;
      s_sram_x_random_ws_en = 1;

      wait(probes_cpu.x31 == 32'hdeadbeef || probes_cpu.x31 == 32'hbadbad00);
      repeat(3) @(posedge free_clk);
      if (probes_cpu.x31 == 32'hbadbad00) begin
         $display("ERROR: a never-taken branch was taken (wrong load data) %t ns", $time);
         error = error + 1;
      end

      check_cpu_reg(22, 32'h88888880);   // run 1 (ROM code): ROM loads
      check_cpu_reg(23, 32'h88888880);   //                   SRAM_X loads
      check_cpu_reg(24, 32'h88888880);   // run 2 (SRAM_X code): ROM loads
      check_cpu_reg(25, 32'h88888880);   //                      SRAM_X loads

      if (CACHE_IF_EN != 0 && n_disc < 100) begin
         $display("ERROR: only %0d discarded fetches: the test no longer exercises the notice %t ns", n_disc, $time);
         error = error + 1;
      end
      else
         $display("INFO:  %0d discarded fetch data phases %t ns", n_disc, $time);

      random_irq_enable = 0;
      repeat(20) @(posedge free_clk);
      stimulus_done = 1;
   end
