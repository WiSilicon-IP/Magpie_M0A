// SPDX-License-Identifier: Apache-2.0
// Check DM register traffic and carry propagation from reset without deposits.
module tb_dmi_count;
  bit clk, reset=1, valid, write_en, auth;
  bit [6:0] addr;
  bit [31:0] payload;
  wire [31:0] response;
  wire [63:0] reads, writes;
  always #5 clk=!clk;
  dm #(.AUTH(1)) dut(.clk,.rst(reset),.sys_rst_n(!reset),.hart_halted('1),.hart_havereset('0),
    .dmi_req_en(valid),.dmi_req_write(write_en),.dmi_req_addr(addr),.dmi_req_data(payload),
    .dmi_resp_data(response),.dmi_reads(reads),.dmi_writes(writes),.auth_ok_i(auth),
    .authbusy_i(!auth),.authdata_rdata_i(payload),.sba_en_i('0),.acc_err('0),.acc_rdata('0),
    .sba_arready('0),.sba_rvalid('0),.sba_rdata('0),.sba_rresp('0),
    .sba_awready('0),.sba_wready('0),.sba_bresp('0),.sba_bvalid('0));
  initial begin
    repeat(3) @(negedge clk);
    reset=0; valid=1; addr='h30;
    payload='1; #1; assert (response=='1); @(negedge clk);
    payload=0; #1; assert (response==0); @(negedge clk);
    auth=1; addr='h10; write_en=1; payload=1; @(negedge clk);
    addr='h05;
    for (int i=0; i<262144; i++) begin
      write_en=1; payload=i^32'h55aa55aa; @(negedge clk);
      write_en=0; #1; assert (response==payload); @(negedge clk);
    end
    assert (reads==262144 && writes==262145);
    addr='h17; write_en=1; payload='1; @(negedge clk);
    write_en=0; #1; assert (response=='1);
    reset=1; @(negedge clk);
    assert (reads==0 && writes==0);
    $display("PASS DMI readback, counter carries and reset");
    $finish;
  end
endmodule
