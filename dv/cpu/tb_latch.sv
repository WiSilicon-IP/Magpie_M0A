// SPDX-License-Identifier: Apache-2.0
// Exercise transparent high storage with changing inputs in both phases.
module tb_latch;
  reg clk = 0, rst_n = 1, rf_we = 0;
  reg [4:0] rf_waddr, rs1, rs2, dbg_addr;
  reg [31:0] rf_wdata;
  wire [31:0] a,b,c,d,e,f;
  rv32_rfu #(.RF_LATCH(0)) ref_ff (.rs1_val(a),.rs2_val(b),.dbg_val(c),.*);
  rv32_rfu #(.RF_LATCH(1)) dut (.rs1_val(d),.rs2_val(e),.dbg_val(f),.*);
  task automatic check;
    #1;
    if ({a,b,c} !== {d,e,f} || ^{d,e,f} === 1'bx)
      $fatal(1,"read mismatch t=%0t x%0d FF=%h latch=%h",$time,rs1,a,d);
  endtask
  initial begin
    #1; rst_n = 0; #1;
    for (integer i=0; i<1024; i=i+1) begin
      rst_n = i != 512;
      rs1 = i[4:0];
      rs2 = i[9:5];
      dbg_addr = 31-rs1;
      rf_we = (i%7 != 0);
      rf_waddr = rs1;
      rf_wdata = $urandom;
      check();
      clk = 1;
      check();
      rf_waddr = dbg_addr;
      rf_wdata = ~rf_wdata;
      check();
      clk = 0;
      check();
    end
    $display("PASS latch GPR FF equivalence, x0, debug and reset");
    $finish;
  end
endmodule
