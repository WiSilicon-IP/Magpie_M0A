// SPDX-License-Identifier: Apache-2.0
// Exercise the full comparator width used by rv32i_dcls.
module compare_walk(input bit clk, output bit done);
  localparam int W = 187;
  bit rst_n, test, clear;
  bit [W-1:0] a, b;
  wire [W-1:0] delayed;
  wire err, ok;
  wire [7:0] count;
  dcls_cmp #(.W(W)) cmp(.clk, .rst_ni(rst_n), .en_i(1'b1), .a_i(a), .b_i(b),
    .ext_err_i(1'b0), .selftest_i(test), .clr_i(clear), .err_o(err), .cnt_o(count), .st_ok_o(ok));
  dcls_delay #(.W(W), .N(2)) delay2(.clk, .rst_ni(rst_n), .d_i(a), .q_o(delayed));
  task automatic tick;
    @(negedge clk);
  endtask
  initial begin
    repeat (3) tick();
    rst_n=1;
    for (int i=0; i<W; i++) begin
      a = 187'b1 << i;
      b = a;
      test=1; tick(); test=0;
      repeat (4) tick();
      assert (delayed==a && ok && !err && count==0);
      b=0; tick();
      assert (err && count==1);
      a=0; clear=1; tick(); clear=0;
      assert (!err && count==0);
    end
    a='1;
    repeat (260) tick();
    assert (err && count==255);
    rst_n=0; tick();
    assert (!err && count==0 && delayed==0);
    done=1;
  end
endmodule

module refill_walk #(parameter int N=2, WORDS=4, SYNC=0, WAYS=1)
    (input bit clk, output bit done);
  bit rst_n, flush_i, i_arvalid, rvalid, rlast, inv_valid;
  bit [31:0] i_araddr, rdata;
  bit [13:0] inv_word;
  wire i_arready, i_rvalid, arvalid, rready;
  wire [31:0] i_rdata, araddr;
  wire [7:0] arlen;
  wire [1:0] i_rresp;
  m0_axi_ifetch #(.ENABLE(1), .LINES(N), .LINE_BYTES(4*WORDS), .WAYS(WAYS),
    .SYNC_RAM(SYNC), .CACHE_REGION2(1), .REGION2(16'hffff), .LINE_INVAL(1)) dut(
    .i_rready(1'b1), .arready(1'b1), .rresp(2'b00), .*);
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic fill(input bit [31:0] base, pattern);
    i_araddr=base; i_arvalid=1; #1;
    assert (i_arready && arvalid && araddr==base && arlen==WORDS-1);
    tick(); i_arvalid=0; rvalid=1;
    for (int j=0; j<WORDS; j++) begin
      rdata=pattern^j;
      rlast=j==WORDS-1; #1;
      assert (rready && i_rvalid==(j==0));
      if (j==0) assert (i_rdata==pattern && !i_rresp);
      tick();
    end
    rvalid=0; rlast=0;
    for (int j=0; j<WORDS; j++) begin
      i_araddr=base+4*j; i_arvalid=1; #1;
      assert (i_arready && !arvalid);
      tick(); i_arvalid=0; #1;
      assert (i_rvalid && !i_rresp && i_rdata==(pattern^j));
      tick();
    end
  endtask
  initial begin
    repeat(3) tick(); rst_n=1;
    for (int pass=0; pass<3; pass++) begin
      for (int i=0; i<N; i++)
        fill(pass==1 ? ~((i+1)*WORDS*4-1) : i*WORDS*4, pass==1 ? '1 : 0);
      assert (&dut.g_cache.valid);
      if (pass==1) begin
        inv_word='1; inv_valid=1; tick(); inv_valid=0;
        assert (!(&dut.g_cache.valid));
      end
      inv_word=0; flush_i=1; tick(); flush_i=0;
      assert (dut.g_cache.valid==0);
    end
    done=1;
  end
endmodule

module ibuf_walk #(parameter int MODE=2, DEPTH=256)(input bit clk, output bit done);
  `include "rv32_defs.vh"
  bit rst_n, flush;
  bit [2:0] state;
  bit [31:0] pc, insn, lookup;
  wire hit;
  wire [31:0] result;
  rv32_ifu #(.C_EXT(1), .FETCH_EARLY(2), .ROM_FAST(1), .IBUF(1),
    .IBUF_ENTRIES(DEPTH), .IBUF_MODE(MODE), .IBUF_COMPACT(1), .IBUF_SRAM_KB(64))
    dut (.clk, .rst_n, .state_q(state), .pc_q(pc), .ir_q(insn), .zc_flush(flush),
         .in_debug(1'b0), .ex_trap(1'b0), .early_seq(1'b0), .early_tgt(1'b1),
         .tgt_sel(1'b1), .pc_imm(lookup), .ibuf_hit(hit), .ibuf_ir(result),
         .i_rdata(32'h00000013), .i_rresp('0), .i_rvalid(1'b0));
  task automatic write_row(input bit [31:0] addr, value);
    state=S_EXEC; pc=addr; insn=value;
    @(negedge clk); state=S_FETCH_AR;
  endtask
  task automatic check(input bit [31:0] addr, value);
    lookup=addr; #1;
    assert (hit && result==value) else $fatal(1,"IBUF mode %d addr %h result %h", MODE,addr,result);
    @(negedge clk);
  endtask
  initial begin
    repeat (3) @(negedge clk);
    rst_n=1;
    if (MODE==2) begin
      for (int i=0; i<DEPTH; i++) write_row(2*i, (i<<20)|'h13);
      for (int i=0; i<DEPTH; i++) check(2*i, (i<<20)|'h13);
    end else begin
      for (int i=0; i<96; i++) begin
        bit [31:0] addr, value;
        addr = (i[3] ? 32'h8000_fffc : 0) ^ ((i*16'h5a36) & 'hfffc);
        value = i[3] ? 32'hffff_ffff : 32'h0000_0013;
        write_row(addr,value);
        write_row(addr ^ 'h100,32'h13);
        check(addr,value);
      end
    end
    flush=1; @(negedge clk); #1;
    assert (!hit);
    done=1;
  end
endmodule

module tb_toggle;
  bit clk;
  wire [6:0] done;
  always #5 clk=!clk;
  compare_walk cmp(clk,done[0]);
  refill_walk async_ram(clk,done[1]);
  refill_walk #(.SYNC(1)) sync_ram(clk,done[2]);
  refill_walk #(.N(32), .WORDS(8), .WAYS(2), .SYNC(1)) sets(clk,done[3]);
  ibuf_walk two_way(clk,done[4]);
  ibuf_walk #(.MODE(4), .DEPTH(128)) victim(clk,done[5]);
  ibuf_walk #(.MODE(3), .DEPTH(128)) victim4(clk,done[6]);
  initial begin
    wait(&done);
    $display("PASS DCLS walking faults, refill readback and IBUF replacement");
    $finish;
  end
  initial #100000 $fatal(1,"timeout");
endmodule
