// SPDX-License-Identifier: Apache-2.0
module tb_i2c_pair;
  bit clk,rst_n,phase,wr,other_low;
  bit [1:0] sel;
  bit [11:0] addr;
  bit [31:0] data;
  wire [1:0] scl_pull,sda_pull,irq,ready,err;
  wire [31:0] rd[2];
  wire scl=!(|scl_pull), sda=!(|sda_pull || other_low);
  always #5 clk=!clk;
  for(genvar i=0;i<2;i++) begin: port
    apb_i2c dev(.pclk(clk),.presetn(rst_n),.pclken(1'b1),.psel(sel[i]),
      .penable(phase),.pwrite(wr),.paddr(addr),.pwdata(data),.pstrb(wr?4'hf:0),
      .pprot({3{wr}}),.prdata(rd[i]),.pready(ready[i]),.pslverr(err[i]),
      .irq_o(irq[i]),.scl_oe(scl_pull[i]),.sda_oe(sda_pull[i]),.scl_i(scl),.sda_i(sda));
  end
  task automatic tick;
    @(negedge clk);
  endtask
  task automatic access(input bit dev,write_en,input bit [11:0] offset,input bit [31:0] value);
    sel=1<<dev; addr=offset; wr=write_en; data=value; tick(); phase=1; #1;
    assert(ready[dev] && !err[dev]);
    if(!wr) assert(rd[dev]==value) else $fatal(1,"port %d offset %h got %h expected %h",dev,addr,rd[dev],value);
    tick(); phase=0; sel=0; tick();
  endtask
  task automatic finish_transfer;
    wait(irq[0]); tick();
    assert(port[0].dev.is_done && !port[0].dev.is_nack && !port[0].dev.is_arb);
    access(0,1,36,16); assert(!irq[0]);
  endtask
  initial begin
    repeat(5) tick(); rst_n=1; repeat(8) tick();
    access(1,1,20,7'h23); access(1,1,16,16'hffff); access(1,1,0,3);
    access(0,1,16,12); access(0,1,32,'h1c);
    // Queue a START, six data bytes, then a last byte with STOP.
    access(0,1,8,'h146);
    for(int i=0;i<7;i++) access(0,1,8,(i==6?'h200:0) | (i[0]?0:'hff));
    assert(port[0].dev.cmd_full);
    access(0,1,0,1); finish_transfer();
    for(int i=0;i<7;i++) access(1,0,28,i[0]?0:'hff);
    // Empty TX stretches SCL until software supplies bytes.
    access(0,1,8,'h147);
    for(int i=0;i<8;i++) access(0,1,8,i==7?'he00:'h400);
    wait(scl_pull[1]); repeat(16) tick(); assert(!scl);
    for(int i=0;i<8;i++) access(1,1,24,i[0]?0:'hff);
    finish_transfer(); assert(port[0].dev.rx_full);
    for(int i=0;i<8;i++) access(0,0,12,i[0]?0:'hff);
    // Hold the bus during a long START setup and check arbitration loss.
    access(0,1,16,'hffff); access(0,1,44,'hffff);
    access(0,1,8,'h146); repeat(100) tick(); other_low=1;
    wait(irq[0]); assert(port[0].dev.is_arb);
    other_low=0; access(0,1,36,8); assert(!irq[0]);
    $display("PASS I2C pair, stretched read, FIFO data, arbitration and W1C");
    $finish;
  end
  initial #10000000 $fatal(1,"timeout");
endmodule
