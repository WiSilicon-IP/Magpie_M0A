// SPDX-License-Identifier: Apache-2.0
// Two lines in one set. Exercise the actual SRAM slave and the response
// address used for CPU/SBA snooping, including separated AW/W channels.
module p5_check #(parameter integer BYTES=32) (input bit clk, output bit done);
  localparam integer N=BYTES/4;
  localparam logic [31:0] A=32'h80000000, B=A+BYTES, C=B+BYTES;
  bit rst_n, flush_i, i_arvalid, i_rready, awvalid, wvalid;
  bit [31:0] i_araddr, awaddr, wdata;
  wire [31:0] araddr, rdata, i_rdata;
  wire [7:0] arlen;
  wire [13:0] bword;
  wire [1:0] rresp, i_rresp;
  wire arvalid, arready, rready, rvalid, rlast, i_arready, i_rvalid;
  wire bvalid, awready, wready;
  m0_axi_ifetch #(.ENABLE(1), .LINE_BYTES(BYTES), .LINES(2), .WAYS(2),
      .CACHE_REGION2(1), .EXEC_KB(4), .SYNC_RAM(1), .LINE_INVAL(1), .WRAP(1))
    dut (.inv_valid(bvalid), .inv_word(bword), .*);
  m0_axi_mem mem (.clk, .rst_n, .awid(2'b0), .awaddr, .awvalid, .awready,
      .wdata, .wstrb(4'hf), .wlast(1'b1), .wvalid, .wready,
      .bvalid, .bready(1'b1), .bword, .arid(2'b0), .araddr, .arlen,
      .arburst(arlen == 0 ? 2'b01 : 2'b10), .arvalid, .arready,
      .rdata, .rresp, .rlast, .rvalid, .rready);

  task automatic tick;
    @(negedge clk);
  endtask
  task automatic patch(input logic [31:0] addr, data, input bit split);
    awaddr = addr;
    wdata = data;
    awvalid = 1;
    wvalid = !split;
    tick();
    awvalid = 0;
    awaddr = '1;
    if (split) begin
      wvalid = 1;
      tick();
    end
    wvalid = 0;
    if (!bvalid || bword !== addr[15:2]) $fatal(1,"bad write address");
    tick();
  endtask
  task automatic get_word(input logic [31:0] addr, data, input bit miss);
    i_arvalid = 1;
    i_araddr = addr;
    #1;
    if (i_arready !== 1 || arvalid !== miss) $fatal(1,"unexpected hit/miss %h",addr);
    if (miss && (araddr !== addr || arlen !== (addr[12] ? 0 : N-1)))
      $fatal(1,"bad critical address or length");
    tick();
    i_arvalid = 0;
    if (i_rvalid !== 1 || i_rdata !== data || i_rresp !== 0)
      $fatal(1,"bad first response %h got %h expected %h",addr,i_rdata,data);
    tick();
  endtask
  initial begin
    repeat(3) tick();
    rst_n = 1;
    i_rready = 1;
    // W before AW. Change the bus data after acceptance to check retention.
    wdata=32'h1234abcd; wvalid=1; tick(); wvalid=0; wdata=0;
    repeat(3) tick(); assert(!wready && awready && !bvalid);
    awaddr=A; awvalid=1; tick(); awvalid=0; assert(bvalid && bword==0); tick();
    get_word(A,32'h1234abcd,1); repeat(N) tick(); flush_i=1; tick(); flush_i=0;
    for (int i=0;i<3*N;i++) patch(A+4*i,i,i%2 != 0);
    // Change another address mid-refill, preserving all words.
    i_rready = 0;
    get_word(A+BYTES-4,N-1,1);
    // The read port is stalled while the bus drains subsequent beats.
    repeat (N-1) begin
      if (i_rvalid !== 1 || i_rdata !== N-1) $fatal(1,"stalled WRAP result changed");
      tick();
    end
    i_rready = 1;
    tick();
    flush_i = 1;
    tick();
    flush_i = 0;
    get_word(A+BYTES-4,N-1,1);
    patch(A+4096,42,0);
    repeat(N) tick();
    for (int i=0;i<N;i++) get_word(A+4*i,i,0);
    get_word(B,N,1);
    repeat(N) tick();
    get_word(A,0,0);
    get_word(C,2*N,1); // evicts B
    repeat(N) tick();
    get_word(A,0,0);
    get_word(B,N,1);
    patch(B+4,99,0); // kill in-flight refill, no stale tail installation
    repeat(N) tick();
    get_word(B+4,99,1);
    repeat(N) tick();
    get_word(A,0,0);
    patch(B,55,1);
    get_word(A,0,0);
    get_word(B,55,1);
    repeat(N) tick();
    get_word(A+4096,42,1); // non-executable prefix boundary stays single
    get_word(A+4096,42,1);
    flush_i = 1;
    tick();
    flush_i = 0;
    get_word(A,0,1);
    done = 1;
  end
endmodule
module tb_p5;
  bit clk;
  always #5 clk = !clk;
  wire [1:0] done;
  p5_check #(16) a(clk,done[0]);
  p5_check #(32) b(clk,done[1]);
  initial begin
    #5000;
    if (done !== 3) $fatal(1,"timeout");
    $display("PASS WRAP4/8, two-way LRU, split write snoop, active refill and executable boundary");
    $finish;
  end
endmodule
