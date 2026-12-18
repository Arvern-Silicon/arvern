//----------------------------------------------------------------------------
//          _    _           Family:    aRVern
//         / \__/ \          Bench:     cache_front
//        /   /\   \         --------------------------------------------
//    ===/   /=========      Copyright: (c) 2026, aRVern-dev
//      /   / RV \   \       Contact:   arvernsilicon@gmail.com
//     /___/______\___\      GitHub:    https://github.com/Arvern-Silicon
//
// SPDX-License-Identifier: BSD-3-Clause
// Full license text is available in the LICENSE file at the repository root.
//----------------------------------------------------------------------------
// Bench (ARV_TB_REAL_CACHE): the real arv_icache and arv_dcache in front of
// one bench memory (ROM or executable SRAM). The fabric port's transfers are
// split by HMASTER: the core's fetches (4'h0) go to the I-cache, the data port
// and the debugger (HMASTER[0] = 1) to the D-cache. Each cache's memory port
// goes to a cache_mem_nat model on the parent's word array. After every hart
// reset APB writes enable each cache (CTRL.EN) and set each FEAT as the
// ARV_TB_RC_* defines ask. Cache configuration: ARV_TB_RC_* defines (_FS / _PY
// / _DP: the D-cache's streaming fills (FEAT.FS_EN), park yield (FEAT.PY_EN) and PREFETCH;
// _IFS / _PF: the I-cache's streaming fills and PREFETCH; each enabled in FEAT;
// _MT / _MT_N / _DREG / _DMT / _DMT_N: the hit modes ("REG", with micro-tags for
// _MT / _DMT); _WB: write-back (WRITE_BACK = 1, CTRL.WB set); _LAT / _BEAT: the memory port's
// first-word latency and word interval). port_gnt_i gates each model's request
// (all 1: two independent ports; ARV_TB_RC_SHARED: one port for every cache of
// the bench, cache_port_arb).
//----------------------------------------------------------------------------
`ifndef ARV_TB_RC_I_KB
 `define ARV_TB_RC_I_KB 4
`endif
`ifndef ARV_TB_RC_D_KB
 `define ARV_TB_RC_D_KB 4
`endif
`ifndef ARV_TB_RC_WAYS
 `define ARV_TB_RC_WAYS 1
`endif
`ifndef ARV_TB_RC_LW
 `define ARV_TB_RC_LW 8
`endif
`ifndef ARV_TB_RC_LAT
 `define ARV_TB_RC_LAT 6
`endif
`ifndef ARV_TB_RC_BEAT
 `define ARV_TB_RC_BEAT 1
`endif
`ifndef ARV_TB_RC_PF
 `define ARV_TB_RC_PF 0
`endif
`ifndef ARV_TB_RC_FS
 `define ARV_TB_RC_FS 1
`endif
`ifndef ARV_TB_RC_IFS
 `define ARV_TB_RC_IFS 1
`endif
`ifndef ARV_TB_RC_PY
 `define ARV_TB_RC_PY 1
`endif
`ifndef ARV_TB_RC_DP
 `define ARV_TB_RC_DP 0
`endif
`ifndef ARV_TB_RC_MT_N
 `define ARV_TB_RC_MT_N 8
`endif
`ifndef ARV_TB_RC_DMT_N
 `define ARV_TB_RC_DMT_N 8
`endif
`ifdef ARV_TB_RC_MT
 `define ARV_TB_RC_HIT_MODE "REG"
 `define ARV_TB_RC_I_MTN `ARV_TB_RC_MT_N
`else
 `define ARV_TB_RC_HIT_MODE "LATE"
 `define ARV_TB_RC_I_MTN 0
`endif
`ifdef ARV_TB_RC_DMT
 `define ARV_TB_RC_D_HIT_MODE "REG"
 `define ARV_TB_RC_D_MTN `ARV_TB_RC_DMT_N
`elsif ARV_TB_RC_DREG
 `define ARV_TB_RC_D_HIT_MODE "REG"
 `define ARV_TB_RC_D_MTN 0
`else
 `define ARV_TB_RC_D_HIT_MODE "LATE"
 `define ARV_TB_RC_D_MTN 0
`endif
`ifdef ARV_TB_RC_WB
 `define ARV_TB_RC_WBK 1
`else
 `define ARV_TB_RC_WBK 0
