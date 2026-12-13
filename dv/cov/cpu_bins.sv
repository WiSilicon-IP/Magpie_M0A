// SPDX-License-Identifier: Apache-2.0
// Each label is one planned bin. Sample at the DUT clock edge.

module cov_rv32i(input wire clk, rst_n, retire_ev, is_m_op, is_branch, br_take, fence_i_o,
    ex_trap, is_ecall, is_ebreak, ebreak_dbg, legal, ir_c_q, early_seq, early_tgt,
    ibuf_hit, i_arvalid, i_arready, halt_now, resume_go, input wire [31:0] ir_q, pc_q, input wire [2:0] f3);
  lui: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h37);
  auipc: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h17);
  jal: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h6f);
  jalr: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h67);
  lb: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h03 && f3 == 0);
  lh: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h03 && f3 == 1);
  lw: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h03 && f3 == 2);
  lbu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h03 && f3 == 4);
  lhu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h03 && f3 == 5);
  sb: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h23 && f3 == 0);
  sh: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h23 && f3 == 1);
  sw: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h23 && f3 == 2);
  addi: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 0);
  slli: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 1);
  slti: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 2);
  sltiu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 3);
  xori: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 4);
  srai: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 5 && ir_q[30]);
  srli: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 5 && !ir_q[30]);
  ori: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 6);
  andi: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h13 && f3 == 7);
  sub: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 0 && !is_m_op && ir_q[30]);
  add: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 0 && !is_m_op && !ir_q[30]);
  sll: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 1 && !is_m_op);
  slt: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 2 && !is_m_op);
  sltu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 3 && !is_m_op);
  xor_op: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 4 && !is_m_op);
  sra: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 5 && !is_m_op && ir_q[30]);
  srl: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 5 && !is_m_op && !ir_q[30]);
  or_op: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 6 && !is_m_op);
  and_op: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h33 && f3 == 7 && !is_m_op);
  csrrw: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h73 && f3 == 1);
  csrrs: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h73 && f3 == 2);
  csrrc: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h73 && f3 == 3);
  csrrwi: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h73 && f3 == 5);
  csrrsi: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h73 && f3 == 6);
  csrrci: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h73 && f3 == 7);
  mul: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 0);
  mulh: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 1);
  mulhsu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 2);
  mulhu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 3);
  div_op: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 4);
  divu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 5);
  rem_op: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 6);
  remu: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_m_op && f3 == 7);
  beq_taken: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 0 && br_take);
  beq_fallthrough: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 0 && !br_take);
  bne_taken: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 1 && br_take);
  bne_fallthrough: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 1 && !br_take);
  blt_taken: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 4 && br_take);
  blt_fallthrough: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 4 && !br_take);
  bge_taken: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 5 && br_take);
  bge_fallthrough: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 5 && !br_take);
  bltu_taken: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 6 && br_take);
  bltu_fallthrough: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 6 && !br_take);
  bgeu_taken: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 7 && br_take);
  bgeu_fallthrough: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && is_branch && f3 == 7 && !br_take);
  fence: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q[6:0] == 7'h0f && f3 == 0);
  fence_i: cover property (@(posedge clk) disable iff (!rst_n) fence_i_o);
  mret: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q == 32'h30200073);
  wfi: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_q == 32'h10500073);
  ecall: cover property (@(posedge clk) disable iff (!rst_n) ex_trap && is_ecall);
  ebreak: cover property (@(posedge clk) disable iff (!rst_n) (ex_trap && is_ebreak) || ebreak_dbg);
  illegal: cover property (@(posedge clk) disable iff (!rst_n) ex_trap && !legal);
  rvc: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && ir_c_q);
  cross_word: cover property (@(posedge clk) disable iff (!rst_n) retire_ev && !ir_c_q && pc_q[1]);
  seq_hit: cover property (@(posedge clk) disable iff (!rst_n) early_seq && ibuf_hit);
  target_hit: cover property (@(posedge clk) disable iff (!rst_n) early_tgt && ibuf_hit);
  seq_request: cover property (@(posedge clk) disable iff (!rst_n) early_seq && i_arvalid && i_arready);
  target_request: cover property (@(posedge clk) disable iff (!rst_n) early_tgt && i_arvalid && i_arready);
  halt: cover property (@(posedge clk) disable iff (!rst_n) halt_now);
  resume: cover property (@(posedge clk) disable iff (!rst_n) resume_go);
endmodule
bind rv32i cov_rv32i monitor_inst (.*);

module cov_rv32i_csr(input wire clk, rst_n, irq_take, rnmi_take, rnmi_exception);
  irq: cover property (@(posedge clk) disable iff (!rst_n) irq_take);
  rnmi: cover property (@(posedge clk) disable iff (!rst_n) rnmi_take);
  rnmi_fault: cover property (@(posedge clk) disable iff (!rst_n) rnmi_exception);
endmodule
bind rv32i_csr cov_rv32i_csr monitor_inst (.*);

module cov_dcls_cmp(input wire clk, rst_ni, e_real, st_ok_o, err_o, clr_i, ext_err_i);
  real_error: cover property (@(posedge clk) disable iff (!rst_ni) e_real);
  selftest_pass: cover property (@(posedge clk) disable iff (!rst_ni) st_ok_o);
  clear_error: cover property (@(posedge clk) disable iff (!rst_ni) clr_i && err_o);
  external_error: cover property (@(posedge clk) disable iff (!rst_ni) ext_err_i);
endmodule
bind dcls_cmp cov_dcls_cmp monitor_inst (.*);
