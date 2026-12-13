// SPDX-License-Identifier: Apache-2.0
module tb_ip_edges;
  bit clk,rst_n,aw,w,ar,final_w,invalid,sel,enable;
  wire b,r,last,wr,done;
  wire [1:0] br,rr;
  wire [31:0] addr=invalid ? 0 : 32'h10000000;
  always #5 clk=!clk;
  tb_m0_xbar #(.PARITY(1)) crossbar(.clk,.reset_n(rst_n),.done);
  axi2apb #(.NSLV(3)) bridge(.clk,.rst_n,.pclken(1'b1),.pready('1),.pslverr('0),.prdata('0),
    .s_axi_awvalid(aw),.s_axi_awaddr(addr),.s_axi_awsize(3'd2),.s_axi_awburst(2'd1),.s_axi_awlen(8'd1),
    .s_axi_wdata('0),.s_axi_wstrb('1),.s_axi_wvalid(w),.s_axi_wlast(final_w),.s_axi_wready(wr),
    .s_axi_bready(1'b1),.s_axi_bvalid(b),.s_axi_bresp(br),
    .s_axi_arvalid(ar),.s_axi_araddr(addr),.s_axi_arsize(3'd2),.s_axi_arburst(2'd1),.s_axi_arlen(8'd1),
    .s_axi_rready(1'b1),.s_axi_rvalid(r),.s_axi_rresp(rr),.s_axi_rlast(last));
  wire eb,er,el;
  axi_xbar_decerr dec(.clk,.rst_n,.aw_req(aw),.w_req(w),.wlast(final_w),.bready(1'b1),.bvalid(eb),
    .ar_req(ar),.arlen(8'd1),.rready(1'b1),.rvalid(er),.rlast(el),.arid('0),.awid('0));
  apb_uart uart(.pclk(clk),.presetn(rst_n),.pclken(1'b1),.psel(sel),.penable(enable),.pwrite(1'b1),
    .paddr(12'hc),.pwdata(32'd2),.pstrb('1),.pprot('0),.uart_rx_i(1'b1));
  task automatic tick;
    @(negedge clk);
  endtask
  initial begin
    #20000; $fatal(1,"timeout");
  end
  initial begin
    repeat(3) tick(); rst_n=1; tick();
    for(int i=0;i<2;i++) begin
      invalid=i[0]; aw=1; tick(); aw=0;
      w=1; final_w=0; assert(wr); tick(); w=0;
      while(!wr) tick();
      w=1; final_w=1; tick(); w=0; assert(eb);
      while(!b) tick();
      assert(br==(invalid ? 3 : 0)); tick();
      ar=1; tick(); ar=0; assert(er && !el);
      fork
        begin tick(); assert(er && el); end
        begin
          for(int j=0;j<2;j++) begin
            while(!r) tick();
            assert(rr==(invalid ? 3 : 0) && last==j[0]); tick();
          end
        end
      join
    end
    sel=1; tick(); enable=1; tick(); enable=0; sel=0;
    assert(uart.ctrl_rxen);
    // Inject a reserved RX state, then check recovery on a baud tick.
    force uart.rst_q=3'd7; tick(); release uart.rst_q;
    while(!uart.tick) tick();
    tick(); assert(uart.rst_q==0);
    wait(done);
    $display("PASS burst, decode error, UART recovery and parity-enabled xbar");
    $finish;
  end
endmodule
