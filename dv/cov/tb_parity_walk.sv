// SPDX-License-Identifier: Apache-2.0
// Exercise the optional parity paths on all eight APB slots. Check bits
// are generated independently of the bridge's internal parity functions.
module tb_parity_walk;
  bit clk, rst_n, aw, w, ar, take, ready, fault;
  bit [31:0] addr, data;
  bit [4:0] id;
  bit [2:0] prot;
  bit [2:0] size=2;
  bit [3:0] lanes=15;
  bit [3:0] cache;
  bit [1:0] inj;
  bit [7:0] len;
  bit final_w=1;
  wire [7:0] sel;
  wire [31:0] pa, pd, rd;
  wire [3:0] pac, pdc, strb;
  wire [2:0] pp;
  wire ena, wr, pc, sc, awr, arr, wready, bv, rv, last, error;
  wire [4:0] bid, rid, hc;
  wire [1:0] br, rr, bc;
  wire [5:0] rc;
  always #5 clk=!clk;
  function automatic logic [3:0] odd(input logic [31:0] x);
    for(int i=0;i<4;i++) odd[i]=~^x[8*i+:8];
  endfunction
  wire [7:0] ac={~^{prot,cache},~^{1'b0,2'b01,size},~^len,~^id,odd(addr)};
  axi2apb #(.PARITY(2),.APB_PARITY(1)) bridge(
    .clk,.rst_n,.pclken(1'b1),
    .s_axi_awid(id),.s_axi_awaddr(addr),.s_axi_awvalid(aw),.s_axi_awready(awr),
    .s_axi_awlen(len),.s_axi_awsize(size),.s_axi_awburst(2'b01),.s_axi_awprot(prot),
    .s_axi_awlock('0),.s_axi_awcache(cache),.s_axi_awchk(ac),
    .s_axi_wvalid(w),.s_axi_wready(wready),.s_axi_wdata(data),.s_axi_wstrb(lanes),
    .s_axi_wlast(final_w),.s_axi_wchk({~^{final_w,lanes},odd(data)}),
    .s_axi_bvalid(bv),.s_axi_bready(take),.s_axi_bid(bid),.s_axi_bresp(br),.s_axi_bchk(bc),
    .s_axi_arid(id),.s_axi_araddr(addr),.s_axi_arvalid(ar),.s_axi_arready(arr),
    .s_axi_arlen(len),.s_axi_arsize(size),.s_axi_arburst(2'b01),.s_axi_arprot(prot),
    .s_axi_arlock('0),.s_axi_arcache(cache),.s_axi_archk(ac),
    .s_axi_rvalid(rv),.s_axi_rready(take),.s_axi_rid(rid),.s_axi_rdata(rd),
    .s_axi_rresp(rr),.s_axi_rlast(last),.s_axi_rchk(rc),
    .s_axi_hchk_in(~{take,take,ar,w,aw}),.s_axi_hchk_out(hc),
    .paddr(pa),.psel(sel),.penable(ena),.pwrite(wr),.pwdata(pd),.pstrb(strb),.pprot(pp),
    .prdata({8{data}}),.pready({8{ready}}),.pslverr({8{fault}}),
    .prdata_chk({8{odd(data)}}),.presp_chk({8{~^{fault,ready}}}),
    .paddr_chk(pac),.pctrl_chk(pc),.pwdata_chk(pdc),.pstrb_chk(sc),
    .par_inj_i(inj),.par_err_o(error));
  task automatic tick;
    #1; assert(hc==~{rv,bv,arr,wready,awr});
    @(negedge clk);
    assert(error==(|inj));
  endtask
  initial begin
    repeat(3) @(negedge clk);
    rst_n=1;
    for(int slot=0;slot<8;slot++) for(int k=0;k<40;k++) begin
      data=k==0 ? 0 : k>=33 ? '1 : (32'b1<<(k-1));
      id=k[4:0]; prot=k[2:0]; cache=k[3:0];
      addr=32'h10000000+slot*4096+4*k;
      // Replay the SAT byte read at +3, then check every legal narrow lane.
      size=2; lanes=15;
      if(k>=34) begin
        size=k<38 ? 0 : 1;
        addr=32'h10000000+slot*4096+(k<38 ? 37-k : 2*(k-38));
        lanes=(size==0 ? 4'b0001 : 4'b0011)<<addr[1:0];
      end
      for(int op=0;op<2;op++) begin
        aw=op==1; ar=!aw;
        inj=k==1 ? 1 : 0;
        #1; assert(aw ? awr : arr);
        tick(); aw=0; ar=0; inj=0;
        if(op==1) begin
          w=1; #1; assert(wready); tick(); w=0;
        end
        #1; assert(!ena && sel==(8'b1<<slot)); tick();
        #1; assert(ena && sel==(8'b1<<slot) && wr==op[0] && pa=={addr[31:2],2'b00} && pp==prot);
        assert(pac==odd(pa) && pc==~^{ena,wr,pp} && sc==~^strb);
        if(wr) assert(pd==data && pdc==odd(pd) && strb==lanes);
        tick(); ready=1; fault=k==3; inj=k==2 ? 2 : 0;
        tick(); ready=0; inj=0;
        if(op==1) begin
          assert(bv && bid==id && br==(fault ? 2 : 0));
          assert(bc=={~^br,~^id});
        end else begin
          assert(rv && last && rd==data && rid==id && rr==(fault ? 2 : 0));
          assert(rc=={~^{last,rr},~^id,odd(rd)});
        end
        take=1; tick(); take=0; fault=0;
      end
    end
    size=2; lanes=15;
    // Exercise protected address updates across a byte carry.
    tick(); addr=32'h100000fc; len=1; aw=1; tick(); aw=0;
    ready=1;
    for(int j=0;j<2;j++) begin
      tick(); w=1; final_w=j==1; tick(); w=0;
      tick(); assert(ena && pa==addr+4*j && pac==odd(pa)); tick();
    end
    assert(bv && br==0 && bc=={~^br,~^id}); take=1; tick(); take=0;
    ar=1; tick(); ar=0;
    for(int j=0;j<2;j++) begin
      tick(); assert(ena && pa==addr+4*j && pac==odd(pa)); tick();
      assert(rv && rd==data && rr==0 && last==(j==1) && rc=={~^{last,rr},~^id,odd(rd)});
      take=1; tick(); take=0;
    end
    addr=32'h10008000; len=0; ar=1; tick(); ar=0;
    assert(rv && last && rr==3 && !sel && rc=={~^{last,rr},~^id,4'hf});
    take=1; tick();
    $display("PASS 643 protected AXI/APB transactions, parity injection and response checks");
    $finish;
  end
  initial #100000 $fatal;
endmodule
