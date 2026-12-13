// SPDX-License-Identifier: Apache-2.0
module tb_i2c_edges;
  bit clk, rst_n, empty=1, scl=1, sda=1;
  bit [12:0] cmd;
  wire pop, busy, arb, addressed;
  always #5 clk=!clk;
  apb_i2c_core dut(.clk,.rst_n,.en(1'b1),.slv_en(1'b1),.div(16'd12),
    .scl_low_extra('0),.scl_high_extra('0),.own_addr(7'h23),.halt(1'b0),
    .cmd_empty(empty),.cmd_data(cmd),.cmd_pop(pop),.rx_full(1'b0),
    .stx_empty(1'b1),.stx_data('0),.srx_full(1'b0),.scl_i(scl),.sda_i(sda),
    .bus_busy(busy),.arb_set(arb),.s_addressed(addressed));
  task automatic hold_bus;
    repeat (10) @(negedge clk);
  endtask
  task automatic issue(input [12:0] data);
    cmd=data; empty=0; @(negedge clk); empty=1;
    assert(pop);
  endtask
  initial #30000 $fatal(1,"timeout");
  initial begin
    hold_bus(); rst_n=1; hold_bus();
    issue(13'h1000); // no byte, START or STOP
    assert(dut.mst==0);
    // Another master addresses 0x00 while our START waits for bus release.
    sda=0; hold_bus(); assert(busy);
    issue(13'h100); assert(dut.mst==13);
    scl=0; hold_bus();
    repeat (8) begin
      scl=1; hold_bus(); scl=0; hold_bus();
    end
    assert(dut.sst==0 && !addressed && dut.mst==13);
    scl=1; hold_bus(); sda=1; hold_bus();
    assert(!busy && dut.mst==1);
    sda=0; // lose arbitration before our START
    wait(arb); @(negedge clk); assert(dut.mst==0);
    force dut.mst=4'd15; @(negedge clk); release dut.mst;
    @(negedge clk); assert(dut.mst==0);
    // A last read byte without STOP completes with the queue empty.
    rst_n=0; sda=1; scl=1; hold_bus(); rst_n=1; hold_bus();
    issue(13'h0c00);
    wait(dut.done_set); @(negedge clk);
    assert(dut.rx_push && dut.rx_wdata==8'hff && dut.mst==0);
    $display("PASS I2C no-op, address mismatch, bus wait, arbitration and recovery");
    $finish;
  end
endmodule
