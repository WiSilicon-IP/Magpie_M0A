// SPDX-License-Identifier: Apache-2.0
module tb_soc_edges;
  bit clk, rst_n, sel, we, sys_ok, havereset, tck, tms, tdi;
  bit [6:0] a;
  bit [31:0] data, addr;
  wire [31:0] result, plic_rd, clint_rd;
  wire bv, arv, rr;
  wire [31:0] ra;
  bit arready, rv;
  always #5 clk=!clk;
  dm debug(.clk,.rst(!rst_n),.sys_rst_n(sys_ok),.hart_halted(1'b1),.hart_havereset(havereset),
    .dmi_req_en(sel),.dmi_req_addr(a),.dmi_req_write(we),.dmi_req_data(data),
    .dmi_resp_data(result),.acc_err(1'b1),.sba_awready(1'b1),.sba_wready(1'b1),
    .sba_arvalid(arv),.sba_araddr(ra),.sba_arready(arready),
    .sba_rvalid(rv),.sba_rready(rr),.sba_rdata(32'h89abcdef),.sba_rresp(2'b00),
    .sba_bvalid(bv),.sba_bready(bv),.sba_bresp(2'b10));
  dtm tap(.clk,.rst(!rst_n),.sys_rst_n(sys_ok),.tck,.tms,.tdi);
  clint timer(.clk,.resetn(rst_n),.en(1'b1),.addr,.wstrb(4'b0),.wdata(0),.rdata(clint_rd));
  soc_plic plic(.clk,.rst_n,.src('0),.en(1'b1),.addr,.wstrb(4'b0),.wdata(0),.rdata(plic_rd));
  bit req, hold_data;
  wire valid, last;
  wire [1:0] status;
  wire [31:0] reg_addr;
  axi4_to_reg #(.READ_LATENCY(1)) regs(.clk,.rst_n,.s_axi_arid('0),.s_axi_arvalid(req),
    .s_axi_araddr(32'h100),.s_axi_arsize(3'd2),.s_axi_arburst(2'd1),.s_axi_arlen(8'd1),
    .s_axi_awvalid(1'b0),.s_axi_wvalid(1'b0),.s_axi_rready(1'b1),.s_axi_rvalid(valid),
    .s_axi_rlast(last),.s_axi_rresp(status),.reg_rdata(32'h55),.reg_busy(1'b0),
    .reg_err(1'b0),.reg_rhold(hold_data),.reg_rerr(reg_addr==32'h104),.reg_addr);
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic put(input bit [6:0] index,input bit [31:0] x);
    sel=1; we=1; a=index; data=x; tick(); sel=0; we=0;
  endtask
  task automatic check(input bit [6:0] index,input bit [31:0] mask,x);
    a=index; sel=1; #1;
    assert((result&mask)==x) else $fatal(1,"DMI %h got %h expected %h",index,result,x);
    tick(); sel=0;
  endtask
  task automatic tapbit(input bit mode);
    tms=mode; tck=0; repeat(4) tick(); tck=1; repeat(4) tick();
  endtask
  initial begin
    repeat(3) tick(); rst_n=1; sys_ok=1; tick();
    addr='h4000; #1; assert(clint_rd=='1);
    addr='hbffc; #1; assert(clint_rd==0);
    addr=4; #1; assert(plic_rd==0);
    addr='h2000; #1; assert(plic_rd==0);
    addr='h200000; #1; assert(plic_rd==0);
    req=1; tick(); req=0; hold_data=1; repeat(2) tick(); assert(!valid);
    hold_data=0; tick(); assert(valid && !last && status==0);
    repeat(3) tick(); assert(valid && last && status==2 && reg_addr=='h104);
    tick();
    // Inject a reserved FSM encoding and check return to idle.
    force regs.state=3'd7; tick(); release regs.state; tick(); assert(regs.state==0);
    put('h10,1); havereset=1; tick(); havereset=0;
    check('h11,'hc0000,'hc0000);
    put(5,'hbeef); check(5,'1,'hbeef); check('h1d,'1,0); check('h30,'1,0);
    put('h17,'h01000000); put('h17,'h00220001); check('h16,'h700,'h200);
    put('h16,'h700); put('h17,'h00200000); check('h16,'h700,0);
    put('h17,'h00220001); tick(); check('h16,'h700,'h200); put('h16,'h700);
    sys_ok=0; put('h17,'h00220001); put('h3c,0); sys_ok=1;
    check('h16,'h700,'h400); check('h38,'h7000,'h7000);
    put('h38,'h67000); put('h3c,1); check('h38,'h7000,'h4000);
    put('h38,'h47000); put('h3c,2); repeat(3) tick(); check('h38,'h7000,'h2000);
    // Abstract command errors are sticky until an explicit W1C.
    put('h16,0); check('h16,'h700,'h400); put('h16,'h700);
    put('h38,'h147000); put('h39,3); check('h38,'h7000,'h3000);
    // Byte at lane 3, halfword at lane 2 and a full word.
    for(int i=0;i<3;i++) begin
      put('h38,'h117000 | (i<<17));
      put('h39,32'h104-(1<<i));
      repeat(3) begin tick(); assert(arv && ra=='h100); end
      arready=1; tick(); arready=0; assert(rr);
      rv=1; tick(); rv=0;
      check('h3c,'1,32'h89abcdef >> (32-(8<<i)));
      check('h39,'1,'h104);
    end
    // With autoincrement disabled the original address is retained.
    put('h38,'h140000); put('h39,'h180);
    arready=1; tick(); arready=0; rv=1; tick(); rv=0;
    check('h39,'1,'h180); check('h3c,'1,32'h89abcdef);
    put('h38,'h100000); put('h39,'h200);
    put('h39,'h204); check('h38,'h400000,'h400000);
    assert(arv && ra=='h200);
    // Disabling the DM must drain the pending read and discard its data.
    put('h10,0); tick(); assert(arv && ra=='h200);
    arready=1; tick(); arready=0; assert(rr);
    rv=1; tick(); rv=0; put('h10,1); check('h3c,'1,0);
    check('h38,'h607000,0);
    // Traverse Pause-IR / Exit2-IR and select BYPASS (all ones).
    tdi=1; repeat(6) tapbit(1); tapbit(0); tapbit(1); tapbit(1); tapbit(0); tapbit(0);
    repeat(4) tapbit(0); tapbit(1); tapbit(0); tapbit(0); tapbit(1); tapbit(1); tapbit(0);
    assert(tap.ir_r==31);
    tapbit(1); tapbit(0); tapbit(0); tapbit(0); tapbit(1); tapbit(1); tapbit(0);
    assert(tap.tap_state_r==1);
    // Direct capture-to-exit paths, then resume shifting after Pause.
    tapbit(0); tapbit(1); tapbit(1); tapbit(0); tapbit(1);
    assert(tap.tap_state_r==12);
    tapbit(0); tapbit(1); tapbit(0); assert(tap.tap_state_r==11);
    tapbit(1); tapbit(1); tapbit(1); assert(tap.tap_state_r==2);
    tapbit(0); tapbit(1); assert(tap.tap_state_r==5);
    tapbit(0); tapbit(0); assert(tap.tap_state_r==6);
    tapbit(1); tapbit(0); assert(tap.tap_state_r==4);
    tapbit(1); tapbit(1); tapbit(0); assert(tap.tap_state_r==1);
    $display("PASS register burst, interrupt registers, DMI errors and TAP pause");
    $finish;
  end
endmodule
