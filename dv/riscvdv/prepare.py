# SPDX-License-Identifier: Apache-2.0
import random
import sys
from pathlib import Path
# Spike boot ROM leaves x5, x10 and x11 live. PyFlow can reserve any GPR.
clear = '\n'.join(f' li x{i},0' for i in range(1, 32))
extra = Path(__file__).with_name("priv.S").read_text() if "--priv" in sys.argv else ""
value = random.Random(int(sys.argv[1])).randrange(-2**31, 2**31)
s = Path('input.S').read_text()
Path("test.S").write_text(f"""
.section .text
.globl _start
_start:
{clear}
 li a0,0xe000
 li a1,{value}
{extra}
 remu a7,a1,a0
 remu a7,a1,zero
 div a7,a1,zero
 li a3,0x80000000
 li a4,-1
 div a7,a3,a4
 rem a7,a3,a4
 li a2,16
loop:
 sw a1,0(a0)
 lb a3,1(a0)
 lbu a4,2(a0)
 lh a5,2(a0)
 lhu a6,0(a0)
 sb a3,3(a0)
 sh a4,0(a0)
 lw a1,0(a0)
 xor a1,a1,a5
 addi a0,a0,4
 addi a2,a2,-1
 bnez a2,loop
 # Repeat a longer loop to exercise IBUF capacity and indexing.
 li a2,3
 .option push
 .option norvc
capacity_loop:
 .rept 80
 addi a1,a1,1
 .endr
 addi a2,a2,-1
 bnez a2,capacity_loop
 .option pop
""" + s[s.index('\ninit:'):s.index('\ntest_done:')] + """
test_done:
 la t5,tohost
 li t6,1
 sw t6,0(t5)
 j .
.section .data
.balign 16
.space 4096
user_stack_end:
.section .tohost,"aw",@progbits
.balign 8
.globl tohost
tohost: .dword 0
.globl fromhost
fromhost: .dword 0
""")
