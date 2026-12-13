// SPDX-License-Identifier: Apache-2.0
module tb #(parameter integer DEPTH=0, MODE=0, RNMI=0);
localparam integer CACHE = DEPTH == 0 ? 0 : 1;
bit [63:0] retired;
integer hits;
bit [31:0] rng;
bit stalls, msip, injected;
integer traps, entries;
// Assert RNMI on the first EBREAK execution boundary only.
wire nmi = RNMI != 0 && !injected && dut.state_q == 3 && dut.ir_q == 32'h00100073;
wire i_ready = !stalls || rng[0] || rng[1];
wire d_ready = !stalls || rng[2] || rng[3];
bit clk,rst_n,iv,dv,bv;
bit [31:0] mem[0:16383],idata,ddata;
always #5 clk=!clk;
rv32i #(.RNMI(RNMI),.RNMI_VEC('h4100),.RESET_PC('h4000),.RF_LATCH(1),.IBUF_LATCH(1),.ZICSR(1),.C_EXT(1),.M_EXT(1),.MISALIGN(1),.ZIFENCEI(1),
 .FETCH_EARLY(1+CACHE),.LSU_EARLY(CACHE),.MUL_CYCLES(2),.DIV_EARLY(0),.ROM_FAST(1),
 .IBUF(CACHE),.IBUF_ENTRIES(CACHE != 0 ? DEPTH : 8),.IBUF_MODE(MODE),.IBUF_COMPACT(CACHE),.IBUF_SUPPRESS(CACHE))
dut(.clk,.rst_n,.i_arready(i_ready),.i_rvalid(iv),.i_rdata(idata),.i_rresp('0),
 .d_arready(d_ready),.d_rvalid(dv),.d_rdata(ddata),.d_rresp('0),
 .d_awready(d_ready),.d_wready(d_ready),.d_bvalid(bv),.d_bresp('0),
 .dm_halt_req_i(0),.dm_resume_req_i(0),.dm_acc_en_i(0),.dm_acc_write_i(0),
 .dm_acc_regno_i(0),.dm_acc_wdata_i(0),.irq_fast_i(0),.irq_nm_i(nmi),
 .irq_m_soft_i(msip),.irq_m_timer_i(0),.irq_m_ext_i(0));
initial begin
 if (!$value$plusargs("seed=%d",rng) || rng==0) $fatal;
 stalls=$test$plusargs("stalls");
 $readmemh("../mem.hex",mem,4096);
 repeat(5) @(negedge clk);
 rst_n=1;
 repeat(200000) @(negedge clk);
 $fatal;
end
always @(posedge clk) if(rst_n) begin
 if(nmi) begin
  assert(dut.sync_preempted);
  injected <= 1;
 end
 rng <= {rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
 if(dut.ibuf_hit) hits <= hits+1;
 if(dut.i_arvalid && i_ready) begin
  assert(dut.i_araddr[31:16]==0 && dut.i_araddr>=16384 && (!iv||dut.i_rready));
  iv<=1; idata<=mem[dut.i_araddr[15:2]];
 end else if(dut.i_rready) iv<=0;
 if(dut.d_arvalid && d_ready) begin
  assert(dut.d_araddr[31:16]==0 && dut.d_araddr>=57344 && (!dv||dut.d_rready));
  dv<=1; ddata<=mem[dut.d_araddr[15:2]];
 end else if(dut.d_rready) dv<=0;
 assert(dut.d_awvalid==dut.d_wvalid);
 if(dut.d_awvalid && d_ready) begin
  assert(!bv || dut.d_bready);
  bv<=1;
  if(dut.d_awaddr==32'h02000000) begin
   assert(dut.d_wstrb==15);
   msip<=dut.d_wdata[0];
  end else begin
   assert(dut.d_awaddr[31:16]==0 && dut.d_awaddr>=57344);
   for(int i=0;i<4;i++) if(dut.d_wstrb[i])
    mem[dut.d_awaddr[15:2]][8*i+:8]<=dut.d_wdata[8*i+:8];
  end
 end else if(dut.d_bready) bv<=0;
end
always @(negedge clk) if(rst_n&&dut.rvfi_valid) begin
 $display("RET %08x %08x %02x %08x %08x %x %x %08x",dut.rvfi_pc_rdata,dut.rvfi_insn,dut.rvfi_rd_addr,dut.rvfi_rd_wdata,dut.rvfi_mem_addr,dut.rvfi_mem_rmask,dut.rvfi_mem_wmask,dut.rvfi_mem_wdata);
 assert(dut.rvfi_order == retired);
 if(dut.rvfi_trap || dut.rvfi_intr)
  $display("EVENT %0d %0d %0d",retired,dut.rvfi_trap,dut.rvfi_intr);
 if(dut.rvfi_trap) traps++;
 if(dut.rvfi_intr) entries++;
 retired++;
 if(dut.rvfi_mem_addr==32'h0000fff0 && dut.rvfi_mem_wmask==15) begin
  assert(mem[16380]==1);
  $display("DONE records=%0d hit_cycles=%0d",retired,hits);
  if(RNMI!=0) assert(injected && traps==1 && entries==2);
  assert(CACHE != 0 ? hits>0 : hits==0);
  $finish;
 end
end
endmodule