`endif

module cache_front #(
    parameter               IW = 12                      // array index width (words of the memory)
) (
    input  wire             hclk_i,                      // free-running clock
    input  wire             hresetn_i,                   // hart / system reset
    input  wire             porn_i,                      // power-on reset
    output wire             hclk_en_o,

    input  wire             hsel_i,
    input  wire      [31:0] haddr_i,
    input  wire       [1:0] htrans_i,
    input  wire       [2:0] hsize_i,
    input  wire             hwrite_i,
    input  wire       [3:0] hprot_i,
    input  wire       [3:0] hmaster_i,
    input  wire      [31:0] hwdata_i,
    input  wire             hready_i,
    output wire             hreadyout_o,
    output wire      [31:0] hrdata_o,
    output wire             hresp_o,

    input  wire             discard_i,
    input  wire             inval_i,
    input  wire             clean_req_i,
    input  wire             wfi_clean_i,
    output wire             clean_ack_o,
    output wire             wbuf_empty_o,

    output wire    [IW-1:0] i_ra_o,
    input  wire      [31:0] i_rd_i,
    output wire    [IW-1:0] d_ra_o,
    input  wire      [31:0] d_rd_i,
    output wire             d_we_o,
    output wire    [IW-1:0] d_wa_o,
    output wire      [31:0] d_wd_o,
    output wire       [3:0] d_ws_o,

    output wire       [1:0] port_req_o,                  // {D, I}: a request offered to the memory model
    output wire       [1:0] port_busy_o,                 // {D, I}: the model serves a request
    input  wire       [1:0] port_gnt_i                   // {D, I}: the model may take a request (shared-port arbiter)
);

// split by HMASTER; the data-phase owner keeps the response
wire       is_i    = (hmaster_i == 4'h0);
wire       i_hsel  = hsel_i &  is_i;
wire       d_hsel  = hsel_i & ~is_i;
reg  [1:0] owner;                                        // 0 none, 1 I, 2 D
always @(posedge hclk_i or negedge hresetn_i)
    if (!hresetn_i)    owner <= 2'd0;
    else if (hready_i) owner <= (hsel_i & htrans_i[1]) ? (is_i ? 2'd1 : 2'd2) : 2'd0;

wire        i_hro, d_hro, i_hresp, d_hresp;
wire [31:0] i_hrd, d_hrd;
assign hreadyout_o = (owner == 2'd1) ? i_hro   : (owner == 2'd2) ? d_hro   : 1'b1;
assign hrdata_o    = (owner == 2'd1) ? i_hrd   : (owner == 2'd2) ? d_hrd   : 32'h0;
assign hresp_o     = (owner == 2'd1) ? i_hresp : (owner == 2'd2) ? d_hresp : 1'b0;

// APB: enable each cache after every hart reset and set each FEAT
reg  [3:0] apb_st;
// (I CTRL in states 1-2, D CTRL in 3-4, D FEAT in 5-6, I FEAT in 7-8, done in 9)
wire       psel    = (apb_st != 4'd0) && (apb_st != 4'd9);
wire       penable = (apb_st == 4'd2) || (apb_st == 4'd4) || (apb_st == 4'd6) || (apb_st == 4'd8);
wire       p_feat  = (apb_st >= 4'd5) && (apb_st <= 4'd8);
wire       p_i     = (apb_st == 4'd1) || (apb_st == 4'd2) || (apb_st == 4'd7) || (apb_st == 4'd8);
always @(posedge hclk_i or negedge hresetn_i)
    if (!hresetn_i)          apb_st <= 4'd0;
    else if (apb_st != 4'd9) apb_st <= apb_st + 4'd1;
wire [31:0] i_ctrl = 32'h1;
wire [31:0] i_feat = {29'h0, (`ARV_TB_RC_PF != 0), 1'b0, (`ARV_TB_RC_IFS != 0)};
wire [31:0] d_feat = {29'h0, (`ARV_TB_RC_DP != 0), (`ARV_TB_RC_PY != 0), (`ARV_TB_RC_FS != 0)};
`ifdef ARV_TB_RC_WB
wire [31:0] d_ctrl = 32'h5;                             // EN, WB
`else
wire [31:0] d_ctrl = 32'h1;
`endif

wire        i_snoop_v;
wire [31:0] i_snoop_a;
wire        i_mreq_v, i_mreq_r, i_mreq_w, i_mreq_wrap, i_mwv, i_mwr, i_mrv, i_mrl, i_mre, i_mtr;
wire [29:0] i_mreq_a;
wire  [4:0] i_mreq_l;
wire [31:0] i_mwd, i_mrd;
wire  [3:0] i_mws;
wire        d_mreq_v, d_mreq_r, d_mreq_w, d_mreq_wrap, d_mwv, d_mwr, d_mrv, d_mrl, d_mre, d_mtr;
wire [29:0] d_mreq_a;
wire  [4:0] d_mreq_l;
wire [31:0] d_mwd, d_mrd;
wire  [3:0] d_mws;
wire        i_hen, d_hen;
wire [31:0] i_prd, d_prd;
wire        i_prdy, d_prdy, i_perr, d_perr, i_hpm, d_hpm, d_late;

localparam integer IC_AW = $clog2((`ARV_TB_RC_I_KB * 256) / (`ARV_TB_RC_LW * `ARV_TB_RC_WAYS));
localparam integer IC_TW = 32 - IC_AW - $clog2(`ARV_TB_RC_LW) - 2;
localparam integer IC_DW = IC_AW + $clog2(`ARV_TB_RC_LW);
wire        [`ARV_TB_RC_WAYS-1:0] ic_ten, ic_den;
wire        [`ARV_TB_RC_WAYS-1:0] ic_twe;
wire               [IC_AW-1:0] ic_ta;
wire               [IC_TW-1:0] ic_twd;
wire [`ARV_TB_RC_WAYS*IC_TW-1:0] ic_trd;
wire      [`ARV_TB_RC_WAYS*4-1:0] ic_dwe;
wire               [IC_DW-1:0] ic_da;
wire                     [31:0] ic_dwd;
wire     [`ARV_TB_RC_WAYS*32-1:0] ic_drd;
arv_cache_ram #(.WAYS(`ARV_TB_RC_WAYS), .TAG_W(IC_TW), .SET_AW(IC_AW), .DATA_AW(IC_DW)) u_icram (
    .clk_i (hclk_i), .tag_en_i (ic_ten), .tag_we_i (ic_twe), .tag_addr_i (ic_ta), .tag_wdata_i (ic_twd),
    .tag_rdata_o (ic_trd), .data_en_i (ic_den), .data_we_i (ic_dwe), .data_addr_i (ic_da),
    .data_wdata_i (ic_dwd), .data_rdata_o (ic_drd)
);

