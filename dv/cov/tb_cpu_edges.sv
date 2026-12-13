// SPDX-License-Identifier: Apache-2.0
// Exercise the C-off alignment checks, abstract registers and RNMI priority.
module tb_cpu_edges;
  bit clk, reset_n, halt, resume_req, access, write_en, nmi;
  bit [15:0] regno, parcel;
  bit [31:0] insn, wd;
  wire [31:0] rd, expanded;
  wire debug_mode, bad, illegal;
  always #5 clk = !clk;
  rv32i_cdec dec(.c_i(parcel),.i_o(expanded),.illegal_o(illegal));
  rv32i #(.RESET_PC(32'h100),.ZICSR(1),.RNMI(1),.DEBUG_STD(1),
          .RNMI_VEC(32'h200),.RNMI_EXC_VEC(32'h280)) dut(
    .clk,.rst_n(reset_n),.i_arready(1'b1),.i_rdata(insn),.i_rvalid(1'b1),.i_rresp(2'b0),
    .d_arready(1'b0),.d_rdata(0),.d_rresp(2'b0),.d_rvalid(1'b0),
    .d_awready(1'b0),.d_wready(1'b0),.d_bresp(2'b0),.d_bvalid(1'b0),
    .irq_m_soft_i(1'b0),.irq_m_timer_i(1'b0),.irq_m_ext_i(1'b0),.irq_fast_i(15'b0),.irq_nm_i(nmi),
    .dm_halt_req_i(halt),.dm_resume_req_i(resume_req),.dm_acc_en_i(access),
    .dm_acc_write_i(write_en),.dm_acc_regno_i(regno),.dm_acc_wdata_i(wd),
    .debug_mode_o(debug_mode),.dm_acc_err_o(bad),.dm_acc_rdata_o(rd));
  wire stopped;
  wire [2:0] cause;
  rv32i plain(.clk,.rst_n(reset_n),.i_arready(1'b1),.i_rdata(32'h00100073),
    .i_rvalid(1'b1),.i_rresp(2'b0),.dm_halt_req_i(halt),.dm_resume_req_i(1'b0),
    .dm_acc_en_i(1'b0),.dm_acc_write_i(1'b0),.dm_acc_regno_i(16'b0),.dm_acc_wdata_i(0),
    .irq_m_soft_i(1'b0),.irq_m_timer_i(1'b0),.irq_m_ext_i(1'b0),.irq_fast_i(15'b0),.irq_nm_i(1'b0),
    .halt_o(stopped),.halt_cause_o(cause));
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic check_reg(input bit [15:0] a,input bit [31:0] x);
    regno=a; access=1; write_en=1; wd=x;
    tick(); assert (!bad); write_en=0;
    #1; assert (!bad && rd==x) else $fatal(1,"reg %h got %h expected %h",a,rd,x);
    access=0;
  endtask
  task automatic execute(input bit [31:0] word);
    insn=word; resume_req=1; tick(); resume_req=0;
    while (dut.state_q!=3) tick();
  endtask
  bit en,st,clr,ext_err;
  wire err,ok;
  wire [7:0] count;
  dcls_cmp #(.PEND_LIM(4)) cmp(.clk,.rst_ni(reset_n),.en_i(en),.a_i(2'd0),.b_i(2'd0),
      .ext_err_i(ext_err),.selftest_i(st),.clr_i(clr),.err_o(err),.st_ok_o(ok),.cnt_o(count));
  initial begin
    #100000; $fatal(1,"timeout");
  end
  initial begin
    int n;
    n=0;
    for (int i=0;i<65536;i++) begin
      parcel=i[15:0]; #1;
      if (parcel[1:0]!=3 && illegal) n++;
      if (!illegal) assert (expanded[1:0]==3);
    end
    assert(n==20329) else $fatal(1,"illegal parcels %d",n);
    tick(); reset_n=1; halt=1; tick(); assert(debug_mode);
    halt=0;
    // Pulse halt during address issue and drop it before retirement.
    insn=32'h13; resume_req=1; tick(); resume_req=0;
    assert (dut.state_q==1);
    halt=1; tick(); halt=0;
    assert (dut.u_dbg.halt_pend_q && !debug_mode);
    repeat(2) tick();
    assert (debug_mode && !dut.u_dbg.halt_pend_q && dut.u_dbg.dpc_q==30'h41);
    check_reg('h7b1,32'hfffffffc); check_reg('h7b1,0);
    check_reg('h340,'1); check_reg('h340,0);
    check_reg('h320,5); check_reg('hb00,123); check_reg('hb80,321);
    check_reg('hb02,7); check_reg('hb82,8); check_reg('h343,32'hfeed);
    check_reg('h740,32'hcafe); check_reg('h741,32'h80); check_reg('h7b1,32'h100);
    check_reg('h1001,32'h5a);
    regno='h7b0; wd=4; access=1; write_en=1; tick(); access=0; write_en=0;
    execute(32'h13); tick(); assert(debug_mode && dut.u_dbg.dpc_q==30'h41);
    regno='h7b0; wd='h8000; access=1; write_en=1; tick(); access=0; write_en=0;
    execute(32'h00100073); tick(); assert(debug_mode);
    regno='h7b0; wd=0; access=1; write_en=1; tick(); access=0; write_en=0;
    check_reg('h744,32'h1808);
    execute(32'h0020006f); assert(dut.mis_insn && dut.ex_trap);
    tick(); assert(dut.g_zicsr.u_csr.mcause_q==0);
    insn=32'h00100073;
    while(dut.state_q!=3) tick();
    nmi=1; #1; assert(dut.g_zicsr.u_csr.rnmi_take && dut.g_zicsr.u_csr.trap_i);
    tick(); nmi=0; assert(dut.pc_q=='h200);
    reset_n=0; repeat(2) tick(); reset_n=1; insn=32'h13;
    repeat(6) tick(); assert(stopped && cause==3);
    halt=1; tick(); assert(plain.state_q==6); halt=0;
    st=1; tick(); st=0; repeat(6) tick(); assert(err && !ok);
    en=1; st=1; tick(); st=0; en=0; repeat(4) tick(); assert(err && !ok);
    en=1; st=1; tick(); st=0; repeat(3) tick(); assert(ok);
    clr=1; tick(); assert(!err && count==0);
    // External error wins over a simultaneous clear.
    ext_err=1; tick(); assert(err && count==1);
    ext_err=0; tick(); assert(!err && count==0);
    $display("PASS compressed decode, debug, alignment, RNMI and DCLS timeouts");
    $finish;
  end
endmodule
