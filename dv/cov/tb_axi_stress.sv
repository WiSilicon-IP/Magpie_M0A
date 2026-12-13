// SPDX-License-Identifier: Apache-2.0
// One outstanding refill. Vary AR acceptance, R gaps, CPU stalls and
// fault position independently. Check partial line validity after RLAST.
module refill_stress #(parameter int N=8, WRAP=1, EARLY=1, SYNC=1)
    (input bit clk, output bit done);
  bit rst_n, flush_i, i_arvalid, i_rready, arready, rvalid, rlast;
  bit [31:0] i_araddr, rdata, base, salt;
  bit [1:0] rresp;
  wire i_arready, i_rvalid, arvalid, rready;
  wire [31:0] i_rdata, araddr;
  wire [7:0] arlen;
  wire [1:0] i_rresp;
  m0_axi_ifetch #(.ENABLE(1), .LINE_BYTES(4*N), .LINES(2), .WAYS(2),
    .WRAP(WRAP), .EARLY_RESTART(EARLY), .SYNC_RAM(SYNC)) dut(
      .inv_valid(1'b0), .inv_word('0), .*);
  function automatic logic [31:0] word_at(input int index);
    return salt ^ (base+4*index);
  endfunction
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic fill(input int wanted, bad, input bit [1:0] err);
    int offset, demand_beat;
    bit delivered, pending;
    demand_beat=WRAP!=0 ? 0 : wanted;
    delivered=0; pending=0;
    i_araddr=base+4*wanted; i_arvalid=1;
    repeat($urandom_range(5)+1) begin
      #1; assert(arvalid && !i_arready && !i_rvalid && int'(arlen)==N-1);
      assert(araddr==(WRAP!=0 ? i_araddr : base));
      tick();
    end
    arready=1; #1; assert(i_arready && arvalid);
    tick(); arready=0; i_arvalid=0;
    for(int j=0;j<N;j++) begin
      offset=WRAP!=0 ? (wanted+j)%N : j;
      repeat($urandom_range(4)) begin
        #1; assert(i_rvalid==pending);
        if(pending) assert(i_rdata==word_at(wanted) && i_rresp==(bad==wanted ? err : 0));
        tick();
      end
      rvalid=1; rlast=j==N-1; rdata=word_at(offset); rresp=offset==bad ? err : 0;
      i_rready=1'($urandom);
      if(j==(EARLY!=0 ? demand_beat : N-1)) pending=1;
      #1; assert(rready && i_rvalid==pending);
      if(pending) begin
        assert(!delivered && i_rdata==word_at(wanted) && i_rresp==(bad==wanted ? err : 0));
        if(i_rready) begin delivered=1; pending=0; end
      end
      tick(); rvalid=0; rlast=0; i_rready=0; rdata=0; rresp=0;
    end
    if(pending) begin
      repeat($urandom_range(4)+1) begin
        #1; assert(i_rvalid && i_rdata==word_at(wanted) && i_rresp==(bad==wanted ? err : 0));
        tick();
      end
      i_rready=1; tick(); i_rready=0; delivered=1;
    end
    #1; assert(delivered && !i_rvalid && !rready);
  endtask
  task automatic hit(input int index);
    i_araddr=base+4*index; i_arvalid=1;
    #1; assert(i_arready && !arvalid);
    tick(); i_arvalid=0;
    repeat($urandom_range(2)+1) begin
      #1; assert(i_rvalid && i_rdata==word_at(index) && i_rresp==0);
      tick();
    end
    i_rready=1; tick(); i_rready=0;
  endtask
  initial begin
    int wanted, bad;
    repeat(3) tick(); rst_n=1;
    for(int trial=0;trial<96;trial++) begin
      flush_i=1; tick(); flush_i=0;
      base=$urandom_range(65536/(4*N)-1)*4*N;
      salt=$urandom;
      wanted=$urandom_range(N-1);
      case(trial%3)
        0: bad=-1;
        1: bad=wanted;
        default: bad=(wanted+1+$urandom_range(N-2))%N;
      endcase
      fill(wanted,bad,trial[0] ? 2'b10 : 2'b11);
      for(int i=0;i<N;i++) if(i!=bad) hit(i);
      // A faulting beat must miss on retry, then hit after a clean refill.
      if(bad>=0) begin fill(bad,-1,0); hit(bad); end
    end
    done=1;
  end
endmodule

module tb_axi_stress;
  bit clk;
  wire [3:0] done;
  always #5 clk=!clk;
  refill_stress #(.N(4),.WRAP(0),.EARLY(1),.SYNC(0)) a(clk,done[0]);
  refill_stress #(.N(8),.WRAP(0),.EARLY(0),.SYNC(1)) b(clk,done[1]);
  refill_stress #(.N(4),.WRAP(1),.EARLY(0),.SYNC(0)) c(clk,done[2]);
  refill_stress #(.N(8),.WRAP(1),.EARLY(1),.SYNC(1)) d(clk,done[3]);
  initial begin
    wait(&done);
    $display("PASS AXI INCR/WRAP 384 trials, 256 error retries, 2304 hit checks");
    $finish;
  end
  initial #500000 $fatal(1,"AXI stress timeout");
endmodule
