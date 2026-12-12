# SPDX-License-Identifier: Apache-2.0
"""Validate the P4/P5 controls and single vs delayed-lockstep executions."""
import csv
import json
from pathlib import Path
import re
from p23 import P4, P5

ROOT = Path(__file__).resolve().parents[2]
PERF = ROOT / 'build/perf'


def results():
    rows = {}
    for name in [*P4, *P5]:
        d = PERF / name
        meta = json.loads((d / 'coremark.json').read_text())
        a, b = (meta['results'][k] for k in ('single','dcls'))
        if (meta['profile'] != name or a != b or a['status'] != 'PASS'
                or not a['crc_validated'] or a['iterations'] != 10):
            raise ValueError(f'CoreMark mismatch for {name}')
        log = (d / 'single/sim.log').read_text()
        sample, = re.findall(r'^(?:IBUF|L1) (.*)$', log, re.M)
        counts = {k:int(v) for k,v in (pair.split('=') for pair in sample.split())}
        if re.findall(r'^SAMPLES (\d+)$',log,re.M) != [str(a['cycles'])]:
            raise ValueError(name)
        if name in P4:
            if name.endswith('0'):
                if counts['touches'] != counts['writes']:
                    raise ValueError(name)
            else:
                ref = rows[name[:-1]+'0']
                if (a['cycles'] != ref['cycles'] or counts['touches'] != ref['touches']
                        or not 0 < counts['writes'] < counts['touches']):
                    raise ValueError(name)
        elif name.startswith('p5ram'):
            # The two minstret reads enclose the mcycle window plus two CSR/store pairs.
            if counts['ram_exec'] != a['instret'] - 4 or bool(P5[name][3]) != bool(counts['hits']):
                raise ValueError(f'Unexpected SRAM execution: {name}')
            if (name == 'p5ramflush') != bool(counts['flushes']):
                raise ValueError(name)
        elif counts['ram_exec']:
            raise ValueError(name)
        rows[name] = dict(profile=name, cycles=a['cycles'], dcls_cycles=b['cycles'],
                          instret=a['instret'], cm_mhz=round(1e7/a['cycles'],5),
                          cpi=a['cpi'], **counts)
    return rows


if __name__ == '__main__':
    data = results()
    for group, names in [('p4', P4), ('p5', P5)]:
        with (PERF / f'{group}_coremark.csv').open('w', newline='') as f:
            writer = csv.DictWriter(f, data[next(iter(names))], lineterminator='\n')
            writer.writeheader()
            writer.writerows(data[name] for name in names)
    print('PASS', len(data), 'single/DCLS pairs')
