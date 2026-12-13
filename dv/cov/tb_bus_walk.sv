// SPDX-License-Identifier: Apache-2.0
// Unit-level 3x5 fabric. Select destinations with bits 14:12 so both
// polarities of the upper address bits are meaningful on every route.
module tb_bus_walk;
  bit clk, rst_n, id, last, exclusive;
  bit [2:0] corrupt;
  wire [4:0] awlock, arlock;
  bit [31:0] addr, data;
  bit [7:0] len;
  bit [2:0] size, prot, av, wv, ar, bwait, rwait, sid;
  bit [3:0] cache, strb;
  bit [1:0] resp, burst, inject;
  bit [4:0] bv, rv, ready;
  wire [2:0] awr, wr, arr, br, rr, rlast, rid, bid;
  wire [4:0] aw, w, read_req, back, rack, wl;
  wire [14:0] aid, read_id;
  wire [159:0] wa, ra, wd;
  wire [95:0] rd;
  wire [5:0] bresp, rresp;
  wire [7:0] axchk;
  wire [4:0] wchk;
  wire [1:0] bchk;
  wire [5:0] rchk;
  wire error;
  wire [5:0] sb;
  wire [17:0] sr;
  wire [1:0] expected_b;
  wire [5:0] expected_r;
  axi_par_b #(.IDW(1)) db(.id,.resp(2'b11),.chk(expected_b));
  axi_par_r #(.IDW(1)) dr(.id,.resp(2'b11),.data('0),.last,.chk(expected_r));
  always #5 clk=!clk;
  axi_par_ax #(.IDW(1)) ac(.id,.addr,.len,.size,.burst(burst),.lock(exclusive),.cache,.prot,.chk(axchk));
  axi_par_w wc(.data,.strb,.last,.chk(wchk));
  axi_par_b #(.IDW(3)) bc(.id(sid),.resp,.chk(bchk));
  axi_par_r #(.IDW(3)) rc(.id(sid),.resp,.data,.last,.chk(rchk));
  wire [14:0] sh;
  wire [24:0] mh;
  for (genvar i=0; i<3; i++)
    assign sh[i*5+:5]= {4'b0,corrupt[i]} ^ ~{rwait[i],bwait[i],ar[i],wv[i],av[i]};
  for (genvar i=0; i<5; i++)
    assign mh[i*5+:5]=~{rv[i],bv[i],{3{ready[i]}}};
  axi_xbar #(.NM(3),.NS(5),.IDW(1),.MAXO(1),.PARITY(2),
      .S_MASK({5{32'h7000}}), .S_BASE({32'h4000,32'h3000,32'h2000,32'h1000,32'h0})) dut(
    .clk,.rst_n,.s_axi_awvalid(av),.s_axi_awready(awr),.s_axi_awaddr({3{addr}}),
    .s_axi_awid({3{id}}),.s_axi_awlen({3{len}}),.s_axi_awsize({3{size}}),
    .s_axi_awburst({3{burst}}),.s_axi_awcache({3{cache}}),.s_axi_awprot({3{prot}}),.s_axi_awlock({3{exclusive}}),.m_axi_awlock(awlock),
    .s_axi_wvalid(wv),.s_axi_wready(wr),.s_axi_wdata({3{data}}),.s_axi_wstrb({3{strb}}),.s_axi_wlast({3{last}}),
    .s_axi_bvalid(br),.s_axi_bready(bwait),.s_axi_bid(bid),.s_axi_bresp(bresp),
    .s_axi_arvalid(ar),.s_axi_arready(arr),.s_axi_araddr({3{addr}}),
    .s_axi_arid({3{id}}),.s_axi_arlen({3{len}}),.s_axi_arsize({3{size}}),
    .s_axi_arburst({3{burst}}),.s_axi_arcache({3{cache}}),.s_axi_arprot({3{prot}}),.s_axi_arlock({3{exclusive}}),.m_axi_arlock(arlock),
    .s_axi_rvalid(rr),.s_axi_rready(rwait),.s_axi_rdata(rd),.s_axi_rresp(rresp),.s_axi_rlast(rlast),.s_axi_rid(rid),
    .m_axi_awvalid(aw),.m_axi_awready(ready),.m_axi_awaddr(wa),.m_axi_awid(aid),
    .m_axi_wvalid(w),.m_axi_wready(ready),.m_axi_wdata(wd),.m_axi_wlast(wl),
    .m_axi_bvalid(bv),.m_axi_bready(back),.m_axi_bid({5{sid}}),.m_axi_bresp({5{resp}}),
    .m_axi_arvalid(read_req),.m_axi_arready(ready),.m_axi_araddr(ra),.m_axi_arid(read_id),
    .m_axi_rvalid(rv),.m_axi_rready(rack),.m_axi_rdata({5{data}}),.m_axi_rid({5{sid}}),
    .m_axi_rresp({5{resp}}),.m_axi_rlast({5{last}}),
    .s_axi_awchk({3{axchk}}),.s_axi_archk({3{axchk}}),.s_axi_wchk({3{wchk}}),
    .m_axi_bchk({5{bchk}}),.m_axi_rchk({5{rchk}}),.s_axi_hchk_in(sh),.m_axi_hchk_in(mh),
    .s_axi_bchk(sb),.s_axi_rchk(sr),.par_inj_i(inject),.par_err_o(error));
  task automatic tick;
    @(negedge clk);
    assert (error == ((|inject) || (|corrupt)));
  endtask
  initial begin
    repeat (3) tick(); rst_n=1;
    for (int m=0; m<3; m++) for (int s=0; s<5; s++) for (int k=0; k<8; k++) begin
      id=k[0]; sid={m[1:0],id};
      addr=(s<<12) | (id ? 32'hffff8000 : 0) | (k==1 ? 'hfff : k==6 ? 'h104 : 0);
      prot=id ? 7 : 0; cache=id ? 15 : 0;
      if(k==7) begin cache=3; prot=1; end
      // Halfword WRAP burst and a FIXED transfer with parity injection.
      burst=k==4 ? 2 : k==5 ? 0 : 1;
      len=k==3 ? 255 : (k==2 || k==4) ? 1 : 0;
      size=k==1 ? 0 : k==4 ? 1 : 2;
      strb=k==1 ? 8 : 15;
      resp=k==2 ? 2 : k==1 ? 3 : 0;
      av=1<<m; ar=av; ready=0;
      inject=k==5 ? 1 : 0; tick(); ready=1<<s; #1;
      assert (awr[m] && arr[m] && aw==ready && read_req==ready);
      assert (wa[s*32+:32]==addr && ra[s*32+:32]==addr);
      assert (aid[s*3+:3]==sid && read_id[s*3+:3]==sid);
      tick(); av=0; ar=0;
      for (int j=0; j<=int'(len); j++) begin
        last=j==int'(len);
        data={4{j[7:0]}} ^ (id ? '1 : 0);
        if (k==4) strb=j==0 ? 3 : 12;
        inject=k==5 ? 3 : 0;
        if(k==6) begin
          ready=0; wv=1<<m; rv=1<<s; rwait=0; tick();
          assert(!wr[m] && !rack[s] && rr[m]); ready=1<<s;
        end
        wv=1<<m; rv=1<<s; rwait=wv; #1;
        assert (wr[m] && w==ready && wd[s*32+:32]==data && wl[s]==last);
        assert (rack[s] && rr==wv && rd[m*32+:32]==data && rlast[m]==last);
        assert (rid[m]==id && rresp[m*2+:2]==resp);
        tick();
      end
      inject=k==5 ? 2 : 0; wv=0; rv=0; rwait=0; bv=1<<s; bwait=1<<m; #1;
      if(k==6) begin
        bwait=0; tick(); assert(!back[s] && br[m]); bwait=1<<m; #1;
      end
      assert (back[s] && br==bwait && bid[m]==id && bresp[m*2+:2]==resp);
      tick(); inject=0; bv=0; bwait=0; tick();
    end
    // Walk exclusive requests on all routes. The responder returns OKAY
    // (no exclusive monitor). Check forwarding, not reservation success.
    for(int m=0;m<3;m++) begin
      corrupt=1<<m; tick(); corrupt=0; tick();
      for(int s=0;s<5;s++) begin
        exclusive=1; addr=32'h01010000 | (s<<12); id=0; sid={m[1:0],id};
        len=0; size=2; burst=1; resp=0; last=1; strb=15;
        ready=1<<s; ar=1<<m; #1;
        assert(arr[m] && read_req==ready && arlock[s] && ra[s*32+:32]==addr);
        tick(); ar=0; rv=1<<s; rwait=1<<m; #1;
        assert(rack[s] && rr[m] && rlast[m] && rresp[m*2+:2]==0);
        tick(); rv=0; rwait=0; av=1<<m; #1;
        assert(awr[m] && aw==ready && awlock[s] && wa[s*32+:32]==addr);
        tick(); av=0; wv=1<<m; #1; assert(wr[m] && w[s] && wl[s]);
        tick(); wv=0; bv=1<<s; bwait=1<<m; #1;
        assert(back[s] && br[m] && bresp[m*2+:2]==0);
        tick(); bv=0; bwait=0; exclusive=0; ready=0; tick();
      end
    end
    // Unmapped burst. Hold both responses, checking locally generated parity.
    for(int m=0;m<3;m++) for(int k=0;k<3;k++) begin
      id=k[0]; addr='h7000; size=2; burst=1; len=3; av=1<<m; ar=av; #1;
      assert(awr[m] && arr[m] && !aw && !read_req);
      tick(); av=0; ar=0; wv=1<<m;
      for(int j=0;j<4;j++) begin
        last=j==3; #1; assert(wr[m] && w==0); tick();
      end
      wv=0;
      repeat(3) begin
        assert(br[m] && bid[m]==id && bresp[2*m+:2]==3 && sb[2*m+:2]==expected_b);
        tick();
      end
      bwait=1<<m; tick(); bwait=0;
      for(int j=0;j<4;j++) begin
        last=j==3; #1;
        assert(rr[m] && rid[m]==id && rresp[2*m+:2]==3 && rlast[m]==last);
        assert(rd[32*m+:32]==0 && sr[6*m+:6]==expected_r);
        rwait=1<<m; tick(); rwait=0;
      end
      tick(); assert(!rr && !br);
    end
    $display("PASS AXI parity, all 15 routes, single and burst transfers");
    $finish;
  end
  initial #100000 $fatal(1,"timeout");
endmodule
