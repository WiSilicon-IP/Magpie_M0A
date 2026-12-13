// SPDX-License-Identifier: Apache-2.0
module victim_probe #(parameter integer COMPACT=0, LATCH=0)(input bit clk,output bit done);
  `include "rv32_defs.vh"
  bit rst_n,flush;
  bit [2:0] state;
  bit [31:0] pc,lookup,word,insn;
  wire [31:0] result,expanded;
  wire hit,compressed;
  rv32_ifu #(.C_EXT(1),.FETCH_EARLY(2),.ROM_FAST(1),.IBUF(1),.IBUF_ENTRIES(8),
    .IBUF_MODE(4),.IBUF_COMPACT(COMPACT),.IBUF_LATCH(LATCH),.IBUF_SRAM_KB(1)) dut(
    .clk,.rst_n,.state_q(state),.pc_q(pc),.ir_q(insn),.i_rdata(word),
    .i_rresp('0),.i_rvalid(state==S_FETCH_R),.zc_flush(flush),.ex_trap('0),
    .in_debug('0),.early_seq('0),.early_tgt(1'b1),.tgt_sel(1'b1),.pc_imm(lookup),
    .ibuf_hit(hit),.ibuf_ir(result),.c_expanded(expanded),.ir_c_q(compressed));
  task automatic fill(input int a,input bit [15:0] parcel);
    pc=a; word={2{parcel}}; state=S_FETCH_R; #1;
    insn=expanded;
    @(negedge clk); assert(compressed);
    state=S_EXEC; @(negedge clk); state=S_FETCH_AR;
  endtask
  task automatic probe(input int a,input bit valid,input int expected);
    lookup=a; #1;
    assert(hit==valid && (!valid || result==expected))
      else $fatal(1,"victim %h hit %b expected %h got %h",a,hit,expected,result);
  endtask
  initial begin
    @(negedge clk); rst_n=1;
    for(int pass=0;pass<3;pass++) begin
      int off,base,expected;
      off=pass==1 ? 0 : 2;
      base=pass==2 ? 32'h80000000 : 0;
      for(int j=0;j<9;j++) begin
        fill(base+off+16*j,pass==1 ? 16'h0001 : 16'hdffe);
        expected=insn;
      end
      for(int j=0;j<8;j++) begin
        probe(base+off+16*j,1,expected);
        probe(base+off+16*j+1,0,0);
      end
      // Promote the oldest victim, preserving the displaced primary.
      fill(base+off,pass==1 ? 16'h0001 : 16'hdffe);
      probe(base+off+128,1,expected);
      flush=1; @(negedge clk); flush=0; probe(base+off,0,0);
    end
    fill('hfffe,16'h0001); probe('hfffe,0,0);
    fill('h800003fe,16'h0001); probe('h800003fe,0,0);
    fill('h800003fc,16'h0001); probe('h800003fc,1,'h13);
    probe('h80000400,0,0); done=1;
  end
endmodule

module tb_victim_walk;
  bit clk;
  wire [2:0] done;
  always #5 clk=!clk;
  victim_probe a(clk,done[0]);
  victim_probe #(.COMPACT(1)) b(clk,done[1]);
  victim_probe #(.LATCH(1)) c(clk,done[2]);
  initial begin
    wait(&done); $display("PASS victim lookup, promotion, flush and ROM/SRAM boundaries"); $finish;
  end
  initial #10000 $fatal;
endmodule
