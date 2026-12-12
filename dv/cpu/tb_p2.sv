// SPDX-License-Identifier: Apache-2.0
module probe #(parameter integer MODE=0, LATCH=0, SUPPRESS=0) (input bit clk, output bit done);
  `include "rv32_defs.vh"
  bit rst_n, flush;
  bit [2:0] state;
  bit [31:0] pc, insn, lookup;
  wire hit;
  wire [31:0] result;
  rv32_ifu #(.C_EXT(1), .FETCH_EARLY(2), .ROM_FAST(1), .IBUF(1),
      .IBUF_ENTRIES(128), .IBUF_LATCH(LATCH), .IBUF_MODE(MODE), .IBUF_COMPACT(1), .IBUF_SUPPRESS(SUPPRESS), .IBUF_SRAM_KB(4))
    dut (.clk, .rst_n, .state_q(state), .pc_q(pc), .ir_q(insn), .zc_flush(flush),
         .in_debug(1'b0), .ex_trap(1'b0), .early_seq(1'b0), .early_tgt(1'b1),
         .tgt_sel(1'b1), .pc_imm(lookup), .ibuf_hit(hit), .ibuf_ir(result),
         .i_rdata(32'h0085), .i_rresp(2'b0), .i_rvalid(1'b1));

  // Addresses differ only in the upper tag of a 128-entry direct map.
  task automatic fill(input int n);
    @(negedge clk);
    pc = n << 8;
    insn = (n << 20) | 'h13;
    state = S_EXEC;
    @(negedge clk);
    state = S_FETCH_AR;
  endtask
  task automatic check(input int n, input bit expected);
    lookup = n << 8;
    #1;
    if (hit !== expected || (expected && result !== ((n << 20) | 'h13)))
      $fatal(1,"mode=%d latch=%d n=%d hit=%b result=%h",MODE,LATCH,n,hit,result);
  endtask
  initial begin
    @(negedge clk);
    rst_n = 1;
    fill(0);
    fill(1);
    check(0, MODE != 0);
    check(1, 1);
    fill(0); // promote a victim or touch the older way
    fill(2);
    check(0, MODE != 0);
    check(1, MODE == 1 || MODE >= 3);
    check(2, 1);
    if (MODE >= 3) begin
      for (int i=3; i<=((MODE==3)?5:9); i++) fill(i);
      check(1,0); // FIFO slot zero was exchanged, then overwritten
      check(0,1);
    end
    @(negedge clk);
    state = S_EXEC;
    insn = 'h100f;
    @(negedge clk);
    state = S_FETCH_AR;
    insn = 'h13;
    check(0,0);
    check(2,0);
    @(negedge clk);
    pc = 'h40;
    state = S_FETCH_R;
    @(negedge clk);
    state = S_EXEC;
    insn = 'h00108093; // C.ADDI x1,1
    @(negedge clk);
    state = S_FETCH_AR;
    lookup = pc;
    #1;
    if ({hit,dut.ibuf_c,dut.ibuf_raw,result} !== {2'b11,16'h0085,32'h00108093})
      $fatal(1,"compressed hit mismatch mode=%d",MODE);
    flush = 1;
    @(negedge clk);
    if (hit !== 0) $fatal(1,"stale compact hit");
    flush = 0;
    lookup = 32'h80000040;
    pc = lookup;
    state = S_EXEC;
    #1;
    if (hit !== 0 || dut.g_ibuf.fill !== 1) $fatal(1,"SRAM cold access");
    @(negedge clk);
    #1;
    if (hit !== 1 || dut.g_ibuf.fill !== !SUPPRESS) $fatal(1,"SRAM allocation");
    state = S_FETCH_AR;
    lookup = 32'h40;
    #1;
    if (hit !== 0) $fatal(1,"ROM and SRAM alias");
    pc = 32'h80000ffe;
    state = S_EXEC;
    #1;
    if (dut.g_ibuf.fill !== 0) $fatal(1,"cross-prefix instruction");
    done = 1;
  end
endmodule

module tb_p2;
  bit clk;
  always #10 clk = !clk;
  wire [19:0] done;
  for (genvar i=0; i<20; i++) begin : g_case
    probe #(i%5,(i/5)%2,i/10) u(clk, done[i]);
  end
  initial begin
    #2000;
    if (done !== '1) $fatal(1,"timeout");
    $display("PASS IBUF conflicts, LRU, victim exchange, compact RVC and flush");
    $finish;
  end
endmodule
