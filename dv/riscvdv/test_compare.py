# SPDX-License-Identifier: Apache-2.0
import unittest
from compare import reference, retired, check, check_events


class Comparator(unittest.TestCase):
    def test_records(self):
        ref = reference(['core 0: 3 0x4000 (0x4505) x10 0x1',
                         'core 0: 3 0x4002 (0x00a50023) mem 0xee01 0x01',
                         'core 0: 3 0x4006 (0x01ff2023) mem 0xfff0 0x01'])
        rows = list(retired(['RET 4000 4505 a 1 0 0 0 0',
                             'RET 4002 00a50023 0 0 ee01 0 1 ffff0001',
                             'RET 4006 01ff2023 0 0 fff0 0 f 1']))
        check(ref, rows)
        for bad in [rows[1:], rows[:-1], rows + rows]:
            with self.assertRaises(ValueError):
                check(ref, bad)
        for field in range(8):
            bad = list(rows[1])
            bad[field] ^= 1
            with self.assertRaisesRegex(ValueError, 'order=1'):
                check(ref, [rows[0], tuple(bad), rows[2]])
        with self.assertRaises(ValueError):
            reference([])

    def test_events(self):
        lines = ['EVENT 2 1 0', 'EVENT 3 0 1']
        check_events(lines, [(2, 1, 0), (3, 0, 1)])
        for bad in [[], [(2, 1, 0)], [(2, 1, 0), (4, 0, 1)]]:
            with self.assertRaises(ValueError):
                check_events(lines, bad)
        with self.assertRaisesRegex(ValueError, 'wrong trap instruction'):
            reference(['core 0: 0x4000 (0x00000073) ecall',
                       'core 0: exception trap_breakpoint, epc 0x4000'], [])
