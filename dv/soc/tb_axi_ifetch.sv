// SPDX-License-Identifier: Apache-2.0
module tb_axi_ifetch #(parameter integer SYNC = 0);
  bit clk, rst_n, flush_i, i_arvalid, i_rready, arready, rvalid, rlast;
  bit [31:0] i_araddr, rdata;
  bit [1:0] rresp;
  wire i_arready, i_rvalid, arvalid, rready;
  wire [31:0] i_rdata, araddr;
  wire [7:0] arlen;
  wire [1:0] i_rresp;
  m0_axi_ifetch #(.ENABLE(1), .SYNC_RAM(SYNC), .LINES(2)) dut (.inv_valid(1'b0), .inv_word(14'b0), .*);
  always #5 clk = ~clk;

  // Exercise blocking return independently of the early-restart sequence.
  bit req, ready, rv, last, done;
  bit [31:0] payload;
  bit [1:0] status;
  wire ack, response, addr_valid, accept;
  wire [31:0] result, addr;
  wire [1:0] error;
  wire [7:0] len;
  m0_axi_ifetch #(.ENABLE(1), .SYNC_RAM(SYNC), .EARLY_RESTART(0)) blocking_dut (.inv_valid(1'b0), .inv_word(14'b0),
    .clk(clk), .rst_n(rst_n), .flush_i(1'b0),
    .i_araddr(32'h14), .i_arvalid(req), .i_arready(ack),
    .i_rdata(result), .i_rresp(error), .i_rvalid(response), .i_rready(ready),
    .araddr(addr), .arlen(len), .arvalid(addr_valid), .arready(1'b1),
    .rdata(payload), .rresp(status), .rvalid(rv), .rlast(last), .rready(accept));
  initial begin
    wait (rst_n);
    @(negedge clk);
    req = 1;
    #1;
    assert (ack && addr_valid && addr == 'h10 && len == 3);
    @(negedge clk);
    req = 0;
    rv = 1;
    for (int j=0; j<4; j++) begin
      payload = 100+j;
      status = j == 1 ? 2'b10 : 0;
      last = j == 3;
      #1;
      assert (accept && response == last);
      if (last) assert (result == 101 && error == 2);
      @(negedge clk);
    end
    rv = 0;
    ready = 1;
    #1;
    assert (response && result == 101 && error == 2);
    @(negedge clk);
    #1;
    assert (!response);
    done = 1;
  end

  task automatic tick;
    @(negedge clk);
  endtask
  task automatic miss(input bit [31:0] addr, input bit bypass = 0);
    i_araddr = addr;
    i_arvalid = 1;
    arready = 0;
    repeat (2) begin
      #1;
      assert (arvalid && !i_arready && !i_rvalid);
      assert (araddr == (bypass ? addr : (addr & ~32'hf)));
      assert (arlen == (bypass ? 0 : 3));
      tick();
    end
    arready = 1;
    #1;
    assert (arvalid && i_arready);
    tick();
    i_arvalid = 0;
  endtask
  task automatic send_word(input bit [31:0] value, input bit last,
                           input bit [1:0] err, input bit deliver);
    rvalid = 1;
    rlast = last;
    rdata = value;
    rresp = err;
    #1;
    assert (rready && i_rvalid == deliver);
    if (deliver) assert (i_rdata == value && i_rresp == err);
    tick();
    rvalid = 0;
  endtask
  task automatic hit(input bit [31:0] addr, value);
    i_araddr = addr;
    i_arvalid = 1;
    #1;
    assert (i_arready && !arvalid);
    tick();
    i_arvalid = 0;
    #1;
    assert (i_rvalid && i_rdata == value && i_rresp == 0);
    tick();
  endtask
  initial begin
    tick();
    rst_n = 1;
    i_rready = 1;
    miss('hff8);
    send_word(10,0,0,0);
    tick();
    send_word(11,0,2,0);
    send_word(12,0,0,1);
    i_araddr = 'hff0;
    i_arvalid = 1;
    i_rready = 0;
    #1;
    assert (i_arready && !arvalid);
    tick();
    i_arvalid = 0;
    i_araddr = 0;
    rvalid = 1;
    rdata = 13;
    rlast = 1;
    #1;
    assert (rready && i_rvalid && i_rdata == 10);
    tick();
    rvalid = 0;
    rlast = 0;
    repeat (2) begin
      assert (i_rvalid && i_rdata == 10 && i_rresp == 0);
      tick();
    end
    i_rready = 1;
    tick();
    hit('hffc,13);
    miss('hff4); // failed non-demand word must retry
    send_word(20,0,0,0);
    i_rready = 0;
    send_word(21,0,3,1);
    rvalid = 1;
    rdata = 22;
    rresp = 0;
    #1;
    assert (rready && i_rvalid && i_rresp == 3 && i_rdata == 21);
    tick();
    rvalid = 0;
    i_rready = 1;
    #1;
    assert (i_rvalid && i_rresp == 3 && i_rdata == 21);
    tick();
    send_word(23,1,0,0);
    miss('hff4);
    send_word(30,0,0,0);
    send_word(31,0,0,1);
    i_arvalid = 1;
    i_araddr = 'h1000; // redirect while previous line drains
    flush_i = 1;
    #1;
    assert (!i_arready && !arvalid);
    send_word(32,0,0,0);
    flush_i = 0;
    #1;
    assert (!i_arready && !arvalid);
    send_word(33,1,0,0);
    miss('h1000);
    send_word(40,0,0,1);
    send_word(41,0,0,0);
    send_word(42,0,0,0);
    send_word(43,1,0,0);
    miss('hffc); // stale tail must not have been installed
    send_word(50,0,0,0);
    send_word(51,0,0,0);
    send_word(52,0,0,0);
    send_word(53,1,0,1);
    hit('h1004,41);
    repeat (2) begin
      miss('h80000004,1);
      send_word(60,1,0,1);
    end
    hit('h1004,41);
    miss('h1020);
    for (int k=0;k<4;k++) send_word(70+k,k==3,0,k==0);
    miss('h1004); // conflicting tag
    for (int k=0;k<4;k++) send_word(80+k,k==3,0,k==1);
    // Late RLAST: drain the bad burst without installing its extra beat.
    miss('h1040);
    for (int k=0;k<4;k++) send_word(90+k,0,0,k==0);
    send_word(94,1,0,0);
    miss('h104c);
    for (int k=0;k<4;k++) send_word(100+k,k==3,0,k==3);
    assert (done);
    $display("PASS AXI stalls, redirects, errors, flush, bypass and eviction");
    $finish;
  end
endmodule
