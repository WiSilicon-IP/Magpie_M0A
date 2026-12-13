// SPDX-License-Identifier: Apache-2.0
module m0_boot_image(input wire [13:0] word_addr, output wire [31:0] word_data);
  bit [31:0] rom [0:16383];
  initial $readmemh("retire.hex", rom);
  assign word_data = rom[word_addr];
endmodule

module tb_retire;
  `ifdef M0_DCLS
    `define CORE dut.cpu.u_main
  `else
    `define CORE dut.cpu
  `endif
  bit clk, reset_n;
  always #5 clk = !clk;
  wire [31:0] loopback;
  magpie_m0_top dut(.clk, .reset_n, .uart_rx_i(1'b1), .gpio_i(loopback), .gpio_o(loopback), .dcls_selftest_i(1'b0),
    .dcls_err_clr_i(1'b0), .dcls_fi_i(1'b0),
    .i2c_scl_i(1'b1), .i2c_sda_i(1'b1), .tck_i(1'b0), .tms_i(1'b1),
    .tdi_i(1'b0), .nmi_i(1'b0));
  initial begin
    repeat (6) @(negedge clk);
    reset_n = 1;
    repeat (5000) @(negedge clk);
    $fatal(1, "retirement timeout");
  end
  always @(posedge clk) if (dut.rst_n) begin
    assert (!dut.dcls_err_o && !`CORE.ex_trap) else $fatal(1, "trap at %h", `CORE.pc_q);
    if (`CORE.core_we && `CORE.rd == 10) begin
      assert (`CORE.ret_wdata == 1) else $fatal(1, "firmware mismatch at %h", `CORE.pc_q);
      repeat (6) @(posedge clk);
      assert (!dut.dcls_err_o);
      $display("PASS CPU retirement and firmware checks");
      $finish;
    end
  end
endmodule
`undef CORE
