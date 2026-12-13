// SPDX-License-Identifier: Apache-2.0
// Stall both early and normal AR on a straddling instruction, then fault its upper half.
module tb_fetch_fault;
  bit clk, rst_n, ready, valid;
  bit [1:0] resp;
  bit [31:0] data;
  wire ar, rready;
  wire [31:0] addr;
  always #5 clk = !clk;
  rv32i #(.RESET_PC(0), .ZICSR(1), .C_EXT(1), .FETCH_EARLY(2), .MISALIGN(0)) dut(
    .clk, .rst_n, .i_arvalid(ar), .i_araddr(addr), .i_arready(ready),
    .i_rvalid(valid), .i_rready(rready), .i_rresp(resp), .i_rdata(data),
    .irq_m_soft_i('0), .irq_m_timer_i('0), .irq_m_ext_i('0), .irq_fast_i('0), .irq_nm_i('0),
    .dm_halt_req_i('0), .dm_resume_req_i('0), .dm_acc_en_i('0), .dm_acc_write_i('0),
    .dm_acc_regno_i('0), .dm_acc_wdata_i('0), .d_awready('0), .d_wready('0),
    .d_bvalid('0), .d_bresp('0), .d_arready('0), .d_rvalid('0), .d_rdata('0), .d_rresp('0));
  task automatic tick;
    @(negedge clk);
  endtask
  initial #1000 $fatal(1, "timeout");
  initial begin
    repeat (3) tick();
    rst_n=1;
    while (!ar) tick();
    assert (addr==0);
    ready=1; tick(); ready=0;
    assert (rready);
    data=32'h0013_0001; // C.NOP followed by low half of ADDI
    valid=1; tick(); valid=0;
    repeat (3) begin
      assert (ar && addr==4);
      tick();
    end
    ready=1; tick(); ready=0;
    assert (rready && dut.fetch_hi_q);
    valid=1; resp=2; tick(); valid=0;
    assert (dut.g_zicsr.u_csr.mcause_q==1 && dut.g_zicsr.u_csr.mepc_v==2 &&
            dut.g_zicsr.u_csr.mtval_q==4);
    // Check a full-word store with misalignment support disabled after reset.
    rst_n=0; tick(); rst_n=1;
    while (!ar) tick();
    ready=1; tick(); ready=0;
    data=32'h00002023; resp=0; valid=1; tick(); valid=0;
    tick();
    assert (dut.d_wvalid && dut.d_wstrb==4'hf);
    $display("PASS straddling fetch stalls, access fault and word strobes");
    $finish;
  end
endmodule
