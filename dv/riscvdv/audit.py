# SPDX-License-Identifier: Apache-2.0
"""Check the directed event counts independently of Spike trace comparison."""
import json
import sys
from collections import Counter
from pathlib import Path


def counts(log):
    result = Counter()
    with log.open() as stream:
        for line in stream:
            if line.startswith('EVENT '):
                _, _, trap, entry = line.split()
                result['traps'] += int(trap)
                result['entries'] += int(entry)
            if not line.startswith('RET '):
                continue
            _, ins, _, val, addr, r, w, _ = (int(x, 16) for x in line.split()[1:])
            result['records'] += 1
            if ins == 0x30200073:
                result['mret'] += 1
            if ins == 0x342022f3:  # csrr t0, mcause
                result[f'cause_{val:x}'] += 1
            width = (r | w).bit_count()
            if width and addr % width:
                result['misaligned'] += 1
                if addr % 4 + width > 4:
                    result['cross_word'] += 1
    return result


def main(run):
    totals = Counter()
    cases = json.loads((run / 'summary.json').read_text())
    if not cases or any(c['status'] != 'PASS' or not c['profiles'] for c in cases):
        sys.exit('Expected a completed, passing dv-priv run')
    for case in cases:
        folder = run / f"seed_{case['seed']}"
        for profile in case['profiles']:
            log = folder / profile / 'rtl.log'
            actual = counts(log)
            expected = Counter(records=case['records'], entries=4, traps=3, mret=4,
                               cause_b=1, cause_3=1, cause_2=1, cause_80000003=1,
                               misaligned=12, cross_word=9)
            if actual != expected:
                sys.exit(f'{log}: expected {expected}, got {actual}')
            totals.update(actual)
    print(json.dumps(totals, indent=2))


if __name__ == '__main__':
    main(Path(sys.argv[1]))
