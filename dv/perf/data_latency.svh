// SPDX-License-Identifier: Apache-2.0
// Hold the actual AXI-Lite response stable upstream. Inject extra delay
// only in the benchmark window, never into the UART used for reporting.
int unsigned read_latency, write_latency, rwait, bwait;
wire slave_rvalid, slave_bvalid, slave_rready, slave_bready;
initial begin
  if (!$value$plusargs("read_latency=%d", read_latency) || !read_latency ||
      !$value$plusargs("write_latency=%d", write_latency) || !write_latency)
    $fatal(1, "Expected nonzero response latencies");
end
assign c_d_rvalid = slave_rvalid && !rwait;
assign slave_rready = c_d_rready && !rwait;
assign c_d_bvalid = slave_bvalid && !bwait;
assign slave_bready = c_d_bready && !bwait;
always @(posedge clk) begin
  if (!rst_n) begin
    rwait <= 0;
    bwait <= 0;
  end else begin
    if (measure && c_d_arvalid && c_d_arready) rwait <= read_latency-1;
    else if (rwait) begin
      if (!slave_rvalid) $fatal(1,"Unexpected backing read stall");
      rwait <= rwait-1;
    end
    if (measure && c_d_wvalid && c_d_wready) begin
      if (!(c_d_awvalid && c_d_awready)) $fatal(1,"Expected paired AW/W for this workload");
      bwait <= write_latency-1;
    end else if (bwait) begin
      if (!slave_bvalid) $fatal(1,"Unexpected backing write stall");
      bwait <= bwait-1;
    end
  end
end
