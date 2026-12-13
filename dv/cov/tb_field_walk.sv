// SPDX-License-Identifier: Apache-2.0
module tb_field_walk;
  bit clk,rst_n,sel,phase,wr,msel,psel,go,take,tck,tms,tdi,ok;
  bit have_reset,accept,respond;
  wire auth_we;
  bit seen_auth;
  always @(posedge clk) if(auth_we) seen_auth<=1;
  bit [31:0] addr,data,auth;
  bit [3:0] id;
  wire [31:0] gpio,pr,cr,rd;
  wire [3:0] bid,rid;
  wire [1:0] mid,mbid;
  wire ready,err,alert,bv,rv,last,mrv,mlast,mbv;
  wire [1:0] mr,mb;
  always #5 clk=!clk;
  apb_gpio #(.SAFETY(1)) port(.pclk(clk),.presetn(rst_n),.pclken(1'b1),
    .psel(sel),.penable(phase),.pwrite(wr),.paddr(addr[11:0]),.pwdata(data),
    .pstrb(wr ? 4'hf : 0),.pprot(id[2:0]),.prdata(gpio),.pready(ready),.pslverr(err),
    .gpio_i('0),.safety_err_i('0),.safety_req_o(alert));
  soc_plic #(.NSRC(31)) plic(.clk,.rst_n,.src('0),.en(psel),.addr,.wstrb(wr ? 4'hf : 0),
    .wdata(data),.rdata(pr));
  clint cl(.clk,.resetn(rst_n),.en(psel),.addr,.wstrb('0),.wdata('0),.rdata(cr));
  axi_xbar_decerr dec(.clk,.rst_n,.aw_req(go),.awid(id),.w_req(go),.wlast(1'b1),
    .bid,.bready(take),.bvalid(bv),.ar_req(go),.arid(id),.arlen(8'hff),
    .rid,.rvalid(rv),.rready(take),.rlast(last));
  m0_axi_mem mem(.clk,.rst_n,.awvalid(msel),.awid(id[1:0]),.awaddr(addr),
    .wvalid(msel),.wlast(1'b1),.wdata(data),.wstrb(4'hf),.bready(take),
    .bid(mbid),.bvalid(mbv),.bresp(mb),.arvalid(go),.arid(id[1:0]),.araddr(0),
    .arlen(8'hff),.arburst(2'b01),.rready(take),.rid(mid),.rvalid(mrv),
    .rlast(mlast),.rdata(rd),.rresp(mr));
  dtm #(.AUTH(1)) tap(.clk,.rst(!rst_n),.sys_rst_n(rst_n),.tck,.tms,.tdi,
    .auth_ok_i(ok),.authbusy_i(!ok),.sba_en_i(ok),.authdata_rdata_i(auth),
    .hart_halted('0),.hart_havereset(have_reset),.authdata_we_o(auth_we),.acc_rdata('0),.acc_err('0),
    .sba_awready('0),.sba_wready('0),.sba_bvalid('0),.sba_bresp('0),
    .sba_arready(accept),.sba_rvalid(respond),.sba_rresp('0),.sba_rdata(32'h12345678));
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic apb(input int offset,x,input bit write);
    sel=1; addr=offset; data=x; wr=write; tick(); phase=1; #1;
    assert(ready && !err && !alert);
    if(!write) assert(gpio==x);
    tick(); sel=0; phase=0; wr=0;
  endtask
  task automatic step(input bit mode,d);
    tms=mode; tdi=d; tck=0; repeat(4) tick(); tck=1; repeat(4) tick();
  endtask
  task automatic scan(input bit [40:0] payload);
    step(1,0); step(0,0); step(0,0);
    for(int i=0;i<41;i++) step(i==40,payload[i]);
    step(1,0); step(0,0); repeat(8) tick();
  endtask
  initial begin
    repeat(3) tick(); rst_n=1;
    for(int k=0;k<2;k++) begin
      id=k==0 ? 15 : 0;
      for(int i=0;i<256;i++) begin
        addr=4*i; data=32'hff00aa55^i; msel=1; tick(); msel=0;
        assert(mbv && mb==0 && mbid==id[1:0]); take=1; tick(); take=0;
      end
      go=1; tick(); go=0;
      assert(bv && bid==id);
      for(int i=0;i<256;i++) begin
        assert(rv && rid==id && last==(i==255));
        assert(mrv && mid==id[1:0] && mr==0 && mlast==last && rd==(32'hff00aa55^i));
        take=1; tick(); take=0;
      end
      assert(!rv && !mrv);
    end
    psel=1;
    for(int i=2;i<32;i++) begin
      addr=1<<i; tick(); addr=0; tick(); assert(cr==0);
    end
    for(int i=0;i<2;i++) begin
      addr='h2000; data=i==0 ? '1 : 0; wr=1; tick(); wr=0; #1;
      assert(pr==(data&32'hfffffffe)); tick();
      addr='h200000; wr=1; tick(); wr=0; #1; assert(pr==(data&7)); tick();
    end
    psel=0;
    for(int i=0;i<10;i++) begin
      id=4'(i);
      addr=i<5 ? 20+4*i : i==9 ? 84 : 64+4*(i-5);
      apb(addr,1,1); apb(addr,1,0); apb(addr,0,1); apb(addr,0,0);
    end
    apb('h58,1,1); apb('h58,1,0); apb('h14,1,1); apb('h14,0,0);
    // Scan AUTHDATA through the DTM and check the captured DM response.
    repeat(6) step(1,0); step(0,0);
    step(1,0); step(1,0); step(0,0); step(0,0);
    for(int i=0;i<5;i++) step(i==4,i==0 || i==4);
    step(1,0); step(0,0); assert(tap.ir_r==17);
    scan({7'h10,32'd1,2'd2});
    for(int i=0;i<4;i++) begin
      auth=i[0] ? '1 : 0; ok=i[1]; scan({7'h30,32'd0,2'd1});
      assert(tap.last_dmi_read_data_r==auth);
    end
    scan({7'h30,32'habcdef01,2'd2}); assert(seen_auth);
    have_reset=1; tick(); have_reset=0;
    scan({7'h11,32'd0,2'd1}); assert(tap.last_dmi_read_data_r[19:18]==3);
    scan({7'h38,32'h88000,2'd2}); // Unsupported access size, read-on-data
    scan({7'h3c,32'd0,2'd1}); scan({7'h38,32'd0,2'd1});
    assert(tap.last_dmi_read_data_r[19:15]==5'b10001 && tap.last_dmi_read_data_r[14:12]==4);
    scan({7'h38,32'h4f000,2'd2}); // Clear error and start word read on data access
    scan({7'h3c,32'd0,2'd1}); assert(tap.sba_arvalid);
    scan({7'h10,32'd0,2'd2}); assert(tap.sba_arvalid);
    accept=1; tick(); accept=0; assert(tap.sba_rready);
    respond=1; tick(); respond=0; assert(!tap.sba_busy);
    scan({7'h10,32'd1,2'd2});
    scan({7'h3c,32'd0,2'd1}); assert(tap.last_dmi_read_data_r==0);
    rst_n=0; ok=0; auth=0; tick(); tick();
    $display("PASS GPIO protection, PLIC, SRAM and DECERR INCR256, DTM AUTHDATA");
    $finish;
  end
  initial #150000 $fatal;
endmodule
