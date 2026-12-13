// SPDX-License-Identifier: Apache-2.0
// Run through the CPU, checking writeback values and both branch outcomes.
.option norvc
.text
.global _start
.macro check value
  li t4, \value
  bne t2, t4, fail
.endm
.macro outcomes op, a, b
  \op \a, \b, 1f
  j fail
1:
  \op \b, \a, fail
.endm
_start:
  li t0, -7
  li t1, 3
  li t3, 0x80000000
  sh t0, 2(t3)
  fence
  lb t2, 2(t3)
  check -7
  lh t2, 2(t3)
  check -7
  lhu t2, 2(t3)
  check 65529
  slti t2, t0, 0
  check 1
  sltiu t2, t0, 1
  check 0
  xori t2, t0, 3
  check -6
  srai t2, t0, 2
  check -2
  sub t2, t0, t1
  check -10
  sll t2, t0, t1
  check -56
  slt t2, t0, t1
  check 1
  sltu t2, t0, t1
  check 0
  xor t2, t0, t1
  check -6
  sra t2, t0, t1
  check -1
  srl t2, t0, t1
  check 0x1fffffff
  csrrwi zero, mscratch, 15
  csrrc t2, mscratch, t1
  check 15
  csrr t2, mscratch
  check 12
  mulh t2, t0, t1
  check -1
  mulhsu t2, t0, t1
  check -1
  mulhu t2, t0, t1
  check 2
  divu t2, t0, t1
  check 1431655763
  rem t2, t0, t1
  check -1
  remu t2, t0, t1
  check 0
  outcomes blt, t0, t1
  outcomes bge, t1, t0
  outcomes bltu, t1, t0
  outcomes bgeu, t0, t1
  wfi
  // Freeze both 64-bit counters while testing both halves.
  li s1, 5
  csrw mcountinhibit, s1
  li s1, -1
  .irp csr, mcycle, mcycleh, minstret, minstreth, mscratch, mcause, mtval, 0x740
    csrw \csr, s1
    csrr t2, \csr
    check -1
    csrw \csr, zero
    csrr t2, \csr
    check 0
  .endr
  .irp csr, mepc, 0x741
    csrw \csr, s1
    csrr t2, \csr
    check -2
    csrw \csr, zero
  .endr
  csrw mtvec, s1
  csrr t2, mtvec
  check -3
  csrw mie, s1
  csrw mie, zero
  csrw mcountinhibit, zero
  .option norelax
  la s0, handle
  csrw mtvec, s0
  csrsi 0x744, 8  // Route access faults to mtvec after reset.
  // Exercise the SRAM boundary, split accesses and APB/CLINT data paths.
  li s1, -1
  li s2, 0
pattern:
  .irp address, 0x8000fffc, 0x80007fff, 0x80000001, 0x80000002, 0x10002004, 0x10002014, 0x10001000, 0x10001020, 0x02004000, 0x02004004
    li t3, \address
    sw s1, 0(t3)
    lw t2, 0(t3)
    bne t2, s1, fail
  .endr
  not s1, s1
  beqz s1, pattern
  // Check DECERR handling with complementary aligned addresses.
  .irp address, 0xfffffffc, 0xaaaaaaa8, 0x55555554
    li t3, \address
    li s2, 7
    sw s1, 0(t3)
    bnez s2, fail
    li s2, 5
    lw t2, 0(t3)
    bnez s2, fail
  .endr
  // Fault at a halfword PC outside the executable windows.
  li t3, 0xffffff80
  li s2, 1
  jalr s3, t3, 0
  bnez s2, fail
  li t3, -2
  li s2, 1
  jalr s3, t3, 0
  bnez s2, fail
  // Exercise the entire PLIC and CLINT decode windows at legal offsets.
  .irp address, 0x0ffffffc, 0x0200fffc
    li t3, \address
    sw s1, 0(t3)
    lw t2, 0(t3)
    check 0
    sw zero, 0(t3)
  .endr
  li a0, 1
  j .
fail:
  li a0, -1
  j .
.balign 4
handle:
  beqz s2, fail
  csrr t2, mcause
  bne s2, t2, fail
  csrr t2, mtval
  bne t3, t2, fail
  csrr t2, mepc
  li t4, 1
  bne s2, t4, next
  bne t2, t3, fail
  addi t2, s3, -4
next:
  addi t2, t2, 4
  csrw mepc, t2
  li s2, 0
  mret
