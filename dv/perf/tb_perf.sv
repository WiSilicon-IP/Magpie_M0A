// SPDX-License-Identifier: Apache-2.0
// Copyright (c) 2026 WiSilicon. All rights reserved.
// 效能量測頂層：magpie_m0_top 從 Boot ROM 執行量測程式（dv/perf/coremark），
// 解碼 UART TX（BAUD 除數 0 = 每 bit 16 cycle）並輸出；看到 "M0PERF done" 結束。
module tb_perf;
  localparam int BIT = 16;
  logic clk = 0, reset_n = 0;
  wire tx;
  wire [31:0] gpio_o, gpio_oe;
  longint unsigned cycles = 0, max_cycles = 400_000_000;
  string line = "";
  wire dcls_err;
  // No overrides in the default measurement. Keep the board preset
  // identical to the FPGA wrappers and change one knob for each ablation.
  magpie_m0_top
`ifdef PERF_TINY
    #(.M0_CONFIG(4))
`elsif PERF_P5
    #(.M0_CONFIG(3), .IBUF_ENTRIES(256), .IBUF_MODE(`P5_MODE),
      .IBUF_COMPACT(1), .IBUF_SUPPRESS(1),
      .I_BURST(1), .I_LINES(32), .I_SYNC_RAM(1), .I_WRAP(`P5_WRAP), .I_WAYS(`P5_WAYS),
      .I_LOCAL_ROM_KB(`P5_LOCAL), .I_CACHE_SRAM(`P5_RAM), .I_EXEC_KB(40),
      .I_LINE_INVAL(`P5_INV), .IBUF_SRAM_KB(`P5_KB))
`elsif PERF_P23
    #(.M0_CONFIG(3), .IBUF_ENTRIES(`P23_DEPTH), .IBUF_MODE(`P23_MODE),
`ifdef PERF_P4
      .IBUF_SUPPRESS(`PERF_P4),
`endif
      .IBUF_COMPACT(`P23_COMPACT), .I_BURST(1), .I_SYNC_RAM(1),
      .I_LOCAL_ROM_KB((`P23_LINES == 1) ? 64 : 0), .I_LINES(`P23_LINES))
`elsif PERF_P1SMALL
    #(.M0_CONFIG(1), .I_BURST(1))
`elsif PERF_P1BALANCED
    #(.M0_CONFIG(2), .I_BURST(1))
`elsif PERF_P1128
    #(.M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128))
`elsif PERF_P1256
    #(.M0_CONFIG(3), .I_BURST(1))
`elsif PERF_P1FF128
    #(.M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128), .RF_LATCH(0), .IBUF_LATCH(0))
`elsif PERF_P1FF256
    #(.M0_CONFIG(3), .I_BURST(1), .RF_LATCH(0), .IBUF_LATCH(0))
`elsif PERF_P1MIXED
    #(.M0_CONFIG(3), .I_BURST(1), .I_LOCAL_ROM_KB(16))
`elsif PERF_P1REMOTE
    #(.M0_CONFIG(3), .I_BURST(1), .I_LOCAL_ROM_KB(0))
`elsif PERF_BASELINE
    #(.FETCH_EARLY(1), .LSU_EARLY(0), .MUL_CYCLES(4), .DIV_EARLY(0),
      .ROM_FAST(0), .IBUF(0))
`elsif PERF_SMALL
    #(.P1(0), .M0_CONFIG(1))
`elsif PERF_SMALL16
    #(.P1(0), .M0_CONFIG(1), .I_BURST(1))
`elsif PERF_LINE16
    #(.P1(0), .M0_CONFIG(2), .I_BURST(1), .I_LINE_BYTES(16))
`elsif PERF_LINE32
    #(.P1(0), .M0_CONFIG(2), .I_BURST(1))
`elsif PERF_CACHE512
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1))
`elsif PERF_CACHE128
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128), .I_LINE_BYTES(32), .I_LINES(16))
`elsif PERF_CACHE128X16
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128), .I_LINE_BYTES(16), .I_LINES(32))
`elsif PERF_CACHE64X16
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(64), .I_LINE_BYTES(16), .I_LINES(32))
`elsif PERF_CACHE128X8
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128), .I_LINE_BYTES(16), .I_LINES(8))
`elsif PERF_CACHE128X16LINES
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128), .I_LINE_BYTES(16), .I_LINES(16))
`elsif PERF_CACHE256X16
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(256), .I_LINE_BYTES(16), .I_LINES(32))
`elsif PERF_CACHE256X32
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(256), .I_LINE_BYTES(32), .I_LINES(16))
`elsif PERF_CACHE128X32L8
    #(.P1(0), .M0_CONFIG(3), .I_BURST(1), .IBUF_ENTRIES(128), .I_LINE_BYTES(32), .I_LINES(8))
`elsif PERF_SINGLE256
    #(.P1(0), .M0_CONFIG(3), .IBUF_ENTRIES(256))
`elsif PERF_UNCACHED
    #(.P1(0), .M0_CONFIG(2), .ROM_FAST(0), .IBUF(0))
`elsif PERF_BALANCED
    #(.P1(0), .M0_CONFIG(2))
`elsif PERF_PERFORMANCE
    #(.P1(0), .M0_CONFIG(3))
`elsif PERF_BOARD
    #(.FPGA_TIMING(1))
`elsif PERF_NO_IBUF
    #(.IBUF(0))
`elsif PERF_MUL1
    #(.MUL_CYCLES(1))
