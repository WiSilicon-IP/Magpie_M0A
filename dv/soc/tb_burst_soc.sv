// SPDX-License-Identifier: Apache-2.0
// Write a two-instruction function into SRAM, call, patch and call again.
module m0_boot_image(input wire [13:0] word_addr, output reg [31:0] word_data);
  always @* case (word_addr)
`ifdef P5_STORE_SNOOP
    13: word_data = 32'h00000013; // isolate automatic store invalidation
    0,8: word_data = 32'h0000100f;
`else
    0,8,13: word_data = 32'h0000100f; // fence.i (first one during ROM refill)
`endif
    1: word_data = 32'h800000b7; // lui x1,0x80000
    2: word_data = 32'h00700137; // lui x2,0x700
    3,11: word_data = 32'h19310113; // addi x2,x2,0x193 (addi x3,x0,7 or 11)
    4,12: word_data = 32'h0020a023; // sw x2,0(x1)
    5: word_data = 32'h00020137; // lui x2,0x20
    6: word_data = 32'h06710113; // addi x2,x2,0x67 (jalr x0,0(x4))
    7: word_data = 32'h0020a223; // sw x2,4(x1)
    9,14: word_data = 32'h00008267; // jalr x4,0(x1)
    10: word_data = 32'h00b00137; // lui x2,0xb00
    default: word_data = 32'h0000006f;
  endcase
endmodule

module tb_burst_soc #(parameter integer P23 = 0, LINES = 16, P5 = 0);
  bit clk, reset_n;
  wire dcls_err;
  magpie_m0_top #(.M0_CONFIG(3), .I_LINES(LINES), .I_SYNC_RAM(P23), .IBUF_MODE(2*P23),
      .IBUF_COMPACT(P23), .IBUF_SUPPRESS(P5), .IBUF_SRAM_KB(4*P5),
      .I_LINE_INVAL(P5), .I_WRAP(P5), .I_WAYS(1+P5), .I_BURST(1), .I_LOCAL_ROM_KB(0), .I_CACHE_SRAM(1)) dut (
    .clk(clk), .reset_n(reset_n), .uart_rx_i(1'b1), .gpio_i(0),
    .i2c_scl_i(1'b1), .i2c_sda_i(1'b1), .dcls_err_o(dcls_err),
    .dcls_selftest_i(1'b0), .dcls_err_clr_i(1'b0), .dcls_fi_i(1'b0),
    .tck_i(1'b0), .tms_i(1'b1), .tdi_i(1'b0), .nmi_i(1'b0));
  always #5 clk = ~clk;
  int calls, fences, ram, rom;
`ifdef P5_STORE_SNOOP
  localparam integer FENCES = 2;
`else
  localparam integer FENCES = 3;
`endif
  always @(posedge clk) if (reset_n) begin
    assert (!dcls_err && !dut.cpu.u_main.ex_trap) else $fatal(1,"DCLS fetch check failed at %0t", $time);
    if (dut.fence_i) begin
      if (fences == 0) assert (dut.adapter_i.g_cache.busy) else $fatal(1,"DCLS fetch check failed at %0t", $time);
      fences++;
    end
    if (dut.s_axi_arvalid[0] && dut.s_axi_arready[0]) begin
      assert (dut.s_axi_arlen[7:0] == 7) else $fatal(1,"DCLS fetch check failed at %0t", $time);
      if (dut.s_axi_araddr[31:5] == 0) rom++;
      if (dut.s_axi_araddr[31:5] == 27'h4000000) ram++;
    end
    if (dut.cpu.u_main.rf_we && dut.cpu.u_main.rf_waddr == 3) begin
      assert (dut.cpu.u_main.rf_wdata == (calls == 0 ? 7 : 11)) else $fatal(1,"DCLS fetch check failed at %0t", $time);
      calls++;
    end
  end
  initial begin
    repeat (6) @(negedge clk);
    reset_n = 1;
    repeat (400) @(negedge clk);
    assert (calls == 2 && fences == FENCES && ram == 2 && rom >= 2) else $fatal(1,"DCLS fetch check failed at %0t", $time);
    $display("PASS DCLS ROM refill, FENCE.I and SRAM code patch");
    $finish;
  end
endmodule
