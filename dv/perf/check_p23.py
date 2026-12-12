# SPDX-License-Identifier: Apache-2.0
"""Cross-check both core modes, six latency points and the compact storage controls."""
import csv
import json
from pathlib import Path

import p23
from run_axi_sweep import LATENCIES

ROOT = Path(__file__).resolve().parents[2]
perf = ROOT / 'build/perf'
out = perf / 'p23'
with (out / 'sweep.csv').open() as f:
    data = list(csv.DictReader(f))
sweep = {(row['profile'], int(row['latency'])): row for row in data}
if len(sweep) != len(data) or set(sweep) != {(p, n) for p in p23.ALL for n in LATENCIES}:
    raise ValueError('Unexpected latency matrix')
rows = []
for profile, (depth, mode, compact, size) in p23.ALL.items():
    info = json.loads((perf / profile / 'coremark.json').read_text())
    single, dual = (info['results'][k] for k in ('single', 'dcls'))
    base = sweep[profile, 1]
    if (info['profile'] != profile or single != dual or single['status'] != 'PASS'
            or not single['crc_validated'] or single['iterations'] != 10
            or any(single[k] != int(base[k]) for k in ('cycles', 'instret'))):
        raise ValueError(f'Single/DCLS/sweep mismatch: {profile}')
    if not size and (base['beats'] != base['reads'] or base['cache_hits'] != '0'):
        raise ValueError(f'Unexpected refill: {profile}')
    if size and not (0 <= 8 * int(base['reads']) - int(base['beats']) < 8):
        raise ValueError(f'Unexpected burst length: {profile}')
    for latency in LATENCIES:
        row = sweep[profile, latency]
        if compact:
            ref = sweep['p3d128c1024' if size else 'p2a', latency]
            if any(row[k] != ref[k] for k in ref if k != 'profile'):
                raise ValueError(f'Compact timing mismatch: {profile} L={latency}')
    rows.append(dict(profile=profile, depth=depth, mode=mode, compact=compact,
                     cache_bytes=size, single_cycles=single['cycles'], dcls_cycles=dual['cycles'],
                     instret=single['instret'], cm_mhz=base['cm_mhz'], cpi=base['cpi'],
                     ibuf_hit_pct=base['hit_pct'], axi_reads=base['reads'], crc='PASS'))
with (out / 'coremark.csv').open('w', newline='') as f:
    writer = csv.DictWriter(f, rows[0], lineterminator='\n')
    writer.writeheader()
    writer.writerows(rows)
print(f'PASS {len(rows)} single/DCLS pairs and {len(data)} AXI runs')
