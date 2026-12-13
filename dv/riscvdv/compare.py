# SPDX-License-Identifier: Apache-2.0
"""Compare RVFI with single-hart Spike --log-commits (M mode)."""
import re
from itertools import zip_longest

ENTRY, TOHOST = 0x4000, 0xfff0
COMMIT = re.compile(
    r'core\s+0: 3 (0x\w+) \((0x\w+)\)(?: x\s*(\d+)\s+(0x\w+))?'
    r'(?: c[0-9]+_\w+ 0x[0-9a-f]+)*'
    r'(?: mem (0x\w+)(?: (0x\w+))?)?\s*')
FIELDS = 'pc insn rd value address rmask wmask store'.split()


TRAPS = {'trap_machine_ecall': 0x73, 'trap_breakpoint': 0x100073,
         'trap_illegal_instruction': 0x0b}


def reference(lines, events=None):
    rows = []
    causes = []
    decoded = None
    for line in lines:
        if events is not None:
            # Spike -l shows faulting instructions that do not commit.
            decode = re.fullmatch(r'core\s+0: (0x\w+) \((0x\w+)\).*\s*', line)
            if decode:
                decoded = tuple(int(x, 16) for x in decode.groups())
                continue
            if re.match(r'core\s+0:\s+(>>>>|tval )', line):
                continue
            exc = re.fullmatch(r'core\s+0: exception (.+), epc (0x\w+)\s*', line)
            if exc:
                name, pc = exc[1], int(exc[2], 16)
                causes.append(name)
                if name in TRAPS:
                    if decoded != (pc, TRAPS[name]):
                        raise ValueError(f'wrong trap instruction at {pc:#x}')
                    events.append((len(rows), 1, 0))
                    rows.append((pc, TRAPS[name], 0, 0, 0, 0, 0, 0))
                elif name != 'interrupt #3' or not rows or pc != rows[-1][0]+4:
                    raise ValueError(f'unexpected interrupt: {line}')
                events.append((len(rows), 0, 1))
                continue
        match = COMMIT.fullmatch(line)
        if not match:
            raise ValueError(f'unrecognized Spike record: {line}')
        pc, ins, rd, val, addr, data = [int(x or '0', 0) for x in match.groups()]
        if not rows and 0x1000 <= pc < 0x1100:
            continue  # Spike boot ROM
        if not rows and pc != ENTRY:
            raise ValueError(f'unexpected entry {pc:#x}')
        rm = wm = 0
        if match[5]:
            # RV32C integer loads/stores are words. MISALIGN=1 uses low lanes.
            width = 4 if ins & 3 != 3 else 1 << ((ins >> 12) & 3)
            if match[6]:
                wm = (1 << width) - 1
            else:
                rm = (1 << width) - 1
        rows.append((pc, ins, rd, val if rd else 0, addr, rm, wm, data))
        if (addr, wm, data) == (TOHOST, 15, 1):
            if events is not None and causes != [*TRAPS, 'interrupt #3']:
                raise ValueError(f'wrong exception sequence: {causes}')
            return rows
    raise ValueError('missing Spike completion store')


def retired(lines):
    for line in lines:
        if line.startswith('RET '):
            pc, ins, rd, val, addr, rm, wm, data = (
                int(x, 16) for x in line.split()[1:])
            yield (pc, ins, rd, val if rd else 0, addr if rm or wm else 0,
                   rm, wm, data & ((1 << (8 * wm.bit_count())) - 1))


def check(expected, actual):
    for index, (ref, rtl) in enumerate(zip_longest(expected, actual)):
        if ref != rtl:
            if ref is None or rtl is None:
                raise ValueError(f'order={index} unexpected end: Spike={ref} RTL={rtl}')
            diff = ', '.join(f'{name}: Spike={a:#x} RTL={b:#x}'
                             for name, a, b in zip(FIELDS, ref, rtl) if a != b)
            raise ValueError(f'order={index} PC={ref[0]:#x} {diff}')

def check_events(lines, expected):
    actual = [tuple(map(int, line.split()[1:])) for line in lines if line.startswith('EVENT ')]
    if actual != expected:
        raise ValueError(f'RVFI trap/handler boundaries: Spike={expected} RTL={actual}')