`endif
    dut (
    .clk(clk), .reset_n(reset_n), .uart_rx_i(1'b1), .uart_tx_o(tx),
    .gpio_i(32'd0), .gpio_o(gpio_o), .gpio_oe(gpio_oe),
    .i2c_scl_i(1'b1), .i2c_sda_i(1'b1), .i2c_scl_pull(), .i2c_sda_pull(),
    .dcls_err_o(dcls_err), .dcls_st_ok_o(), .dcls_selftest_i(1'b0), .dcls_err_clr_i(1'b0), .dcls_fi_i(1'b0),
    .tck_i(1'b0), .tms_i(1'b1), .tdi_i(1'b0), .tdo_o(), .nmi_i(1'b0));
`ifdef PERF_TINY
  initial begin
    if (dut.IBUF || dut.I_BURST || dut.LSU_EARLY || dut.DIV_EARLY ||
        dut.FETCH_EARLY != 1 || dut.MUL_CYCLES != 2 || !dut.RF_LATCH)
      $fatal(1, "Unexpected ASIC Tiny configuration");
  end
`endif
  always #10 clk = ~clk;
  always @(posedge clk) begin
    if (reset_n && dcls_err) $fatal(1, "DCLS mismatch");
    cycles <= cycles + 1;
    if (cycles >= max_cycles) $fatal(1, "timeout after %0d cycles", cycles);
  end
  initial begin
    void'($value$plusargs("max_cycles=%d", max_cycles));
    repeat (5) @(posedge clk);
    reset_n = 1;
  end
  // UART 接收：起始位元中央取樣
  initial begin
    logic [7:0] b;
    forever begin
      @(negedge tx);
      repeat (BIT / 2) @(posedge clk);
      if (tx) continue;
      for (int i = 0; i < 8; i++) begin
        repeat (BIT) @(posedge clk);
        b[i] = tx;
      end
      repeat (BIT) @(posedge clk);
      if (b == 8'h0a) begin
        $display("%s", line);
        if (line == "M0PERF done") begin
          $display("M0PERF sim_cycles=%0d", cycles);
          $finish;
        end
        line = "";
      end else if (b != 8'h0d) begin
        line = {line, string'(b)};
      end
    end
  end
`ifdef PERF_TRACE
  bit tracing;
  int elapsed;
  always @(posedge clk) begin
    if (dut.cpu.retire_ev && (dut.cpu.ir_q & 32'hfffff07f) == 32'hb0002073) begin
      if (tracing) begin
        $display("SAMPLES %0d", elapsed);
        $finish;
      end else begin
        $dumpfile("core.saif");
        $dumpvars(0, dut.cpu);
        tracing = 1;
      end
    end
    if (tracing) elapsed++;
  end
`endif
`ifdef PERF_ACTIVITY
  // Sample primary inputs between the two retired CSR reads in CoreMark.
  wire [148:0] pins = {dut.cpu.rst_n, dut.cpu.i_arready, dut.cpu.i_rdata,
    dut.cpu.i_rresp, dut.cpu.i_rvalid, dut.cpu.d_arready, dut.cpu.d_rdata,
    dut.cpu.d_rresp, dut.cpu.d_rvalid, dut.cpu.d_awready, dut.cpu.d_wready,
    dut.cpu.d_bresp, dut.cpu.d_bvalid, dut.cpu.dm_halt_req_i, dut.cpu.dm_resume_req_i,
    dut.cpu.dm_acc_en_i, dut.cpu.dm_acc_write_i, dut.cpu.dm_acc_regno_i,
    dut.cpu.dm_acc_wdata_i, dut.cpu.irq_m_soft_i, dut.cpu.irq_m_timer_i,
    dut.cpu.irq_m_ext_i, dut.cpu.irq_fast_i, dut.cpu.irq_nm_i};
  bit [$bits(pins)-1:0] prev;
  int unsigned ones[$bits(pins)], flips[$bits(pins)], samples;
  bit measuring;
`ifdef PERF_P5
  int unsigned fetches, bursts, flushes, ram_exec, l0hits;
`endif
`ifdef PERF_P4
  int unsigned touches, writes;
`endif
  always @(posedge clk) begin
    if (dut.cpu.retire_ev && (dut.cpu.ir_q & 32'hfffff07f) == 32'hb0002073) begin
      if (measuring) begin
        $display("SAMPLES %0d", samples);
`ifdef PERF_P5
        $display("L1 fetches=%0d bursts=%0d flushes=%0d ram_exec=%0d hits=%0d",
                 fetches, bursts, flushes, ram_exec, l0hits);
`endif
`ifdef PERF_P4
        $display("IBUF touches=%0d writes=%0d", touches, writes);
`endif
        for (int i = $bits(pins)-1; i >= 0; i--)
          $display("ACT %0d %0d", ones[i], flips[i]);
      end
      measuring = !measuring;
    end
    if (measuring) begin
      for (int i = 0; i < $bits(pins); i++) begin
        ones[i] += pins[i];
        flips[i] += pins[i] ^ prev[i];
      end
`ifdef PERF_P4
      touches += dut.cpu.u_ifu.g_ibuf.touch;
      writes += dut.cpu.u_ifu.g_ibuf.fill;
`endif
`ifdef PERF_P5
      fetches += dut.s_axi_arvalid[0] && dut.s_axi_arready[0];
      bursts += dut.s_axi_arvalid[0] && dut.s_axi_arready[0] && |dut.s_axi_arlen[7:0];
      flushes += dut.i_flush;
      ram_exec += dut.cpu.retire_ev && dut.cpu.pc_q[31];
      l0hits += dut.cpu.ibuf_hit;
`endif
      samples++;
    end
    prev = pins;
  end
`endif
endmodule
