// SPDX-License-Identifier: Apache-2.0
// Every fast interrupt, including sources not wired in the integrated SoC.
module tb_vectors;
  bit clk, rst_n, halt, resume_req, access, wr;
  bit [15:0] regno;
  bit [14:0] fast;
  bit [31:0] wd;
  wire [31:0] rd;
  wire debug_mode, bad, error;
  always #5 clk=!clk;
  rv32i_dcls #(.RESET_PC(0), .ZICSR(1), .FAST_IRQ(1), .C_EXT(1), .DEBUG_STD(1)) dut(
    .clk,.rst_n,.i_arready(1'b1),.i_rdata(32'h00010001),.i_rvalid(1'b1),.i_rresp('0),
    .d_arready('0),.d_rdata('0),.d_rresp('0),.d_rvalid('0),
    .d_awready('0),.d_wready('0),.d_bresp('0),.d_bvalid('0),
    .irq_m_soft_i('0),.irq_m_timer_i('0),.irq_m_ext_i('0),.irq_fast_i(fast),.irq_nm_i('0),
    .dm_halt_req_i(halt),.dm_resume_req_i(resume_req),.dm_acc_en_i(access),
    .dm_acc_write_i(wr),.dm_acc_regno_i(regno),.dm_acc_wdata_i(wd),
    .debug_mode_o(debug_mode),.dm_acc_err_o(bad),.dm_acc_rdata_o(rd),
    .dcls_err_o(error),.dcls_selftest_i('0),.dcls_err_clr_i('0));
  task automatic tick;
    @(negedge clk);
    assert (!error);
  endtask
  task automatic write_csr(input bit [15:0] index, input bit [31:0] value);
    regno=index; wd=value; access=1; wr=1; tick();
    assert (!bad);
    wr=0; access=0;
  endtask
  initial begin
    for (int i=0; i<15; i++) begin
      rst_n=0; halt=1; repeat (4) tick(); rst_n=1;
      while (!debug_mode) tick();
      halt=0;
      write_csr('h7b1,32'hfffffffc);
      write_csr('h305,32'hffffff81);
      write_csr('h304,1<<(16+i));
      write_csr('h300,8);
      regno='1; access=1; #1; assert (bad);
      tick(); access=0; regno=0;
      resume_req=1; tick(); resume_req=0;
      fast=1<<i;
      while (!dut.u_main.g_zicsr.zc_irq_take) tick();
      tick(); fast=0;
      assert (dut.u_main.pc_q==32'hffffff80+4*(16+i));
      assert (dut.u_main.g_zicsr.zc_mcause==(32'h80000010+i));
      assert (dut.u_main.g_zicsr.zc_mepc==32'hfffffffe);
      repeat (6) tick();
    end
    $display("PASS 15 fast interrupt vectors, high PC and lockstep");
    $finish;
  end
  initial #20000 $fatal(1,"timeout");
endmodule