localparam integer DC_AW = $clog2((`ARV_TB_RC_D_KB * 256) / (`ARV_TB_RC_LW * `ARV_TB_RC_WAYS));
localparam integer DC_TW = 32 - DC_AW - $clog2(`ARV_TB_RC_LW) - 2;
localparam integer DC_DW = DC_AW + $clog2(`ARV_TB_RC_LW);
wire        [`ARV_TB_RC_WAYS-1:0] dc_ten, dc_den;
wire        [`ARV_TB_RC_WAYS-1:0] dc_twe;
wire               [DC_AW-1:0] dc_ta;
wire               [DC_TW-1:0] dc_twd;
wire [`ARV_TB_RC_WAYS*DC_TW-1:0] dc_trd;
wire      [`ARV_TB_RC_WAYS*4-1:0] dc_dwe;
wire               [DC_DW-1:0] dc_da;
wire                     [31:0] dc_dwd;
wire     [`ARV_TB_RC_WAYS*32-1:0] dc_drd;
arv_cache_ram #(.WAYS(`ARV_TB_RC_WAYS), .TAG_W(DC_TW), .SET_AW(DC_AW), .DATA_AW(DC_DW)) u_dcram (
    .clk_i (hclk_i), .tag_en_i (dc_ten), .tag_we_i (dc_twe), .tag_addr_i (dc_ta), .tag_wdata_i (dc_twd),
    .tag_rdata_o (dc_trd), .data_en_i (dc_den), .data_we_i (dc_dwe), .data_addr_i (dc_da),
    .data_wdata_i (dc_dwd), .data_rdata_o (dc_drd)
);

