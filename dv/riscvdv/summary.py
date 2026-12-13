# SPDX-License-Identifier: Apache-2.0
"""Count unique CPU RTL source points across parameterizations."""
import json


def summarize(out):
    points = {kind: set() for kind in ('line', 'branch', 'toggle')}
    hit = {kind: set() for kind in points}
    with (out / 'coverage.dat').open() as stream:
        for row in stream:
            if not row.startswith("C '"):
                continue
            meta, count = row[3:].rsplit("' ", 1)
            f = dict(x.split('\x02', 1) for x in meta.split('\x01') if '\x02' in x)
            name, kind = f['f'], f['t']
            if kind not in points or not name.startswith('rtl/'):
                continue
            if kind == 'line':
                keys = set()
                for span in f.get('S', f['l']).split(','):
                    lo, _, hi = span.partition('-')
                    keys.update((name, i) for i in range(int(lo), int(hi or lo)+1))
            else:
                keys = {(name, f['l'], f['n'], f['o'])}
            points[kind].update(keys)
            if int(count):
                hit[kind].update(keys)
    result = {}
    for kind, keys in points.items():
        if not keys:
            raise ValueError(f'no RTL {kind} coverage')
        result[kind] = dict(covered=len(hit[kind]), total=len(keys))
        print(f'CPU {kind}: {len(hit[kind])}/{len(keys)} ({len(hit[kind])/len(keys):.2%})')
    (out / 'coverage.json').write_text(json.dumps(result, indent=2)+'\n')
