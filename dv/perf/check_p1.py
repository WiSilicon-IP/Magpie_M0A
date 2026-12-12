# SPDX-License-Identifier: Apache-2.0
"""Check P1 CPU retirement, zero-wait cycle counts and lockstep equivalence."""
import csv
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'build/perf'
CONTROLS = {
    'p1small': 'small', 'p1balanced': 'balanced', 'p1128': 'performance',
    'p1256': 'single256', 'p1ff128': 'performance', 'p1ff256': 'single256',
    'p1mixed': 'p1mixed', 'p1remote': 'cache256x32',
}


def main():
    base = {}
    for name in ['axi_latency', 'm0a']:
        with (ROOT / 'docs/m0a' / (name + '.csv')).open() as f:
            base.update({x['profile']: int(x['cycles']) for x in csv.DictReader(f)
                         if x['latency'] == '1'})
    with (ROOT / 'docs/m0a/p1_latency.csv').open() as f:
        mixed, = (int(r['cycles']) for r in csv.DictReader(f)
                  if r['profile'] == 'p1mixed' and r['latency'] == '1')
    base['p1mixed'] = mixed
    rows = []
    for profile, ref in CONTROLS.items():
        src = OUT / profile
        result = json.loads((src / 'coremark.json').read_text())
        cpu, dcls = (result['results'][k] for k in ['single', 'dcls'])
        if (result['profile'] != profile or cpu != dcls or cpu['status'] != 'PASS'
                or cpu['instret'] != 2722149 or cpu['iterations'] != 10
                or not cpu['crc_validated'] or cpu['cycles'] != base[ref]):
            raise ValueError(f'{profile}: {cpu}, {dcls}')
        digest = hashlib.sha256((src / 'fw/coremark.bin').read_bytes()).hexdigest()
        rows.append(dict(profile=profile, cycles=cpu['cycles'], instret=cpu['instret'],
                         cm_mhz=cpu['coremark_per_mhz'], cpi=cpu['cpi'], sha256=digest))
    if len({r['sha256'] for r in rows}) != 1:
        raise ValueError('Mismatched binaries')
    with (OUT / 'p1_coremark.csv').open('w', newline='') as f:
        writer = csv.DictWriter(f, rows[0].keys(), lineterminator='\n')
        writer.writeheader()
        writer.writerows(rows)
    print('PASS P1 single and DCLS, FF vs latch and M0 baseline checks')


if __name__ == '__main__':
    main()