arv_icache #(
    .SIZE_KB      (`ARV_TB_RC_I_KB),
    .HIT_MODE     (`ARV_TB_RC_HIT_MODE),
    .MICROTAG_N   (`ARV_TB_RC_I_MTN),
    .PREFETCH     (`ARV_TB_RC_PF),
    .WAYS         (`ARV_TB_RC_WAYS),
    .LINE_WORDS   (`ARV_TB_RC_LW)
) u_icache (
    .hclk_i (hclk_i), .hrst_n_i (hresetn_i), .porst_n_i (porn_i), .hclk_en_o (i_hen),
    .hsel_i (i_hsel), .haddr_i (haddr_i), .htrans_i (htrans_i), .hsize_i (hsize_i), .hwrite_i (hwrite_i),
    .hprot_i (hprot_i), .hmaster_i (hmaster_i), .hwdata_i (hwdata_i), .hready_i (hready_i),
    .hreadyout_o (i_hro), .hrdata_o (i_hrd), .hresp_o (i_hresp),
    .mreq_valid_o (i_mreq_v), .mreq_ready_i (i_mreq_r), .mreq_addr_o (i_mreq_a), .mreq_len_o (i_mreq_l),
    .mreq_write_o (i_mreq_w), .mreq_wrap_o (i_mreq_wrap), .mwvalid_o (i_mwv), .mwready_i (i_mwr),
    .mwdata_o (i_mwd), .mwstrb_o (i_mws), .mrvalid_i (i_mrv), .mrdata_i (i_mrd), .mrlast_i (i_mrl), .mrerr_i (i_mre), .mrtrunc_o (i_mtr),
    .tag_en_o (ic_ten), .tag_we_o (ic_twe), .tag_addr_o (ic_ta), .tag_wdata_o (ic_twd), .tag_rdata_i (ic_trd),
    .data_en_o (ic_den), .data_we_o (ic_dwe), .data_addr_o (ic_da), .data_wdata_o (ic_dwd), .data_rdata_i (ic_drd),
    .psel_i (psel & p_i), .penable_i (penable & p_i), .paddr_i (p_feat ? 8'h30 : 8'h00), .pwrite_i (1'b1), .pwdata_i (p_feat ? i_feat : i_ctrl),
    .pstrb_i (4'hf), .pprot_i (3'b001), .psmode_i (1'b0), .pready_o (i_prdy), .prdata_o (i_prd), .pslverr_o (i_perr),
    .cache_inst_discard_i (discard_i), .cache_inst_inval_i (inval_i),
    .snoop_valid_i (i_snoop_v), .snoop_addr_i (i_snoop_a),
    .hpm_event_o (i_hpm)
);

arv_dcache #(
    .SIZE_KB      (`ARV_TB_RC_D_KB),
    .HIT_MODE     (`ARV_TB_RC_D_HIT_MODE),
    .MICROTAG_N   (`ARV_TB_RC_D_MTN),
    .WRITE_BACK   (`ARV_TB_RC_WBK),
    .WAYS         (`ARV_TB_RC_WAYS),
    .LINE_WORDS   (`ARV_TB_RC_LW),
    .PREFETCH     (`ARV_TB_RC_DP)
) u_dcache (
    .hclk_i (hclk_i), .hrst_n_i (hresetn_i), .porst_n_i (porn_i), .hclk_en_o (d_hen),
    .hsel_i (d_hsel), .haddr_i (haddr_i), .htrans_i (htrans_i), .hsize_i (hsize_i), .hwrite_i (hwrite_i),
    .hprot_i (hprot_i), .hmaster_i (hmaster_i), .hwdata_i (hwdata_i), .hready_i (hready_i),
    .hreadyout_o (d_hro), .hrdata_o (d_hrd), .hresp_o (d_hresp),
    .mreq_valid_o (d_mreq_v), .mreq_ready_i (d_mreq_r), .mreq_addr_o (d_mreq_a), .mreq_len_o (d_mreq_l),
    .mreq_write_o (d_mreq_w), .mreq_wrap_o (d_mreq_wrap), .mwvalid_o (d_mwv), .mwready_i (d_mwr),
    .mwdata_o (d_mwd), .mwstrb_o (d_mws), .mrvalid_i (d_mrv), .mrdata_i (d_mrd), .mrlast_i (d_mrl), .mrerr_i (d_mre), .mrtrunc_o (d_mtr),
    .tag_en_o (dc_ten), .tag_we_o (dc_twe), .tag_addr_o (dc_ta), .tag_wdata_o (dc_twd), .tag_rdata_i (dc_trd),
    .data_en_o (dc_den), .data_we_o (dc_dwe), .data_addr_o (dc_da), .data_wdata_o (dc_dwd), .data_rdata_i (dc_drd),
    .psel_i (psel & ~p_i), .penable_i (penable & ~p_i), .paddr_i (p_feat ? 8'h30 : 8'h00), .pwrite_i (1'b1), .pwdata_i (p_feat ? d_feat : d_ctrl),
    .pstrb_i (4'hf), .pprot_i (3'b001), .psmode_i (1'b0), .pready_o (d_prdy), .prdata_o (d_prd), .pslverr_o (d_perr),
    .wbuf_empty_o (wbuf_empty_o), .snoop_valid_o (i_snoop_v), .snoop_addr_o (i_snoop_a), .late_err_o (d_late),
    .clean_req_i (clean_req_i), .clean_ack_o (clean_ack_o), .wfi_clean_i (wfi_clean_i),
    .hpm_event_o (d_hpm)
);

cache_mem_nat #(.AW(30), .IW(IW), .LAT(`ARV_TB_RC_LAT), .BEAT(`ARV_TB_RC_BEAT)) u_i_mem (
    .clk_i (hclk_i), .rst_n_i (porn_i),
    .req_valid_i (i_mreq_v & port_gnt_i[0]), .req_ready_o (i_mreq_r), .req_addr_i (i_mreq_a), .req_len_i (i_mreq_l),
    .req_write_i (i_mreq_w), .req_wrap_i (i_mreq_wrap), .wvalid_i (i_mwv), .wready_o (i_mwr),
    .wdata_i (i_mwd), .wstrb_i (i_mws), .rvalid_o (i_mrv), .rdata_o (i_mrd), .rlast_o (i_mrl), .rerr_o (i_mre), .busy_o (port_busy_o[0]), .rtrunc_i (i_mtr),
    .arr_ra_o (i_ra_o), .arr_rd_i (i_rd_i), .arr_we_o (), .arr_wa_o (), .arr_wd_o (), .arr_ws_o ()
);

cache_mem_nat #(.AW(30), .IW(IW), .LAT(`ARV_TB_RC_LAT), .BEAT(`ARV_TB_RC_BEAT)) u_d_mem (
    .clk_i (hclk_i), .rst_n_i (porn_i),
    .req_valid_i (d_mreq_v & port_gnt_i[1]), .req_ready_o (d_mreq_r), .req_addr_i (d_mreq_a), .req_len_i (d_mreq_l),
    .req_write_i (d_mreq_w), .req_wrap_i (d_mreq_wrap), .wvalid_i (d_mwv), .wready_o (d_mwr),
    .wdata_i (d_mwd), .wstrb_i (d_mws), .rvalid_o (d_mrv), .rdata_o (d_mrd), .rlast_o (d_mrl), .rerr_o (d_mre), .busy_o (port_busy_o[1]), .rtrunc_i (d_mtr),
    .arr_ra_o (d_ra_o), .arr_rd_i (d_rd_i), .arr_we_o (d_we_o), .arr_wa_o (d_wa_o), .arr_wd_o (d_wd_o), .arr_ws_o (d_ws_o)
);

assign port_req_o = {d_mreq_v, i_mreq_v};
assign hclk_en_o = i_hen | d_hen | (apb_st != 3'd7);

// The caches' behavioural RAMs start with zeros, as a technology RAM starts with
// some value: while a fill waits, the I-cache's HRDATA is the RAM output, which
// the core may decode (it is not used), and an X there would spread through it.
localparam integer I_WORDS = (`ARV_TB_RC_I_KB * 256) / `ARV_TB_RC_WAYS;
localparam integer D_WORDS = (`ARV_TB_RC_D_KB * 256) / `ARV_TB_RC_WAYS;
genvar gz;
generate
for (gz = 0; gz < `ARV_TB_RC_WAYS; gz = gz + 1) begin : g_ram_zero
    integer k;
    initial begin
        for (k = 0; k < I_WORDS; k = k + 1) u_icram.g_way[gz].data_mem[k] = 32'h0;
        for (k = 0; k < D_WORDS; k = k + 1) u_dcram.g_way[gz].data_mem[k] = 32'h0;
        u_icram.g_way[gz].data_q = 32'h0;
        u_dcram.g_way[gz].data_q = 32'h0;
    end
end
endgenerate

endmodule
