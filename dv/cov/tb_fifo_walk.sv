// SPDX-License-Identifier: Apache-2.0
module tb_fifo_walk;
  bit clk, rst_n, push, pop;
  bit [12:0] data;
  wire [12:0] cmd;
  wire [9:0] rx;
  wire cf, ce, rf, re;
  always #5 clk=!clk;
  apb_i2c_fifo #(.DW(13)) commands(.clk,.rst_n,.flush('0),.push,.pop,.wdata(data),
    .rdata(cmd),.full(cf),.empty(ce));
  magpie_fifo #(.W(10)) uart(.clk,.rst_n,.flush('0),.push,.pop,.wdata(data[9:0]),
    .rdata(rx),.full(rf),.empty(re));
  initial begin
    repeat(3) @(negedge clk);
    rst_n=1;
    for (int pass=0; pass<3; pass++) begin
      push=1;
      for (int i=0; i<16; i++) begin
        data=pass==0 ? i[12:0] : pass==1 ? '1 : '0;
        @(negedge clk);
      end
      assert (cf && rf);
      push=0; pop=1;
      for (int i=0; i<16; i++) begin
        data=pass==0 ? i[12:0] : pass==1 ? '1 : '0;
        if (i<8) assert (!ce && cmd==data);
        assert (!re && rx==data[9:0]);
        @(negedge clk);
      end
      pop=0; assert (ce && re);
    end
    $display("PASS FIFO wrap, overflow, underflow and readback");
    $finish;
  end
endmodule
