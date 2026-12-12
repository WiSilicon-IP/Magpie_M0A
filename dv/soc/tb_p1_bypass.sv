// SPDX-License-Identifier: Apache-2.0
// Low 4 KiB of ROM and the entire SRAM are local. Upper ROM uses INCR.
module tb_p1_bypass #(parameter integer SYNC = 0);
  bit clk, rst_n, flush_i, i_arvalid, i_rready, arready, rvalid, rlast;
  bit [31:0] i_araddr, rdata;
  bit [1:0] rresp;
  wire i_arready, i_rvalid, arvalid, rready;
  wire [31:0] i_rdata, araddr;
  wire [7:0] arlen;
  wire [1:0] i_rresp;
  m0_axi_ifetch #(.ENABLE(1), .LINE_BYTES(32), .LINES(16),
                  .LOCAL_ROM_KB(4), .SYNC_RAM(SYNC)) dut (.inv_valid(1'b0), .inv_word(14'b0), .*);
  always #5 clk = ~clk;
  task automatic local_read(input bit [31:0] addr, input bit [1:0] err);
    i_arvalid = 1;
    i_araddr = addr;
    arready = 0;
    #1;
    assert (arvalid && !i_arready && araddr == addr && arlen == 0);
    @(negedge clk);
    arready = 1;
    #1;
    assert (arvalid && i_arready && araddr == addr && arlen == 0);
    @(negedge clk);
    i_arvalid = 0;
    i_araddr = 'h1000;
    rvalid = 1;
    rlast = 1;
    rdata = ~addr;
    rresp = err;
    i_rready = 0;
    #1;
    assert (i_rvalid && !rready && i_rdata == ~addr && i_rresp == err);
    @(negedge clk);
    i_rready = 1;
    #1;
    assert (i_rvalid && rready && i_rdata == ~addr && i_rresp == err);
    @(negedge clk);
    rvalid = 0;
    rresp = 0;
  endtask
  initial begin
    repeat (2) @(negedge clk);
    rst_n = 1;
    repeat (2) local_read('hffc,0);
    local_read('h80001000,0);
    local_read('h10000000,3);
    i_araddr = 'h1000;
    i_arvalid = 1;
    #1;
    assert (i_arready && arvalid && araddr == 'h1000 && arlen == 7);
    @(negedge clk);
    i_arvalid = 0;
    for (int n=0; n<8; n++) begin
      rvalid = 1;
      rlast = n == 7;
      rdata = 100+n;
      if (n != 0) begin
        i_araddr = 'hffc;
        i_arvalid = 1;
      end
      #1;
      assert (rready && !arvalid && i_rvalid == (n==0));
      if (n != 0) assert (!i_arready);
      @(negedge clk);
    end
    rvalid = 0;
    local_read('hffc,0);
    // Local reads never evict a valid cached word.
    i_araddr = 'h1004;
    i_arvalid = 1;
    #1;
    assert (!arvalid && i_arready);
    @(negedge clk);
    i_arvalid = 0;
    #1;
    assert (i_rvalid && i_rdata == 101 && i_rresp == 0);
    $display("PASS P1 ROM split, SRAM, errors, backpressure and redirect");
    $finish;
  end
endmodule
