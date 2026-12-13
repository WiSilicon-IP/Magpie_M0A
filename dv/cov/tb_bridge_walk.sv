// SPDX-License-Identifier: Apache-2.0
// Check both bridges against the same INCR burst sequence and seeded traffic, including
// response backpressure, target stalls and injected downstream errors.
module bridge_walk #(parameter bit APB=0, parameter int LATENCY=0)
    (input bit clk, output bit done);
  bit rst_n, aw, w, ar, last, accept, stall, fault;
  bit qual=1;
  bit [1:0] burst=1;
  bit reject;
  bit [1:0] expected;
  bit [31:0] addr, data;
  bit [7:0] len;
  function automatic logic [31:0] beat_addr(input int i);
    int span;
    span=4*(int'(len)+1);
    case (burst)
      0: return addr;
      2: return addr - addr%span + (addr+4*i)%span;
      default: return addr+4*i;
    endcase
  endfunction
  bit [4:0] id;
  wire awready, wready, arready, bv, rv, rl;
  wire [31:0] rd, target_addr, target_data;
  wire [4:0] bid, rid;
  wire [1:0] br, rr;
  wire active, writing;
  if (APB) begin : g_apb
    wire [7:0] sel;
    wire enable;
    assign active = qual && |sel && enable && !stall;
    axi2apb #(.BASE(32'hffff0000)) dut(
      .pclken(qual), .psel(sel), .penable(enable), .pwrite(writing),
      .paddr(target_addr), .pwdata(target_data), .prdata({8{target_addr}}),
      .pready({8{!stall}}), .pslverr({8{fault}}), .s_axi_awprot(id[2:0]), .s_axi_arprot(id[2:0]),
      .clk, .rst_n, .s_axi_awid(id), .s_axi_awaddr(addr), .s_axi_awlen(len),
      .s_axi_awsize(3'd2), .s_axi_awburst(burst), .s_axi_awvalid(aw), .s_axi_awready(awready),
      .s_axi_wdata(data), .s_axi_wstrb(4'hf), .s_axi_wlast(last), .s_axi_wvalid(w), .s_axi_wready(wready),
      .s_axi_bvalid(bv), .s_axi_bready(accept), .s_axi_bid(bid), .s_axi_bresp(br),
      .s_axi_arid(id), .s_axi_araddr(addr), .s_axi_arlen(len), .s_axi_arsize(3'd2),
      .s_axi_arburst(burst), .s_axi_arvalid(ar), .s_axi_arready(arready),
      .s_axi_rvalid(rv), .s_axi_rready(accept), .s_axi_rdata(rd), .s_axi_rid(rid),
      .s_axi_rlast(rl), .s_axi_rresp(rr));
  end else begin : g_reg
    wire [3:0] mask;
    assign writing = |mask;
    axi4_to_reg #(.READ_LATENCY(LATENCY)) dut(
      .reg_addr(target_addr), .reg_wdata(target_data), .reg_wstrb(mask),
      .reg_en(active), .reg_err(fault), .reg_rdata(target_addr),
      .reg_busy(stall), .reg_rerr(1'b0), .reg_rhold(1'b0),
      .clk, .rst_n, .s_axi_awid(id), .s_axi_awaddr(addr), .s_axi_awlen(len),
      .s_axi_awsize(3'd2), .s_axi_awburst(burst), .s_axi_awvalid(aw), .s_axi_awready(awready),
      .s_axi_wdata(data), .s_axi_wstrb(4'hf), .s_axi_wlast(last), .s_axi_wvalid(w), .s_axi_wready(wready),
      .s_axi_bvalid(bv), .s_axi_bready(accept), .s_axi_bid(bid), .s_axi_bresp(br),
      .s_axi_arid(id), .s_axi_araddr(addr), .s_axi_arlen(len), .s_axi_arsize(3'd2),
      .s_axi_arburst(burst), .s_axi_arvalid(ar), .s_axi_arready(arready),
      .s_axi_rvalid(rv), .s_axi_rready(accept), .s_axi_rdata(rd), .s_axi_rid(rid),
      .s_axi_rlast(rl), .s_axi_rresp(rr));
  end
  int beats;
  always @(posedge clk) begin
    if (aw || ar) beats<=0;
    else if (active) begin
      assert (!reject && target_addr==beat_addr(beats));
      if (writing) assert (target_data==beat_addr(beats));
      beats<=beats+1;
    end
  end
  task automatic tick;
    @(negedge clk);
  endtask
  initial begin
    repeat (3) tick(); rst_n=1;
    for (int pass=0; pass<3; pass++) begin
      addr=pass==1 ? 32'hffff7c00 : APB ? 32'hffff0000 : 0;
      len=pass==1 ? 255 : 0;
      id=pass==1 ? '1 : 0;
      fault=pass==1;
      aw=1; #1; assert (awready);
      tick(); aw=0; stall=1; tick(); stall=0;
      for (int i=0; i<=int'(len); i++) begin
        w=1; data=addr+4*i; last=i==int'(len); #1;
        while (!wready) tick();
        tick(); w=0;
      end
      while (!bv) tick();
      tick();
      assert (bv && bid==id && br==(fault ? 2 : 0) && beats==int'(len)+1);
      accept=1; tick(); accept=0;
      ar=1; #1; assert (arready);
      tick(); ar=0; stall=1; tick(); stall=0;
      if (APB) begin
        qual=0; repeat (2) begin tick(); assert (!rv); end
        qual=1;
      end
      for (int i=0; i<=int'(len); i++) begin
        while (!rv) tick();
        tick();
        assert (rv && rid==id && rr==(fault ? 2 : 0));
        assert (rd==addr+4*i && rl==(i==int'(len)));
        accept=1; tick(); accept=0;
      end
      assert (beats==int'(len)+1);
    end
    // Burst lengths 2/4/8/16. The register bridge rejects WRAP.
    // An unmapped APB burst must drain without any downstream accesses.
    for(int n=0;n<96;n++) begin
      burst=2'(n%3);
      len=8'((2<<((n/3)%4))-1);
      id=5'($urandom);
      addr=(APB ? 32'hffff0000 : 0) + 4*$urandom_range(239);
      if(APB && n%8==0) addr=32'h2000;
      reject=APB ? n%8==0 : burst==2;
      fault=n%5==1;
      expected=reject && APB ? 3 : (reject || fault) ? 2 : 0;
      aw=1; #1; assert(awready); tick(); aw=0;
      for(int i=0;i<=int'(len);i++) begin
        repeat($urandom_range(3)+1) tick();
        w=1; data=beat_addr(i); last=i==int'(len);
        stall=1; #1;
        if(!APB) repeat($urandom_range(3)) tick();
        stall=0; #1;
        while(!wready) tick();
        tick(); w=0;
      end
      while(!bv) tick();
      repeat($urandom_range(4)+1) begin
        assert(bv && bid==id && br==expected);
        tick();
      end
      assert(beats==(reject ? 0 : int'(len)+1));
      accept=1; tick(); accept=0;
      ar=1; #1; assert(arready); tick(); ar=0;
      for(int i=0;i<=int'(len);i++) begin
        qual=0; stall=1; repeat($urandom_range(3)+1) tick();
        qual=1; repeat($urandom_range(3)) tick(); stall=0;
        while(!rv) tick();
        repeat($urandom_range(4)+1) begin
          assert(rv && rid==id && rr==expected && rl==(i==int'(len)));
          assert(rd==(reject ? 0 : beat_addr(i)));
          tick();
        end
        accept=1; tick(); accept=0;
      end
      assert(beats==(reject ? 0 : int'(len)+1));
    end
    rst_n=0; tick(); done=1;
  end
endmodule

module tb_bridge_walk;
  bit clk;
  wire [2:0] done;
  always #5 clk=!clk;
  bridge_walk reg0(clk,done[0]);
  bridge_walk #(.LATENCY(1)) reg1(clk,done[1]);
  bridge_walk #(.APB(1)) apb(clk,done[2]);
  initial begin
    wait(&done);
    $display("PASS AXI register and APB burst addresses, stalls and errors");
    $finish;
  end
  initial #600000 $fatal(1,"timeout");
endmodule
