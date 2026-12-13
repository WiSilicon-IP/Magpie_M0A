# SPDX-License-Identifier: Apache-2.0
# a0 is the scratch page, a1 is the seed-dependent payload.
 la t0,trap_entry
 csrw mtvec,t0
 csrr t1,mtvec
 csrrw t1,mscratch,a1
 csrrs t1,mscratch,a0
 csrrc t2,mscratch,a0
 csrrwi t3,mscratch,7
 csrrsi t4,mscratch,16
 csrrci t5,mscratch,5
 csrr t6,mscratch
 li s0,0
 .option push
 .option norvc
 ecall
 ebreak
 .word 0x0000000b
 .option pop
 # Raise a pending machine software interrupt before enabling MIE.
 li s1,0x02000000
 li s2,1
 sw s2,0(s1)
 csrsi mie,8
 csrr t1,mie
 csrsi mstatus,8
 csrci mstatus,8
 csrci mie,8
 j after_handler
 .balign 4
trap_entry:
 csrr t0,mcause
 csrr t1,mepc
 csrr t2,mtval
 csrr t3,mstatus
 addi s0,s0,1
 bltz t0,software_irq
 addi t1,t1,4
 csrw mepc,t1
 mret
software_irq:
 sw zero,0(s1)
 mret
after_handler:
 li t0,4
 bne s0,t0,failed
 j memory_tests
failed:
 j failed
memory_tests:
 sw a1,0(a0)
 sw a1,4(a0)
 .irp off,1,2,3
 sw a1,\off(a0)
 lw a2,\off(a0)
 lw a3,0(a0)
 lw a4,4(a0)
 sh a1,\off(a0)
 lh a5,\off(a0)
 lhu a6,\off(a0)
 lw a7,0(a0)
 lw t6,4(a0)
 .endr
