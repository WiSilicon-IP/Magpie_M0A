// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 WiSilicon. All rights reserved.
module rv32_rfu #(parameter integer RF_LATCH = 0) (
  input wire clk, input wire rst_n, input wire rf_we,
  input wire [4:0] rf_waddr, input wire [31:0] rf_wdata,
  input wire [4:0] rs1, input wire [4:0] rs2, input wire [4:0] dbg_addr,
  output wire [31:0] rs1_val, output wire [31:0] rs2_val, output wire [31:0] dbg_val
);
  wire [31:0] rf [0:31];
  assign rf[0] = 32'd0;
  // The shared input FF isolates the transparent write phase from changing
  // ALU data. A resettable valid bit masks each uninitialized latch row.
  reg [31:0] write_q;
  always @(posedge clk)
    if (RF_LATCH != 0 && rf_we && rf_waddr != 0) write_q <= rf_wdata;
  genvar gi;
  generate
    for (gi = 1; gi < 32; gi = gi + 1) begin : g_rf
      localparam [4:0] IDX = gi;
      reg [31:0] x_q;
      wire wr = rf_we && rf_waddr == IDX;
      if (RF_LATCH != 0) begin : g_latch
        reg valid_q;
        always @(posedge clk or negedge rst_n)
          if (!rst_n) valid_q <= 1'b0;
          else if (wr) valid_q <= 1'b1;
        // Low-phase enable latch, then transparent-high storage.
        reg enable_l;
        /* verilator lint_off LATCH */
        always @* if (!clk) enable_l = wr;
        wire row_clk = clk && enable_l;
        always @(row_clk or write_q) if (row_clk) x_q <= write_q;
        /* verilator lint_on LATCH */
        assign rf[gi] = valid_q ? x_q : 32'd0;
      end else begin : g_ff
        always @(posedge clk or negedge rst_n)
          if (!rst_n) x_q <= 32'd0;
          else if (wr) x_q <= rf_wdata;
        assign rf[gi] = x_q;
      end
    end
  endgenerate

  assign rs1_val = rf[rs1];
  assign rs2_val = rf[rs2];
  assign dbg_val = rf[dbg_addr];
endmodule
