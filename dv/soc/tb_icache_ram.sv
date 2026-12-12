// SPDX-License-Identifier: Apache-2.0
`timescale 1ns/1ps
module tb_icache_ram #(parameter integer AW = 8);
  bit clk, we, re;
  bit [AW-1:0] wa, ra;
  bit [31:0] wd;
  wire [31:0] q;
  m0_icache_ram #(.AW(AW)) dut (.*);
  always #10 clk = !clk;
  initial begin
    repeat (3) @(negedge clk);
    we = 1;
    for (int i=0; i<(1<<AW); i++) begin
      wa = i;
      wd = 32'habc12345 ^ i;
      re = i != 0;
      ra = i-1;
      @(negedge clk);
      if (i && q !== (32'habc12345 ^ (i-1))) $fatal(1,"read %d got %h",i-1,q);
    end
    we = 0;
    ra = '1;
    @(negedge clk);
    re = 0;
    we = 1;
    wa = 0;
    wd = 0;
    repeat (3) begin
      @(negedge clk);
      if (q !== (32'habc12345 ^ ((1<<AW)-1))) $fatal(1,"hold got %h",q);
    end
    $display("PASS SRAM %d words", 1<<AW);
    $finish;
  end
endmodule
