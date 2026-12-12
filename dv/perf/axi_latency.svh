// SPDX-License-Identifier: Apache-2.0
// Test-only I-port shim. The ROM holds its response until the programmed
// AR-to-R interval has elapsed. Keep AR, RDATA, RRESP and the D port intact.
wire upstream_rvalid, upstream_rready;
int unsigned latency, remaining, expected_latency;
// For P1 only, the low ROM prefix responds in one clock regardless of
// the modeled latency of the high ROM window. Check routing independently.
wire local_rom = s_axi_araddr[31:16] == 0 &&
                 int'(s_axi_araddr[15:0]) < I_LOCAL_ROM_KB * 1024;
`ifdef PERF_P23
// Sweep all backing reads, including uncached single beats.
wire [31:0] requested_latency = latency;
`else
wire [31:0] requested_latency = P1 != 0 && local_rom ? 32'd1 : latency;
`endif
int unsigned local_reads;
initial begin
  if (!$value$plusargs("latency=%d", latency) || latency < 1 || latency > 32)
    $fatal(1, "expected +latency=1..32");
end
assign upstream_rvalid = s_axi_rvalid[0] && remaining == 0;
assign s_axi_rready[0] = upstream_rready && remaining == 0;
wire ar_fire = s_axi_arvalid[0] && s_axi_arready[0];
wire r_fire = upstream_rvalid && upstream_rready;
bit pending;
int unsigned age, beat;
logic [7:0] len;
always @(posedge clk) begin
  if (!rst_n) begin
    remaining <= 0;
    pending <= 0;
    age <= 0;
    beat <= 0;
  end else if (ar_fire) begin
    if (pending) $fatal(1, "overlapping I reads");
    if (s_axi_arburst[1:0] != ((I_WRAP != 0 && |s_axi_arlen[7:0]) ? 2 : 1) ||
        s_axi_arsize[2:0] != 2 || (s_axi_arburst[1:0] == 1 &&
        s_axi_araddr[11:0] + 4*(1 + int'(s_axi_arlen[7:0])) > 4096))
      $fatal(1, "invalid instruction burst");
    pending <= 1;
    if (P1 != 0 && (s_axi_arlen[7:0] != (local_rom ? 0 : I_LINE_BYTES/4-1)))
      $fatal(1, "P1 routing error at %h", s_axi_araddr[31:0]);
    expected_latency <= requested_latency;
    remaining <= requested_latency - 1;
    age <= 1;
    beat <= 0;
    len <= s_axi_arlen[7:0];
  end else if (pending) begin
    age <= age + 1;
    if (remaining != 0) remaining <= remaining - 1;
    if (r_fire) begin
      beat <= beat + 1;
      if (s_axi_rlast[0]) pending <= 0;
    end
  end
  if (r_fire && (!pending || age != expected_latency + beat || s_axi_rresp[1:0] != 0 ||
                 s_axi_rlast[0] != (beat == len)))
    $fatal(1, "bad I response age=%0d latency=%0d beat=%0d", age, expected_latency, beat);
end
assert property (@(posedge clk) disable iff (!rst_n)
  s_axi_arvalid[0] && !s_axi_arready[0] |=>
  s_axi_arvalid[0] && $stable({s_axi_araddr[31:0],s_axi_arlen[7:0]}));
assert property (@(posedge clk) disable iff (!rst_n)
  s_axi_rvalid[0] && !s_axi_rready[0] |=>
  s_axi_rvalid[0] && $stable({s_axi_rdata[31:0],s_axi_rresp[1:0],s_axi_rlast[0]}));

// Sample exactly the interval used by the CoreMark port, excluding UART I/O.
bit measure;
int unsigned ticks, reads, wait_r, wait_ar, eligible, hits, overlap;
int unsigned branches, taken, branch_hits, taken_hits, data_reads, data_writes;
int unsigned beats, requests, cache_hits;
int trace_fd;
initial if ($test$plusargs("addresses")) trace_fd = $fopen("addresses.hex","w");
always @(posedge clk) begin
  if (cpu.retire_ev && (cpu.ir_q & 32'hfffff07f) == 32'hb0002073) begin
    if (measure) begin
      if (I_BURST == 0 && (pending || reads != beats)) $fatal(1, "unbalanced fetch counts");
      if (P1 != 0) $display("P1 local_reads=%0d",local_reads);
      if (I_BURST != 0)
        $display("BURST beats=%0d requests=%0d cache_hits=%0d",beats,requests,cache_hits);
      $display("SWEEP ticks=%0d reads=%0d wait_r=%0d wait_ar=%0d eligible=%0d hits=%0d overlap=%0d branches=%0d taken=%0d branch_hits=%0d taken_hits=%0d data_reads=%0d data_writes=%0d",
               ticks, reads, wait_r, wait_ar, eligible, hits, overlap, branches, taken,
               branch_hits, taken_hits, data_reads, data_writes);
      if (trace_fd) $fclose(trace_fd);
    end
    measure = !measure;
  end
  if (measure) begin
    ticks++;
    if (ar_fire) begin
      reads++;
      if (local_rom) local_reads++;
      if (trace_fd) $fdisplay(trace_fd,"%08x",s_axi_araddr[31:0]);
    end
    if (r_fire) beats++;
    if (c_i_arvalid && c_i_arready) begin
      requests++;
      if (!ar_fire) cache_hits++;
    end
    if (c_i_rready && !c_i_rvalid) wait_r++;
    if (c_i_arvalid && !c_i_arready) wait_ar++;
    if (cpu.early_seq || cpu.early_tgt) eligible++;
    if (cpu.ibuf_hit) hits++;
    if (cpu.ibuf_hit && cpu.early_cexec) overlap++;
    if (cpu.retire_ev && cpu.is_branch) begin
      branches++;
      if (cpu.br_take) taken++;
      if (cpu.ibuf_hit) branch_hits++;
      if (cpu.ibuf_hit && cpu.br_take) taken_hits++;
    end
    if (cpu.d_arvalid && cpu.d_arready) data_reads++;
    if (cpu.d_awvalid && cpu.d_awready) data_writes++;
  end
end
