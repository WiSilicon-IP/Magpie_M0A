// SPDX-License-Identifier: Apache-2.0
// A four-state simulator is needed: all binary FSM encodings are assigned.
module tb_x_recovery;
  bit clk, rst_n, tck;
  always #5 clk=!clk;
  apb_i2c_core i2c(.clk,.rst_n,.en(1'b1),.slv_en(1'b1),.cmd_empty(1'b1),
    .sda_i(1'b1),.scl_i(1'b1));
  dtm tap(.clk,.rst(!rst_n),.sys_rst_n(rst_n),.tck,.tms(1'b0),.tdi(1'b0));
  axi2apb bridge(.clk,.rst_n,.pclken(1'b1),.s_axi_arvalid(1'b0),.s_axi_awvalid(1'b0));
  initial begin
    repeat(3) @(negedge clk);
    rst_n=1; tck=1;
    repeat(6) @(negedge clk);
    if(tap.tap_state_r!==4'd1) $fatal(1,"TAP did not enter idle");
    tck=0; repeat(6) @(negedge clk);
    tck=1; wait(tap.tck_rising); @(negedge clk);
    // Deposit X, without holding it across the active edge.
    if ($test$plusargs("trace")) $stop;
    tap.tap_state_r=4'bxxxx;
    bridge.state=3'bxxx;
    i2c.sst=3'bxxx;
    if (!$isunknown(i2c.sst)) $fatal(1,"I2C X injection failed");
    if (!$isunknown(tap.tap_state_r) || !$isunknown(bridge.state)) $fatal(1,"four-state simulation required");
    @(negedge clk);
    if (tap.tap_state_r!==4'd0 || bridge.state!==3'd0 || i2c.sst!==3'd0) $fatal(1,"bad recovery");
    $display("PASS X recovery to Test-Logic-Reset, APB idle and I2C slave idle");
    $finish;
  end
  initial #500 $fatal(1,"timeout");
endmodule
