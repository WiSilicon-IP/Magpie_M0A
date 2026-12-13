// SPDX-License-Identifier: Apache-2.0
module tb_io_walk;
  bit clk, rst_n, sel, enable, wr, safe;
  bit [31:0] data, addr, pins;
  bit [14:0] src;
  bit [3:0] strb;
  wire [31:0] rd, gpio, oe, prio_rd, time_rd;
  wire ready, fault, alert, irq;
  always #5 clk=!clk;
  // Two independent APB targets share a test sequencer. Both registers
  // are writable 32-bit fields that reset to zero.
  bit qual, probe, phase, probe_write;
  wire [31:0] timer_rd, i2c_rd;
  wire timer_ready, i2c_ready, timer_err, i2c_err;
  bit [11:0] timer_addr;
  apb_timer #(.SAFETY(1)) timer(.pclk(clk), .presetn(rst_n), .pclken(qual), .psel(probe),
    .penable(phase), .pwrite(probe_write), .paddr(timer_addr), .pwdata('1),
    .pstrb({4{probe_write}}), .pprot('0), .prdata(timer_rd), .dbg_halt_i('0),
    .pready(timer_ready), .pslverr(timer_err));
  apb_i2c serial(.pclk(clk), .presetn(rst_n), .pclken(qual), .psel(probe),
    .penable(phase), .pwrite(probe_write), .paddr(12'h2c), .pwdata('1),
    .pstrb({4{probe_write}}), .pprot('1), .prdata(i2c_rd), .sda_i('1), .scl_i('1),
    .pready(i2c_ready), .pslverr(i2c_err));
  apb_gpio #(.SAFETY(1)) port(.pclk(clk), .presetn(rst_n), .pclken(1'b1),
    .psel(sel), .penable(enable), .pwrite(wr), .paddr(addr[11:0]), .pwdata(data),
    .pstrb(wr ? 4'hf : 4'h0), .pprot(3'b0), .prdata(rd), .pready(ready), .pslverr(fault),
    .gpio_i(pins), .gpio_o(gpio), .gpio_oe(oe), .safety_err_i(safe), .safety_req_o(alert));
  soc_plic plic(.clk, .rst_n, .src, .en(!sel), .addr, .wstrb(strb),
    .wdata(data), .rdata(prio_rd), .meip_o(irq));
  clint cl(.clk, .resetn(rst_n), .en(!sel && addr[25]), .addr,
    .wstrb(strb), .wdata(data), .rdata(time_rd));
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic apb(input bit write, input int offset, value);
    sel=1; enable=0; addr=offset; data=value; wr=write; tick();
    enable=1; #1;
    assert (ready && !fault);
    if (!write) assert (rd==value);
    tick(); sel=0; enable=0;
  endtask
  task automatic put(input int offset, value);
    addr=offset; data=value; strb='1; tick(); strb=0;
  endtask
  initial begin
    repeat(3) tick(); rst_n=1;
    probe=1; probe_write=1; qual=1; tick();
    phase=1; qual=0; repeat (3) tick();
    assert (timer.load_wr==0 && timer.load_q[0]==0 && serial.scl_low_extra==0);
    qual=1; tick();
    phase=0; probe_write=0; tick(); phase=1; #1;
    assert (timer_ready && i2c_ready && !timer_err && !i2c_err);
    assert (timer_rd=='1 && i2c_rd=='1);
    tick(); phase=0; probe=0;
    // Enable redundant counting, then reload both channels from channel 0.
    probe=1; probe_write=1; timer_addr='h40; tick(); phase=1; tick(); phase=0;
    timer_addr=0; tick(); phase=1; tick(); phase=0; probe=0;
    assert(timer.dual && timer.armed && timer.value[0]=='1 && timer.value[1]=='1);
    // Inject a single channel mismatch and check the sticky alarm through APB.
    repeat(2) tick(); assert(!timer.safety_req_o);
    force timer.g_ch[1].u_ch.value[0]=0; tick();
    release timer.g_ch[1].u_ch.value[0]; tick();
    assert(timer.safety_req_o && timer.cmperr && !timer.perr);
    timer_addr='h48; probe=1; probe_write=0; tick(); phase=1; #1;
    assert(timer_ready && !timer_err && timer_rd[4] && !timer_rd[2]);
    tick(); probe=0; phase=0;
    rst_n=0; tick(); rst_n=1; tick(); assert(!timer.safety_req_o);
    // Separate reset epoch so parity must independently generate an alert.
    force timer.g_safe.ref_p[0]=1; tick(); release timer.g_safe.ref_p; tick();
    assert(timer.safety_req_o && timer.perr && !timer.cmperr);
    // Ignore partial writes outside the MSIP and PLIC enable lanes.
    addr='h02000000; data='1; strb=2; tick(); strb=0; #1; assert(time_rd==0);
    addr='h2000; strb=4; tick(); strb=0; #1; assert(prio_rd==0);
    put('h2000,'1);
    for (int i=1; i<=15; i++) begin
      put(4*i,7); #1; assert (prio_rd==7);
      src=1<<(i-1); tick(); src=0;
      addr='h200004; #1;
      assert (irq && prio_rd==i);
      tick(); assert (!irq);
      put('h200004,i);
      put(4*i,0);
    end
    put('h2000,0);
    // mtime is read-only. Exercise each byte lane on mtimecmp instead.
    for (int h=0; h<2; h++) begin
      put(32'h02004000+4*h,0); #1; assert (time_rd==0);
      for (int lane=0; lane<4; lane++) begin
        strb=1<<lane; data='1; tick(); strb=0; #1;
        assert (time_rd==(32'hffffffff >> (24-8*lane)));
      end
    end
    // All driven pins disagree with the sampled pads. Verify sticky W1C flags.
    apb(1,'h54,3);
    apb(1,'h4c,1);
    apb(1,'h48,'1);
    apb(1,4,'1);
    apb(1,'h14,'1);
    repeat(65540) tick();
    assert (port.g_rb.rb_cnt==16'hffff);
    assert (alert && gpio=='1 && oe=='1);
    apb(0,'h50,'1);
    pins='1; repeat(5) tick();
    apb(1,'h50,'1);
    apb(0,'h50,0);
    assert (!alert);
    assert (port.g_rb.rb_cnt==0);
    apb(1,'h48,0);
    apb(1,'h40,0);
    apb(1,'h44,0);
    safe=1; tick(); assert (gpio==0 && oe==0);
    safe=0; tick(); assert (gpio=='1 && oe=='1);
    // Inject one parity reference fault after the write pipeline drains.
    repeat(3) tick(); assert(!port.perr);
    force port.g_par.ref_p[0]=1'b1; tick(); release port.g_par.ref_p;
    tick(); assert(port.perr && alert);
    rst_n=0; tick();
    assert (serial.scl_low_extra==0 && timer.load_q[0]==0 && !timer.safety_req_o);
    $display("PASS PLIC claim/complete, CLINT byte writes and GPIO readback");
    $finish;
  end
endmodule
