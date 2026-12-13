// SPDX-License-Identifier: Apache-2.0
// Each label is one planned bin. Sample at the DUT clock edge.

module cov_m0_axi_ifetch #(parameter integer WRAP=0)(input wire clk, rst_n, arvalid, arready, i_rvalid, i_rready,
    rvalid, rready, flush_i, inv_valid, input wire [7:0] arlen, input wire [1:0] rresp);
  single_read: cover property (@(posedge clk) disable iff (!rst_n) arvalid && arready && arlen == 0);
  ar_stall: cover property (@(posedge clk) disable iff (!rst_n) arvalid && !arready);
  core_stall: cover property (@(posedge clk) disable iff (!rst_n) i_rvalid && !i_rready);
  read_error: cover property (@(posedge clk) disable iff (!rst_n) rvalid && rready && rresp != 0);
  flush: cover property (@(posedge clk) disable iff (!rst_n) flush_i);
  invalidate: cover property (@(posedge clk) disable iff (!rst_n) inv_valid);
  wrap4: cover property (@(posedge clk) disable iff (!rst_n) arvalid && arready && arlen == 3 && WRAP == 1);
  wrap8: cover property (@(posedge clk) disable iff (!rst_n) arvalid && arready && arlen == 7 && WRAP == 1);
  incr4: cover property (@(posedge clk) disable iff (!rst_n) arvalid && arready && arlen == 3 && WRAP == 0);
  incr8: cover property (@(posedge clk) disable iff (!rst_n) arvalid && arready && arlen == 7 && WRAP == 0);
endmodule
bind m0_axi_ifetch cov_m0_axi_ifetch #(.WRAP(WRAP)) monitor_inst (.*);
