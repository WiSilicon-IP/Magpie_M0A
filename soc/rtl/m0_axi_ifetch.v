// SPDX-License-Identifier: Apache-2.0
// Single-word instruction requests to a 32-bit, single-ID AXI4 read master.
// One outstanding bus transaction. Only complete, side-effect-free cache line
// regions may be enabled. Other addresses always use a single transfer.
module m0_axi_ifetch #(
  parameter integer ENABLE = 0,
  parameter integer LINE_BYTES = 16,
  parameter integer LINES = 1,
  parameter integer EARLY_RESTART = 1,
  parameter [15:0] REGION = 16'h0000,
  parameter integer CACHE_REGION2 = 0,
  parameter [15:0] REGION2 = 16'h8000,
  // Low KiB of REGION use single-word reads even when refill is enabled.
  parameter integer LOCAL_ROM_KB = 0,
  parameter integer SYNC_RAM = 0,
  parameter integer WRAP = 0,
  parameter integer WAYS = 1,
  parameter integer EXEC_KB = 64,
  parameter integer LINE_INVAL = 0
) (
  input wire clk, rst_n, flush_i,
  input wire [31:0] i_araddr,
  input wire i_arvalid, output wire i_arready,
  output wire [31:0] i_rdata, output wire [1:0] i_rresp,
  output wire i_rvalid, input wire i_rready,
  output wire [31:0] araddr, output wire [7:0] arlen,
  output wire arvalid, input wire arready,
  input wire [31:0] rdata, input wire [1:0] rresp,
  input wire rvalid, rlast, output wire rready,
  input wire inv_valid, input wire [13:0] inv_word
);
  generate
  if (LOCAL_ROM_KB < 0 || LOCAL_ROM_KB > 64 || EXEC_KB < 0 || EXEC_KB > 64) begin : g_bad_prefix
    invalid_local_rom_size invalid ();
  end
  if (ENABLE == 0 || (LOCAL_ROM_KB == 64 && CACHE_REGION2 == 0)) begin : g_bypass
    assign araddr = i_araddr;
    assign arlen = 0;
    assign arvalid = i_arvalid;
    assign i_arready = arready;
    assign i_rdata = rdata;
    assign i_rresp = rresp;
    assign i_rvalid = rvalid;
    assign rready = i_rready;
  end else begin : g_cache
    if ((LINE_BYTES != 16 && LINE_BYTES != 32) || LINES < 1 ||
        LINES > 128 || (WAYS != 1 && WAYS != 2) || LINES < WAYS || (LINES & (LINES-1)) != 0) begin : g_bad
      invalid_instruction_cache_geometry invalid ();
    end
    localparam integer WORDS = LINE_BYTES/4;
    localparam integer W = $clog2(WORDS);
    localparam integer I = $clog2(LINES);
    localparam integer IX = I == 0 ? 1 : I;
    localparam integer SETS = LINES / WAYS;
    localparam integer S = $clog2(SETS);
    localparam integer SX = S == 0 ? 1 : S;
    localparam integer T = W + 2 + S;
    localparam [7:0] LEN = LINE_BYTES == 16 ? 8'd3 : 8'd7;
    // Index uses the aligned line number. A single line has no index bits.
    wire [SX-1:0] set_idx = SETS == 1 ? 0 : i_araddr[W+2 +: SX];
    wire [IX-1:0] first = {{(IX-SX){1'b0}},set_idx};
    localparam integer HALF = LINES/2;
    localparam [IX-1:0] WAY_BIT = (WAYS == 2) ? HALF[IX-1:0] : {IX{1'b0}};
    wire [IX-1:0] second = first | WAY_BIT;
    wire [W-1:0] word_sel = i_araddr[W+1:2];
    // KiB boundaries align to both supported line sizes. No refill
    // may straddle the local / slow boundary.
    wire local_word;
    if (LOCAL_ROM_KB == 0) assign local_word = 1'b0;
    else assign local_word = {1'b0,i_araddr[15:10]} < LOCAL_ROM_KB[6:0];
    wire rom_refill = i_araddr[31:16] == REGION && !local_word;
    wire cacheable = rom_refill ||
                     (CACHE_REGION2 != 0 && i_araddr[31:16] == REGION2 &&
                      {1'b0,i_araddr[15:10]} < EXEC_KB[6:0]);
    reg [31:T] tags [0:LINES-1];
    reg [LINES*WORDS-1:0] valid;
    // Invalidate the matching SRAM line only, including a partial refill.
    wire invalidate = LINE_INVAL != 0 && CACHE_REGION2 != 0 && inv_valid;
    wire [31:0] inv_addr = {REGION2,inv_word,2'b0};
    wire [SX-1:0] inv_set = SETS == 1 ? 0 : inv_addr[W+2 +: SX];
    wire [IX-1:0] inv_first = {{(IX-SX){1'b0}},inv_set};
    wire [IX-1:0] inv_second = inv_first | WAY_BIT;
    wire inv0 = invalidate && tags[inv_first] == inv_addr[31:T];
    wire inv1 = invalidate && WAYS == 2 && tags[inv_second] == inv_addr[31:T];
    wire conflict = invalidate && inv_addr[31:W+2] == i_araddr[31:W+2];
    wire match0 = tags[first] == i_araddr[31:T];
    wire match1 = tags[second] == i_araddr[31:T];
    // Preserve the way of a partially valid line on a retry. Avoid
    // allocating duplicate tags after an errored speculative beat.
    wire [IX-1:0] idx;
    if (WAYS == 2) begin : g_ways
      reg [SETS-1:0] lru;
      wire v0 = |valid[first*WORDS +: WORDS];
      wire v1 = |valid[second*WORDS +: WORDS];
      wire use_second = (v1 && match1) || (v0 && !match0 && (!v1 || lru[set_idx]));
      assign idx = use_second ? second : first;
      always @(posedge clk) if (i_arvalid && i_arready && cacheable)
        lru[set_idx] <= !use_second;
    end else begin : g_direct
      assign idx = first;
    end
    wire [I+W-1:0] rd;
    if (LINES == 1) assign rd = word_sel;
    else assign rd = {idx,word_sel};
    wire hit = cacheable && valid[rd] && tags[idx] == i_araddr[31:T] && !flush_i && !conflict;

    // Single ID: a local request waits for any previous burst tail.
    // Once accepted, use the saved route even if the next PC changes.
    reg busy, local_pending, killed, demand;
    reg [I+W-1:0] base;
    reg [W-1:0] beat, wanted;
    reg held, held_hit;
    wire [31:0] hit_word;
    reg [31:0] saved_data;
    reg [1:0] saved_resp;
    wire [W-1:0] offset = WRAP != 0 ? wanted + beat : beat;
    wire [I+W-1:0] wr = base | {{I{1'b0}},offset};
    wire [IX-1:0] active;
    if (LINES == 1) assign active = 0;
    else assign active = base[I+W-1:W];
    wire kill_fill = (inv0 && inv_first == active) || (inv1 && inv_second == active);
    wire last_expected = &beat;
    wire selected = demand && offset == wanted;
    // An accepted miss always drains to RLAST. Deliver only the requested
    // word's RRESP. A bad speculative word is never installed.
    wire finish = demand && rlast;
    wire deliver = busy && rvalid && (finish || (EARLY_RESTART != 0 && selected));
    wire use_bus = selected;
    wire [1:0] resp = (rlast != last_expected) ? 2'b10 :
                      (use_bus ? rresp : saved_resp);
    assign i_rdata = local_pending ? rdata : (held_hit ? hit_word :
                     ((held || !use_bus) ? saved_data : rdata));
    assign i_rresp = local_pending ? rresp : (held ? saved_resp : resp);
    assign i_rvalid = local_pending ? rvalid : (held || deliver);
    assign rready = local_pending ? i_rready : busy;
    // No speculative address acceptance. During a refill, either service
    // a valid word or stall until the word arrives / the AXI slot is free.
    wire available = !held && !demand && !local_pending;
    assign i_arready = available && (hit || (!busy && arready));
    assign arvalid = available && i_arvalid && !hit && !busy;
    assign araddr = cacheable && WRAP == 0 ? {i_araddr[31:W+2],{(W+2){1'b0}}} : i_araddr;
    assign arlen = cacheable ? LEN : 8'd0;
    wire addr_fire = arvalid && arready;
    wire launch = addr_fire && cacheable;
    wire store = busy && rvalid && !killed && !flush_i && !kill_fill &&
                 rresp == 0 && (rlast == last_expected);

    // The registered hit response is the SRAM Q itself. Hold the read port
    // idle on CPU backpressure; the independent refill port may keep writing.
    wire hit_fire = i_arvalid && i_arready && hit;
    if (SYNC_RAM != 0) begin : g_sync
      m0_icache_ram #(.AW(I+W)) ram (
        .clk(clk), .we(store), .wa(wr), .wd(rdata),
        .re(hit_fire), .ra(rd), .q(hit_word));
    end else begin : g_async
      reg [31:0] data [0:LINES*WORDS-1];
      reg [31:0] hit_q;
      always @(posedge clk) begin
        if (store) data[wr] <= rdata;
        if (hit_fire) hit_q <= data[rd];
      end
      assign hit_word = hit_q;
    end
    always @(posedge clk) if (launch) tags[idx] <= i_araddr[31:T];
    always @(posedge clk or negedge rst_n) begin
      if (!rst_n) begin
        busy <= 0;
        local_pending <= 0;
        demand <= 0;
        killed <= 0;
        held <= 0;
        held_hit <= 0;
        valid <= 0;
        base <= 0;
        beat <= 0;
        wanted <= 0;
        saved_resp <= 0;
        saved_data <= 0;
      end else begin
        if (addr_fire && !cacheable) local_pending <= 1;
        if (local_pending && rvalid && i_rready) local_pending <= 0;
        if (held && i_rready) begin held <= 0; held_hit <= 0; end
        if (hit_fire) begin
          held <= 1;
          held_hit <= 1;
          saved_resp <= 0;
        end
        if (launch) begin
          busy <= 1;
          demand <= 1;
          killed <= 0;
          beat <= 0;
          wanted <= word_sel;
          base <= (rd >> W) << W;
          valid[idx*WORDS +: WORDS] <= 0;
        end
        if (busy && rvalid) begin
          if (selected) begin
            saved_data <= rdata;
            saved_resp <= resp;
          end
          if (deliver) begin
            held <= !i_rready;
            demand <= 0;
            saved_resp <= resp;
          end
          if (store) valid[wr] <= 1;
          if (rlast) busy <= 0;
          else if (!last_expected) beat <= beat + 1'b1;
          else killed <= 1;
        end
        if (inv0) valid[inv_first*WORDS +: WORDS] <= 0;
        if (inv1) valid[inv_second*WORDS +: WORDS] <= 0;
        if (busy && kill_fill) killed <= 1;
        // Discard the tail of a stale refill without cancelling an accepted
        // transfer or changing a response already presented to the core.
        if (flush_i) begin
          valid <= 0;
          killed <= 1;
        end
      end
    end
  end endgenerate
endmodule

// 1R1W synchronous data array. Tag and per-word validity stay outside.
// A hit is always to a previously valid word, never to the word being filled.
// Bind a site-local dual-port cell via M0A_SRAM_CELL and M0A_SRAM_AW.
// No technology identifiers or library files are part of the RTL.
module m0_icache_ram #(parameter integer AW = 8) (
  input wire clk, we, re,
  input wire [AW-1:0] wa, ra,
  input wire [31:0] wd,
  output wire [31:0] q
);
`ifdef M0A_SRAM_CELL
  generate if (AW != `M0A_SRAM_AW) begin : g_width_error
    wrong_icache_sram_geometry invalid ();
  end endgenerate
  wire [31:0] unused_qa;
  `M0A_SRAM_CELL bank (
    .CLKA(clk), .CEBA(!we), .WEBA(1'b0), .AA(wa), .DA(wd), .BWEBA(32'b0), .QA(unused_qa),
    .CLKB(clk), .CEBB(!re), .WEBB(1'b1), .AB(ra), .DB(32'b0), .BWEBB(32'hffffffff), .QB(q),
    .SLP(1'b0), .SD(1'b0), .WTSEL(2'b01), .RTSEL(2'b01), .VG(1'b1), .VS(1'b1), .AWT(1'b0));
`else
  reg [31:0] words [0:(1<<AW)-1];
  reg [31:0] read_q;
  always @(posedge clk) begin
    if (we) words[wa] <= wd;
    if (re) read_q <= words[ra];
  end
  assign q = read_q;
`endif
endmodule
