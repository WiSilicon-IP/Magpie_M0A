// SPDX-License-Identifier: Apache-2.0
// Physical TAP scans through the SoC debug master and 3x5 AXI fabric.
module tb_sba_walk;
  bit clk,rst_n,tck,tms,tdi,selftest,clear;
  wire tdo,st_ok,err;
  always #5 clk=!clk;
  wire scl_pull,sda_pull;
  magpie_m0_top #(.FPGA_I2C(1)) dut(
    .clk,.reset_n(rst_n),.uart_rx_i(1'b1),.gpio_i('0),
    .i2c_scl_i(!scl_pull),.i2c_sda_i(!sda_pull),
    .i2c_scl_pull(scl_pull),.i2c_sda_pull(sda_pull),.dcls_err_o(err),.dcls_st_ok_o(st_ok),
    .dcls_selftest_i(selftest),.dcls_err_clr_i(clear),.dcls_fi_i(1'b0),
    .tck_i(tck),.tms_i(tms),.tdi_i(tdi),.tdo_o(tdo),.nmi_i(1'b0));
  task automatic step(input bit mode,d);
    tms=mode; tdi=d; tck=0; repeat(4) @(negedge clk);
    tck=1; repeat(4) @(negedge clk);
  endtask
  bit [40:0] result;
  task automatic scan(input bit [40:0] payload);
    step(1,0); step(0,0); step(0,0);
    for(int i=0;i<41;i++) begin
      tms=(i==40); tdi=payload[i]; tck=0; repeat(4) @(negedge clk);
      result[i]=tdo;
      tck=1; repeat(4) @(negedge clk);
    end
    step(1,0); step(0,0); repeat(8) @(negedge clk);
    assert(result[1:0]==0);
  endtask
  task automatic put(input bit [6:0] a,input bit [31:0] d);
    scan({a,d,2'd2});
  endtask
  task automatic check(input bit [6:0] a,input bit [31:0] mask,expected);
    scan({a,32'd0,2'd1}); scan('0);
    assert(result[40:34]==a && (result[33:2]&mask)==expected)
      else $fatal(1,"DMI %h got %h expected %h mask %h",a,result,expected,mask);
  endtask
  task automatic store(input bit [31:0] a,d);
    put('h39,a); put('h3c,d);
  endtask
  initial begin
    repeat(5) @(negedge clk); rst_n=1;
    repeat(40) @(negedge clk); selftest=1;
    repeat(12) @(negedge clk); selftest=0;
    assert(st_ok && !err); clear=1; @(negedge clk); clear=0;
    repeat(6) step(1,0); step(0,0);
    step(1,0); step(1,0); step(0,0); step(0,0);
    for(int i=0;i<5;i++) step(i==4,i==0 || i==4);
    step(1,0); step(0,0);
    put('h10,1); put('h10,'h80000001); check('h11,'h300,'h300);
    check('h7f,'1,0);
    // Byte stores on each lane, then read the reconstructed word.
    put('h38,0);
    for(int i=0;i<4;i++) begin
      put('h39,32'h8000fffc+i); put('h3c,'ha0+i);
    end
    put('h38,'h140000); put('h39,32'h8000fffc);
    check('h3c,'1,32'ha3a2a1a0);
    // Nonexistent APB slot must signal a bus error. Clear it via SBCS.
    put('h39,'h1000fffc); check('h38,'h7000,'h2000);
    put('h38,'h147000); put('h39,'h10000000); check('h38,'h7000,0);
    // Read reserved offsets inside the CLINT and PLIC windows.
    put('h39,'h0200fffc); check('h38,'h7000,0);
    put('h39,'h0ffffffc); check('h38,'h7000,0);
    put('h39,0); check('h38,'h7000,0);
    put('h38,'h40000);
    store('h02000000,0); store('h0c000004,1);
    check('h38,'h7000,0);
    store('h0000fffc,'hffffffff); check('h38,'h7000,'h2000);
    put('h38,'h47000);
    // No target on the open-drain bus. Check NACK at the fast IRQ input.
    store('h10003010,12); store('h10003020,4); store('h10003000,1);
    store('h10003008,'h146); repeat(1000) @(negedge clk);
    assert(dut.i2c_irq && dut.irq_fast[3]);
    store('h10003024,4); assert(!dut.i2c_irq && !dut.irq_fast[3]);
    check('h38,'h7000,0);
    assert(!err);
    $display("PASS DCLS self-test and JTAG SBA across five AXI targets");
    $finish;
  end
  initial #500000 $fatal;
endmodule
