# SPDX-License-Identifier: Apache-2.0
.section .text
.globl _start
.option norvc
_start:
 li s0,0
 li s1,0
 la t0,sync_handler
 csrw mtvec,t0
 csrsi 0x744,8
retry_pc:
 ebreak
 li t0,1
 bne s0,t0,fail
 bne s1,t0,fail
 la t1,tohost
 sw t0,0(t1)
fail:
 j fail
sync_handler:
 csrr t0,mcause
 li t1,3
 bne t0,t1,fail
 csrr t0,mepc
 la t1,retry_pc
 bne t0,t1,fail
 addi t0,t0,4
 csrw mepc,t0
 addi s1,s1,1
 mret
.org 0x100
nmi_handler:
 csrr t0,0x741
 la t1,retry_pc
 bne t0,t1,fail
 csrr t0,0x742
 li t1,0x80000000
 bne t0,t1,fail
 csrr t0,0x744
 andi t0,t0,8
 bnez t0,fail
 addi s0,s0,1
 .word 0x70200073
.section .tohost,"aw",@progbits
tohost: .dword 0,0
