// SPDX-License-Identifier: Apache-2.0
// Rising-edge samples for the M0A fetch diagrams. Single outstanding ROM.
module fetch_case #(parameter string NAME="tiny", parameter integer N=128, MODE=0,
    parameter bit TINY=0, BURST=0, WRAP=0, CONFLICT=0, RVC=0, STALL=0, SRAM=0)
    (input logic clk, rst_n);
  localparam logic [31:0] BASE = SRAM ? 32'h80000000 : 0;
  wire [31:0] ia, idata, araddr;
  wire [7:0] arlen;
  wire [1:0] resp;
  wire iv, ir, rv, rr, arvalid, rready, fence;
  bit rvalid;
  logic [31:0] word_addr, data;
  logic [7:0] left;
  integer cycle;
  wire ready = !(STALL && (cycle == 11 || cycle == 12));
  wire last = rvalid && left == 0;
  rv32i #(.RESET_PC(BASE+16), .ZICSR(1), .M_EXT(1), .DEBUG_STD(1), .FAST_IRQ(1), .RNMI(1), .C_EXT(1), .MISALIGN(1), .ZIFENCEI(1),
      .FETCH_EARLY(TINY ? 1 : 2), .LSU_EARLY(TINY ? 0 : 1), .ROM_FAST(1),
      .MUL_CYCLES(2), .DIV_EARLY(0), .RF_LATCH(1), .IBUF(TINY ? 0 : 1),
      .IBUF_ENTRIES(N), .IBUF_LATCH(1), .IBUF_MODE(MODE), .IBUF_COMPACT(1),
      .IBUF_SUPPRESS(1), .IBUF_SRAM_KB(SRAM ? 40 : 0)) cpu (
    .clk, .rst_n, .i_araddr(ia), .i_arvalid(iv), .i_arready(ir), .fence_i_o(fence),
    .i_rdata(idata), .i_rresp(resp), .i_rvalid(rv), .i_rready(rr),
    .d_arready(1'b0), .d_rdata(0), .d_rresp(2'b0), .d_rvalid(1'b0),
    .d_awready(1'b0), .d_wready(1'b0), .d_bresp(2'b0), .d_bvalid(1'b0),
    .dm_halt_req_i(1'b0), .dm_resume_req_i(1'b0), .dm_acc_en_i(1'b0),
    .dm_acc_write_i(1'b0), .dm_acc_regno_i(16'b0), .dm_acc_wdata_i(0),
    .irq_m_soft_i(1'b0), .irq_m_timer_i(1'b0), .irq_m_ext_i(1'b0),
    .irq_fast_i(15'b0), .irq_nm_i(1'b0));
  wire fill, victim;
  wire [7:0] row;
  if (!TINY) begin
    assign fill = cpu.u_ifu.g_ibuf.fill;
    assign row = 8'(cpu.u_ifu.g_ibuf.wr);
    assign victim = cpu.ibuf_hit && cpu.u_ifu.g_ibuf.victim_hit;
  end else begin
    assign fill = 0;
    assign row = 0;
    assign victim = 0;
  end
  m0_axi_ifetch #(.ENABLE((BURST || SRAM) ? 1 : 0), .LINE_BYTES(32), .LINES(32),
      .WAYS(2), .SYNC_RAM(1), .WRAP(WRAP ? 1 : 0), .EARLY_RESTART(1)) bridge (
    .clk, .rst_n, .flush_i(fence), .inv_valid(1'b0), .inv_word(14'b0),
    .i_araddr(ia), .i_arvalid(iv), .i_arready(ir), .i_rvalid(rv),
    .i_rready(rr), .i_rdata(idata), .i_rresp(resp),
    .araddr, .arlen, .arvalid, .arready(ready), .rdata(data),
    .rresp(2'b0), .rvalid, .rlast(last), .rready);
  always_comb begin
    data = 32'h00000013;
    if (CONFLICT) begin
      case (word_addr)
        16: data = 32'h1000006f;  // JAL +256
        272: data = 32'hf0dff06f; // JAL -244
        28: data = 32'hff5ff06f;  // JAL -12
        default: data = 32'h00000013;
      endcase
    end
    else if (RVC) begin
      case (word_addr)
        16: data = 32'h00010001; // two C.NOPs
        20: data = 32'h0000100f; // FENCE.I
        24: data = 32'hff9ff06f; // JAL -8
        default: data = 32'h00000013;
      endcase
    end else if (!BURST) begin
      case (word_addr-BASE)
        16: data = 32'h00300213; // x4 = 3
        20: data = 32'hfff20213; // ADDI x4,x4,-1
        24: data = 32'hfe021ee3; // BNE x4,x0,-4
        default: data = 32'h00000013;
      endcase
    end else if (word_addr == 24) data = 32'hff9ff06f; // JAL -8
  end
  assert property (@(posedge clk) iv && !ir |=> iv && $stable(ia));
  always @(posedge clk) if (rst_n) begin
    cycle <= cycle + 1;
    if (arvalid && ready) begin
      assert (!rvalid && arlen == (BURST ? 7 : 0));
      word_addr <= araddr;
      left <= arlen;
      rvalid <= 1;
    end else if (rvalid && rready) begin
      if (last) rvalid <= 0;
      else begin
        left <= left - 1;
        word_addr[4:0] <= word_addr[4:0] + 5'd4;
      end
    end
    assert (!(cpu.ibuf_hit && iv));
    $display("FETCH,%s,%0d,%0d,%h,%h,%b,%b,%0d,%b,%b,%b,%b,%h,%b,%b,%b,%h,%b,%h,%b,%b,%b",
        NAME, cycle, cpu.state_q, cpu.pc_q, cpu.ir_q, cpu.ibuf_hit, fill, row, victim,
        cpu.early_cexec, iv, ir, ia, rv, rr, arvalid, araddr, rvalid, word_addr,
        last, fence, cpu.early_tgt);
  end
endmodule

module tb_m0a_fetch;
  bit clk, rst_n;
  always #5 clk = !clk;
  initial begin
    repeat (3) @(negedge clk);
    rst_n = 1;
    repeat (22) @(negedge clk);
    $finish;
  end
  fetch_case #(.TINY(1)) tiny_cpu (.*);
  fetch_case #(.NAME("small")) small_cpu (.*);
  fetch_case #(.NAME("balanced"), .MODE(2), .CONFLICT(1)) balanced_cpu (.*);
  fetch_case #(.NAME("direct"), .CONFLICT(1)) direct_cpu (.*);
  fetch_case #(.NAME("xor"), .MODE(1), .CONFLICT(1)) xor_cpu (.*);
  fetch_case #(.NAME("victim"), .MODE(4), .CONFLICT(1)) victim_cpu (.*);
  fetch_case #(.NAME("performance"), .MODE(2), .N(256), .STALL(1)) perf_cpu (.*);
  fetch_case #(.NAME("sram"), .N(256), .SRAM(1)) sram_cpu (.*);
  fetch_case #(.NAME("rvc"), .MODE(2), .RVC(1)) rvc_cpu (.*);
  fetch_case #(.NAME("wrap"), .MODE(2), .N(256), .BURST(1), .WRAP(1)) wrap_cpu (.*);
  fetch_case #(.NAME("incr"), .MODE(2), .N(256), .BURST(1)) incr_cpu (.*);
endmodule
