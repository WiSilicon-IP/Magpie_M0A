# SPDX-License-Identifier: Apache-2.0
"""Source-level branch, directional toggle and named functional bin coverage."""
import csv
import json
import re
from collections import defaultdict
from pathlib import Path

from report import GROUPS


def summarize(files, base):
    planned = {}
    for path in (Path('dv/cov/cpu_bins.sv'), Path('dv/cov/axi_bins.sv')):
        for i, row in enumerate(path.read_text().splitlines(), 1):
            label = re.match(r'\s*(\w+): cover property', row)
            if label:
                planned[str(path), i, label[1]] = set()

    points = defaultdict(dict)
    observed = set()
    for test, path in files.items():
        types = set()
        with path.open() as stream:
            for row in stream:
                if not row.startswith("C '"):
                    continue
                meta, count = row[3:].rsplit("' ", 1)
                f = dict(x.split('\x02', 1) for x in meta.split('\x01') if '\x02' in x)
                kind, name = f['t'], f['f']
                if kind == 'user':
                    key = name, int(f['l']), f['o']
                    if key in planned:
                        observed.add(key)
                        if int(count):
                            planned[key].add(test)
                if kind not in ('branch', 'toggle') or not name.startswith(GROUPS):
                    continue
                types.add(kind)
                key = int(f['l']), int(f['n']), f['o']
                bucket = points[name, kind]
                bucket[key] = max(bucket.get(key, 0), int(count))
        if 'toggle' not in types:
            raise ValueError(f'Missing RTL toggle data for {test}')
    if planned.keys() != observed:
        raise ValueError(f'Missing functional instrumentation {planned.keys() - observed}')

    stats = {}
    with (base/'gaps.csv').open('w') as out:
        gaps = csv.writer(out, lineterminator='\n')
        gaps.writerow(['metric', 'file', 'line', 'column', 'point'])
        for (name, kind), bucket in sorted(points.items()):
            for key, count in sorted(bucket.items()):
                if not count:
                    gaps.writerow([kind, name, *key])
            stats.setdefault(name, {})[kind] = [sum(bool(v) for v in bucket.values()), len(bucket)]
    groups = {}
    for group in (*GROUPS, 'all'):
        rows = [v for k,v in stats.items() if group == 'all' or k.startswith(group)]
        groups[group] = {}
        for kind in ('branch', 'toggle'):
            hit, total = map(sum, zip(*(r.get(kind, [0, 0]) for r in rows)))
            groups[group][kind] = [hit, total]
            print(f'{group} {kind} {hit}/{total} ({100*hit/total:.2f}%)')
    bins = {f'{name}:{i}:{label}': sorted(tests) for (name,i,label), tests in planned.items()}
    missing = [key for key, tests in bins.items() if not tests]
    print(f'Functional {len(bins)-len(missing)}/{len(bins)}. Missing {missing}')
    result = dict(tests=list(files), groups=groups, files=stats, functional_bins=bins,
                  functional_missing=missing)
    (base/'metrics.json').write_text(json.dumps(result, indent=2)+'\n')
